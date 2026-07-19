#!/usr/bin/env bash
# ai-feature-builder de-branding guard.
#
# Recursively scan a directory for banned project-identifying tokens and, by default, for any
# unresolved {{...}} placeholder. Exit non-zero on any hit, printing file:line. Reusable as a
# standalone command and as the CI gate (see test/e2e.sh).
#
# Usage:
#   check.sh <dir> [--allow-placeholders] [--tokens FILE]
#
#   --allow-placeholders   Skip the {{...}} residue check. Use when scanning canonical sources
#                          under src/, which legitimately contain neutral placeholders.
#   --tokens FILE          Read the banned-token list from FILE instead of the default.
#
# The token list is configuration, not code. Resolution order:
#   1. --tokens FILE
#   2. $AI_FEATURE_BUILDER_BANNED_TOKENS (environment)
#   3. banned-tokens.txt next to this script (your local list, gitignored)
#   4. banned-tokens.example.txt next to this script (shipped generic examples)
#
# File format (see banned-tokens.example.txt): one entry per line; '#' comments and blank
# lines ignored; a plain entry is a case-insensitive substring match; a 'word:' prefix makes
# it a case-insensitive whole-word match (word:develop catches the branch name but lets
# "Development" pass).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

DIR=""
ALLOW_PLACEHOLDERS=0
TOKENS_FILE=""

while [ $# -gt 0 ]; do
  case "$1" in
    --allow-placeholders) ALLOW_PLACEHOLDERS=1; shift ;;
    --tokens)   [ $# -ge 2 ] || { echo "check.sh: --tokens needs a file" >&2; exit 2; }; TOKENS_FILE="$2"; shift 2 ;;
    --tokens=*) TOKENS_FILE="${1#--tokens=}"; shift ;;
    -h|--help) grep '^#' "$0" | sed 's/^#\{1,\} \{0,1\}//'; exit 0 ;;
    --*) echo "check.sh: unknown option '$1'" >&2; exit 2 ;;
    *) DIR="$1"; shift ;;
  esac
done

[ -n "$DIR" ] || { echo "check.sh: usage: check.sh <dir> [--allow-placeholders] [--tokens FILE]" >&2; exit 2; }
[ -d "$DIR" ] || { echo "check.sh: '$DIR' is not a directory" >&2; exit 2; }

# --- resolve the token file ---
if [ -z "$TOKENS_FILE" ]; then
  TOKENS_FILE="${AI_FEATURE_BUILDER_BANNED_TOKENS:-}"
fi
if [ -z "$TOKENS_FILE" ]; then
  if [ -f "$SCRIPT_DIR/banned-tokens.txt" ]; then
    TOKENS_FILE="$SCRIPT_DIR/banned-tokens.txt"
  else
    TOKENS_FILE="$SCRIPT_DIR/banned-tokens.example.txt"
  fi
fi
[ -f "$TOKENS_FILE" ] || { echo "check.sh: token list not found: $TOKENS_FILE" >&2; exit 2; }

# --- parse the token file into substring and whole-word lists ---
BANNED=()
BANNED_WORDS=()
while IFS= read -r entry || [ -n "$entry" ]; do
  # strip trailing CR (file may come from a Windows checkout) and surrounding spaces
  entry="${entry%$'\r'}"
  entry="$(printf '%s' "$entry" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  case "$entry" in
    ''|\#*) continue ;;
    word:*) BANNED_WORDS+=("${entry#word:}") ;;
    *)      BANNED+=("$entry") ;;
  esac
done < "$TOKENS_FILE"

if [ "${#BANNED[@]}" -eq 0 ] && [ "${#BANNED_WORDS[@]}" -eq 0 ]; then
  echo "check.sh: warning — token list '$TOKENS_FILE' has no entries; only the placeholder check runs" >&2
fi

hits=0

# --- banned-token scan (recursive, case-insensitive, fixed-string, skip binaries + .git) ---
for tok in "${BANNED[@]+"${BANNED[@]}"}"; do
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    echo "banned token '$tok' -> $line"
    hits=$((hits + 1))
  done < <(grep -RIniF --exclude-dir=.git -e "$tok" "$DIR" 2>/dev/null || true)
done

# --- whole-word banned scan ---
for tok in "${BANNED_WORDS[@]+"${BANNED_WORDS[@]}"}"; do
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    echo "banned word '$tok' -> $line"
    hits=$((hits + 1))
  done < <(grep -RIniwF --exclude-dir=.git -e "$tok" "$DIR" 2>/dev/null || true)
done

# --- unresolved placeholder scan (generated output must carry zero {{...}}) ---
if [ "$ALLOW_PLACEHOLDERS" -eq 0 ]; then
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    echo "unresolved placeholder -> $line"
    hits=$((hits + 1))
  done < <(grep -RInE --exclude-dir=.git -e '\{\{[^}]*\}\}' "$DIR" 2>/dev/null || true)
fi

if [ "$hits" -gt 0 ]; then
  echo "check.sh: FAIL — $hits hit(s) in '$DIR' (tokens: $TOKENS_FILE)" >&2
  exit 1
fi

echo "check.sh: OK — no banned tokens or unresolved placeholders in '$DIR'"
