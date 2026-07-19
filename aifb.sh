#!/usr/bin/env bash
# ai-feature-builder installer — copy-based, selective install of skills/rules into a target
# project's .claude/ and .cursor/ trees, plus verbatim orchestration scripts into
# scripts/ai-feature-builder/. Bash drives the CLI and guards; Node does the JSON parsing,
# generation (generate.mjs), and file writes.
#
# Usage:
#   aifb.sh init            [--target DIR]              copy ai-feature-builder.config.example.json -> ai-feature-builder.config.json
#   aifb.sh add <group|id>… [--target DIR] [--pack P]   resolve, generate and copy items into the target
#   aifb.sh remove <id|grp>…[--target DIR]              delete only ledger-tracked files for those ids
#   aifb.sh list            [--target DIR]              print installed items from the ledger
#   aifb.sh update          [--target DIR]              re-run add for every tracked item (idempotent)
#   aifb.sh purge           [--target DIR]              full uninstall: remove every tracked item, delete
#                                                          .ai-feature-builder/ + ai-feature-builder.config.json, strip the .gitignore block
#
# --target defaults to the current directory.
#
# --pack <name> (add only) resolves the requested groups/ids against a pattern-specific example
# pack at examples/<name>/manifest.json instead of the core manifest, and records the originating
# pack per item in the ledger. remove/update/list stay ledger-driven and take no --pack flag: each
# ledger entry carries its own pack, so update re-resolves every item against its recorded source.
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
[ -z "$PACK" ] || [ "$CMD" = "add" ] || die "--pack is only valid with 'add'"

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
const PACK = process.env.PACK || ''; // '' = core manifest; else examples/<PACK>/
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

// A pack name resolves to examples/<pack>/; '' (core) means the builder root.
const packRoot = (pack) => (pack ? join(BUILDER_ROOT, 'examples', pack) : BUILDER_ROOT);

function loadManifest(pack) {
  const p = join(packRoot(pack), 'manifest.json');
  if (!existsSync(p)) {
    die(pack
      ? `unknown pack '${pack}' — no manifest at examples/${pack}/manifest.json`
      : 'core manifest.json missing');
  }
  return JSON.parse(readFileSync(p, 'utf8'));
}

// Merge the core manifest with every example pack manifest, so ledger-driven commands
// (remove) can expand a group id regardless of which source originally provided it. Each
// item is tagged with its pack ('' for core). Group/id collisions resolve last-wins — harmless
// here since remove only ever deletes files the ledger already tracks.
function loadMergedManifest() {
  const merged = { groups: {}, items: {} };
  const packs = [''];
  const examplesDir = join(BUILDER_ROOT, 'examples');
  if (existsSync(examplesDir)) {
    for (const name of readdirSync(examplesDir)) {
      if (existsSync(join(examplesDir, name, 'manifest.json'))) packs.push(name);
    }
  }
  for (const pack of packs) {
    const m = loadManifest(pack);
    Object.assign(merged.groups, m.groups);
    for (const [id, item] of Object.entries(m.items)) merged.items[id] = { ...item, pack };
  }
  return merged;
}

// Expand requested groups/ids into a de-duplicated list of concrete item ids.
function resolveIds(manifest, requested) {
  const out = [];
  for (const r of requested) {
    if (manifest.groups[r]) out.push(...manifest.groups[r]);
    else if (manifest.items[r]) out.push(r);
    else die(`unknown group or id '${r}'`);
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

function addItems(itemIds, pack) {
  const config = loadConfig();
  const manifest = loadManifest(pack);
  const root = packRoot(pack);
  const ledger = readLedger();
  for (const id of itemIds) {
    const item = manifest.items[id];
    if (!item) die(`unknown item '${id}' in ${pack ? `pack '${pack}'` : 'core'} manifest`);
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
        die(`unresolved placeholder in generated output for '${id}' -> ${path}`);
      }
      const dest = join(TARGET, path);
      mkdirSync(dirname(dest), { recursive: true });
      writeFileSync(dest, contents.endsWith('\n') ? contents : `${contents}\n`);
      written.push(path);
    }
    ledger[id] = { type: item.type, pack: pack || null, files: written };
    console.log(`add: ${id} (${written.length} file(s))`);
  }
  writeLedger(ledger);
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
  const byPack = new Map();
  for (const id of keys) {
    const pack = ledger[id].pack ?? ''; // legacy ledgers with no pack -> core
    if (!byPack.has(pack)) byPack.set(pack, []);
    byPack.get(pack).push(id);
  }
  for (const [pack, packIds] of byPack) addItems(packIds, pack);
}

switch (cmd) {
  case 'add':    addItems(resolveIds(loadManifest(PACK), ids), PACK); syncGitignore(); break;
  case 'remove': removeItems(resolveIds(loadMergedManifest(), ids)); syncGitignore(); break;
  case 'list':   listItems(); break;
  case 'update': updateItems(); syncGitignore(); break;
  case 'purge':  purgeAll(); break; // no syncGitignore: it would re-seed the block just stripped
  case 'syncignore': syncGitignore(); break;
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
