#!/usr/bin/env bash
# End-to-end acceptance gate for the ai-feature-builder (restructured core + example pack).
#
# Two provable claims:
#   1. CORE PURITY — the canonical core (src/) is architecture-agnostic. A frozen marker list
#      (test/core-purity-markers.txt: Clean-Arch layer names + the pack-only {{backend_src}} /
#      {{frontend_src}} / {{api_prefix}} placeholders) is grepped over src/ with ZERO hits. The
#      behavioral complement: every core group installs cleanly under a ai-feature-builder.config.json that
#      OMITS paths.backend_src / paths.frontend_src / api.prefix — the core needs none of them.
#      (Grepping installed output for {{backend_src}} would prove nothing: the installer dies on
#      any residual {{…}} before writing, so resolved output never carries a token.)
#   2. PACK INSTALL — the clean-architecture example pack installs on top of a core install:
#      `add … --pack clean-architecture` with a config that now DOES carry the pack keys emits
#      the backend skills (pack-only {{backend_src}} / {{frontend_src}} / {{api_prefix}} resolved)
#      and the backend layer rules — Claude (paths:) and Cursor (globs:+alwaysApply:) frontmatter —
#      recording the originating pack per ledger entry. The same pack items, added under the
#      pack-keys-OMITTED config, fail loudly with "Missing config key".
#
# Also asserts: manifest coverage on the core install, skill frontmatter fidelity, the check.sh
# guard fires on banned tokens / {{…}} residue and passes clean output, ledger-driven remove
# (pack off, core intact) and update (canonical edit propagates to core AND pack items).
#
# Canonical scans (purity, check.sh --allow-placeholders) run against the REAL builder sources.
# Behavioral install/remove/update run against a TEMP COPY of the builder, so the update test can
# safely edit a canonical file without touching the repo.
#
# Run: bash ai-feature-builder/test/e2e.sh

set -euo pipefail

BUILDER="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHECK="$BUILDER/check.sh"
MARKERS="$BUILDER/test/core-purity-markers.txt"
# Pin the SHIPPED example token list so the gate is deterministic: a maintainer's local
# banned-tokens.txt (gitignored, resolution default) must not change what CI asserts.
TOKENS="$BUILDER/banned-tokens.example.txt"

# Every group in the CORE (root) manifest. The Clean-Arch skills/rules live in the opt-in
# packs/clean-architecture pack and are exercised by the pack pass below. The coverage
# assertion (list count == core manifest item count) fails loudly if a new core group/item lands
# and this list is not updated — so it is self-checking.
# NB: do not name this `GROUPS` — that is a bash special variable (the caller's group IDs).
ALL_GROUPS="dev-helpers git spec-workflow trello"
PACK="clean-architecture"
PACK_GROUPS="skills-scaffold arch-check rules-layers"
# Idiom pack: tier-3 content for one stack. Ships a single rule whose id is pack-unique, so it
# lands beside the base pack's rules in the ledger instead of overwriting one of them.
IDIOM_PACK="clean-arch-python-fastapi"
IDIOM_GROUPS="idioms"
AGENTS=2   # claude + cursor, per the sample configs below

# --- temp builder copy: behavioral installs drive this, so the update test can edit a canonical ---
TMP_BUILDER="$(mktemp -d)"
TARGET="$(mktemp -d)"
scratch=()          # extra temp dirs registered by negative tests
cleanup() { rm -rf "$TMP_BUILDER" "$TARGET" "${scratch[@]}"; }
trap cleanup EXIT

cp "$BUILDER/aifb.sh" "$BUILDER/generate.mjs" "$BUILDER/manifest.json" \
   "$BUILDER/ai-feature-builder.config.example.json" "$TMP_BUILDER/"
cp -R "$BUILDER/adapters" "$BUILDER/src" "$BUILDER/packs" "$BUILDER/scripts" "$TMP_BUILDER/"
chmod +x "$TMP_BUILDER/aifb.sh"
INSTALL="$TMP_BUILDER/aifb.sh"

pass=0
fail=0
check() { # check <description> <condition-cmd...>
  local desc="$1"; shift
  if "$@"; then echo "ok   - $desc"; pass=$((pass + 1)); else echo "FAIL - $desc"; fail=$((fail + 1)); fi
}
# Record a manual pass/fail (for inline conditionals that can't be a single command).
record() { # record <ok|fail> <description>
  if [ "$1" = ok ]; then echo "ok   - $2"; pass=$((pass + 1)); else echo "FAIL - $2"; fail=$((fail + 1)); fi
}

# Config helpers: same neutral values as the smoke test. api.prefix "/gateway" so
# "{{api_prefix}}/v1/…" never forms the banned "/api/v1"; frontend_src "web/ui" so it never
# forms the banned "frontend/".
write_core_config() {   # OMITS paths.backend_src / paths.frontend_src / api.prefix
  printf '%s\n' '{
  "prefix": "ai-fb-",
  "agents": ["claude", "cursor"],
  "paths": { "spec_dir": "docs/specs" },
  "git": { "base_branch": "main" },
  "trello": { "board": "Development", "prefix": "TASK" }
}' > "$TARGET/ai-feature-builder.config.json"
}
write_full_config() {   # adds the pack-only keys
  printf '%s\n' '{
  "prefix": "ai-fb-",
  "agents": ["claude", "cursor"],
  "paths": { "backend_src": "src/backend", "frontend_src": "web/ui", "spec_dir": "docs/specs" },
  "layers": {
    "domain": "src/backend/core/domain",
    "application": "src/backend/core/application",
    "infrastructure": "src/backend/infrastructure",
    "presentation": "src/backend/api",
    "composition": "src/backend/config",
    "tests": "src/backend/tests"
  },
  "git": { "base_branch": "main" },
  "api": { "prefix": "/gateway" },
  "trello": { "board": "Development", "prefix": "TASK" }
}' > "$TARGET/ai-feature-builder.config.json"
}

# ===========================================================================
# 1. CORE PURITY — marker scan over the REAL canonical src/ (zero hits)
# ===========================================================================
# Read the frozen marker list; grep each as a case-insensitive fixed string over a dir.
# Returns 0 when clean (no hit), 1 on the first marker found.
purity_scan() { # purity_scan <dir>
  local dir="$1" tok
  while IFS= read -r tok; do
    case "$tok" in ''|\#*) continue ;; esac
    if grep -RIniF --exclude-dir=.git -e "$tok" "$dir" >/dev/null 2>&1; then
      echo "purity: marker '$tok' found under '$dir'" >&2
      return 1
    fi
  done < "$MARKERS"
  return 0
}
check "marker list exists" test -f "$MARKERS"
check "core src/ is architecture-agnostic (zero purity markers)" purity_scan "$BUILDER/src"

# Negative: planting a marker in a copy of a core skill makes the scan bite.
plant_dir="$(mktemp -d)"; scratch+=("$plant_dir")
cp -R "$BUILDER/src/." "$plant_dir/"
printf '\nEdit files under the domain-layer here.\n' >> "$plant_dir/skills/explain/skill.md"
if purity_scan "$plant_dir" 2>/dev/null; then
  record fail "purity gate bites on a planted marker"
else
  record ok   "purity gate bites on a planted marker"
fi

# ===========================================================================
# 2. CORE INSTALL under the pack-keys-OMITTED config
# ===========================================================================
"$INSTALL" init --target "$TARGET" >/dev/null
check "init wrote ai-feature-builder.config.json" test -f "$TARGET/ai-feature-builder.config.json"

# Core purity, third form: plain `init` must not hand a core-only project any pack key. The
# template's pack blocks stay suffixed and inert, so `config.layers` does not exist — which is
# what keeps the layers guard silent for a project that never installs a layered pack.
check "init (no --pack) leaves every pack key inert" \
  bash -c "node -e 'const c=require(\"$TARGET/ai-feature-builder.config.json\");
    process.exit(!c.layers && !c.api && !c.paths.backend_src ? 0 : 1)'"

# `init --pack` promotes them instead of making the user hand-merge — the step that otherwise
# leaves a target carrying the shipped placeholder values.
INIT_PACK_TARGET="$(mktemp -d)"; scratch+=("$INIT_PACK_TARGET")
"$INSTALL" init --pack "$PACK" --target "$INIT_PACK_TARGET" >/dev/null
check "init --pack promotes the pack's config blocks" \
  bash -c "node -e 'const c=require(\"$INIT_PACK_TARGET/ai-feature-builder.config.json\");
    process.exit(c.layers && c.api && c.paths.backend_src && c.paths.spec_dir ? 0 : 1)'"
check "init --pack strips the now-promoted suffixed keys" \
  bash -c "! grep -q '_pack_' '$INIT_PACK_TARGET/ai-feature-builder.config.json'"

write_core_config

"$INSTALL" add $ALL_GROUPS --target "$TARGET" >/dev/null
check "core add created a .claude/ tree" test -d "$TARGET/.claude"
check "core add created a .cursor/ tree" test -d "$TARGET/.cursor"

# Coverage: every core manifest item installed. Skills/rules emit one file per enabled agent;
# script items emit exactly one verbatim copy under scripts/ai-feature-builder/ instead.
ITEMS=$(grep -c '"type":' "$TMP_BUILDER/manifest.json")
SCRIPT_ITEMS=$(grep -c '"type": "script"' "$TMP_BUILDER/manifest.json")
INSTALLED=$("$INSTALL" list --target "$TARGET" | grep -c .)
check "coverage: every core item installed ($INSTALLED == $ITEMS)" test "$INSTALLED" -eq "$ITEMS"
EXPECTED=$(( (ITEMS - SCRIPT_ITEMS) * AGENTS ))
GENERATED=$(find "$TARGET/.claude" "$TARGET/.cursor" -type f | grep -c .)
check "coverage: generated file count ($GENERATED == $EXPECTED)" test "$GENERATED" -eq "$EXPECTED"
COPIED_SCRIPTS=$(find "$TARGET/scripts/ai-feature-builder" -type f 2>/dev/null | grep -c .)
check "coverage: script copy count ($COPIED_SCRIPTS == $SCRIPT_ITEMS)" test "$COPIED_SCRIPTS" -eq "$SCRIPT_ITEMS"

# Script items: verbatim copies, exec bit preserved, tracked in the managed .gitignore block.
check "script: run-spec.sh installed"    test -f "$TARGET/scripts/ai-feature-builder/run-spec.sh"
check "script: junit-to-md.py installed" test -f "$TARGET/scripts/ai-feature-builder/junit-to-md.py"
check "script: run-spec.sh is executable" test -x "$TARGET/scripts/ai-feature-builder/run-spec.sh"
check "script: copied verbatim (byte-identical)" \
  cmp -s "$TMP_BUILDER/scripts/run-spec.sh" "$TARGET/scripts/ai-feature-builder/run-spec.sh"
check "script: no {{…}} substitution applied" \
  cmp -s "$TMP_BUILDER/scripts/junit-to-md.py" "$TARGET/scripts/ai-feature-builder/junit-to-md.py"
check "script: listed in the managed .gitignore block" \
  bash -c "sed -n '/>>> ai-feature-builder/,/<<< ai-feature-builder/p' '$TARGET/.gitignore' | grep -qx 'scripts/ai-feature-builder/run-spec.sh'"

# Skill frontmatter fidelity (golden shape): argument-hint kept for Claude, dropped for Cursor.
CL_SKILL="$TARGET/.claude/skills/ai-fb-implement/SKILL.md"
CU_SKILL="$TARGET/.cursor/skills/ai-fb-implement/SKILL.md"
check "Claude skill: prefixed name"      grep -q '^name: ai-fb-implement$' "$CL_SKILL"
check "Claude skill: argument-hint kept" grep -q '^argument-hint: ' "$CL_SKILL"
check "Cursor skill: prefixed name"      grep -q '^name: ai-fb-implement$' "$CU_SKILL"
check "Cursor skill: no argument-hint"   bash -c "! grep -q '^argument-hint:' '$CU_SKILL'"

# Clean output: no banned token, no unresolved {{…}}.
check "check.sh clean on core .claude/" "$CHECK" --tokens "$TOKENS" "$TARGET/.claude"
check "check.sh clean on core .cursor/" "$CHECK" --tokens "$TOKENS" "$TARGET/.cursor"

# ===========================================================================
# 3. NEGATIVE — a pack item needs a key the core config omits
# ===========================================================================
# Under the pack-keys-OMITTED config, adding a pack backend skill (uses {{backend_src}}) must
# fail loudly. Proves both that the pack keys are genuinely pack-only and that generation is
# fail-loud on a missing config key.
err="$("$INSTALL" add skills-scaffold --pack "$PACK" --target "$TARGET" 2>&1 || true)"
case "$err" in
  *"Missing config key"*) record ok   "pack add under omit-config fails with 'Missing config key'" ;;
  *)                       record fail "pack add under omit-config fails with 'Missing config key' (got: $err)" ;;
esac

# ===========================================================================
# 4. PACK INSTALL — same target, config now carries the pack keys
# ===========================================================================
write_full_config
"$INSTALL" add $PACK_GROUPS --pack "$PACK" --target "$TARGET" >/dev/null
check "pack add installs backend skills (claude)" \
  test -f "$TARGET/.claude/skills/ai-fb-add-endpoint/SKILL.md"
check "pack add installs backend skills (cursor)" \
  test -f "$TARGET/.cursor/skills/ai-fb-add-endpoint/SKILL.md"

# Skill bodies carry the pack-only placeholders resolved (backend_src / api_prefix / frontend_src).
CL_ADD_EP="$TARGET/.claude/skills/ai-fb-add-endpoint/SKILL.md"
check "skill: {{domain_dir}} resolved" grep -q 'src/backend/core/domain' "$CL_ADD_EP"
check "skill: {{api_prefix}} resolved"  grep -q '/gateway/orders' "$CL_ADD_EP"
check "skill: {{presentation_dir}} resolved" grep -q 'src/backend/api' "$CL_ADD_EP"

# Claude rule frontmatter: paths: with the {{backend_src}} glob resolved.
CL_RULE="$TARGET/.claude/rules/domain-layer.md"
check "Claude rule: paths: frontmatter"       grep -q '^paths:' "$CL_RULE"
check "Claude rule: {{domain_dir}} resolved"   grep -q 'src/backend/core/domain' "$CL_RULE"
# Cursor rule frontmatter: globs: + alwaysApply: false.
CU_RULE="$TARGET/.cursor/rules/domain-layer.mdc"
check "Cursor rule: globs: frontmatter"        grep -q '^globs:' "$CU_RULE"
check "Cursor rule: alwaysApply present"       grep -q '^alwaysApply:' "$CU_RULE"

# No residue anywhere after the pack lands.
check "check.sh clean on .claude/ after pack" "$CHECK" --tokens "$TOKENS" "$TARGET/.claude"
check "check.sh clean on .cursor/ after pack" "$CHECK" --tokens "$TOKENS" "$TARGET/.cursor"

# Ledger carries the pack origin per item.
check "ledger records the originating pack" \
  bash -c "'$INSTALL' list --target '$TARGET' | grep add-endpoint | grep -q '$PACK'"
check "ledger keeps core items marked core" \
  bash -c "'$INSTALL' list --target '$TARGET' | grep '^implement' | grep -q core"

# ===========================================================================
# 4b. IDIOM PACK — a THIRD source root stacks on top without collision
# ===========================================================================
# The base pack states the invariants; the idiom pack states how one stack writes them. Both
# install into the same target: the idiom rule's pack-unique id keeps it from overwriting a
# base-pack rule file, and its coarse {{backend_src}}/** glob makes it load beside them.
BASE_RULE_COPY="$TMP_BUILDER/domain-layer.before"
cp "$TARGET/.claude/rules/domain-layer.md" "$BASE_RULE_COPY"
"$INSTALL" add $IDIOM_GROUPS --pack "$IDIOM_PACK" --target "$TARGET" >/dev/null
check "idiom pack installs its rule (claude)" \
  test -f "$TARGET/.claude/rules/idioms-python-fastapi.md"
check "idiom pack installs its rule (cursor)" \
  test -f "$TARGET/.cursor/rules/idioms-python-fastapi.mdc"
check "idiom rule uses the coarse {{backend_src}} glob" \
  grep -q 'src/backend/\*\*' "$TARGET/.claude/rules/idioms-python-fastapi.md"
check "idiom pack did not overwrite a base-pack rule" \
  cmp -s "$BASE_RULE_COPY" "$TARGET/.claude/rules/domain-layer.md"
check "ledger records the idiom pack separately" \
  bash -c "'$INSTALL' list --target '$TARGET' | grep idioms-python-fastapi | grep -q '$IDIOM_PACK'"
check "check.sh clean on .claude/ after the idiom pack" "$CHECK" --tokens "$TOKENS" "$TARGET/.claude"
"$INSTALL" remove $IDIOM_GROUPS --target "$TARGET" >/dev/null
check "idiom pack removed, base pack intact" \
  bash -c "test ! -e '$TARGET/.claude/rules/idioms-python-fastapi.md' -a -f '$TARGET/.claude/rules/domain-layer.md'"

# ===========================================================================
# 5. UPDATE — a canonical edit propagates to BOTH core and pack items via the ledger
# ===========================================================================
# Edit temp-builder canonicals (marker-free, banned-free sentinel), then `update` (no --pack).
SENTINEL="E2E-UPDATE-SENTINEL"
printf '\n%s\n' "$SENTINEL" >> "$TMP_BUILDER/src/skills/explain/skill.md"
printf '\n%s\n' "$SENTINEL" >> "$TMP_BUILDER/packs/$PACK/rules/domain-layer/rule.md"
printf '\n# %s\n' "$SENTINEL" >> "$TMP_BUILDER/scripts/run-spec.sh"
"$INSTALL" update --target "$TARGET" >/dev/null
check "update propagated to a core item" \
  grep -q "$SENTINEL" "$TARGET/.claude/skills/ai-fb-explain/SKILL.md"
check "update propagated to a pack item" \
  grep -q "$SENTINEL" "$TARGET/.claude/rules/domain-layer.md"
check "update propagated to a script item" \
  grep -q "$SENTINEL" "$TARGET/scripts/ai-feature-builder/run-spec.sh"

# ===========================================================================
# 6. REMOVE — dropping the pack leaves the core install intact
# ===========================================================================
"$INSTALL" remove $PACK_GROUPS --target "$TARGET" >/dev/null
check "remove deleted the pack rule (claude)"  test ! -e "$TARGET/.claude/rules/domain-layer.md"
check "remove deleted the pack skill (cursor)" test ! -e "$TARGET/.cursor/skills/ai-fb-add-endpoint/SKILL.md"
check "remove left a core skill intact"        test -f "$TARGET/.claude/skills/ai-fb-implement/SKILL.md"
check "remove left the core count in the ledger" \
  bash -c "test \$('$INSTALL' list --target '$TARGET' | grep -c .) -eq $ITEMS"

# Script items: remove deletes the verbatim copies, prunes the now-empty dir, and drops the
# paths from the managed .gitignore block (scripts/ itself is a shared root — never removed).
"$INSTALL" remove run-spec junit-to-md --target "$TARGET" >/dev/null
check "remove deleted the script copies"     test ! -e "$TARGET/scripts/ai-feature-builder/run-spec.sh"
check "remove pruned scripts/ai-feature-builder/" test ! -d "$TARGET/scripts/ai-feature-builder"
check "remove dropped script paths from .gitignore" \
  bash -c "! grep -q 'scripts/ai-feature-builder' '$TARGET/.gitignore'"

# ===========================================================================
# 6b. ORPHANS — a target installed before a rename recovers without `purge`
# ===========================================================================
# When an id is renamed or dropped upstream, the target keeps generated files nothing can
# regenerate. Simulate one by hand-writing a ledger entry for an id no manifest knows, plus its
# file. `update` must report it and still refresh everything else; `remove` must accept it.
ORPHAN_FILE="$TARGET/.claude/rules/gone-upstream.md"
mkdir -p "$(dirname "$ORPHAN_FILE")"   # section 6 pruned the now-empty rules dir
printf -- '---\npaths:\n  - "src/backend/**"\n---\n\nstale rule body\n' > "$ORPHAN_FILE"
node -e '
  const fs = require("fs"), p = process.argv[1];
  const l = JSON.parse(fs.readFileSync(p, "utf8"));
  l["gone-upstream"] = { type: "rule", pack: "clean-architecture", files: [".claude/rules/gone-upstream.md"] };
  fs.writeFileSync(p, JSON.stringify(l, null, 2) + "\n");
' "$TARGET/.ai-feature-builder/installed.json"

up_out="$("$INSTALL" update --target "$TARGET" 2>&1 || echo "EXIT_FAIL")"
case "$up_out" in
  *EXIT_FAIL*) record fail "update survives an orphaned ledger entry (exited non-zero)" ;;
  *)           record ok   "update survives an orphaned ledger entry" ;;
esac
case "$up_out" in
  *"gone-upstream"*) record ok   "update names the orphan in its report" ;;
  *)                 record fail "update names the orphan in its report (got: $up_out)" ;;
esac
check "update still refreshed a live item" \
  grep -q "$SENTINEL" "$TARGET/.claude/skills/ai-fb-explain/SKILL.md"
check "update left the orphan's file in place" test -f "$ORPHAN_FILE"

# Failure mode #3 of the same family: a builder version that needs a config key the target does
# not have yet. Every pack item fails to regenerate; the core items must still refresh, the failed
# ids must be named, and the command must still exit non-zero.
write_core_config     # drops the layers block the pack rules need
"$INSTALL" add $PACK_GROUPS --pack "$PACK" --target "$TARGET" >/dev/null 2>&1 || true
write_full_config
"$INSTALL" add $PACK_GROUPS --pack "$PACK" --target "$TARGET" >/dev/null
write_core_config     # now the pack IS installed and the key is gone — the real stale-target case
SENTINEL2="E2E-DEGRADED-SENTINEL"
printf '\n%s\n' "$SENTINEL2" >> "$TMP_BUILDER/src/skills/explain/skill.md"
deg_out="$("$INSTALL" update --target "$TARGET" 2>&1 || echo "EXIT_NONZERO")"
case "$deg_out" in
  *EXIT_NONZERO*) record ok   "update exits non-zero when an item cannot be regenerated" ;;
  *)              record fail "update exits non-zero when an item cannot be regenerated" ;;
esac
case "$deg_out" in
  *"Missing config key"*) record ok   "update names the missing config key" ;;
  *)                      record fail "update names the missing config key (got: $deg_out)" ;;
esac
case "$deg_out" in
  *"FAILED domain-layer"*) record ok   "update names each item it could not regenerate" ;;
  *)                       record fail "update names each item it could not regenerate" ;;
esac
check "update still refreshed the core items around the failure" \
  grep -q "$SENTINEL2" "$TARGET/.claude/skills/ai-fb-explain/SKILL.md"
check "update left the un-regenerable item's file in place" \
  test -f "$TARGET/.claude/rules/domain-layer.md"

# Restore a working config and clear the pack again, so the sections below see the same state
# they did before this degraded-config pass.
write_full_config
"$INSTALL" remove $PACK_GROUPS --target "$TARGET" >/dev/null

"$INSTALL" remove gone-upstream --target "$TARGET" >/dev/null
check "remove accepts an orphaned id (ledger fallback)" test ! -e "$ORPHAN_FILE"
check "remove cleared the orphan from the ledger" \
  bash -c "! '$INSTALL' list --target '$TARGET' | grep -q 'gone-upstream'"
check "remove still rejects an id in neither manifest nor ledger" \
  bash -c "! '$INSTALL' remove no-such-id --target '$TARGET' >/dev/null 2>&1"

# ===========================================================================
# 6c. LAYERS GUARD — a glob that matches nothing is the one failure with no error
# ===========================================================================
# A layer rule's globs are baked at generate time, so a `layers` value naming no real directory
# installs a rule that never fires. Nothing else in the pipeline notices: generation succeeded,
# no placeholder is left, check.sh passes. Hence the guard — and hence these assertions, since a
# guard nobody tests is a guard that silently stops firing.
write_full_config          # its layers point at src/backend/... which this target does not have
guard_out="$("$INSTALL" update --target "$TARGET" 2>&1 || true)"
case "$guard_out" in
  *"all 6 paths are missing"*) record ok   "guard: all-missing layers reports the all-vs-some count" ;;
  *) record fail "guard: all-missing layers reports the all-vs-some count (got: $guard_out)" ;;
esac
case "$guard_out" in
  *"src/backend/core/domain"*) record ok   "guard: names the offending path" ;;
  *) record fail "guard: names the offending path" ;;
esac
check "guard: does not fail the command (greenfield is legitimate)" \
  bash -c "'$INSTALL' update --target '$TARGET' >/dev/null 2>&1"

# Some-missing reads differently from all-missing: one is an unadapted config, the other is a
# project whose scaffolding has not created every layer yet.
mkdir -p "$TARGET"/src/backend/core/domain "$TARGET"/src/backend/core/application \
         "$TARGET"/src/backend/infrastructure "$TARGET"/src/backend/api
some_out="$("$INSTALL" update --target "$TARGET" 2>&1 || true)"
case "$some_out" in
  *"2 of 6 paths are missing"*) record ok   "guard: some-missing counts only what is absent" ;;
  *) record fail "guard: some-missing counts only what is absent (got: $some_out)" ;;
esac
mkdir -p "$TARGET"/src/backend/config "$TARGET"/src/backend/tests
quiet_out="$("$INSTALL" update --target "$TARGET" 2>&1 || true)"
case "$quiet_out" in
  *"layers:"*) record fail "guard: silent when every layers path exists (got: $quiet_out)" ;;
  *)           record ok   "guard: silent when every layers path exists" ;;
esac
rm -rf "$TARGET/src"

# `add` is fail-loud and stops at the first bad item — but the items before it are already on
# disk. The ledger must record them, or `remove` cannot reach files the installer itself wrote.
# (Before addItems took a try/catch, die() skipped the trailing writeLedger and left them
# untracked: on disk forever, invisible to remove and purge.)
PARTIAL_TARGET="$(mktemp -d)"; scratch+=("$PARTIAL_TARGET")
"$INSTALL" init --pack "$PACK" --target "$PARTIAL_TARGET" >/dev/null
node -e '
  const fs = require("fs"), p = process.argv[1];
  const c = JSON.parse(fs.readFileSync(p, "utf8"));
  delete c.layers.tests;          // every rule but `testing` can still resolve
  delete c.frontend_layers;
  fs.writeFileSync(p, JSON.stringify(c, null, 2) + "\n");
' "$PARTIAL_TARGET/ai-feature-builder.config.json"
"$INSTALL" add rules-layers --pack "$PACK" --target "$PARTIAL_TARGET" >/dev/null 2>&1 || true
if [ -d "$PARTIAL_TARGET/.claude/rules" ]; then
  PARTIAL_DISK=$(find "$PARTIAL_TARGET/.claude/rules" -type f | wc -l | tr -d ' ')
else
  PARTIAL_DISK=0
fi
PARTIAL_LEDGER=$("$INSTALL" list --target "$PARTIAL_TARGET" | grep -c . || true)
check "partial add: every file written is tracked ($PARTIAL_DISK on disk == $PARTIAL_LEDGER in ledger)" \
  bash -c "test '$PARTIAL_DISK' -gt 0 -a '$PARTIAL_DISK' -eq '$PARTIAL_LEDGER'"
"$INSTALL" remove rules-layers --target "$PARTIAL_TARGET" >/dev/null 2>&1 || true
# removeItems prunes the now-empty rules dir, so `find` on a missing path would abort the whole
# script under `set -e` + pipefail. Ask about the directory first.
if [ -d "$PARTIAL_TARGET/.claude/rules" ]; then
  PARTIAL_LEFT=$(find "$PARTIAL_TARGET/.claude/rules" -type f | wc -l | tr -d ' ')
else
  PARTIAL_LEFT=0
fi
check "partial add: remove then cleans everything it wrote ($PARTIAL_LEFT left)" \
  test "$PARTIAL_LEFT" -eq 0

# ===========================================================================
# 7. GUARD negative tests — check.sh must FAIL on banned token / {{…}} residue
# ===========================================================================
banned_dir="$(mktemp -d)"; residue_dir="$(mktemp -d)"; word_dir="$(mktemp -d)"
scratch+=("$banned_dir" "$residue_dir" "$word_dir")
# Fixture tokens come from the pinned example list: 'acme-corp' (substring) and 'develop'
# (word: entry) are both present in banned-tokens.example.txt.
printf 'skill body mentions acme-corp here\n'        > "$banned_dir/x.md"
printf 'skill body with an {{unresolved}} placeholder\n' > "$residue_dir/x.md"
printf 'checkout the develop branch here\n'          > "$word_dir/x.md"

check "check.sh fails on a banned token"   bash -c "! '$CHECK' --tokens '$TOKENS' '$banned_dir' >/dev/null 2>&1"
check "check.sh fails on a {{…}} residue"   bash -c "! '$CHECK' --tokens '$TOKENS' '$residue_dir' >/dev/null 2>&1"
check "check.sh fails on the 'develop' word" bash -c "! '$CHECK' --tokens '$TOKENS' '$word_dir' >/dev/null 2>&1"
check "check.sh --allow-placeholders passes a pure placeholder file" \
  "$CHECK" --allow-placeholders --tokens "$TOKENS" "$residue_dir"
check "check.sh --allow-placeholders still catches a banned token" \
  bash -c "! '$CHECK' --allow-placeholders --tokens '$TOKENS' '$banned_dir' >/dev/null 2>&1"

# ===========================================================================
# 8. Canonical sources carry no banned token (placeholders allowed) — core + every pack
# ===========================================================================
check "check.sh --allow-placeholders clean on canonical src/" \
  "$CHECK" --allow-placeholders --tokens "$TOKENS" "$BUILDER/src"
check "check.sh --allow-placeholders clean on packs/" \
  "$CHECK" --allow-placeholders --tokens "$TOKENS" "$BUILDER/packs"

echo
echo "e2e: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
