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
# examples/clean-architecture pack and are exercised by the pack pass below. The coverage
# assertion (list count == core manifest item count) fails loudly if a new core group/item lands
# and this list is not updated — so it is self-checking.
# NB: do not name this `GROUPS` — that is a bash special variable (the caller's group IDs).
ALL_GROUPS="dev-helpers git spec-workflow trello"
PACK="clean-architecture"
PACK_GROUPS="backend rules-backend"
AGENTS=2   # claude + cursor, per the sample configs below

# --- temp builder copy: behavioral installs drive this, so the update test can edit a canonical ---
TMP_BUILDER="$(mktemp -d)"
TARGET="$(mktemp -d)"
scratch=()          # extra temp dirs registered by negative tests
cleanup() { rm -rf "$TMP_BUILDER" "$TARGET" "${scratch[@]}"; }
trap cleanup EXIT

cp "$BUILDER/aifb.sh" "$BUILDER/generate.mjs" "$BUILDER/manifest.json" \
   "$BUILDER/ai-feature-builder.config.example.json" "$TMP_BUILDER/"
cp -R "$BUILDER/adapters" "$BUILDER/src" "$BUILDER/examples" "$BUILDER/scripts" "$TMP_BUILDER/"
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
write_core_config
check "init wrote ai-feature-builder.config.json" test -f "$TARGET/ai-feature-builder.config.json"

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
err="$("$INSTALL" add backend --pack "$PACK" --target "$TARGET" 2>&1 || true)"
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
check "skill: {{backend_src}} resolved" grep -q 'src/backend/core/domain' "$CL_ADD_EP"
check "skill: {{api_prefix}} resolved"  grep -q '/gateway/agents' "$CL_ADD_EP"
check "skill: {{frontend_src}} resolved" \
  grep -q 'web/ui/' "$TARGET/.claude/skills/ai-fb-check-arch/SKILL.md"

# Claude rule frontmatter: paths: with the {{backend_src}} glob resolved.
CL_RULE="$TARGET/.claude/rules/domain-layer.md"
check "Claude rule: paths: frontmatter"       grep -q '^paths:' "$CL_RULE"
check "Claude rule: {{backend_src}} resolved"  grep -q 'src/backend/core/domain' "$CL_RULE"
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
# 5. UPDATE — a canonical edit propagates to BOTH core and pack items via the ledger
# ===========================================================================
# Edit temp-builder canonicals (marker-free, banned-free sentinel), then `update` (no --pack).
SENTINEL="E2E-UPDATE-SENTINEL"
printf '\n%s\n' "$SENTINEL" >> "$TMP_BUILDER/src/skills/explain/skill.md"
printf '\n%s\n' "$SENTINEL" >> "$TMP_BUILDER/examples/$PACK/rules/domain-layer/rule.md"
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
check "check.sh --allow-placeholders clean on examples/ packs" \
  "$CHECK" --allow-placeholders --tokens "$TOKENS" "$BUILDER/examples"

echo
echo "e2e: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
