#!/usr/bin/env bash
#
# run-spec.sh — orchestrate the tasks of a spec by launching one fresh
# headless session per task. Sequential by default; parallel via worktrees.
#
# Usage:
#   scripts/run-spec.sh <feature-or-spec-file> [--base <branch>] [--preview]
#                       [--parallel [N]] [--budget <usd>] [--timeout <secs>] [--follow]
#                       [--retry-failed] [--min-effort <level>] [--model <model>]
#
#   <feature-or-spec-file>  Feature name as it appears in the spec dir's INDEX.md
#                           (e.g. "Spec-Driven Task Orchestration" or its slug
#                           "spec-driven-task-orchestration"), OR a path to the
#                           feature's spec file / folder.
#   --base <branch>         Base branch to branch off (default: git.base_branch
#                           from ai-feature-builder.config.json). Never modified.
#   --preview               Print the planned schedule (waves, task→model) and exit.
#                           No git operations, no status writes, no sessions.
#                           (alias: --dry-run)
#   --parallel [N]          Run independent tasks concurrently (default N=2), one git
#                           worktree per task. Tasks whose **Files**: overlap are
#                           serialized. Old-format features ignore this (stay sequential).
#   --budget <usd>          Per-session spend cap → claude --max-budget-usd.
#   --timeout <secs>        Per-session wall-clock cap → timeout/gtimeout wrapper.
#   --follow                Mirror the live agent stream into THIS terminal too
#                           (sequential only — parallel would interleave). Default:
#                           the stream goes to the per-task log file only, watch it
#                           with `tail -f` from another terminal. Readable view when
#                           `jq` is present; raw stream-json otherwise.
#   --retry-failed          On resume, reset every ❌ FAILED task back to TODO so it
#                           re-runs. Without it: an interactive terminal asks per
#                           failed task; a non-interactive run leaves them FAILED.
#                           A retried task is ESCALATED one rung first (see below).
#   --min-effort <level>    Raise every task below <level> up to it for this run
#                           (low|medium|high|xhigh|max). Never lowers. haiku tasks
#                           are skipped — haiku has no effort levels; use --model
#                           to lift those. In-memory only: INDEX.md is not rewritten.
#   --model <model>         Force every task onto <model> for this run
#                           (haiku|sonnet|opus|fable). In-memory only. A task forced
#                           onto haiku loses its effort; one forced off haiku with no
#                           effort of its own gets the --min-effort value, else `high`.
#
# Effort/model are validated against the legal set before anything runs (including
# under --preview), so a typo fails loudly here instead of at `claude -p` launch.
#
# ESCALATION LADDER — a FAILED task re-runs one rung higher, never at the setting
# that already failed. Persisted back into INDEX.md (new-format specs only):
#   haiku/—  →  sonnet/high  →  sonnet/xhigh  →  opus/xhigh  →  opus/max  (ceiling)
# A task below the ladder (e.g. sonnet/low) jumps to the next rung above it.
#
# Source of truth for scheduling is INDEX.md (status, deps, model, thinking,
# effort). Per-task **Files**: lines (from the spec doc) feed the scope check
# and the parallel file-overlap gate.
#
# Each session streams live to logs/run-spec-<spec>/task-<N>.log (stream-json);
# `tail -f` it from another terminal to watch the agent work in real time.
#
# Constraints: bash + git only. The final claude -p result object (last
# stream-json event) is parsed with grep, never jq. Headless runs use
# --dangerously-skip-permissions on the feature branch (sequential) or a
# per-task worktree (parallel); base is never touched.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# ---- config (ai-feature-builder.config.json) + project root ------------------------------
# Every project-specific value (source roots, spec dir, base branch, api prefix,
# skill prefix, Trello board/prefix) is read once here from ai-feature-builder.config.json via
# node — no jq dependency, node is already required by the builder. A missing file
# or key aborts before any git work.
#
# ROOT is the project repo root — every git operation, the INDEX.md lookup and
# the logs dir anchor to it. It is defined as the directory holding
# ai-feature-builder.config.json: AI_FEATURE_BUILDER_CONFIG overrides explicitly; otherwise walk up from the
# script's own directory. That covers both layouts — builder-resident
# (scripts/run-spec.sh, config at the builder root) and installed
# (<target>/scripts/ai-feature-builder/run-spec.sh, config at the target root).
if [ -n "${AI_FEATURE_BUILDER_CONFIG:-}" ]; then
  [ -f "$AI_FEATURE_BUILDER_CONFIG" ] || { echo "error: ai-feature-builder.config.json not found: $AI_FEATURE_BUILDER_CONFIG (run aifb.sh init)" >&2; exit 1; }
  CONFIG_FILE="$AI_FEATURE_BUILDER_CONFIG"
  ROOT="$(cd "$(dirname "$AI_FEATURE_BUILDER_CONFIG")" && pwd)"
else
  ROOT="$SCRIPT_DIR"
  while [ "$ROOT" != "/" ] && [ ! -f "$ROOT/ai-feature-builder.config.json" ]; do
    ROOT="$(dirname "$ROOT")"
  done
  [ -f "$ROOT/ai-feature-builder.config.json" ] || { echo "error: ai-feature-builder.config.json not found walking up from $SCRIPT_DIR (run aifb.sh init, or set AI_FEATURE_BUILDER_CONFIG)" >&2; exit 1; }
  CONFIG_FILE="$ROOT/ai-feature-builder.config.json"
fi

load_config() {
  node -e '
const fs = require("fs");
const cfg = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
const get = (p) => p.split(".").reduce((o, k) => (o == null ? undefined : o[k]), cfg);
// Core keys — always required (agnostic; every builder project has them).
const need = {
  PREFIX: "prefix",
  SPEC_DIR: "paths.spec_dir",
  BASE_BRANCH: "git.base_branch",
};
// Optional keys. Absent config resolves to "" and the stages that consume them
// skip with a logged notice — a core-only project with no Trello board runs the
// full flow without ever setting these.
//   trello.*        — absent OR empty disables the card moves entirely.
//   paths/api/verify — pack-only; the stack-specific stages skip without them.
const opt = {
  TRELLO_BOARD: "trello.board",
  TRELLO_PREFIX: "trello.prefix",
  BACKEND_SRC: "paths.backend_src",
  FRONTEND_SRC: "paths.frontend_src",
  API_PREFIX: "api.prefix",
  VERIFY_PORT: "verify.port",
  VERIFY_SERVER_CMD: "verify.server_cmd",
};
let out = "";
for (const [name, key] of Object.entries(need)) {
  const v = get(key);
  if (v == null) { console.error("ai-feature-builder.config.json: missing key " + key); process.exit(3); }
  out += name + "=" + JSON.stringify(String(v)) + "\n";
}
for (const [name, key] of Object.entries(opt)) {
  const v = get(key);
  out += name + "=" + JSON.stringify(v == null ? "" : String(v)) + "\n";
}
process.stdout.write(out);
' "$CONFIG_FILE"
}

_cfg="$(load_config)" || { echo "error: could not read ai-feature-builder.config.json ($CONFIG_FILE)" >&2; exit 1; }
eval "$_cfg"; unset _cfg

# Final-verify defaults (used only when paths.backend_src is set — see final_test_stage).
VERIFY_PORT="${VERIFY_PORT:-8000}"

# Normalize the source roots: drop a trailing '/' and a leading './' so that path
# joins and the "^<root>/" prefix match below see one canonical spelling ('src/',
# './src' and 'src' all mean 'src'). A bare '.' (source root == repo root) is left
# as-is and handled explicitly where it matters.
BACKEND_SRC="${BACKEND_SRC%/}";  BACKEND_SRC="${BACKEND_SRC#./}"
FRONTEND_SRC="${FRONTEND_SRC%/}"; FRONTEND_SRC="${FRONTEND_SRC#./}"

INDEX="$ROOT/$SPEC_DIR/INDEX.md"

# Status markers (single source — used for both writing and matching).
S_TODO="🔲 TODO"
S_INPROGRESS="🔄 IN PROGRESS"
S_DONE="✅ DONE"
S_FAILED="❌ FAILED"

# ---- defaults --------------------------------------------------------------
BASE="$BASE_BRANCH"
PREVIEW=0
PARALLEL=0
PMAX=2
BUDGET=""
TIMEOUT=""
FOLLOW=0
RETRY_FAILED=0
MIN_EFFORT=""
FORCE_MODEL=""
ARG=""
WT_BASE=""

# Legal values — the single source for validation, the escalation ladder and the
# --min-effort/--model overrides. `fable` is accepted but never auto-seeded by the
# spec skill. `haiku` carries no effort level, so its only legal effort is the
# em-dash placeholder.
VALID_MODELS="haiku sonnet opus fable"
VALID_EFFORTS="low medium high xhigh max"

usage() {
  awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$0"
}

# Interactive picker lists only features that are still active — everything from
# the "## Completed" heading down is archived (that section is always last).
# Passing a feature name explicitly still resolves anywhere in the INDEX.
prompt_feature() {
  local features
  mapfile -t features < <(awk '/^## Completed/ { exit } /^### / { sub(/^### /, ""); print }' "$INDEX")
  [ "${#features[@]}" -gt 0 ] || { echo "error: no active features in $INDEX" >&2; exit 1; }
  echo >&2
  PS3="Select feature: "
  select feature in "${features[@]}"; do
    [ -n "$feature" ] && { printf '%s' "$feature"; break; }
  done
}

# ---- argument parsing ------------------------------------------------------
HAS_PARAMS=0
while [ $# -gt 0 ]; do
  case "$1" in
    --base)    BASE="${2:-}"; HAS_PARAMS=1; shift 2;;
    --preview|--dry-run) PREVIEW=1; HAS_PARAMS=1; shift;;   # --dry-run kept as alias
    --parallel)
      PARALLEL=1; HAS_PARAMS=1
      if [ -n "${2:-}" ] && printf '%s' "$2" | grep -Eq '^[0-9]+$'; then
        PMAX="$2"; shift 2
      else
        shift
      fi
      ;;
    --budget)  BUDGET="${2:-}"; HAS_PARAMS=1; shift 2;;
    --timeout) TIMEOUT="${2:-}"; HAS_PARAMS=1; shift 2;;
    --follow)  FOLLOW=1; HAS_PARAMS=1; shift;;
    --retry-failed) RETRY_FAILED=1; HAS_PARAMS=1; shift;;
    --min-effort) MIN_EFFORT="${2:-}"; HAS_PARAMS=1; shift 2;;
    --model)   FORCE_MODEL="${2:-}"; HAS_PARAMS=1; shift 2;;
    -h|--help) usage; exit 0;;
    --*)       echo "Unknown option: $1" >&2; usage; exit 2;;
    *)         if [ -z "$ARG" ]; then ARG="$1"; else echo "Unexpected argument: $1" >&2; exit 2; fi; shift;;
  esac
done

[ -f "$INDEX" ] || { echo "error: INDEX not found: $INDEX" >&2; exit 1; }

[ -n "$ARG" ] || ARG="$(prompt_feature)"
[ -n "$ARG" ] || { echo "error: no feature selected" >&2; exit 2; }
[ "$PMAX" -ge 1 ] 2>/dev/null || { echo "error: --parallel N must be >= 1" >&2; exit 2; }

# Whitespace-delimited membership test — the one primitive behind every
# model/effort check below. Avoids `case` globs matching a prefix by accident.
in_list() { case " $2 " in *" $1 "*) return 0;; *) return 1;; esac; }

if [ -n "$MIN_EFFORT" ] && ! in_list "$MIN_EFFORT" "$VALID_EFFORTS"; then
  echo "error: --min-effort '$MIN_EFFORT' invalid (expected: $VALID_EFFORTS)" >&2; exit 2
fi
if [ -n "$FORCE_MODEL" ] && ! in_list "$FORCE_MODEL" "$VALID_MODELS"; then
  echo "error: --model '$FORCE_MODEL' invalid (expected: $VALID_MODELS)" >&2; exit 2
fi

if [ -n "$TIMEOUT" ] && ! command -v timeout >/dev/null 2>&1 && ! command -v gtimeout >/dev/null 2>&1; then
  echo "warning: --timeout set but neither 'timeout' nor 'gtimeout' found; sessions run unbounded" >&2
fi

# ---- helpers ---------------------------------------------------------------
slugify() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed -E 's/^-+//; s/-+$//'
}

trim() { printf '%s' "$1" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//'; }

# Copy a file to stdout with its trailing blank lines dropped — blanks are held
# back and only flushed once another non-blank line proves they were interior.
strip_trailing_blanks() {
  awk '
    /^[[:space:]]*$/ { held = held $0 "\n"; next }
    { printf "%s", held; held = ""; print }
  ' "$1"
}

# Extract a feature block from INDEX (everything after "### <heading>" up to the
# next "## " or "### " heading).
extract_block() {
  awk -v h="### $1" '
    $0==h {cap=1; next}
    cap && /^#{2,3} / {exit}
    cap {print}
  ' "$INDEX"
}

# ---- resolve the requested feature -----------------------------------------
# Derive the lookup slug from the argument (feature name, folder, or spec path).
# Only treat ARG as a path when it actually points at an existing file/dir — a
# feature *name* may legitimately contain '/' (e.g. "Allow/Block List"), so the
# mere presence of '/' is NOT enough to assume a path (that misfires on names
# selected from the interactive menu and turns "…Allow/Block List" into its
# basename "Block List").
if [ -e "$ARG" ] || [ -e "$ROOT/$ARG" ]; then
  p="${ARG%/}"
  case "$p" in *.md) p="$(dirname "$p")";; esac
  ARG_SLUG="$(slugify "$(basename "$p")")"
else
  ARG_SLUG="$(slugify "$ARG")"
fi

FEATURE_HEADING=""
FOLDER=""
BLOCK=""

while IFS= read -r hline; do
  htext="$(trim "${hline#*### }")"
  hslug="$(slugify "$htext")"
  blk="$(extract_block "$htext")"
  folder="$(printf '%s\n' "$blk" | grep -m1 '^\*\*Folder\*\*:' | sed -E 's/.*`([^`]+)`.*/\1/')"
  fbase="$(basename "${folder%/}")"
  fslug="$(slugify "$fbase")"
  if [ "$ARG_SLUG" = "$hslug" ] || [ "$ARG_SLUG" = "$fslug" ]; then
    FEATURE_HEADING="$htext"
    FOLDER="$folder"
    BLOCK="$blk"
    break
  fi
done < <(grep '^### ' "$INDEX")

[ -n "$FEATURE_HEADING" ] || { echo "error: feature '$ARG' not found in INDEX (slug '$ARG_SLUG')" >&2; exit 1; }
[ -n "$FOLDER" ] || { echo "error: feature '$FEATURE_HEADING' has no **Folder** entry in INDEX" >&2; exit 1; }

SPEC_NAME="$(basename "${FOLDER%/}")"
FOLDER_ABS="$ROOT/${FOLDER%/}"
# Per-task session logs (gitignored: matches `logs` + `*.log`). Live-tailable;
# preserved by `git clean -fd` (no -x) and never staged by `git add -A`.
LOG_DIR="$ROOT/logs/run-spec-$SPEC_NAME"

# Format: multi-file (00-overview.md) vs single-file (spec-*.md).
if printf '%s\n' "$BLOCK" | grep -q '^\*\*Overview\*\*:'; then
  FORMAT="multi"
else
  FORMAT="single"
fi
SPEC_FILE=""
if [ "$FORMAT" = "single" ]; then
  SPEC_FILE="$(ls "$FOLDER_ABS"/spec-*.md 2>/dev/null | head -1)"
fi

# ---- parse the INDEX table -------------------------------------------------
TABLE="$(printf '%s\n' "$BLOCK" | grep '^|')"
HEADER="$(printf '%s\n' "$TABLE" | head -1)"
if printf '%s' "$HEADER" | grep -q 'Model' && printf '%s' "$HEADER" | grep -q 'Deps'; then
  NEWFMT=1
else
  NEWFMT=0
fi

# Split a markdown table row into trimmed cells, one per line.
split_row() {
  printf '%s\n' "$1" | awk -F'|' '{
    for (i=2; i<NF; i++) {
      c=$i; gsub(/^[[:space:]]+|[[:space:]]+$/,"",c); print c
    }
  }'
}

TASK_NUM=(); TASK_NAME=(); TASK_MODEL=(); TASK_THINKING=()
TASK_EFFORT=(); TASK_DEPS=(); TASK_STATUS=(); STATUS_CODE=(); TASK_FILES=()

status_to_code() {
  case "$1" in
    *DONE*)         echo "DONE";;
    *"IN PROGRESS"*) echo "INPROGRESS";;
    *FAILED*)       echo "FAILED";;
    *TODO*)         echo "TODO";;
    "—"|"")         echo "NOOP";;
    *)              echo "TODO";;
  esac
}

rown=0
while IFS= read -r row; do
  rown=$((rown + 1))
  [ "$rown" -eq 1 ] && continue                                   # header
  printf '%s' "$row" | grep -Eq '^\|[[:space:]:|-]+\|[[:space:]]*$' && continue  # separator

  step=""; name=""; cx=""; model=""; thinking=""; effort=""; deps=""; status=""
  ci=0
  while IFS= read -r cell; do
    if [ "$NEWFMT" -eq 1 ]; then
      case "$ci" in
        0) step="$cell";; 1) name="$cell";; 2) cx="$cell";; 3) model="$cell";;
        4) thinking="$cell";; 5) effort="$cell";; 6) deps="$cell";; 7) status="$cell";;
      esac
    else
      case "$ci" in
        0) step="$cell";; 1) name="$cell";; 2) status="$cell";;
      esac
    fi
    ci=$((ci + 1))
  done < <(split_row "$row")

  [ -n "$step" ] || continue

  # Backward compat: old-format tasks → sonnet / thinking on / effort medium / no deps.
  if [ "$NEWFMT" -eq 0 ]; then
    model="sonnet"; thinking="on"; effort="medium"; deps="—"; cx=""
  fi
  case "$deps" in ""|"—") deps="";; esac

  TASK_NUM+=("$step")
  TASK_NAME+=("$name")
  TASK_MODEL+=("$model")
  TASK_THINKING+=("$thinking")
  TASK_EFFORT+=("$effort")
  TASK_DEPS+=("$deps")
  TASK_STATUS+=("$status")
  STATUS_CODE+=("$(status_to_code "$status")")
  TASK_FILES+=("")
done < <(printf '%s\n' "$TABLE")

COUNT=${#TASK_NUM[@]}
[ "$COUNT" -gt 0 ] || { echo "error: no tasks parsed for '$FEATURE_HEADING'" >&2; exit 1; }

# ---- model/effort: validation, ladder, overrides ---------------------------
# The INDEX table is hand-written, so every model/effort cell is untrusted input.
# It reaches `claude -p --model/--effort` verbatim, where a typo surfaces as a
# dead session and a FAILED task. Validate the whole table up front instead, and
# report every bad cell in one pass rather than aborting on the first.

# Rank on the effort ladder. `—`/empty (haiku, or thinking off) ranks 0.
effort_rank() {
  case "$1" in
    low) echo 1;; medium) echo 2;; high) echo 3;; xhigh) echo 4;; max) echo 5;;
    *) echo 0;;
  esac
}
effort_at_rank() {
  case "$1" in
    1) echo low;; 2) echo medium;; 3) echo high;; 4) echo xhigh;; 5) echo max;;
    *) echo "—";;
  esac
}

# Next rung of the escalation ladder for a (model, effort) pair. Echoes
# "<model> <effort>", or nothing when already at the ceiling. The ladder skips
# low/medium entirely: `high` is the floor the spec skill seeds, so a task that
# failed below it jumps straight to the floor rather than crawling.
#   haiku/— → sonnet/high → sonnet/xhigh → opus/xhigh → opus/max
next_rung() {
  local m="$1" e="$2" r
  r="$(effort_rank "$e")"
  case "$m" in
    haiku)  echo "sonnet high";;
    sonnet)
      if   [ "$r" -lt 3 ]; then echo "sonnet high"
      elif [ "$r" -eq 3 ]; then echo "sonnet xhigh"
      else echo "opus $(effort_at_rank "$r")"; fi;;
    opus)
      if   [ "$r" -lt 3 ]; then echo "opus high"
      elif [ "$r" -lt 5 ]; then echo "opus $(effort_at_rank $((r + 1)))"
      fi;;                                  # opus/max and fable: ceiling, echo nothing
  esac
}

# Reject any cell that `claude -p` would choke on. Collects all violations, then
# exits once — a spec with three typos reports three, not one per re-run.
validate_task_config() {
  local i errs="" m e t
  for i in $(seq 0 $((COUNT - 1))); do
    m="${TASK_MODEL[$i]}"; e="${TASK_EFFORT[$i]}"; t="${TASK_THINKING[$i]}"
    in_list "$m" "$VALID_MODELS" || \
      errs="$errs  task ${TASK_NUM[$i]}: model '$m' invalid (expected: $VALID_MODELS)\n"
    if [ -n "$e" ] && [ "$e" != "—" ] && ! in_list "$e" "$VALID_EFFORTS"; then
      errs="$errs  task ${TASK_NUM[$i]}: effort '$e' invalid (expected: $VALID_EFFORTS or —)\n"
    fi
    if [ "$m" = "haiku" ] && [ -n "$e" ] && [ "$e" != "—" ]; then
      errs="$errs  task ${TASK_NUM[$i]}: haiku has no effort levels — set effort to — or raise the model\n"
    fi
    if [ -n "$t" ] && [ "$t" != "on" ] && [ "$t" != "off" ]; then
      errs="$errs  task ${TASK_NUM[$i]}: thinking '$t' invalid (expected: on|off)\n"
    fi
  done
  if [ -n "$errs" ]; then
    echo "error: invalid execution metadata in $INDEX (feature '$FEATURE_HEADING'):" >&2
    printf "%b" "$errs" >&2
    exit 2
  fi
}

# Apply --model / --min-effort to the in-memory schedule. INDEX.md is never
# rewritten here: an override is scoped to this run, unlike an escalation, which
# is a durable decision about the task and is persisted.
apply_overrides() {
  local i changed=0 r floor
  [ -n "$FORCE_MODEL" ] || [ -n "$MIN_EFFORT" ] || return 0
  floor="$(effort_rank "${MIN_EFFORT:-}")"
  for i in $(seq 0 $((COUNT - 1))); do
    if [ -n "$FORCE_MODEL" ] && [ "${TASK_MODEL[$i]}" != "$FORCE_MODEL" ]; then
      TASK_MODEL[$i]="$FORCE_MODEL"
      if [ "$FORCE_MODEL" = "haiku" ]; then
        TASK_EFFORT[$i]="—"; TASK_THINKING[$i]="off"     # haiku has no effort levels
      elif [ "$(effort_rank "${TASK_EFFORT[$i]}")" -eq 0 ]; then
        # Lifted off haiku with no effort of its own — seed it at the floor.
        TASK_EFFORT[$i]="$(effort_at_rank "$([ "$floor" -gt 0 ] && echo "$floor" || echo 3)")"
        TASK_THINKING[$i]="on"
      fi
      changed=1
    fi
    if [ "$floor" -gt 0 ] && [ "${TASK_MODEL[$i]}" != "haiku" ]; then
      r="$(effort_rank "${TASK_EFFORT[$i]}")"
      if [ "$r" -lt "$floor" ]; then
        TASK_EFFORT[$i]="$MIN_EFFORT"; TASK_THINKING[$i]="on"; changed=1
      fi
    fi
  done
  [ "$changed" -eq 1 ] && OVERRIDES_APPLIED=1
  return 0
}

OVERRIDES_APPLIED=0
validate_task_config
apply_overrides

# Old-format features stay fully sequential (no metadata to schedule in parallel).
if [ "$PARALLEL" -eq 1 ] && [ "$NEWFMT" -eq 0 ]; then
  echo "note: '$FEATURE_HEADING' is old-format → ignoring --parallel (running sequentially)"
  PARALLEL=0
fi

# ---- parse **Files**: per task ---------------------------------------------
files_single() {
  awk -v num="$1" '
    $0 ~ ("^### Task " num "([^0-9]|$)") {insec=1; next}
    insec && /^### Task / {insec=0}
    insec && /^\*\*Files\*\*:/ { sub(/^\*\*Files\*\*:[[:space:]]*/,""); print; exit }
  ' "$SPEC_FILE"
}

files_multi() {
  local num10 padded tf
  num10=$((10#$1))
  padded="$(printf '%02d' "$num10")"
  tf="$(ls "$FOLDER_ABS"/${padded}-*.md 2>/dev/null | head -1)"
  [ -n "$tf" ] && [ -f "$tf" ] || return 0
  awk '/^\*\*Files\*\*:/ { sub(/^\*\*Files\*\*:[[:space:]]*/,""); print; exit }' "$tf"
}

i=0
while [ "$i" -lt "$COUNT" ]; do
  num="${TASK_NUM[$i]}"
  if [ "$FORMAT" = "single" ] && [ -n "$SPEC_FILE" ]; then
    TASK_FILES[$i]="$(trim "$(files_single "$num")")"
  else
    TASK_FILES[$i]="$(trim "$(files_multi "$num")")"
  fi
  i=$((i + 1))
done

# ---- task lookups ----------------------------------------------------------
idx_of_num() {
  local n="$1" j=0
  while [ "$j" -lt "$COUNT" ]; do
    [ "${TASK_NUM[$j]}" = "$n" ] && { echo "$j"; return 0; }
    j=$((j + 1))
  done
  echo "-1"
}

deps_list() {
  case "$1" in ""|"—") return 0;; esac
  printf '%s' "$1" | tr ',' '\n' | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' | grep -v '^$'
}

# Compute optimal PMAX: max number of TODO tasks runnable in any single dep wave.
suggest_pmax() {
  local placed=" " remaining="" i max_wave=0
  for i in $(seq 0 $((COUNT - 1))); do
    [ "${STATUS_CODE[$i]}" = "TODO" ] && remaining="$remaining $i"
  done
  while [ -n "$(echo "$remaining" | tr -d ' ')" ]; do
    local wave="" still="" ok d wcount=0
    for i in $remaining; do
      ok=1
      while IFS= read -r d; do
        [ -n "$d" ] || continue
        case " $placed " in *" $d "*) ;; *) ok=0;; esac
      done < <(deps_list "${TASK_DEPS[$i]}")
      [ "$ok" -eq 1 ] && wave="$wave $i" || still="$still $i"
    done
    for i in $wave; do wcount=$((wcount + 1)); placed="$placed${TASK_NUM[$i]} "; done
    [ "$wcount" -gt "$max_wave" ] && max_wave=$wcount
    remaining="$still"
    [ "$wcount" -eq 0 ] && break
  done
  echo "$max_wave"
}

prompt_parameters() {
  local answer

  echo
  echo "=== Run options ==="
  echo

  read -p "Preview only (print schedule and exit)? (y/n): " answer
  [ "$answer" = "y" ] && PREVIEW=1

  read -p "Run in parallel? (y/n): " answer
  if [ "$answer" = "y" ]; then
    PARALLEL=1
    local suggested; suggested="$(suggest_pmax)"
    [ "$suggested" -lt 1 ] && suggested=2
    read -p "  Max concurrent tasks [suggested: $suggested]: " pmax
    if [ -n "$pmax" ] && printf '%s' "$pmax" | grep -Eq '^[0-9]+$'; then
      PMAX="$pmax"
    else
      PMAX="$suggested"
    fi
    echo "  Using PMAX=$PMAX"
  fi

  read -p "Budget cap per session in USD? (leave blank = none): " answer
  [ -n "$answer" ] && BUDGET="$answer"

  read -p "Timeout per session in seconds? (leave blank = none): " answer
  [ -n "$answer" ] && TIMEOUT="$answer"

  [ "$PARALLEL" -eq 0 ] && {
    read -p "Mirror live stream to terminal (--follow)? (y/n): " answer
    [ "$answer" = "y" ] && FOLLOW=1
  }

  echo
}

# All deps of task index $1 are satisfied (DONE or NOOP)?
deps_done() {
  local d j code
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    j="$(idx_of_num "$d")"
    [ "$j" -lt 0 ] && continue                # unknown dep → ignore
    code="${STATUS_CODE[$j]}"
    [ "$code" = "DONE" ] || [ "$code" = "NOOP" ] || return 1
  done < <(deps_list "${TASK_DEPS[$1]}")
  return 0
}

# Do tasks at index $1 and $2 share any declared **Files**: path?
# Unknown (empty) Files on either side → treat as overlapping (serialize, safe default).
files_overlap() {
  local fa fb oldifs
  [ -n "${TASK_FILES[$1]}" ] && [ -n "${TASK_FILES[$2]}" ] || return 0
  oldifs="$IFS"; IFS=','
  for fa in ${TASK_FILES[$1]}; do
    fa="$(trim "$fa")"; [ -n "$fa" ] || continue
    for fb in ${TASK_FILES[$2]}; do
      fb="$(trim "$fb")"; [ -n "$fb" ] || continue
      if [ "$fa" = "$fb" ]; then IFS="$oldifs"; return 0; fi
    done
  done
  IFS="$oldifs"
  return 1
}

# Echo (one per line) the changed paths NOT in the task's declared **Files**:.
undeclared_files() {
  local declared="$1" changed="$2" path hit oldifs f
  while IFS= read -r path; do
    [ -n "$path" ] || continue
    hit=0
    oldifs="$IFS"; IFS=','
    for f in $declared; do
      [ "$(trim "$f")" = "$path" ] && hit=1
    done
    IFS="$oldifs"
    [ "$hit" -eq 0 ] && echo "$path"
  done < <(printf '%s\n' "$changed")
}

# ---- status writers (awk/sed) ----------------------------------------------
set_index_status() {
  local num="$1" st="$2" tmp
  tmp="$(mktemp)"
  awk -v h="### $FEATURE_HEADING" -v num="$num" -v st="$st" '
    $0==h { inblk=1; print; next }
    inblk && /^#{2,3} / { inblk=0 }
    inblk && /^\|/ {
      n=split($0, a, "|")
      c=a[2]; gsub(/^[[:space:]]+|[[:space:]]+$/,"",c)
      if (c==num && n>=3) {
        a[n-1]=" " st " "
        out=a[1]
        for (k=2; k<=n; k++) out=out "|" a[k]
        print out; next
      }
    }
    { print }
  ' "$INDEX" > "$tmp" && mv "$tmp" "$INDEX"
}

# Rewrite one arbitrary cell of a task's INDEX row. Columns are 1-based over the
# logical table (1=Step 2=Task 3=Cx 4=Model 5=Thinking 6=Effort 7=Deps 8=Status);
# awk's split() puts an empty field before the leading pipe, hence col+1.
# New-format tables only — the 3-column old format has no such cells.
set_index_cell() {
  local num="$1" col="$2" val="$3" tmp
  [ "$NEWFMT" -eq 1 ] || return 0
  tmp="$(mktemp)"
  awk -v h="### $FEATURE_HEADING" -v num="$num" -v col="$((col + 1))" -v val="$val" '
    $0==h { inblk=1; print; next }
    inblk && /^#{2,3} / { inblk=0 }
    inblk && /^\|/ {
      n=split($0, a, "|")
      c=a[2]; gsub(/^[[:space:]]+|[[:space:]]+$/,"",c)
      if (c==num && n>col) {
        a[col]=" " val " "
        out=a[1]
        for (k=2; k<=n; k++) out=out "|" a[k]
        print out; next
      }
    }
    { print }
  ' "$INDEX" > "$tmp" && mv "$tmp" "$INDEX"
}

# Mirror of set_spec_status for the non-Status metadata lines (**Model**,
# **Thinking**, **Effort**) so an escalation doesn't leave the spec doc
# contradicting INDEX.md.
set_spec_field() {
  local num="$1" label="$2" val="$3" tmp tf
  if [ "$FORMAT" = "single" ] && [ -n "$SPEC_FILE" ]; then
    tmp="$(mktemp)"
    awk -v num="$num" -v lb="$label" -v val="$val" '
      $0 ~ ("^### Task " num "([^0-9]|$)") { insec=1; print; next }
      insec && /^### Task / { insec=0 }
      insec && index($0, "**" lb "**:")==1 && !done { print "**" lb "**: " val; done=1; next }
      { print }
    ' "$SPEC_FILE" > "$tmp" && mv "$tmp" "$SPEC_FILE"
  else
    local num10 padded
    num10=$((10#$num)); padded="$(printf '%02d' "$num10")"
    tf="$(ls "$FOLDER_ABS"/${padded}-*.md 2>/dev/null | head -1)"
    [ -n "$tf" ] && [ -f "$tf" ] || return 0
    tmp="$(mktemp)"
    awk -v lb="$label" -v val="$val" '
      index($0, "**" lb "**:")==1 && !done { print "**" lb "**: " val; done=1; next }
      { print }
    ' "$tf" > "$tmp" && mv "$tmp" "$tf"
  fi
}

set_spec_status() {
  local num="$1" st="$2" tmp tf
  if [ "$FORMAT" = "single" ] && [ -n "$SPEC_FILE" ]; then
    tmp="$(mktemp)"
    awk -v num="$num" -v st="$st" '
      $0 ~ ("^### Task " num "([^0-9]|$)") { insec=1; print; next }
      insec && /^### Task / { insec=0 }
      insec && /^\*\*Status\*\*:/ && !done { print "**Status**: " st; done=1; next }
      { print }
    ' "$SPEC_FILE" > "$tmp" && mv "$tmp" "$SPEC_FILE"
  else
    local num10 padded
    num10=$((10#$num)); padded="$(printf '%02d' "$num10")"
    tf="$(ls "$FOLDER_ABS"/${padded}-*.md 2>/dev/null | head -1)"
    [ -n "$tf" ] && [ -f "$tf" ] || return 0
    tmp="$(mktemp)"
    awk -v st="$st" '
      /^\*\*Status\*\*:/ && !done { print "**Status**: " st; done=1; next }
      { print }
    ' "$tf" > "$tmp" && mv "$tmp" "$tf"
  fi
}

# No-op: status edits (INDEX.md, spec) are left as uncommitted working-tree changes.
# The user commits manually when ready.
commit_status() { :; }

# ---- schedule (preview) ----------------------------------------------------
print_header() {
  echo "Feature : $FEATURE_HEADING"
  echo "Spec    : $SPEC_NAME  (${FORMAT}-file, $([ "$NEWFMT" -eq 1 ] && echo new || echo old)-format)"
  echo "Folder  : $FOLDER"
  echo "Base    : $BASE      Feature branch: feature/$SPEC_NAME"
  [ "$PARALLEL" -eq 1 ] && echo "Mode    : parallel (max $PMAX concurrent)" || echo "Mode    : sequential"
  if [ "$OVERRIDES_APPLIED" -eq 1 ]; then
    echo "Override: ${FORCE_MODEL:+--model $FORCE_MODEL }${MIN_EFFORT:+--min-effort $MIN_EFFORT }(this run only — INDEX.md not rewritten)"
  fi
  echo
  echo "Tasks:"
  local i esc rung
  for i in $(seq 0 $((COUNT - 1))); do
    # A FAILED task is about to be escalated by retry_failed_tasks — show where
    # it lands so --preview reflects what the next run will actually launch.
    esc=""
    if [ "${STATUS_CODE[$i]}" = "FAILED" ]; then
      rung="$(next_rung "${TASK_MODEL[$i]}" "${TASK_EFFORT[$i]}")"
      if [ -n "$rung" ]; then esc="  → on retry: ${rung%% *}/${rung##* }"
      else esc="  → on retry: at ceiling"; fi
    fi
    printf "  %-3s %-44s model=%-7s effort=%-7s deps=%-8s status=%s%s\n" \
      "${TASK_NUM[$i]}" "${TASK_NAME[$i]}" "${TASK_MODEL[$i]}" \
      "${TASK_EFFORT[$i]:-—}" "${TASK_DEPS[$i]:-—}" "${TASK_STATUS[$i]}" "$esc"
  done
  echo
}

# Echo dep-waves: one line per wave, each a space-separated list of task indices.
compute_dep_waves() {
  local placed=" " remaining="" i
  for i in $(seq 0 $((COUNT - 1))); do remaining="$remaining $i"; done
  while [ -n "$(echo "$remaining" | tr -d ' ')" ]; do
    local wave="" still="" ok d
    for i in $remaining; do
      ok=1
      while IFS= read -r d; do
        [ -n "$d" ] || continue
        case " $placed " in *" $d "*) ;; *) ok=0;; esac
      done < <(deps_list "${TASK_DEPS[$i]}")
      if [ "$ok" -eq 1 ]; then wave="$wave $i"; else still="$still $i"; fi
    done
    if [ -z "$(echo "$wave" | tr -d ' ')" ]; then
      echo "error: unsatisfiable dependencies among:${remaining}" >&2
      return 1
    fi
    for i in $wave; do placed="$placed${TASK_NUM[$i]} "; done
    echo "$wave"
    remaining="$still"
  done
}

# Split a dep-wave (space-separated indices) into execution sub-waves honoring the
# file-overlap gate and the PMAX concurrency cap. Echo one sub-wave per line.
split_subwaves() {
  local pending="$1" sub rest i j ok count
  while [ -n "$(echo "$pending" | tr -d ' ')" ]; do
    sub=""; rest=""; count=0
    for i in $pending; do
      if [ "$count" -ge "$PMAX" ]; then rest="$rest $i"; continue; fi
      ok=1
      for j in $sub; do files_overlap "$i" "$j" && { ok=0; break; }; done
      if [ "$ok" -eq 1 ]; then sub="$sub $i"; count=$((count + 1)); else rest="$rest $i"; fi
    done
    echo "$sub"
    pending="$rest"
  done
}

render_wave() {
  local wave_no="$1" indices="$2" line="" nums="" i
  for i in $indices; do
    line="$line${line:+, }${TASK_NUM[$i]}[${TASK_MODEL[$i]}]"
    nums="$nums${nums:+,}${TASK_NUM[$i]}"
  done
  printf "  Wave %s: %s\n" "$wave_no" "$line"
  COMPACT="$COMPACT${COMPACT:+ → }{$nums}"
}

print_schedule() {
  print_header
  if [ "$NEWFMT" -eq 0 ]; then
    echo "Schedule (old format → fully sequential, model sonnet):"
    local seq_line="" i
    for i in $(seq 0 $((COUNT - 1))); do
      printf "  Wave %s: task %s — %s [sonnet]\n" "$((i + 1))" "${TASK_NUM[$i]}" "${TASK_NAME[$i]}"
      seq_line="$seq_line${seq_line:+ → }${TASK_NUM[$i]}"
    done
    echo
    echo "Sequential: $seq_line"
    return 0
  fi

  local waves
  waves="$(compute_dep_waves)" || { echo "  error: unsatisfiable dependencies" >&2; return 1; }

  if [ "$PARALLEL" -eq 1 ]; then
    echo "Schedule (parallel: max $PMAX concurrent, file-overlap serialized):"
  else
    echo "Schedule (parallel-capable waves by deps):"
  fi

  COMPACT=""
  local wave_no=0 wline sub
  while IFS= read -r wline; do
    [ -n "$(echo "$wline" | tr -d ' ')" ] || continue
    if [ "$PARALLEL" -eq 1 ]; then
      while IFS= read -r sub; do
        [ -n "$(echo "$sub" | tr -d ' ')" ] || continue
        wave_no=$((wave_no + 1))
        render_wave "$wave_no" "$sub"
      done < <(split_subwaves "$wline")
    else
      wave_no=$((wave_no + 1))
      render_wave "$wave_no" "$wline"
    fi
  done <<EOF
$waves
EOF
  echo
  echo "Waves: $COMPACT"
}

# ---- git -------------------------------------------------------------------
git_preamble() {
  local branch="feature/$SPEC_NAME"
  echo "git: fetch"
  git -C "$ROOT" fetch --quiet || true
  if git -C "$ROOT" show-ref --verify --quiet "refs/heads/$branch"; then
    echo "git: feature branch '$branch' exists → checkout (resume)"
    git -C "$ROOT" checkout --quiet "$branch" || { echo "error: cannot checkout $branch" >&2; exit 1; }
  else
    echo "git: creating '$branch' off '$BASE'"
    git -C "$ROOT" checkout --quiet "$BASE" || { echo "error: cannot checkout base '$BASE'" >&2; exit 1; }
    git -C "$ROOT" pull --ff-only --quiet || true
    git -C "$ROOT" checkout --quiet -b "$branch" || { echo "error: cannot create $branch" >&2; exit 1; }
  fi
}

# Remove a leftover worktree + branch for task $1 (parallel resume cleanup).
remove_task_worktree() {
  local num="$1" br="task/$SPEC_NAME-$num" wt
  wt="$(git -C "$ROOT" worktree list --porcelain 2>/dev/null | awk -v b="refs/heads/$br" '
    /^worktree /{w=substr($0,10)} $1=="branch" && $2==b {print w}')"
  [ -n "$wt" ] && git -C "$ROOT" worktree remove --force "$wt" 2>/dev/null
  git -C "$ROOT" worktree prune 2>/dev/null
  git -C "$ROOT" show-ref --verify --quiet "refs/heads/$br" && git -C "$ROOT" branch -D "$br" >/dev/null 2>&1
  return 0
}

reset_in_progress() {
  local i changed=0
  for i in $(seq 0 $((COUNT - 1))); do
    if [ "${STATUS_CODE[$i]}" = "INPROGRESS" ]; then
      echo "reset: leftover IN PROGRESS task ${TASK_NUM[$i]} → TODO"
      remove_task_worktree "${TASK_NUM[$i]}"      # drop any orphaned parallel worktree/branch
      set_index_status "${TASK_NUM[$i]}" "$S_TODO"
      set_spec_status "${TASK_NUM[$i]}" "$S_TODO"
      STATUS_CODE[$i]="TODO"
      changed=1
    fi
  done
  if [ "$changed" -eq 1 ]; then
    : # status files already updated by set_index_status / set_spec_status above
  fi
}

# Raise a FAILED task one rung before it re-runs, so a retry never repeats the
# exact setting that just failed. Persisted to INDEX.md and the spec doc — unlike
# a --min-effort override this is a durable judgement about the task, and it must
# survive into the next resume.
escalate_task() {
  local i="$1" num="${TASK_NUM[$i]}" rung m e
  rung="$(next_rung "${TASK_MODEL[$i]}" "${TASK_EFFORT[$i]}")"
  if [ -z "$rung" ]; then
    echo "  escalate: task $num already at the ceiling (${TASK_MODEL[$i]}/${TASK_EFFORT[$i]:-—}) — re-running unchanged"
    return 0
  fi
  m="${rung%% *}"; e="${rung##* }"
  echo "  escalate: task $num ${TASK_MODEL[$i]}/${TASK_EFFORT[$i]:-—} → $m/$e"
  TASK_MODEL[$i]="$m"; TASK_EFFORT[$i]="$e"; TASK_THINKING[$i]="on"
  set_index_cell "$num" 4 "$m"
  set_index_cell "$num" 5 "on"
  set_index_cell "$num" 6 "$e"
  set_spec_field "$num" "Model" "$m"
  set_spec_field "$num" "Thinking" "on"
  set_spec_field "$num" "Effort" "$e"
}

# Resume policy for ❌ FAILED tasks. --retry-failed resets them all to TODO; an
# interactive terminal asks per task; a non-interactive run leaves them FAILED
# (their dependents stay BLOCKED). Edits from the prior failed run are kept.
retry_failed_tasks() {
  local i ans do_retry
  for i in $(seq 0 $((COUNT - 1))); do
    [ "${STATUS_CODE[$i]}" = "FAILED" ] || continue
    do_retry=0
    if [ "$RETRY_FAILED" -eq 1 ]; then
      do_retry=1
    elif [ -t 0 ]; then
      read -p "  Task ${TASK_NUM[$i]} (${TASK_NAME[$i]}) is FAILED — re-run it? (y/n): " ans
      [ "$ans" = "y" ] && do_retry=1
    fi
    if [ "$do_retry" -eq 1 ]; then
      escalate_task "$i"
      echo "  retry: task ${TASK_NUM[$i]} → TODO"
      set_index_status "${TASK_NUM[$i]}" "$S_TODO"
      set_spec_status "${TASK_NUM[$i]}" "$S_TODO"
      STATUS_CODE[$i]="TODO"
    else
      echo "  keep:  task ${TASK_NUM[$i]} stays FAILED (dependents blocked)"
    fi
  done
}

# ---- headless session ------------------------------------------------------
# Display-only consumer for the live stream (used as a `tee` side branch via
# process substitution). With --follow in sequential mode and a writable
# controlling terminal, it mirrors a readable view (assistant text, tool names,
# final result) into the terminal — falling back to the raw stream when `jq` is
# absent. Otherwise it silently discards. It never writes to stdout, so the
# caller's result parsing (grep on the captured stdout) is unaffected.
mirror_consume() {
  if [ "$FOLLOW" -eq 1 ] && [ "$PARALLEL" -eq 0 ] && { : >/dev/tty; } 2>/dev/null; then
    if command -v jq >/dev/null 2>&1; then
      # -R + fromjson? tolerates any non-JSON line (e.g. stray stderr) without aborting.
      jq -rR --unbuffered 'fromjson? | (
        if .type=="assistant" then
          (.message.content[]? | if .type=="text" then .text
                                 elif .type=="tool_use" then "⚙ " + .name
                                 else empty end)
        elif .type=="result" then "✅ " + .subtype
        else empty end)' 2>/dev/null >/dev/tty
    else
      cat >/dev/tty
    fi
  else
    cat >/dev/null
  fi
}

# Run the task's headless session in directory $1. Writes output to logfile; returns claude's rc.
# Output is NOT echoed to stdout — callers read the logfile for result parsing.
launch_session() {
  local dir="$1" num="$2" model="$3" effort="$4" thinking="$5"
  local logfile="$LOG_DIR/task-$num.log"
  local cmd=(claude -p --model "$model")
  # Thinking is realized purely through --effort: on + any effort-capable model →
  # pass it; off or haiku (which has no effort levels) → omit it entirely.
  if [ "$thinking" = "on" ] && [ "$model" != "haiku" ] \
     && [ -n "$effort" ] && [ "$effort" != "—" ]; then
    cmd+=(--effort "$effort")
  fi
  [ -n "$BUDGET" ] && cmd+=(--max-budget-usd "$BUDGET")
  # stream-json emits events live so `tail -f $logfile` shows real-time progress.
  # tee stdout goes to /dev/null; callers read the logfile directly — avoids the
  # $() command-substitution buffering race that plagued parallel workers.
  cmd+=(--output-format stream-json --verbose --dangerously-skip-permissions \
        "/${PREFIX}implement $SPEC_NAME --task $num --orchestrated")

  local runner=()
  if [ -n "$TIMEOUT" ]; then
    if command -v timeout >/dev/null 2>&1; then runner=(timeout "$TIMEOUT")
    elif command -v gtimeout >/dev/null 2>&1; then runner=(gtimeout "$TIMEOUT"); fi
  fi

  # `tee` writes to the log file; stdout is discarded. `>(mirror_consume)` handles
  # --follow output to the terminal. `set -o pipefail` propagates claude's exit
  # code (e.g. 124 on timeout) through the pipeline.
  if [ "${#runner[@]}" -gt 0 ]; then
    ( cd "$dir" && set -o pipefail && "${runner[@]}" "${cmd[@]}" 2>&1 | tee "$logfile" >(mirror_consume) >/dev/null )
  else
    ( cd "$dir" && set -o pipefail && "${cmd[@]}" 2>&1 | tee "$logfile" >(mirror_consume) >/dev/null )
  fi
}

# Success detection. Primary = the --output-format stream-json result event in the logfile;
# exit code alone is NOT sufficient. The TASK_RESULT: sentinel is a secondary cross-check.
# rc 124 = timeout kill.
session_succeeded() {
  local logfile="$1" rc="$2"
  [ "$rc" -eq 0 ] || return 1
  [ -f "$logfile" ] || return 1
  grep -Eq '"is_error"[[:space:]]*:[[:space:]]*false' "$logfile" || return 1
  grep -Eq '"subtype"[[:space:]]*:[[:space:]]*"success"' "$logfile" || return 1
  # Only check TASK_RESULT sentinel in actual text output (type:"text"), not in
  # thinking blocks (type:"thinking") which quote the skill instructions verbatim
  # and may contain the string "TASK_RESULT: FAILED" as part of the quoted rule.
  if command -v jq &>/dev/null; then
    jq -r 'select(.type == "assistant") | .message.content[]? | select(.type == "text") | .text' \
      "$logfile" 2>/dev/null | grep -q 'TASK_RESULT: FAILED' && return 1
  else
    grep -q 'TASK_RESULT: FAILED' "$logfile" && return 1
  fi
  return 0
}

# ---- test gate -------------------------------------------------------------
SCOPE_WARN=""

# paths.backend_src is NOT necessarily a self-contained sub-project. Two layouts
# are in the wild and both are legal:
#   monorepo — backend_src is a sub-project root carrying its own tests/ and .venv/
#              (backend/tests, backend/.venv);
#   flat     — backend_src is just the package directory (src/), while tests/ and
#              .venv/ live in the repo root.
# Derive the directory pytest runs from instead of assuming the first: the
# sub-project wins only when it actually carries tests/, else fall back to the
# repo (or worktree) root. Echoes an absolute path.
backend_test_root() {
  local dir="$1"
  if [ -n "$BACKEND_SRC" ] && [ -d "$dir/$BACKEND_SRC/tests" ]; then
    printf '%s\n' "$dir/$BACKEND_SRC"
  else
    printf '%s\n' "$dir"
  fi
}

# Same story for the frontend: the sub-project wins only when it has its own
# package.json (frontend/package.json), else the toolchain lives in the root.
# Echoes nothing when neither has one — frontend_src can point at a directory that
# is not a JS project at all (e.g. a Python UI package), and running vitest there
# would fail the gate on a project that has no vitest to run.
frontend_test_root() {
  local dir="$1"
  [ -n "$FRONTEND_SRC" ] || return 0
  if [ -f "$dir/$FRONTEND_SRC/package.json" ]; then
    printf '%s\n' "$dir/$FRONTEND_SRC"
  elif [ -f "$dir/package.json" ]; then
    printf '%s\n' "$dir"
  fi
}

# Python interpreter for a resolved test root: its own venv, else the repo root's
# venv (flat layout with the test root deeper), else whatever is on PATH. Echoes
# the interpreter ALONE — callers append '-m pytest'.
backend_python() {
  local testroot="$1" dir="$2"
  if [ -x "$testroot/.venv/bin/python" ]; then
    printf '%s\n' "$testroot/.venv/bin/python"
  elif [ -x "$dir/.venv/bin/python" ]; then
    printf '%s\n' "$dir/.venv/bin/python"
  else
    printf '%s\n' ""
  fi
}

# pytest target for the "unit scope" — integration tests need a live server and
# always fail headless, so they are never in it. tests/unit when the layout has
# that split, else the whole tree minus tests/integration. Word-split at the call
# site (may expand to two arguments).
unit_target() {
  local testroot="$1"
  if [ -d "$testroot/tests/unit" ]; then
    printf '%s\n' "tests/unit"
  elif [ -d "$testroot/tests/integration" ]; then
    printf '%s\n' "tests --ignore=tests/integration"
  else
    printf '%s\n' "tests"
  fi
}

backend_pytest() {
  local files="$1" dir="${2:-$ROOT}" targets="" f oldifs PY py_bin testroot strip=""
  testroot="$(backend_test_root "$dir")"
  # **Files**: entries are repo-root relative, so the backend_src prefix is stripped
  # only when pytest actually runs from inside backend_src.
  [ -n "$BACKEND_SRC" ] && [ "$testroot" = "$dir/$BACKEND_SRC" ] && strip="$BACKEND_SRC/"
  oldifs="$IFS"; IFS=','
  for f in $files; do
    f="$(trim "$f")"
    case "$f" in *test*.py) targets="$targets ${f#$strip}";; esac
  done
  IFS="$oldifs"
  if [ ! -d "$testroot/tests" ] && [ -z "$targets" ]; then
    echo "  test gate: no tests/ directory under $testroot — skipped"
    return 0
  fi
  py_bin="$(backend_python "$testroot" "$dir")"
  if [ -n "$py_bin" ]; then
    PY="$py_bin -m pytest"
  else
    PY="pytest"
  fi
  if [ -n "$targets" ]; then
    ( cd "$testroot" && $PY -q $targets >/dev/null 2>&1 )
  else
    # Unit scope only — see unit_target(). Matches the scope the implement skill runs.
    ( cd "$testroot" && $PY -q $(unit_target "$testroot") >/dev/null 2>&1 )
  fi
}

test_gate() {
  local files="$1" changed="$2" dir="${3:-$ROOT}" backend=0 frontend=0 rc=0
  # Stack-specific gates only run when their source root is configured. A core-only
  # project (no paths.backend_src / paths.frontend_src) has no per-task test gate.
  # A source root of '.' (repo root) has no path prefix to match on — fall back to
  # the file extension, which is what the gate is really keyed on.
  case "$BACKEND_SRC" in
    "") ;;
    .)  printf '%s\n' "$changed" | grep -q '\.py$' && backend=1 ;;
    *)  printf '%s\n' "$changed" | grep -q "^$BACKEND_SRC/" && backend=1 ;;
  esac
  case "$FRONTEND_SRC" in
    "") ;;
    .)  printf '%s\n' "$changed" | grep -qE '\.(ts|tsx|js|jsx|mjs|cjs|vue|svelte)$' && frontend=1 ;;
    *)  printf '%s\n' "$changed" | grep -q "^$FRONTEND_SRC/" && frontend=1 ;;
  esac
  if [ "$backend" -eq 0 ] && [ "$frontend" -eq 0 ]; then
    if [ -z "$BACKEND_SRC" ] && [ -z "$FRONTEND_SRC" ]; then
      echo "  test gate: no stack test config (paths.backend_src / paths.frontend_src unset) — skipped"
    else
      echo "  test gate: none (no backend/frontend changes) — skipped"
    fi
    return 0
  fi
  if [ "$backend" -eq 1 ]; then
    echo "  test gate: pytest (backend, in $(backend_test_root "$dir"))"
    backend_pytest "$files" "$dir" || rc=1
  fi
  if [ "$frontend" -eq 1 ]; then
    local fe_root; fe_root="$(frontend_test_root "$dir")"
    if [ -z "$fe_root" ]; then
      echo "  test gate: no package.json for '$FRONTEND_SRC' — frontend gate skipped"
    else
      echo "  test gate: npx vitest run (frontend, in $fe_root)"
      ( cd "$fe_root" && npx vitest run >/dev/null 2>&1 ) || rc=1
    fi
  fi
  return $rc
}

# Compare changed files vs the task's declared **Files**: (sequential = warn only).
scope_check() {
  local num="$1" declared="$2" changed="$3" path
  while IFS= read -r path; do
    [ -n "$path" ] || continue
    echo "  scope warning: task $num touched undeclared file '$path'"
    SCOPE_WARN="$SCOPE_WARN  task $num: $path"$'\n'
  done < <(undeclared_files "$declared" "$changed")
}

changed_files() {
  local dir="${1:-$ROOT}"
  git -C "$dir" status --porcelain | sed -E 's/^...//; s/^.* -> //'
}

# ---- sequential execution --------------------------------------------------
run_task() {
  local i="$1"
  local num="${TASK_NUM[$i]}" name="${TASK_NAME[$i]}" model="${TASK_MODEL[$i]}"
  local effort="${TASK_EFFORT[$i]}" thinking="${TASK_THINKING[$i]}" files="${TASK_FILES[$i]}"

  echo
  echo "▶ Task $num — $name  [model=$model effort=${effort:-—} thinking=$thinking]"
  echo "  log: $LOG_DIR/task-$num.log  (tail -f to watch)"

  set_index_status "$num" "$S_INPROGRESS"
  set_spec_status "$num" "$S_INPROGRESS"
  STATUS_CODE[$i]="INPROGRESS"

  local rc
  launch_session "$ROOT" "$num" "$model" "$effort" "$thinking"; rc=$?

  if session_succeeded "$LOG_DIR/task-$num.log" "$rc"; then
    local changed; changed="$(changed_files)"
    scope_check "$num" "$files" "$changed"      # sequential → warn only
    if test_gate "$files" "$changed"; then
      set_index_status "$num" "$S_DONE"
      set_spec_status "$num" "$S_DONE"
      STATUS_CODE[$i]="DONE"
      echo "  ✅ DONE — changes in working tree (commit manually)"
      return 0
    fi
    echo "  ❌ test gate failed"
  else
    [ "$rc" -eq 124 ] && echo "  ❌ session timed out (rc=124)" || echo "  ❌ session failed (rc=$rc)"
  fi

  # Failure path: KEEP the partial edits in the working tree. The orchestrator no
  # longer commits, so a reset --hard / clean here would throw away real, fixable
  # work. Record FAILED in the status files; the user inspects and fixes manually.
  set_index_status "$num" "$S_FAILED"
  set_spec_status "$num" "$S_FAILED"
  STATUS_CODE[$i]="FAILED"
  echo "  ↳ partial edits kept in working tree — inspect with: git status / git diff"
  return 1
}

run_loop() {
  while true; do
    local picked=-1 i
    for i in $(seq 0 $((COUNT - 1))); do
      if [ "${STATUS_CODE[$i]}" = "TODO" ] && deps_done "$i"; then picked=$i; break; fi
    done
    [ "$picked" -lt 0 ] && break
    run_task "$picked" || true
  done
}

# ---- parallel execution ----------------------------------------------------
RUN_PID=(); WT=(); RES=()

cleanup_worktrees() {
  [ -n "$WT_BASE" ] || return 0
  rm -rf "$WT_BASE" 2>/dev/null || true
  git -C "$ROOT" worktree prune 2>/dev/null || true
}

# Background worker: run the session in the worktree, scope-check, test-gate.
# Commits nothing and writes no status — only a PASS / FAIL:<reason> result file.
run_worker() {
  local i="$1" wt="$2" res="$3"
  local num="${TASK_NUM[$i]}" model="${TASK_MODEL[$i]}"
  local effort="${TASK_EFFORT[$i]}" thinking="${TASK_THINKING[$i]}" files="${TASK_FILES[$i]}"
  local rc

  launch_session "$wt" "$num" "$model" "$effort" "$thinking"; rc=$?
  if ! session_succeeded "$LOG_DIR/task-$num.log" "$rc"; then
    if [ "$rc" -eq 124 ]; then echo "FAIL: session timed out (rc=124)" > "$res"
    else echo "FAIL: session failed (rc=$rc)" > "$res"; fi
    return 0
  fi

  local changed undeclared
  changed="$(changed_files "$wt")"
  undeclared="$(undeclared_files "$files" "$changed")"
  if [ -n "$undeclared" ]; then
    echo "FAIL: scope — undeclared $(printf '%s' "$undeclared" | tr '\n' ' ')" > "$res"
    return 0
  fi

  if test_gate "$files" "$changed" "$wt" >/dev/null 2>&1; then
    echo "PASS" > "$res"
  else
    echo "FAIL: test gate" > "$res"
  fi
}

# Does ready task $1 overlap **Files**: with any currently-running task?
overlaps_running() {
  local i="$1" j
  for j in $(seq 0 $((COUNT - 1))); do
    [ -n "${RUN_PID[$j]}" ] || continue
    files_overlap "$i" "$j" && return 0
  done
  return 1
}

start_task_parallel() {
  local i="$1" num="${TASK_NUM[$i]}" name="${TASK_NAME[$i]}"
  local wt="$WT_BASE/task-$num" res="$WT_BASE/res-$num"
  echo
  echo "▶ Task $num — $name  [model=${TASK_MODEL[$i]} effort=${TASK_EFFORT[$i]:-—}]  (parallel, worktree)"
  echo "  log: $LOG_DIR/task-$num.log  (tail -f to watch)"

  set_index_status "$num" "$S_INPROGRESS"
  set_spec_status "$num" "$S_INPROGRESS"
  STATUS_CODE[$i]="INPROGRESS"
  commit_status "task $num — in progress"

  rm -f "$res"
  if ! git -C "$ROOT" worktree add -q -b "task/$SPEC_NAME-$num" "$wt" "feature/$SPEC_NAME" 2>/dev/null; then
    git -C "$ROOT" worktree add -q "$wt" "feature/$SPEC_NAME" 2>/dev/null
  fi
  WT[$i]="$wt"; RES[$i]="$res"
  run_worker "$i" "$wt" "$res" &
  RUN_PID[$i]=$!
}

# Copy a worktree's changed files into the main checkout (no commit). Mirrors the
# worktree's git-status delta: modified/added copied, deleted removed.
sync_worktree_to_root() {
  local wt="$1" f wt_changed
  wt_changed="$(changed_files "$wt")"
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    if [ -f "$wt/$f" ]; then
      mkdir -p "$ROOT/$(dirname "$f")"
      cp "$wt/$f" "$ROOT/$f"
    else
      rm -f "$ROOT/$f"
    fi
  done <<< "$wt_changed"
}

# Reap a finished worker: land its changes in the main checkout (pass AND fail —
# failed edits are kept for inspection) and write terminal status, serially.
reap_task_parallel() {
  local i="$1" num="${TASK_NUM[$i]}" name="${TASK_NAME[$i]}"
  local wt="${WT[$i]}" res="${RES[$i]}" br="task/$SPEC_NAME-$num" result reason
  if [ -f "$res" ]; then result="$(cat "$res")"; else result="FAIL: worker crashed (no result)"; fi

  case "$result" in
    PASS*)
      sync_worktree_to_root "$wt"
      set_index_status "$num" "$S_DONE"
      set_spec_status "$num" "$S_DONE"
      STATUS_CODE[$i]="DONE"
      git -C "$ROOT" worktree remove --force "$wt" 2>/dev/null
      git -C "$ROOT" branch -D "$br" >/dev/null 2>&1
      # Commit so dependent tasks' worktrees (created from the branch tip) see this
      # task's code. Without a commit here, any task with deps: $num would run in a
      # worktree blind to the files just written.
      if git -C "$ROOT" diff --quiet HEAD 2>/dev/null && git -C "$ROOT" diff --cached --quiet 2>/dev/null; then
        echo "  ✅ Task $num DONE — no file changes (nothing to commit)"
      else
        git -C "$ROOT" add -A
        git -C "$ROOT" commit -m "chore(orchestrator): task $num done — $name" --no-verify >/dev/null
        echo "  ✅ Task $num DONE — committed to feature branch"
      fi
      ;;
    *)
      reason="${result#FAIL: }"
      # Keep the failed task's partial edits: copy them into the main checkout
      # before the worktree (under WT_BASE, wiped at EXIT) is removed.
      sync_worktree_to_root "$wt"
      set_index_status "$num" "$S_FAILED"
      set_spec_status "$num" "$S_FAILED"
      STATUS_CODE[$i]="FAILED"
      git -C "$ROOT" worktree remove --force "$wt" 2>/dev/null
      git -C "$ROOT" branch -D "$br" >/dev/null 2>&1
      echo "  ❌ Task $num FAILED — $reason"
      echo "  ↳ partial edits kept in working tree — inspect with: git status / git diff"
      ;;
  esac
  RUN_PID[$i]=""; WT[$i]=""; RES[$i]=""
}

run_loop_parallel() {
  local i running=0 finished
  for i in $(seq 0 $((COUNT - 1))); do RUN_PID[$i]=""; WT[$i]=""; RES[$i]=""; done

  while true; do
    # Fill free slots with ready, non-overlapping tasks.
    while [ "$running" -lt "$PMAX" ]; do
      local pick=-1
      for i in $(seq 0 $((COUNT - 1))); do
        [ "${STATUS_CODE[$i]}" = "TODO" ] || continue
        deps_done "$i" || continue
        overlaps_running "$i" && continue
        pick=$i; break
      done
      [ "$pick" -lt 0 ] && break
      start_task_parallel "$pick"
      running=$((running + 1))
    done

    [ "$running" -eq 0 ] && break    # nothing running and nothing startable

    # Poll for any finished worker (portable: no bash 4 `wait -n`).
    finished=-1
    while [ "$finished" -lt 0 ]; do
      for i in $(seq 0 $((COUNT - 1))); do
        [ -n "${RUN_PID[$i]}" ] || continue
        if ! kill -0 "${RUN_PID[$i]}" 2>/dev/null; then finished=$i; break; fi
      done
      [ "$finished" -lt 0 ] && sleep 1
    done
    wait "${RUN_PID[$finished]}" 2>/dev/null || true
    reap_task_parallel "$finished"
    running=$((running - 1))
  done
}

# ---- Trello ----------------------------------------------------------------
# The doc that carries the feature's prose header: the overview in multi-file
# format, the single spec file otherwise. Fallback source for the card link.
feature_doc() {
  if [ "$FORMAT" = "multi" ]; then
    printf '%s' "$FOLDER_ABS/00-overview.md"
  else
    printf '%s' "$SPEC_FILE"
  fi
}

# Trello is opt-in: both trello.board and trello.prefix must be set and non-empty
# in ai-feature-builder.config.json. Absent or empty ⇒ the project does not use
# Trello and every card move below is a silent no-op.
trello_enabled() { [ -n "$TRELLO_BOARD" ] && [ -n "$TRELLO_PREFIX" ]; }

# Resolve the linked card's idShort. Three sources, first hit wins:
#   1. the INDEX heading — `### Some Feature (PREFIX-95)`, the canonical linkage
#      the implement/cleanup skills document;
#   2. the first *Trello-labelled* line of the feature's overview/spec doc, where
#      a card is far more often recorded as a markdown link
#      (`Card Trello [PREFIX-95](https://trello.com/c/…)`) — a form the
#      parenthesised heading pattern can never match, since there the
#      parentheses hold the URL, not the id;
#   3. that doc's own H1 suffix.
# Step 2 requires the line to name Trello, and prefers the `[PREFIX-<n>]` link
# form over a bare mention: a free scan of the whole body would happily read a
# release string (`PREFIX-2024`) or a *related* card cited in passing as this
# feature's card, and then move the wrong one. No card ⇒ echoes nothing, and
# every caller no-ops.
trello_card_no() {
  local esc re doc line tok
  # Also guards the pattern: an empty prefix would degrade `PREFIX-<n>` to a bare
  # `-<n>`, which matches far too much.
  trello_enabled || return 0
  esc="$(printf '%s' "$TRELLO_PREFIX" | sed 's/[][\.^$*+?(){}|]/\\&/g')"
  re="$esc-[0-9]+"
  tok="$(printf '%s' "$FEATURE_HEADING" | grep -oiE "\($re\)" | head -1)"
  if [ -z "$tok" ]; then
    doc="$(feature_doc)"
    if [ -n "$doc" ] && [ -f "$doc" ]; then
      line="$(grep -iE -m1 "trello.*$re" "$doc")"
      if [ -n "$line" ]; then
        tok="$(printf '%s' "$line" | grep -oiE "\[$re\]" | head -1)"
        [ -n "$tok" ] || tok="$(printf '%s' "$line" | grep -oiE "$re" | head -1)"
      fi
      [ -n "$tok" ] || tok="$(grep -m1 '^# ' "$doc" | grep -oiE "\($re\)" | head -1)"
    fi
  fi
  # Last numeric run of the token — a prefix that itself ends in digits
  # (`ab1-16`) must not shadow the card number.
  printf '%s' "$(printf '%s' "$tok" | grep -oE '[0-9]+' | tail -1)"
}

# Run one best-effort card move through a headless haiku session and report what
# actually happened. `claude -p` exits 0 whenever the *session* completed, so the
# exit code says nothing about the move — the prompt asks for a single
# 'OK'/'SKIP:<reason>' token and THAT is what decides the reported outcome
# (checking the exit code alone reports "done" even when no card was touched).
# Never affects the run's result.
trello_move_card() {
  local prompt="$1" out last
  out="$(claude -p --model haiku --dangerously-skip-permissions "$prompt" 2>&1)" || true
  last="$(printf '%s\n' "$out" | tr -d '\r' | grep -v '^[[:space:]]*$' | tail -1)"
  case "$last" in
    OK*) echo "done";;
    "")  echo "skipped (no response)";;
    *)   echo "skipped: $(printf '%s' "$last" | cut -c1-100)";;
  esac
}

trello_move_to_in_progress() {
  local card_no doc
  trello_enabled || return 0
  card_no="$(trello_card_no)"
  if [ -z "$card_no" ]; then
    doc="$(feature_doc)"; [ -n "$doc" ] || doc="the overview/spec doc"
    echo "Trello: no linked card — no '$TRELLO_PREFIX-<n>' in the INDEX heading or in $doc."
    return 0
  fi
  printf 'Trello: moving %s-%s → In Progress… ' "$TRELLO_PREFIX" "$card_no"
  trello_move_card \
    "Move Trello card idShort=$card_no to the 'In Progress' list on the $TRELLO_BOARD board. Steps: 1) mcp__trello__get_lists to find the In Progress list id. 2) Search for the card by scanning mcp__trello__get_cards_by_list_id across the board's lists (try To Do and Backlog first, then the rest) until found by idShort=$card_no. 3) If already In Progress: skip. 4) Otherwise mcp__trello__move_card. Best effort — output only 'OK' or 'SKIP:<reason>'."
}

# The orchestrated counterpart of the implement skill's Step 8b — same delegation
# as the INDEX block move: headless sessions perform no external mutations, so
# closing the card is the orchestrator's job. Gated by the caller, best effort
# throughout: a missing card, an unavailable MCP server or a failed call never
# affects the run's outcome.
trello_move_to_done() {
  local card_no
  trello_enabled || return 0
  card_no="$(trello_card_no)"
  # Silent when there is no card: the start-of-run move already said so.
  [ -n "$card_no" ] || return 0
  printf 'Trello: moving %s-%s → Done… ' "$TRELLO_PREFIX" "$card_no"
  trello_move_card \
    "Move Trello card idShort=$card_no to the Done list on the $TRELLO_BOARD board. Steps: 1) mcp__trello__get_lists and pick the list whose name starts with 'Done' (case-insensitive, e.g. 'Done 🎉'). 2) Search for the card by scanning mcp__trello__get_cards_by_list_id across the board's lists (try In Progress first, then the rest) until found by idShort=$card_no. 3) If already in the Done list: skip. 4) Otherwise mcp__trello__move_card. Best effort — output only 'OK' or 'SKIP:<reason>'."
}

# ---- final test stage ------------------------------------------------------
# Runs ONCE after the run loop, when ≥1 task reached DONE. Executes the full
# backend suite (unit + integration) against a live server — reusing one if it
# is already up, otherwise spinning one up on verify.port (default 8000) and
# tearing it down after. The boot command comes from verify.server_cmd (default:
# 'python run.py', preferring the backend's .venv interpreter); the suite itself
# is pytest-shaped (tests/ + tests/unit with junit XML). Projects with a
# different stack skip this stage by leaving paths.backend_src unset.
# Failures are written to a triage artifact (test-failures.md); they
# NEVER mutate task statuses and NEVER touch git. Skipped on a fully no-op run.
FINAL_ARTIFACT=""

final_test_stage() {
  # Gate: at least one task DONE. run_loop already drained every dep-runnable
  # TODO, so "no runnable TODO remaining" is guaranteed here — just count DONE.
  local i done_count=0
  for i in $(seq 0 $((COUNT - 1))); do
    [ "${STATUS_CODE[$i]}" = "DONE" ] && done_count=$((done_count + 1))
  done
  if [ "$done_count" -eq 0 ]; then
    echo
    echo "Final test stage: skipped (no task reached DONE — nothing to verify)."
    return 0
  fi

  echo
  echo "===== Final test stage ====="

  # The live-server final suite is stack-specific: it needs a configured backend
  # source root. A core-only project (no paths.backend_src) has no such stage.
  if [ -z "$BACKEND_SRC" ]; then
    echo "  no backend source configured (paths.backend_src unset) — skipping final test stage"
    return 0
  fi

  if [ ! -d "$ROOT/$BACKEND_SRC" ]; then
    echo "  no backend source directory ($BACKEND_SRC) — skipping final test stage"
    return 0
  fi

  # Same layout resolution as the per-task gate: backend_src is the sub-project root
  # only when it carries its own tests/, otherwise the repo root is (so pytest, the
  # venv and the server boot command all resolve where the project actually lives).
  local svc_dir; svc_dir="$(backend_test_root "$ROOT")"
  if [ ! -d "$svc_dir/tests" ]; then
    echo "  no tests/ directory under $svc_dir — skipping final test stage"
    return 0
  fi

  # Interpreter: prefer the venv python, fall back to PATH python. NOTE: this is
  # the interpreter ALONE — unlike backend_pytest's $PY which bakes in '-m pytest'.
  local py_bin
  py_bin="$(backend_python "$svc_dir" "$ROOT")"
  [ -n "$py_bin" ] || py_bin="python"

  # Probe for an already-running server. started=0 → reuse (never killed).
  local health_url="http://localhost:${VERIFY_PORT}${API_PREFIX}/health"
  local started=0 srv_pid="" up=0
  if command -v curl >/dev/null 2>&1; then
    if curl -fsS --max-time 2 "$health_url" >/dev/null 2>&1; then
      up=1
      echo "  server: reusing existing instance on :$VERIFY_PORT (will not be torn down)"
    fi
  else
    echo "  warning: curl not found — cannot probe/boot a live server"
  fi

  # No server up → try to launch one (exec so $! is the server PID, not a wrapper).
  # Boot command: verify.server_cmd when configured, else '<python> run.py'.
  if [ "$up" -eq 0 ] && command -v curl >/dev/null 2>&1; then
    if [ -n "${VERIFY_SERVER_CMD:-}" ]; then
      echo "  server: none on :$VERIFY_PORT — launching '$VERIFY_SERVER_CMD'…"
      ( cd "$svc_dir" && exec sh -c "$VERIFY_SERVER_CMD" ) >"$LOG_DIR/final-server.log" 2>&1 &
    else
      echo "  server: none on :$VERIFY_PORT — launching 'python run.py'…"
      ( cd "$svc_dir" && exec "$py_bin" run.py ) >"$LOG_DIR/final-server.log" 2>&1 &
    fi
    srv_pid=$!
    started=1
    # Poll health up to 30s.
    local waited=0
    while [ "$waited" -lt 30 ]; do
      if curl -fsS --max-time 2 "$health_url" >/dev/null 2>&1; then
        up=1; break
      fi
      # Bail early if the process died.
      kill -0 "$srv_pid" 2>/dev/null || { echo "  server: process exited during boot (see $LOG_DIR/final-server.log)"; break; }
      sleep 1; waited=$((waited + 1))
    done
    [ "$up" -eq 1 ] && echo "  server: up after ${waited}s (pid $srv_pid)" || echo "  server: did not become healthy within 30s"
  fi

  # Run the suite. Server up → full suite; otherwise unit-only.
  # NOTE: pytest exits non-zero when tests fail — the junit XML is the source of
  # truth, so we deliberately ignore pytest's rc and always proceed to the writer.
  # NOTE: no .xml suffix — BSD mktemp does not expand X's when the template has a
  # trailing extension, which would yield a non-unique literal filename.
  local tmpxml; tmpxml="$(mktemp "${TMPDIR:-/tmp}/run-spec-junit-${SPEC_NAME}.XXXXXX")"
  if [ "$up" -eq 1 ]; then
    echo "  running full suite: pytest tests"
    ( cd "$svc_dir" && "$py_bin" -m pytest tests -q --junitxml="$tmpxml" >/dev/null 2>&1 ) || true
  else
    # Could not start a server → unit suite only. The unit XML contains no
    # tests/integration cases, so the writer's no-live-env tagging is moot here —
    # we intentionally do NOT pass the flag (it would tag nothing). Integration
    # coverage is simply absent this run, by design (see spec Architecture Notes).
    local ut; ut="$(unit_target "$svc_dir")"
    echo "  running unit suite only: pytest $ut  (no live server)"
    ( cd "$svc_dir" && "$py_bin" -m pytest $ut -q --junitxml="$tmpxml" >/dev/null 2>&1 ) || true
  fi

  # Convert junit XML → triage artifact (written on failures, removed when green).
  local artifact="$FOLDER_ABS/test-failures.md"
  if [ -f "$tmpxml" ]; then
    "$py_bin" "$SCRIPT_DIR/junit-to-md.py" "$tmpxml" "$artifact" || \
      echo "  warning: junit-to-md.py failed — artifact not updated"
    rm -f "$tmpxml"
  else
    echo "  warning: no junit XML produced — skipping artifact generation"
  fi
  [ -f "$artifact" ] && FINAL_ARTIFACT="$artifact"

  # Teardown: only a server WE started, and only if still alive. Never kill a
  # pre-existing (reused) server.
  if [ "$started" -eq 1 ] && [ -n "$srv_pid" ] && kill -0 "$srv_pid" 2>/dev/null; then
    echo "  server: tearing down launched instance (pid $srv_pid)"
    kill "$srv_pid" 2>/dev/null || true
  fi

  if [ -n "$FINAL_ARTIFACT" ]; then
    echo "  result: failures recorded → $FINAL_ARTIFACT"
  else
    echo "  result: full suite green — no test-failures.md"
  fi
}

# ---- feature completion -----------------------------------------------------
# The implement skill's Steps 8b/8c (Trello Done + INDEX block move) both skip
# under --orchestrated and delegate here: a headless session has no global view
# of the feature and, in --parallel, several of them would rewrite INDEX.md at
# once. The orchestrator runs after the loop, serially, with STATUS_CODE holding
# every task — so it owns both closing actions, behind one shared gate.

# True when no task is left to do: every row DONE or NOOP (a '—' / skipped row).
feature_complete() {
  local i
  for i in $(seq 0 $((COUNT - 1))); do
    case "${STATUS_CODE[$i]}" in
      DONE|NOOP) ;;
      *) return 1;;
    esac
  done
  return 0
}

# Structural move of the feature's INDEX.md block from ## Active to ## Completed
# — nothing inside the block is edited. Caller gates; this only guards against
# moving a block that already sits under ## Completed (makes a re-run a no-op).
move_completed_block() {
  local tmp blkf headf tailf
  tmp="$(mktemp)"; blkf="$(mktemp)"; headf="$(mktemp)"; tailf="$(mktemp)"

  # One pass: everything but the block -> $tmp, the block itself -> $blkf.
  # A block ends at whichever comes first: the next '## '/'### ' heading (the
  # delimiter extract_block() uses), or a '---' rule. Both terminators stay in
  # the main stream — a '---' is a section separator belonging to the section,
  # not a block terminator to be carried along. Some INDEX dialects have no
  # '---' at all, so a block delimited *only* by '---' would run to EOF and drag
  # every following feature with it. Trailing blank lines go with the block so
  # the cut leaves no double gap. Capturing is suppressed when the heading
  # already sits under '## Completed' (makes a re-run a no-op).
  awk -v h="### $FEATURE_HEADING" -v blk="$blkf" '
    cap && (/^#{2,3} / || /^---[[:space:]]*$/) { cap = 0 }
    /^## / { sect = $0 }
    $0 == h && sect !~ /^## Completed[[:space:]]*$/ && !seen { seen = 1; cap = 1; print > blk; next }
    cap { print > blk; next }
    { print }
  ' "$INDEX" > "$tmp"

  if [ ! -s "$blkf" ]; then rm -f "$tmp" "$blkf" "$headf" "$tailf"; return 0; fi

  # Split the remainder at the end of the '## Completed' section: $headf runs
  # through that section, $tailf holds any '## ' section below it (the template
  # keeps Completed last, but a hand-written INDEX may not). Appending the block
  # to $headf therefore lands it at the bottom of Completed, not merely at EOF.
  if grep -q '^## Completed[[:space:]]*$' "$tmp"; then
    awk -v headf="$headf" -v tailf="$tailf" '
      /^## / && seenc && $0 !~ /^## Completed[[:space:]]*$/ { intail = 1 }
      /^## Completed[[:space:]]*$/ { seenc = 1 }
      { print > (intail ? tailf : headf) }
    ' "$tmp"
  else
    cat "$tmp" > "$headf"
    printf '\n## Completed\n' >> "$headf"
    : > "$tailf"
  fi

  # A '---' closing the section (dialects that end the file with one) has to sit
  # below the appended block, not above it: pop it off $headf and re-emit last.
  local rule=""
  if [ "$(strip_trailing_blanks "$headf" | tail -n 1)" = "---" ]; then
    rule="---"
    strip_trailing_blanks "$headf" | sed '$d' > "$headf.tmp" && mv "$headf.tmp" "$headf"
  fi

  {
    strip_trailing_blanks "$headf"
    printf '\n'
    strip_trailing_blanks "$blkf"
    if [ -n "$rule" ]; then printf '\n%s\n' "$rule"; fi
    if [ -s "$tailf" ]; then printf '\n'; cat "$tailf"; fi
  } > "$tmp.out" && mv "$tmp.out" "$INDEX"
  rm -f "$tmp" "$blkf" "$headf" "$tailf"

  echo
  echo "INDEX: '$FEATURE_HEADING' complete — block moved to ## Completed."
}

# ---- report ----------------------------------------------------------------
report() {
  echo
  echo "===== Run report ====="
  local done="" failed="" blocked="" i
  for i in $(seq 0 $((COUNT - 1))); do
    case "${STATUS_CODE[$i]}" in
      DONE)              done="$done ${TASK_NUM[$i]}";;
      FAILED|INPROGRESS) failed="$failed ${TASK_NUM[$i]}";;
      TODO)              blocked="$blocked ${TASK_NUM[$i]}";;
    esac
  done
  echo "DONE   :${done:- —}"
  echo "FAILED :${failed:- —}"
  echo "BLOCKED:${blocked:- —}   (deps not satisfied / blocked by a failure)"
  [ -n "$FINAL_ARTIFACT" ] && echo "Test failures: $FINAL_ARTIFACT  (triage only — task statuses untouched)"
  if [ -n "$SCOPE_WARN" ]; then
    echo
    echo "Scope warnings (undeclared files — fix the task's **Files**:):"
    printf '%s' "$SCOPE_WARN"
  fi
  local leftover
  leftover="$(git -C "$ROOT" branch --list "task/$SPEC_NAME-*" 2>/dev/null | sed 's/^[* ]*//' | tr '\n' ' ')"
  if [ -n "$(echo "$leftover" | tr -d ' ')" ]; then
    echo
    echo "Unmerged task branches (manual merge needed): $leftover"
  fi
}

# ---- main ------------------------------------------------------------------
[ "$HAS_PARAMS" -eq 0 ] && prompt_parameters

if [ "$PREVIEW" -eq 1 ]; then
  print_schedule
  exit 0
fi

print_header
mkdir -p "$LOG_DIR"
echo "Logs    : $LOG_DIR/task-<N>.log"
echo "          watch live → tail -f \"$LOG_DIR\"/task-*.log"
[ "$FOLLOW" -eq 1 ] && [ "$PARALLEL" -eq 0 ] && echo "          --follow: live stream mirrored into THIS terminal"
[ "$FOLLOW" -eq 1 ] && [ "$PARALLEL" -eq 1 ] && echo "          note: --follow ignored in parallel mode (use tail -f)"
echo
git_preamble
reset_in_progress
retry_failed_tasks
trello_move_to_in_progress
if [ "$PARALLEL" -eq 1 ]; then
  # Guard: untracked or unstaged spec files are invisible in worktrees (they are git
  # snapshots of the committed tip). Abort early with a clear message rather than
  # letting every task fail with a cryptic "feature not found" error.
  _spec_dirty="$(git -C "$ROOT" status --porcelain "$FOLDER_ABS" 2>/dev/null | grep -v '^$' | head -3)"
  if [ -n "$_spec_dirty" ]; then
    echo "error: spec folder '$FOLDER' has uncommitted changes — commit before --parallel:" >&2
    printf '  %s\n' "$_spec_dirty" >&2
    exit 1
  fi
  unset _spec_dirty
  WT_BASE="$(mktemp -d "${TMPDIR:-/tmp}/run-spec-${SPEC_NAME}.XXXXXX")"
  trap cleanup_worktrees EXIT
  run_loop_parallel
else
  run_loop
fi
# Full-suite verification once the loop is done. In parallel mode this runs in
# the main checkout ($ROOT/$BACKEND_SRC) after all worktrees are reaped, so no
# leftover process blocks the server boot.
final_test_stage
# Close the feature out — INDEX block move + Trello card — only when nothing is
# left to do AND the final suite came back green. A recorded test failure keeps
# the feature under ## Active and the card where it is, so the triage artifact
# is not silently buried behind a "completed" label.
if feature_complete; then
  if [ -n "$FINAL_ARTIFACT" ]; then
    echo
    echo "Feature complete but the final suite recorded failures — left under ## Active (Trello card untouched)."
  else
    move_completed_block
    trello_move_to_done
  fi
fi
report
