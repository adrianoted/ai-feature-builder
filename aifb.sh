#!/usr/bin/env bash
# ai-feature-builder installer — copy-based, selective install of skills/rules into a target
# project's .claude/ and .cursor/ trees, plus verbatim orchestration scripts into
# scripts/ai-feature-builder/. Bash drives the CLI and guards; Node does the JSON parsing,
# generation (generate.mjs), and file writes.
#
# Usage:
#   aifb.sh init            [--target DIR] [--pack P]   copy ai-feature-builder.config.example.json -> ai-feature-builder.config.json;
#                                                          with --pack, also promote that pack's
#                                                          '<key>_pack_<name>' blocks to live top-level keys
#   aifb.sh add <group|id>… [--target DIR] [--pack P]   resolve, generate and copy items into the target
#   aifb.sh remove <id|grp>…[--target DIR]              delete only ledger-tracked files for those ids
#   aifb.sh list            [--target DIR]              print installed items from the ledger
#   aifb.sh update          [--target DIR]              re-run add for every tracked item (idempotent)
#   aifb.sh purge           [--target DIR]              full uninstall: remove every tracked item, delete
#                                                          .ai-feature-builder/ + ai-feature-builder.config.json, strip the .gitignore block
#
# --target defaults to the current directory.
#
# --pack <name> (add only) resolves the requested groups/ids against a pattern-specific
# pack at packs/<name>/manifest.json instead of the core manifest, and records the originating
# pack per item in the ledger. remove/update/list stay ledger-driven and take no --pack flag: each
# ledger entry carries its own pack, so update re-resolves every item against its recorded source.
#
# Orphans: when an id is renamed or dropped upstream, the target still holds its generated files.
# `update` reports each orphan and regenerates everything else (it never aborts on one); `remove`
# accepts an orphaned id by falling back to the ledger. Recovery is update -> read the warning ->
# remove <orphan>; `purge` is never required for it.
#
# The installer only ever touches files it created — tracked in <target>/.ai-feature-builder/installed.json.
# It never clobbers the user's own .claude/ or .cursor/ content, and never overwrites an
# existing ai-feature-builder.config.json.

set -euo pipefail

BUILDER_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

die() { echo "aifb.sh: $*" >&2; exit 1; }

require_tools() {
  local t
  for t in node git bash; do
    command -v "$t" >/dev/null 2>&1 || die "required tool '$t' not found on PATH"
  done
}

# --- parse: subcommand, then positional ids and --target in any order ---
[ $# -ge 1 ] || die "usage: aifb.sh <init|add|remove|list|update|purge> [ids…] [--target DIR]"
CMD="$1"; shift

TARGET="."
PACK=""
POSITIONAL=()
while [ $# -gt 0 ]; do
  case "$1" in
    --target)   [ $# -ge 2 ] || die "--target needs a directory argument"; TARGET="$2"; shift 2 ;;
    --target=*) TARGET="${1#--target=}"; shift ;;
    --pack)     [ $# -ge 2 ] || die "--pack needs a pack name argument"; PACK="$2"; shift 2 ;;
    --pack=*)   PACK="${1#--pack=}"; shift ;;
    -h|--help)  grep '^#' "$0" | sed 's/^#\{1,\} \{0,1\}//'; exit 0 ;;
    --*)        die "unknown option '$1'" ;;
    *)          POSITIONAL+=("$1"); shift ;;
  esac
done

require_tools
[ -d "$TARGET" ] || die "target directory '$TARGET' does not exist"
[ -z "$PACK" ] || [ "$CMD" = "add" ] || [ "$CMD" = "init" ] || die "--pack is only valid with 'add' or 'init'"

# Run the embedded Node driver: JSON resolve + generate + copy + ledger. The subcommand and
# ids are passed as argv; paths travel through the environment.
run_node() {
  BUILDER_ROOT="$BUILDER_ROOT" TARGET="$TARGET" PACK="$PACK" node --input-type=module - "$@" <<'NODE'
import {
  readFileSync, writeFileSync, mkdirSync, rmSync,
  existsSync, readdirSync, rmdirSync,
  copyFileSync, chmodSync, statSync,
} from 'node:fs';
import { dirname, join, basename } from 'node:path';
import { pathToFileURL } from 'node:url';

const BUILDER_ROOT = process.env.BUILDER_ROOT;
const TARGET = process.env.TARGET;
const PACK = process.env.PACK || ''; // '' = core manifest; else packs/<PACK>/
const [cmd, ...ids] = process.argv.slice(2);

const gen = await import(pathToFileURL(join(BUILDER_ROOT, 'generate.mjs')).href);

const ledgerPath = join(TARGET, '.ai-feature-builder', 'installed.json');
const readLedger = () =>
  existsSync(ledgerPath) ? JSON.parse(readFileSync(ledgerPath, 'utf8')) : {};
const writeLedger = (l) => {
  mkdirSync(dirname(ledgerPath), { recursive: true });
  writeFileSync(ledgerPath, `${JSON.stringify(l, null, 2)}\n`);
};

const die = (msg) => { console.error(`aifb.sh: ${msg}`); process.exit(1); };

// A pack name resolves to packs/<pack>/; '' (core) means the builder root.
const packRoot = (pack) => (pack ? join(BUILDER_ROOT, 'packs', pack) : BUILDER_ROOT);

// Non-fatal read: null when the pack (or its manifest) is gone. Used to detect ledger entries
// whose source no longer exists, without aborting the command that found them.
function loadManifestSafe(pack) {
  const p = join(packRoot(pack), 'manifest.json');
  return existsSync(p) ? JSON.parse(readFileSync(p, 'utf8')) : null;
}

function loadManifest(pack) {
  const m = loadManifestSafe(pack);
  if (!m) {
    die(pack
      ? `unknown pack '${pack}' — no manifest at packs/${pack}/manifest.json`
      : 'core manifest.json missing');
  }
  return m;
}

// Merge the core manifest with every pack manifest, so ledger-driven commands
// (remove) can expand a group id regardless of which source originally provided it. Each
// item is tagged with its pack ('' for core). Group/id collisions resolve last-wins — harmless
// here since remove only ever deletes files the ledger already tracks.
function loadMergedManifest() {
  const merged = { groups: {}, items: {} };
  const packs = [''];
  const packsDir = join(BUILDER_ROOT, 'packs');
  if (existsSync(packsDir)) {
    for (const name of readdirSync(packsDir)) {
      if (existsSync(join(packsDir, name, 'manifest.json'))) packs.push(name);
    }
  }
  for (const pack of packs) {
    const m = loadManifest(pack);
    Object.assign(merged.groups, m.groups);
    for (const [id, item] of Object.entries(m.items)) merged.items[id] = { ...item, pack };
  }
  return merged;
}

// A pack NAME is not a group id: `add clean-architecture` and `add --pack P clean-arch-python-fastapi`
// both land here, and the bare "unknown group or id" leaves the user guessing. We already hold what
// they need — packs/<name>/manifest.json exists and lists the groups — so say it. Returns '' when
// the token is not a pack, so the caller keeps the plain message.
function packHint(r) {
  // Guard the path join: '' resolves packRoot() to the builder root (the core manifest), and a
  // separator would walk out of packs/. Neither is a pack name.
  if (!r || r.includes('/') || r.includes('\\') || r === '.' || r === '..') return '';
  const m = loadManifestSafe(r);
  if (!m) return '';
  const groups = Object.keys(m.groups || {}).join(' ');
  return `\n  hint: '${r}' is a pack, not a group — did you mean --pack ${r}?`
    + `\n        one pack per invocation; list its groups explicitly (there is no "all"):`
    + `\n        aifb.sh add ${groups} --pack ${r}`;
}

// Expand requested groups/ids into a de-duplicated list of concrete item ids.
function resolveIds(manifest, requested) {
  const out = [];
  for (const r of requested) {
    if (manifest.groups[r]) out.push(...manifest.groups[r]);
    else if (manifest.items[r]) out.push(r);
    else die(`unknown group or id '${r}'${packHint(r)}`);
  }
  return [...new Set(out)];
}

// remove is ledger-driven by contract (see the header): an id that a rename or an upstream
// deletion removed from every manifest is still installed in the target, and must still be
// removable. Falling back to the ledger is the difference between `remove <orphan>` and `purge`,
// which would also delete the target's config. A typo still fails loudly — it is in neither place.
function resolveIdsForRemove(requested) {
  const manifest = loadMergedManifest();
  const ledger = readLedger();
  const out = [];
  for (const r of requested) {
    if (manifest.groups[r]) out.push(...manifest.groups[r]);
    else if (manifest.items[r]) out.push(r);
    else if (ledger[r]) out.push(r); // orphan: gone from every manifest, still on disk
    else die(`unknown group or id '${r}' — not in any manifest and not in the ledger`);
  }
  return [...new Set(out)];
}

function loadConfig() {
  const p = join(TARGET, 'ai-feature-builder.config.json');
  if (!existsSync(p)) die('ai-feature-builder.config.json not found in target — run "aifb.sh init" first');
  return JSON.parse(readFileSync(p, 'utf8'));
}

// Runtime config (not a placeholder): git.commit_generated toggles gitignore management.
function loadConfigSafe() {
  const p = join(TARGET, 'ai-feature-builder.config.json');
  return existsSync(p) ? JSON.parse(readFileSync(p, 'utf8')) : {};
}

// Pack config keys ship under a `<key>_pack_<name>` suffix in the example template. JSON has no
// commented-out state, and the suffix is what keeps them inert: the generator reads `config.layers`
// and never sees `config.layers_pack_clean_architecture`, so a core-only install carries them
// harmlessly. `init --pack <name>` is what promotes them — the hand-merge they otherwise require is
// where a target ends up with the shipped placeholder values still in place.
//
// The pack DIRECTORY is kebab-case (`clean-architecture`); the JSON suffix is snake_case
// (`_pack_clean_architecture`). One is a filename, the other a JSON identifier — hence the
// translation rather than a straight concatenation.
//
// Never clobbers: a top-level key the config already sets wins, and is reported as skipped. Values
// come from the target's own suffixed keys when it has them (it was copied from this template), and
// from the template otherwise — so `init --pack` also works on a config written before the pack
// existed. Merged keys land where their suffixed counterpart sat, keeping each `//<key>` doc string
// next to the key it documents.
function initMergePack(pack) {
  const suffix = `_pack_${pack.replace(/-/g, '_')}`;
  const cfgPath = join(TARGET, 'ai-feature-builder.config.json');
  const tpl = JSON.parse(readFileSync(join(BUILDER_ROOT, 'ai-feature-builder.config.example.json'), 'utf8'));
  const cfg = JSON.parse(readFileSync(cfgPath, 'utf8'));

  const sources = { ...tpl, ...cfg };  // target's own suffixed values win over the template's
  const packKeys = Object.keys(sources).filter((k) => k.endsWith(suffix));
  if (!packKeys.length) {
    // A pack needing no config of its own is normal — an idiom pack reuses the base pack's keys.
    // A pack that does not exist at all is a typo, and must not pass silently.
    loadManifest(pack);
    console.log(`init: pack '${pack}' needs no config keys of its own — nothing to merge`);
    return;
  }

  const merged = [];
  const skipped = [];
  const out = {};

  // Promote a suffixed key's value onto `out`, shallow-merging when both sides are plain objects.
  const promote = (live, value) => {
    const existing = out[live];
    const plain = (v) => v && typeof v === 'object' && !Array.isArray(v);
    if (plain(existing) && plain(value)) {
      for (const [k, v] of Object.entries(value)) {
        if (k in existing) skipped.push(`${live}.${k}`);
        else { existing[k] = v; merged.push(`${live}.${k}`); }
      }
    } else if (live in out) {
      skipped.push(live);
    } else {
      out[live] = value;
      merged.push(live);
    }
  };

  for (const [key, value] of Object.entries(cfg)) {
    if (key === `//pack:${pack}`) continue;   // its merge instructions no longer apply
    if (key.endsWith(suffix)) promote(key.slice(0, -suffix.length), value);
    else out[key] = value;
  }
  // Keys the target never carried (config predates this template) get appended.
  for (const key of packKeys) {
    if (key in cfg) continue;
    promote(key.slice(0, -suffix.length), sources[key]);
  }

  writeFileSync(cfgPath, `${JSON.stringify(out, null, 2)}\n`);
  console.log(merged.length
    ? `init: merged ${merged.length} key(s) from pack '${pack}': ${merged.join(', ')}`
    : `init: pack '${pack}' added no new keys`);
  if (skipped.length) {
    console.log(`init: kept the config's existing value for ${skipped.join(', ')}`);
  }
}

// A layer rule's path-globs are baked at generate time from the `layers` map. A value that names
// no real directory therefore yields a glob matching nothing: the rule installs, and then never
// loads. Unlike a missing config key that fails generation outright, that failure is completely
// silent — which is why it is worth spending six existsSync calls on.
//
// Not fatal. A greenfield target legitimately has no layer directories yet; the scaffolding skills
// exist to create them. The count is the real signal: ALL missing means the values were never
// adapted from the shipped example, SOME missing is ordinary greenfield.
function reportLayerPaths() {
  const config = loadConfigSafe();
  for (const mapName of ['layers', 'frontend_layers']) {
    const map = config[mapName];
    if (!map || typeof map !== 'object' || Array.isArray(map)) continue;
    const entries = Object.entries(map);
    const missing = entries.filter(([, p]) => !p || !existsSync(join(TARGET, p)));
    if (!missing.length) continue;
    for (const [layer, p] of missing) {
      console.error(`${mapName}: '${p}' (${layer}) does not exist in the target`);
    }
    console.error(
      missing.length === entries.length
        ? `${mapName}: all ${entries.length} paths are missing — the layer rules will install but never load. `
          + `Point '${mapName}' in ai-feature-builder.config.json at your project's real directory names; `
          + `the values shipped in ai-feature-builder.config.example.json are placeholders, not defaults.`
        : `${mapName}: ${missing.length} of ${entries.length} paths are missing — those layer rules stay `
          + `inert until the directories exist.`,
    );
  }
}

// Keep a delimited, self-maintaining block in the target's .gitignore that excludes every
// builder-managed path — the exact files the ledger records (never a shared dir, so a user's own
// .claude/rules or .cursor/rules files are never swept up), plus ai-feature-builder.config.json and the
// .ai-feature-builder/ ledger. Rebuilt from the ledger on every add/remove/update and on init; set
// git.commit_generated=true to drop the block and commit the generated files instead.
const GITIGNORE_BEGIN = '# >>> ai-feature-builder (managed — regenerated by aifb.sh; do not edit) >>>';
const GITIGNORE_END = '# <<< ai-feature-builder <<<';

// Remove the managed block (and a dangling blank line before it) from `lines` in place.
// Returns true when a block was found and stripped.
function stripManagedBlock(lines) {
  const b = lines.indexOf(GITIGNORE_BEGIN);
  const e = lines.indexOf(GITIGNORE_END);
  if (b === -1 || e === -1 || e < b) return false;
  lines.splice(b, e - b + 1);
  if (b > 0 && lines[b - 1] === '') lines.splice(b - 1, 1);
  return true;
}

function syncGitignore() {
  const commit = loadConfigSafe()?.git?.commit_generated === true;
  const gitignorePath = join(TARGET, '.gitignore');

  // Strip any prior managed block so we rewrite cleanly. Preserve the file's original
  // trailing-newline style so we never introduce a spurious "No newline at end of file"
  // change; a fresh file (or one we're creating) gets the POSIX-standard trailing newline.
  const raw = existsSync(gitignorePath) ? readFileSync(gitignorePath, 'utf8') : null;
  const finalNewline = raw ? raw.endsWith('\n') : true;
  let lines = raw !== null ? raw.split('\n') : [];
  stripManagedBlock(lines);
  while (lines.length && lines[lines.length - 1] === '') lines.pop();

  // Managed entries: exact ledger file paths + config + ledger dir. Empty when commit_generated.
  const entries = new Set();
  if (!commit) {
    entries.add('ai-feature-builder.config.json');
    entries.add('.ai-feature-builder/');
    for (const item of Object.values(readLedger())) {
      for (const f of item.files) entries.add(f);
    }
  }

  if (entries.size) {
    if (lines.length) lines.push('');
    lines.push(GITIGNORE_BEGIN, ...[...entries].sort(), GITIGNORE_END);
  }

  const out = lines.length ? `${lines.join('\n')}${finalNewline ? '\n' : ''}` : '';
  if (out === '' && !existsSync(gitignorePath)) return; // nothing to write, nothing existed
  writeFileSync(gitignorePath, out);
  console.log(commit
    ? 'gitignore: commit_generated=true — managed block removed'
    : `gitignore: ${entries.size} builder path(s) ignored`);
}

// `add` is fail-loud: the first bad item aborts the command (a typo or a missing config key must
// not be half-applied). `update` passes tolerant:true instead — it is a bulk replay over items the
// target already has, so one broken item must not leave every later item on stale content. In that
// mode each failure is collected and returned; the caller reports them and sets the exit code.
function addItems(itemIds, pack, { tolerant = false } = {}) {
  const config = loadConfig();
  const manifest = loadManifest(pack);
  const root = packRoot(pack);
  const ledger = readLedger();
  const failures = [];
  for (const id of itemIds) {
    try {
      const item = manifest.items[id];
      if (!item) throw new Error(`unknown item '${id}' in ${pack ? `pack '${pack}'` : 'core'} manifest`);
      // Scripts are copied verbatim into scripts/ai-feature-builder/ — no generation and no
      // placeholder substitution (they read ai-feature-builder.config.json at run time), so the {{…}}
      // guard below does not apply to them. Exec bit is carried over from the source.
      if (item.type === 'script') {
        const srcPath = join(root, item.src);
        const rel = `scripts/ai-feature-builder/${basename(item.src)}`;
        const dest = join(TARGET, rel);
        mkdirSync(dirname(dest), { recursive: true });
        copyFileSync(srcPath, dest);
        chmodSync(dest, statSync(srcPath).mode & 0o777);
        ledger[id] = { type: item.type, pack: pack || null, files: [rel] };
        console.log(`add: ${id} (1 file)`);
        continue;
      }
      const canonicalText = readFileSync(join(root, item.src), 'utf8');
      const artifacts = gen.generate(canonicalText, config, item.type);
      const written = [];
      for (const { path, contents } of artifacts) {
        // Belt-and-suspenders: generate.mjs already fails loud on unknown/missing placeholders;
        // reject any residual {{…}} before it ever lands in the target.
        if (/\{\{[^}]*\}\}/.test(contents)) {
          throw new Error(`unresolved placeholder in generated output for '${id}' -> ${path}`);
        }
        const dest = join(TARGET, path);
        mkdirSync(dirname(dest), { recursive: true });
        writeFileSync(dest, contents.endsWith('\n') ? contents : `${contents}\n`);
        written.push(path);
      }
      ledger[id] = { type: item.type, pack: pack || null, files: written };
      console.log(`add: ${id} (${written.length} file(s))`);
    } catch (err) {
      if (!tolerant) { writeLedger(ledger); die(err.message); }
      failures.push([id, err.message]);
    }
  }
  writeLedger(ledger);
  return failures;
}

function removeItems(itemIds) {
  const ledger = readLedger();
  for (const id of itemIds) {
    const entry = ledger[id];
    if (!entry) { console.log(`remove: ${id} not installed — skipped`); continue; }
    for (const rel of entry.files) {
      const dest = join(TARGET, rel);
      if (existsSync(dest)) rmSync(dest);
      // Prune the item's own now-empty dir (e.g. a per-skill folder); never touch shared roots.
      const dir = dirname(dest);
      try {
        if (existsSync(dir) && readdirSync(dir).length === 0) rmdirSync(dir);
      } catch { /* non-empty or shared — leave it */ }
    }
    delete ledger[id];
    console.log(`remove: ${id}`);
  }
  writeLedger(ledger);
}

function listItems() {
  const ledger = readLedger();
  const keys = Object.keys(ledger).sort();
  if (!keys.length) { console.log('(nothing installed)'); return; }
  for (const id of keys) {
    const e = ledger[id];
    console.log(`${id}\t${e.type}\t${e.pack ?? 'core'}\t${e.files.length} file(s)`);
  }
}

// purge: strip only the managed block from the target's .gitignore, leaving every other line
// untouched (unlike syncGitignore, which rebuilds the block from the ledger). If the rest of
// the file is empty afterwards we still leave the file in place — the installer does not track
// whether .gitignore existed before the builder. Returns true when a block was stripped.
function purgeGitignore() {
  const gitignorePath = join(TARGET, '.gitignore');
  if (!existsSync(gitignorePath)) return false;
  const raw = readFileSync(gitignorePath, 'utf8');
  const lines = raw.split('\n');
  if (!stripManagedBlock(lines)) return false;
  // Match syncGitignore: drop trailing blanks and preserve the original trailing-newline style
  // so purge restores the file to its pre-builder shape without leaving a whitespace-only diff.
  while (lines.length && lines[lines.length - 1] === '') lines.pop();
  const body = lines.join('\n');
  writeFileSync(gitignorePath, lines.length && raw.endsWith('\n') ? `${body}\n` : body);
  return true;
}

// Full uninstall: every ledger-tracked item (with per-item dir pruning via removeItems), the
// .ai-feature-builder/ ledger dir, ai-feature-builder.config.json, and the managed .gitignore block. Files the installer
// did not create are never touched. Idempotent: an already-clean target is a no-op.
function purgeAll() {
  const builderDir = join(TARGET, '.ai-feature-builder');
  const configPath = join(TARGET, 'ai-feature-builder.config.json');
  const itemIds = Object.keys(readLedger()).sort();
  const hadBuilderDir = existsSync(builderDir);
  const hadConfig = existsSync(configPath);

  if (itemIds.length) removeItems(itemIds);
  if (existsSync(builderDir)) rmSync(builderDir, { recursive: true, force: true });
  if (hadConfig) rmSync(configPath);
  const strippedIgnore = purgeGitignore();

  if (!itemIds.length && !hadBuilderDir && !hadConfig && !strippedIgnore) {
    console.log('purge: nothing to purge');
    return;
  }
  console.log(`purge: ${itemIds.length} item(s) removed`);
  if (hadBuilderDir) console.log('purge: removed .ai-feature-builder/');
  if (hadConfig) console.log('purge: removed ai-feature-builder.config.json');
  if (strippedIgnore) console.log('purge: stripped the managed .gitignore block');
}

function updateItems() {
  const ledger = readLedger();
  const keys = Object.keys(ledger);
  if (!keys.length) { console.log('(nothing to update)'); return; }
  // Replay `add` per recorded pack so every item re-resolves against its own source.
  // An entry whose id (or whose whole pack) no longer exists upstream — renamed or dropped — is
  // an ORPHAN: its files are still live in the target and still auto-load, but nothing can
  // regenerate them. Aborting the run over one would leave every later item on stale content,
  // so orphans are reported at the end and the rest of the update proceeds.
  const byPack = new Map();
  const orphans = [];
  for (const id of keys) {
    const pack = ledger[id].pack ?? ''; // legacy ledgers with no pack -> core
    const manifest = loadManifestSafe(pack);
    if (!manifest?.items?.[id]) { orphans.push([id, pack]); continue; }
    if (!byPack.has(pack)) byPack.set(pack, []);
    byPack.get(pack).push(id);
  }
  // tolerant: a broken item (e.g. a config key a newly required placeholder needs) must not stop
  // the replay — the remaining items would silently keep stale content, which is failure #1 again
  // wearing a different hat. Every failure is named at the end and the command still exits 1.
  const failures = [];
  for (const [pack, packIds] of byPack) failures.push(...addItems(packIds, pack, { tolerant: true }));

  if (orphans.length) {
    for (const [id, pack] of orphans) {
      console.error(`update: '${id}' no longer exists in ${pack ? `pack '${pack}'` : 'core'} — files kept, NOT regenerated`);
    }
    const ids = orphans.map(([id]) => id).join(' ');
    console.error(
      `update: ${orphans.length} orphaned item(s). Their files are still installed and still ` +
      `active in your agent. Remove them with:\n  aifb.sh remove ${ids} --target <dir>`,
    );
  }

  if (failures.length) {
    for (const [id, msg] of failures) console.error(`update: FAILED ${id} — ${msg}`);
    console.error(
      `update: ${failures.length} item(s) could not be regenerated and still hold their previous ` +
      'content. A "Missing config key" above means this builder version needs a config key your ' +
      'ai-feature-builder.config.json does not have yet — add it and re-run update.',
    );
  }
  return failures.length;
}

switch (cmd) {
  case 'add':    addItems(resolveIds(loadManifest(PACK), ids), PACK); reportLayerPaths(); syncGitignore(); break;
  case 'remove': removeItems(resolveIdsForRemove(ids)); syncGitignore(); break;
  case 'list':   listItems(); break;
  // Exit 1 only on a real regeneration failure; an orphan is reported but is a recoverable,
  // expected state after an upstream rename (see removeItems' ledger fallback).
  case 'update': { const failed = updateItems(); reportLayerPaths(); syncGitignore(); if (failed) process.exit(1); break; }
  case 'purge':  purgeAll(); break; // no syncGitignore: it would re-seed the block just stripped
  case 'syncignore': syncGitignore(); break;
  case 'initmerge':  initMergePack(PACK); break;
  default:       die(`internal: unknown node cmd '${cmd}'`);
}
NODE
}

case "$CMD" in
  init)
    src="$BUILDER_ROOT/ai-feature-builder.config.example.json"
    dst="$TARGET/ai-feature-builder.config.json"
    [ -f "$src" ] || die "missing template: $src"
    if [ -f "$dst" ]; then
      echo "aifb.sh: $dst already exists — leaving it untouched" >&2
    else
      cp "$src" "$dst"
      echo "init: wrote $dst"
    fi
    # --pack promotes that pack's '<key>_pack_<name>' blocks to live top-level keys. Additive and
    # never clobbering, so it is also the way to add a pack to a config written before it existed.
    [ -z "$PACK" ] || run_node initmerge
    # Seed the managed .gitignore block (honors git.commit_generated in the fresh config).
    run_node syncignore
    ;;
  add)
    [ ${#POSITIONAL[@]} -ge 1 ] || die "add needs at least one group or id"
    run_node add "${POSITIONAL[@]}"
    ;;
  remove)
    [ ${#POSITIONAL[@]} -ge 1 ] || die "remove needs at least one group or id"
    run_node remove "${POSITIONAL[@]}"
    ;;
  list)
    run_node list
    ;;
  update)
    run_node update
    ;;
  purge)
    [ ${#POSITIONAL[@]} -eq 0 ] || die "purge takes no ids — it removes everything the ledger tracks"
    run_node purge
    ;;
  *)
    die "unknown command '$CMD' (expected init|add|remove|list|update|purge)"
    ;;
esac
