# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A build/install pipeline that ships **AI coding-agent skills and rules** into other projects. Each
skill/rule has one neutral canonical source; the generator resolves it against a target's
`ai-feature-builder.config.json` and emits per-agent output (`.claude/` and `.cursor/` trees). There is **no build
step and no `package.json`** — it runs directly on Node (ESM, >= 18) and bash. Windows requires WSL or
Git Bash.

## Commands

```bash
# Unit tests — generator engine + adapters (golden-file + fail-loud). Node's built-in runner.
node --test test/generate.test.mjs
node --test --test-name-pattern="Cursor skill" test/generate.test.mjs   # single test

# End-to-end acceptance gate — the real gate. init -> add every group into a scratch target ->
# assert generated trees are clean, coverage complete, frontmatter faithful, pack install works,
# ledger remove/update behave. Drives a TEMP COPY of the builder (safe to edit canonicals).
bash test/e2e.sh

# Installer smoke test — resolve(group) -> generate -> copy -> ledger -> remove round-trip.
bash test/aifb.smoke.sh

# De-branding guard — scan any dir for banned project tokens + unresolved {{...}} residue.
./check.sh <dir>
./check.sh --allow-placeholders src        # scanning canonical sources (placeholders expected)
./check.sh --tokens my-tokens.txt <dir>

# Installer CLI (operates on a --target project, default: cwd)
./aifb.sh init --target DIR             # copy ai-feature-builder.config.example.json -> ai-feature-builder.config.json
./aifb.sh add <group|id>… [--pack P] --target DIR
./aifb.sh remove|list|update --target DIR
```

`.gitlab-ci.yml` currently wires only SAST + secret-detection — it does **not** run the tests above.
Run `test/e2e.sh` (and the unit tests) locally as the acceptance gate before landing changes.

## Architecture

The system is two independent concerns that share `ai-feature-builder.config.json`:

### 1. The generate → install pipeline

```
src/skills/<id>/skill.md          ─┐
packs/<pack>/skills/<id>/skill.md ─┤─► generate.mjs ─(per-agent adapter)─► .claude/ + .cursor/
packs/<pack>/rules/<id>/rule.md   ─┘        ▲
ai-feature-builder.config.json ─────────────┘
```

- **`generate.mjs`** is the pure engine: `parseCanonical` (splits neutral YAML frontmatter from body)
  → dispatch to each enabled adapter's `emitSkill`/`emitRule` → `substitute` every `{{placeholder}}`.
  It exports `generate`, `parseCanonical`, `substitute`.
- **`adapters/{claude,cursor,generic}.mjs`** translate neutral frontmatter + body tokens into each
  agent's dialect. Skills prefix the name with `{{prefix}}`; rules map `path-globs` to Claude `paths:`
  vs Cursor `globs:`/`alwaysApply:`. Body invocation tokens `%%invoke%%` / `%%args%%` are rendered
  per agent (Claude: `/{{prefix}}<name>` + `$ARGUMENTS`; Cursor: prose). `generic` (AGENTS.md) is an
  **experimental v1 stub** — not covered by golden tests.
- **`aifb.sh`** is a bash CLI wrapping an embedded Node driver (a heredoc, `run_node`). Bash does
  arg parsing + tool checks; Node does JSON resolve, generation, file writes, and the ledger.
- **`manifest.json`** maps `groups` → member ids and `items` → `{ type, src, agents }`. `src` is
  resolved against the builder root for core, or the pack root for a pack. `type: "script"` items
  have no `agents` key and bypass generation — copied verbatim to `scripts/ai-feature-builder/` (§2).
- **Ledger** `<target>/.ai-feature-builder/installed.json` records every file the installer wrote, tagged with its
  originating pack. The installer **only ever touches files it created** — `remove`/`update`/`list`
  are ledger-driven and take no `--pack` (each entry carries its own).

### 2. Spec-workflow orchestration scripts

`scripts/run-spec.sh` and `scripts/junit-to-md.py` are manifest items of **type `script`**
(ids `run-spec`, `junit-to-md`, members of the `spec-workflow` group): the installer copies them
**verbatim** — no generation, no placeholder substitution, exec bit preserved — into
`<target>/scripts/ai-feature-builder/`, tracked in the ledger like any other item (so
`remove`/`update`/`purge` and the managed `.gitignore` block cover them). They read the target's
`ai-feature-builder.config.json` at run time; `run-spec.sh` anchors `ROOT` (git ops, `INDEX.md`, logs) to the
directory holding that config — `AI_FEATURE_BUILDER_CONFIG` overrides, else it walks up from its own location.
`run-spec.sh` orchestrates spec-driven development by launching one headless Claude session per
task (sequential or parallel via git worktrees), driven by an `INDEX.md` schedule; its final
pytest stage feeds the sibling `junit-to-md.py` to produce a triage artifact.

## Frozen contract — read `docs/00-conventions.md` before changing any of this

Nothing in the contract changes without bumping `manifest.json` `version`. The high-leverage
invariants (they couple files that don't obviously reference each other):

- **The placeholder set is frozen in multiple places that must stay in sync.** Adding/removing a
  placeholder means editing: the `RESOLVERS` map in [generate.mjs](generate.mjs) (the only valid
  token set), the two tables in [docs/00-conventions.md](docs/00-conventions.md) §1, the keys in
  [ai-feature-builder.config.example.json](ai-feature-builder.config.example.json), and possibly
  [test/core-purity-markers.txt](test/core-purity-markers.txt).
- **Fail-loud is layered and deliberate.** `generate.mjs` throws on an unknown placeholder, a
  placeholder with inner spaces, or a missing config value — never emitting partial output. Adapters
  leave `{{…}}` **intact**; substitution is centralized in `generate.mjs` so validation happens once.
  `aifb.sh` re-rejects any residual `{{…}}` before writing, and `check.sh` scans output in CI.
  Don't add substitution or `{{…}}` tolerance to an adapter.
- **Core vs packs — enforced, not conventional.** `src/` (core `manifest.json`) is
  architecture-agnostic. Packs (`packs/<pack>/`) are a *second source root* with the identical
  manifest schema and carry pattern-specific skills/rules. **Pack-only** placeholders
  (`{{backend_src}}`, `{{frontend_src}}`, `{{api_prefix}}`, and the six `layers` tokens
  `{{domain_dir}}` / `{{application_dir}}` / `{{infrastructure_dir}}` / `{{presentation_dir}}` /
  `{{composition_dir}}` / `{{tests_dir}}`) and Clean-Arch layer names are **banned
  under `src/`** — `test/e2e.sh` greps `src/` against `test/core-purity-markers.txt` with zero hits.
  Adding a pack-only placeholder **without** adding it to that marker file leaves the gate green
  while letting the token leak into `src/` from then on: update both in the same change.
- **Base pack vs idiom pack.** `packs/clean-architecture/` states layered-architecture *invariants*
  only — no language, framework, or library name — and takes its topology from the target's `layers`
  config map, so it installs on any stack. The *idioms* (how immutability, DI, error mapping are
  written) are extracted, not diluted, into a companion pack such as
  `packs/clean-arch-python-fastapi/`: one rule, a **pack-unique item id** (the id is the generated
  filename — a shared id means one pack silently overwrites the other), a coarse glob.
- **Rules bake globs at generate time; skills read config at run time.** Topology that decides when a
  rule loads must be a placeholder. Topology that is optional or must vary at run time belongs in a
  skill (`check-arch` reads `layers`/`frontend_layers`, `inspect` reads `scopes`). A glob that
  matches nothing fails **silently** — that is the failure mode this split exists to avoid.
  A core-only install works with a config that omits the pack keys.
- **Core purity has a behavioral complement:** every core group must install cleanly under a config
  that omits `paths.backend_src` / `paths.frontend_src` / `api.prefix`.
- **`test/e2e.sh` coverage is self-checking:** its `ALL_GROUPS` list must be updated when you add a
  core group/item, or the "every core item installed" assertion fails.
- **Banned tokens are configuration, not code.** `check.sh` resolves the token list in order:
  `--tokens FILE` → `$AI_FEATURE_BUILDER_BANNED_TOKENS` → local `banned-tokens.txt` (gitignored) →
  `banned-tokens.example.txt`. Tests pin the shipped example list so CI stays deterministic. A plain
  entry is a case-insensitive substring; a `word:` prefix is a whole-word match.
- **`scopes` is a runtime config map, not a placeholder** — the `inspect` skill reads it from
  `ai-feature-builder.config.json` at run time, so it has no resolver and no body token.
- **Cross-platform bash:** scripts avoid GNU/BSD-only flags (no `sed -i`; `mktemp`/`timeout` handle
  both coreutils flavors) so they run on macOS and Linux.
