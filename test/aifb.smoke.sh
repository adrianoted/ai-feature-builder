#!/usr/bin/env bash
# Smoke test for aifb.sh — exercises resolve(group) -> generate -> copy -> ledger -> remove
# on a scratch target, without depending on canonical sources that later tasks add.
#
# Strategy: build a temp copy of the builder (aifb.sh + generate.mjs + adapters + manifest +
# config template) and, for any spec-workflow source that is missing, drop a neutral stub. This
# uses the *real* manifest group expansion while staying runnable even on a partial checkout;
# when the real sources are present the stub step is skipped.
#
# Asserts:
#   1. init writes ai-feature-builder.config.json to the target.
#   2. add spec-workflow produces the expected .claude/ and .cursor/ SKILL.md files.
#   3. no residual {{...}} and no banned token in any copied file.
#   4. add then remove deletes only builder files; a pre-existing unrelated .claude file survives.
#   5. add backend --pack clean-architecture installs the 5 backend skills with placeholders resolved.
#   6. update/list/remove round-trip WITHOUT --pack — each ledger entry carries its own pack.
#   7. add backend WITHOUT --pack fails: the core manifest no longer exposes pack content.
#   8. purge fully uninstalls: builder files, .ai-feature-builder/, ai-feature-builder.config.json and the gitignore block go;
#      pre-existing user content in .gitignore and .claude/ survives; re-running purge is a no-op.

set -euo pipefail

REAL_BUILDER="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

BUILDER="$(mktemp -d)"
TARGET="$(mktemp -d)"
TARGET2=""   # pack round-trip target, created later
cleanup() { rm -rf "$BUILDER" "$TARGET" "${TARGET2:-}"; }
trap cleanup EXIT

pass=0
fail=0
check() { # check <description> <condition-cmd...>
  local desc="$1"; shift
  if "$@"; then echo "ok   - $desc"; pass=$((pass + 1)); else echo "FAIL - $desc"; fail=$((fail + 1)); fi
}

# --- build the temp builder ---
cp "$REAL_BUILDER/aifb.sh" "$BUILDER/aifb.sh"
cp "$REAL_BUILDER/generate.mjs" "$BUILDER/generate.mjs"
cp "$REAL_BUILDER/manifest.json" "$BUILDER/manifest.json"
cp "$REAL_BUILDER/ai-feature-builder.config.example.json" "$BUILDER/ai-feature-builder.config.example.json"
mkdir -p "$BUILDER/adapters"
cp "$REAL_BUILDER"/adapters/*.mjs "$BUILDER/adapters/"
chmod +x "$BUILDER/aifb.sh"

# Copy the clean-architecture example pack (real sources exist post-restructure) so the
# pack-aware assertions below run against a genuine second source root.
mkdir -p "$BUILDER/examples/clean-architecture"
cp -R "$REAL_BUILDER/examples/clean-architecture/." "$BUILDER/examples/clean-architecture/"

# Script items of the spec-workflow group: copy the real sources, or stub them on a
# partial checkout (they are copied verbatim — content never goes through the generator).
mkdir -p "$BUILDER/scripts"
for s in run-spec.sh junit-to-md.py; do
  if [ -f "$REAL_BUILDER/scripts/$s" ]; then
    cp "$REAL_BUILDER/scripts/$s" "$BUILDER/scripts/$s"
  else
    printf '#!/usr/bin/env bash\n# stub %s for the installer smoke test\n' "$s" > "$BUILDER/scripts/$s"
  fi
done
chmod +x "$BUILDER/scripts/run-spec.sh"

# Stub any spec-workflow source not yet written by later tasks. Neutral content only:
# placeholders resolve cleanly and no banned token appears.
for id in analysis spec implement cleanup; do
  src_dir="$BUILDER/src/skills/$id"
  real_src="$REAL_BUILDER/src/skills/$id/skill.md"
  mkdir -p "$src_dir"
  if [ -f "$real_src" ]; then
    cp "$real_src" "$src_dir/skill.md"
  else
    cat > "$src_dir/skill.md" <<STUB
---
name: $id
description: Stub $id skill for the installer smoke test. Use when validating install/remove.
groups:
  - spec-workflow
---

# $id

Run %%invoke%% with %%args%%. Specs live in \`{{spec_dir}}\`; branch off \`{{base_branch}}\`.
STUB
  fi
done

INSTALL="$BUILDER/aifb.sh"

# --- 1. init ---
"$INSTALL" init --target "$TARGET" >/dev/null
check "init writes ai-feature-builder.config.json" test -f "$TARGET/ai-feature-builder.config.json"

# init is idempotent: a second run must not error and must not clobber
echo '{"prefix":"custom-"}' > "$TARGET/ai-feature-builder.config.json"
"$INSTALL" init --target "$TARGET" >/dev/null
check "init does not overwrite an existing ai-feature-builder.config.json" grep -q 'custom-' "$TARGET/ai-feature-builder.config.json"
# Write a neutral config for the add step. Values are chosen so no *resolved* placeholder
# forms a banned substring (frontend_src avoids "frontend/"); the banned-token assertion below
# then checks de-branding, not the caller's own path choices.
cat > "$TARGET/ai-feature-builder.config.json" <<'CFG'
{
  "prefix": "ai-fb-",
  "agents": ["claude", "cursor"],
  "paths": { "backend_src": "src/backend", "frontend_src": "web/ui", "spec_dir": "docs/specs" },
  "git": { "base_branch": "main" },
  "api": { "prefix": "/gateway" },
  "trello": { "board": "Development", "prefix": "TASK" }
}
CFG

# --- pre-existing unrelated file that must survive remove ---
mkdir -p "$TARGET/.claude/skills/user-own"
echo '# user file' > "$TARGET/.claude/skills/user-own/SKILL.md"

# --- 2. add group ---
"$INSTALL" add spec-workflow --target "$TARGET" >/dev/null
check "add creates a Claude skill file"  test -f "$TARGET/.claude/skills/ai-fb-spec/SKILL.md"
check "add creates a Cursor skill file"  test -f "$TARGET/.cursor/skills/ai-fb-spec/SKILL.md"
check "add creates all 4 group members (claude)" \
  test -f "$TARGET/.claude/skills/ai-fb-analysis/SKILL.md" \
       -a -f "$TARGET/.claude/skills/ai-fb-implement/SKILL.md" \
       -a -f "$TARGET/.claude/skills/ai-fb-cleanup/SKILL.md"
check "add writes the ledger" test -f "$TARGET/.ai-feature-builder/installed.json"

# --- 3. no residual placeholders / banned tokens in copied files ---
copied_files() { find "$TARGET/.claude" "$TARGET/.cursor" -type f -name 'SKILL.md' ! -path '*user-own*'; }

no_placeholder() {
  ! grep -rl '{{' $(copied_files) >/dev/null 2>&1
}
check "no unresolved {{...}} in copied files" no_placeholder

# Banned tokens come from the SHIPPED example list (pinned, like test/e2e.sh, so a
# maintainer's local banned-tokens.txt cannot change what this test asserts). Same format
# as check.sh: '#'/blank lines ignored; 'word:' prefix = whole-word match, else substring.
TOKENS_FILE="$REAL_BUILDER/banned-tokens.example.txt"
no_banned() {
  local f entry tok
  for f in $(copied_files); do
    while IFS= read -r entry || [ -n "$entry" ]; do
      entry="${entry%$'\r'}"
      case "$entry" in
        ''|\#*) continue ;;
        word:*) tok="${entry#word:}"
                if grep -iqwF "$tok" "$f"; then echo "banned word '$tok' in $f" >&2; return 1; fi ;;
        *)      if grep -iqF "$entry" "$f"; then echo "banned '$entry' in $f" >&2; return 1; fi ;;
      esac
    done < "$TOKENS_FILE"
  done
  return 0
}
check "no banned token in copied files" no_banned

# --- 4. list ---
check "list reports installed ids" bash -c "'$INSTALL' list --target '$TARGET' | grep -q '^spec\b'"

# --- 4b. gitignore management (default: git.commit_generated absent -> ignore builder files) ---
# The managed block excludes exact ledger paths + ai-feature-builder.config.json + .ai-feature-builder/, and must never
# sweep up the user's own file (exact-path entries, no shared-dir globs).
gi="$TARGET/.gitignore"
block() { sed -n '/>>> ai-feature-builder/,/<<< ai-feature-builder/p' "$gi"; }
set_commit_generated() { # <true|false>
  node -e 'const fs=require("fs"),p=process.argv[1];const c=JSON.parse(fs.readFileSync(p));(c.git||(c.git={})).commit_generated=(process.argv[2]==="true");fs.writeFileSync(p,JSON.stringify(c,null,2))' "$TARGET/ai-feature-builder.config.json" "$1"
}
check "add writes a managed .gitignore block" bash -c "grep -q '>>> ai-feature-builder' '$gi'"
check "gitignore block ignores ai-feature-builder.config.json" bash -c "block() { sed -n '/>>> ai-feature-builder/,/<<< ai-feature-builder/p' '$gi'; }; block | grep -qx 'ai-feature-builder.config.json'"
check "gitignore block ignores the ledger dir" bash -c "sed -n '/>>> ai-feature-builder/,/<<< ai-feature-builder/p' '$gi' | grep -qx '.ai-feature-builder/'"
check "gitignore block ignores a builder skill file by exact path" \
  bash -c "sed -n '/>>> ai-feature-builder/,/<<< ai-feature-builder/p' '$gi' | grep -qx '.claude/skills/ai-fb-spec/SKILL.md'"
check "gitignore block never lists the user's own file" \
  bash -c "! sed -n '/>>> ai-feature-builder/,/<<< ai-feature-builder/p' '$gi' | grep -q 'user-own'"

# git.commit_generated=true drops the block entirely (files become committable).
set_commit_generated true
"$INSTALL" update --target "$TARGET" >/dev/null
check "commit_generated=true removes the managed block" bash -c "! grep -q '>>> ai-feature-builder' '$gi'"
# revert to the default so the remove assertions below run under ignore mode
set_commit_generated false
"$INSTALL" update --target "$TARGET" >/dev/null

# --- 5. remove leaves target clean but keeps the user's own file ---
"$INSTALL" remove spec-workflow --target "$TARGET" >/dev/null
check "remove deletes the builder skill file" test ! -e "$TARGET/.claude/skills/ai-fb-spec/SKILL.md"
check "remove deletes all builder skill files (cursor)" test ! -e "$TARGET/.cursor/skills/ai-fb-analysis/SKILL.md"
check "remove preserves the user's own .claude file" test -f "$TARGET/.claude/skills/user-own/SKILL.md"
check "remove clears the id from the ledger" bash -c "! '$INSTALL' list --target '$TARGET' | grep -q '^spec\b'"
check "remove prunes builder skills from the gitignore block" \
  bash -c "! sed -n '/>>> ai-feature-builder/,/<<< ai-feature-builder/p' '$gi' | grep -q 'ai-fb-spec'"
check "remove keeps ai-feature-builder.config.json ignored in the block" \
  bash -c "sed -n '/>>> ai-feature-builder/,/<<< ai-feature-builder/p' '$gi' | grep -qx 'ai-feature-builder.config.json'"

# --- 6. pack install: add backend --pack clean-architecture on a fresh target ---
TARGET2="$(mktemp -d)"
"$INSTALL" init --target "$TARGET2" >/dev/null
cat > "$TARGET2/ai-feature-builder.config.json" <<'CFG'
{
  "prefix": "ai-fb-",
  "agents": ["claude", "cursor"],
  "paths": { "backend_src": "src/backend", "frontend_src": "web/ui", "spec_dir": "docs/specs" },
  "git": { "base_branch": "main" },
  "api": { "prefix": "/gateway" },
  "trello": { "board": "Development", "prefix": "TASK" }
}
CFG

"$INSTALL" add backend --pack clean-architecture --target "$TARGET2" >/dev/null
check "pack add installs all 5 backend skills (claude)" \
  test -f "$TARGET2/.claude/skills/ai-fb-add-endpoint/SKILL.md" \
       -a -f "$TARGET2/.claude/skills/ai-fb-add-entity/SKILL.md" \
       -a -f "$TARGET2/.claude/skills/ai-fb-add-usecase/SKILL.md" \
       -a -f "$TARGET2/.claude/skills/ai-fb-add-provider/SKILL.md" \
       -a -f "$TARGET2/.claude/skills/ai-fb-check-arch/SKILL.md"
check "pack add installs cursor skills too" test -f "$TARGET2/.cursor/skills/ai-fb-add-endpoint/SKILL.md"

pack_out() { find "$TARGET2/.claude" "$TARGET2/.cursor" -type f -name 'SKILL.md'; }
pack_no_placeholder() { ! grep -rl '{{' $(pack_out) >/dev/null 2>&1; }
check "pack: no unresolved {{...}} in output" pack_no_placeholder
check "pack: {{backend_src}} resolved in a skill" grep -q 'src/backend' "$TARGET2/.claude/skills/ai-fb-add-endpoint/SKILL.md"
check "pack: ledger records the originating pack in list" \
  bash -c "'$INSTALL' list --target '$TARGET2' | grep add-endpoint | grep -q clean-architecture"

# --- 7. ledger round-trip WITHOUT --pack: update + list + remove all resolve via the ledger ---
"$INSTALL" update --target "$TARGET2" >/dev/null
check "pack: update (no --pack) re-resolves via recorded pack" \
  test -f "$TARGET2/.claude/skills/ai-fb-add-endpoint/SKILL.md"
check "pack: list reports 5 items after update" \
  bash -c "test \$('$INSTALL' list --target '$TARGET2' | grep -c .) -eq 5"

"$INSTALL" remove backend --target "$TARGET2" >/dev/null
check "pack: remove (no --pack) deletes the pack skill files" \
  test ! -e "$TARGET2/.claude/skills/ai-fb-add-endpoint/SKILL.md"
check "pack: remove empties the ledger" \
  bash -c "'$INSTALL' list --target '$TARGET2' | grep -qi 'nothing installed'"

# --- 8. core manifest no longer exposes pack content: add backend (no --pack) must fail ---
check "core add backend (no --pack) fails" \
  bash -c "! '$INSTALL' add backend --target '$TARGET2' >/dev/null 2>&1"
check "core add backend error names an unknown group/id" \
  bash -c "'$INSTALL' add backend --target '$TARGET2' 2>&1 | grep -qi 'unknown group or id'"

# --- 9. purge: full uninstall on TARGET (still carries the user-own .claude file) ---
# Seed user content in .gitignore, reinstall a group so the managed block is appended after it,
# then purge and assert everything builder-owned is gone while user content survives.
printf '# user rules\nnode_modules/\n' > "$gi"
"$INSTALL" add spec-workflow --target "$TARGET" >/dev/null
check "pre-purge: builder skill installed" test -f "$TARGET/.claude/skills/ai-fb-spec/SKILL.md"
check "pre-purge: managed block follows user content" bash -c "grep -q '>>> ai-feature-builder' '$gi'"

check "pre-purge: script copy installed" test -f "$TARGET/scripts/ai-feature-builder/run-spec.sh"

"$INSTALL" purge --target "$TARGET" >/dev/null
check "purge deletes builder skill files (claude)" test ! -e "$TARGET/.claude/skills/ai-fb-spec/SKILL.md"
check "purge deletes builder skill files (cursor)" test ! -e "$TARGET/.cursor/skills/ai-fb-spec/SKILL.md"
check "purge deletes the script copies and prunes the dir" test ! -e "$TARGET/scripts/ai-feature-builder"
check "purge deletes the .ai-feature-builder/ ledger dir" test ! -e "$TARGET/.ai-feature-builder"
check "purge deletes ai-feature-builder.config.json" test ! -e "$TARGET/ai-feature-builder.config.json"
check "purge strips the managed gitignore block" bash -c "! grep -q 'ai-feature-builder' '$gi'"
check "purge preserves user gitignore content" bash -c "grep -qx 'node_modules/' '$gi'"
check "purge preserves the user's own .claude file" test -f "$TARGET/.claude/skills/user-own/SKILL.md"
check "repeated purge on a clean target succeeds" bash -c "'$INSTALL' purge --target '$TARGET' >/dev/null"
check "repeated purge reports nothing to purge" \
  bash -c "'$INSTALL' purge --target '$TARGET' | grep -qi 'nothing to purge'"
check "purge rejects positional ids" \
  bash -c "! '$INSTALL' purge spec-workflow --target '$TARGET' >/dev/null 2>&1"

# --- 10. trailing-newline style: a .gitignore with no final newline must stay that way ---
# Regression: the builder used to force a trailing newline onto every .gitignore it rewrote,
# leaving a "No newline at end of file" diff after add/purge. Seed WITHOUT a trailing newline.
"$INSTALL" init --target "$TARGET" >/dev/null   # section 9's purge removed ai-feature-builder.config.json
printf '# user rules\nnode_modules/' > "$gi"   # note: no trailing newline
"$INSTALL" add spec-workflow --target "$TARGET" >/dev/null
check "add preserves a missing trailing newline" bash -c "[ -n \"\$(tail -c1 '$gi')\" ]"
"$INSTALL" purge --target "$TARGET" >/dev/null
check "purge preserves a missing trailing newline" bash -c "[ -n \"\$(tail -c1 '$gi')\" ]"
check "purge restores the no-newline file exactly" \
  bash -c "printf '# user rules\nnode_modules/' | diff - '$gi'"

echo
echo "aifb.smoke: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
