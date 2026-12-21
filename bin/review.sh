#!/usr/bin/env bash
# Run the milestone reviewers at the same time, read-only, on a pinned checkout, and print ONE
# line per reviewer. The lead then reads only <build>/reviews/<milestone>-<reviewer>.md.
#
#   review.sh <milestone> <review-checkout> <build-dir> [codex] [cursor] [carbon] [fable]
#
#   review.sh m1 ~/code/myrepo-review-m1 ~/.claude/plans/x-build
#   review.sh m1 ~/code/myrepo-review-m1 ~/.claude/plans/x-build fable cursor carbon   (Codex is out)
#
# The brief must already be at <build>/reviews/<milestone>-brief.md. With no reviewer named,
# codex, cursor and carbon run. fable runs only when named: it is Codex's seat when Codex is rate
# limited or out (owner, 2026-11-24), and is skipped (NOCLAUDE) when Claude is excluded for
# model-related research and work. A reviewer that cannot run is reported, never replaced by
# another model.
#
# Read-only, per reviewer:
#   codex   sandbox read-only; Codex itself writes only the -o file.
#   cursor  plan mode. Cursor's CLI is the Grok CLI since 2026-12-05, which refuses an --add-dir
#           folder it does not trust, and whose headless runs cannot approve a shell command or a
#           read outside the workspace: a review asked for one and ended with no report
#           (2026-12-10). So the brief, and each file of the build folder it names (never a
#           reviewer's report), is copied into <checkout>/.build-review/, which ignores itself in
#           git, and the Grok CLI runs with its shell, subagent and web tools removed. If the
#           repository tracks .build-review, Cursor is not run, and its line says why.
#   fable   claude -p on Fable 5.2 in plan mode with only the Read, Grep and Glob tools.
#   carbon  agy on Gemini 4 Carbon (Argon is no longer used: owner, 2026-11-10), with --sandbox.
#           A PreToolUse guard refuses every write, web, MCP, subagent and shell tool (agy's
#           headless mode ends the run with no output when a shell command needs a permission,
#           and --dangerously-skip-permissions is refused by Claude Code's auto mode). The guard
#           itself sits in a temp folder; agy reads hooks only from <checkout>/.agents/hooks.json,
#           so that one file is written into the checkout, and only when the repository does not
#           track it. If it does, the guard is not installed and the carbon line says so. Carbon
#           reads with its own file tools, and the guard logs each tool call to
#           <build>/logs/<m>-carbon-guard.log. The checkout is a throwaway, and any file changed
#           anyway is reported on its line.
#
# The reports reach <build>/reviews/ only when every reviewer has finished, so no reviewer can read
# another's while it works; the lines are printed then.
#
# Exit: 0 when at least one reviewer wrote a review, 1 when none did, 2 on bad usage.

set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=roster.sh
. "$HERE/roster.sh"
# shellcheck source=deadline.sh
. "$HERE/deadline.sh"  # run_deadline: stops the whole process tree at the deadline
TIMEOUT="${REVIEW_TIMEOUT:-2700}"
# Carbon high is slow: a run stopped at 45 minutes lost its whole review; one given 90 finished
# (2026-11-10). Its brief still asks for the report by minute 35; the rest is margin.
CARBON_TIMEOUT="${CARBON_REVIEW_TIMEOUT:-5400}"
timeout_of() { if [ "$1" = carbon ]; then echo "$CARBON_TIMEOUT"; else echo "$TIMEOUT"; fi; }

if [ "$#" -lt 3 ]; then
  echo "usage: review.sh <milestone> <review-checkout> <build-dir> [codex] [cursor] [carbon] [fable]" >&2
  exit 2
fi
M="$1"; CO="$2"; BUILD="$3"; shift 3
REVIEWERS="${*:-codex cursor carbon}"
REVIEWERS="$(printf '%s\n' $REVIEWERS | awk '!seen[$0]++' | tr '\n' ' ')"   # a name given twice runs once
BRIEF="$BUILD/reviews/$M-brief.md"
[ -f "$BRIEF" ] || { echo "$M NOBRIEF $BRIEF does not exist" >&2; exit 2; }
git_safe_dir "$CO"   # a checkout on a drive without file owners (exFAT) needs safe.directory
git -C "$CO" rev-parse --git-dir >/dev/null 2>&1 || { echo "$M NOCHECKOUT $CO is not a git checkout" >&2; exit 2; }
mkdir -p "$BUILD/logs" "$BUILD/reviews"

# runner_path (from roster.sh) converts paths to absolute form (C:/... on Windows).
CO_W="$(runner_path "$CO")"; BUILD_W="$(runner_path "$BUILD")"; BRIEF_W="$(runner_path "$BRIEF")"
ASK="Read ${BRIEF_W} and follow it exactly. Reply with the review report only."

# Each report is written outside the build folder while the reviewers run, and moved into
# <build>/reviews/ only when all of them have finished: codex, carbon and fable can read the build
# folder, and a slow reviewer must not find a fast one's report there.
OUT="$(mktemp -d)"

run_codex() {
  run_deadline "$TIMEOUT" codex exec - -s read-only -m "$CODEX_REVIEW_MODEL" \
    -c "model_reasoning_effort=\"$CODEX_REVIEW_EFFORT\"" -C "$CO_W" \
    -o "$(runner_path "$OUT/$M-codex.md")" < "$BRIEF" > "$BUILD/logs/$M-codex.log" 2>&1
}

CURSOR_ASK="Read .build-review/$M-brief.md and follow it exactly. Each file it names under ${BUILD_W} is copied, with the same name, into the .build-review folder of your workspace: read that copy. Use only your file reading, listing and search tools, and run no shell command. Reply with the review report only."
CURSOR_SKIP=""
setup_cursor_packet() {  # copies the brief, and the files it names, into the checkout
  if git -C "$CO" ls-files --error-unmatch -- .build-review >/dev/null 2>&1; then
    CURSOR_SKIP=" the checkout tracks .build-review, so Cursor's copy of the packet has nowhere to go"; return
  fi
  local p="$CO/.build-review" f name
  rm -rf -- "$p"; mkdir -p "$p" && printf '*\n' > "$p/.gitignore" && cp "$BRIEF" "$p/"
  # Only files the brief names, and never a reviewer's report: the reviews stay independent.
  for f in "$BUILD/plan.md" "$BUILD/status.md" "$BUILD/reviews/"*; do
    [ -f "$f" ] && [ "$f" != "$BRIEF" ] || continue
    name="$(basename "$f")"
    case "$name" in *-codex.md|*-cursor.md|*-carbon.md|*-fable.md) continue ;; esac
    grep -qF -- "$name" "$BRIEF" && cp "$f" "$p/"
  done
}

run_cursor() {
  local mode=(--mode plan)
  if [ "${_CURSOR_FLAVOR:-}" = grok ]; then
    mode=(--permission-mode plan --disallowed-tools "run_terminal_cmd,task,web_search,web_fetch")
  fi
  run_deadline "$TIMEOUT" "$CURSOR" -p "${mode[@]}" --model "$CURSOR_REVIEW_MODEL" --trust --workspace "$CO_W" \
    --output-format text "$CURSOR_ASK" </dev/null \
    > "$OUT/$M-cursor.md" 2> "$BUILD/logs/$M-cursor.log"
}

run_fable() {
  (cd "$CO" && run_deadline "$TIMEOUT" claude -p "$ASK" --model "$FABLE_REVIEW_MODEL" --effort "$FABLE_REVIEW_EFFORT" \
    --permission-mode plan --tools "Read,Grep,Glob" --add-dir "$BUILD_W" </dev/null) \
    > "$OUT/$M-fable.md" 2> "$BUILD/logs/$M-fable.log"
}

# Carbon's guard is set up before any reviewer starts, and nothing the repository tracks is
# written: the guard goes in a temp folder, and hooks.json goes into the checkout only when the
# repository does not track it. CARBON_NOTE is added to the carbon line. HOOKS_MADE marks the one
# file this script wrote into the checkout, the only file the changed-files check leaves out.
CARBON_NOTE=""; HOOKS_MADE=""; GUARD_DIR=""; GUARD_LOG_TMP=""
move_reports() {  # every report written so far goes to <build>/reviews/
  local f
  for f in "$OUT"/*.md; do [ -f "$f" ] && mv -f "$f" "$BUILD/reviews/"; done
}
cleanup() {
  if [ -n "$GUARD_LOG_TMP" ] && [ -s "$GUARD_LOG_TMP" ]; then
    cp "$GUARD_LOG_TMP" "$BUILD/logs/$M-carbon-guard.log"
  fi
  if [ -n "$GUARD_DIR" ]; then rm -rf "$GUARD_DIR"; fi
  move_reports; rm -rf "$OUT"
}
trap cleanup EXIT

setup_carbon_guard() {
  if git -C "$CO" ls-files --error-unmatch -- .agents/hooks.json >/dev/null 2>&1; then
    CARBON_NOTE=" WARNING guard not installed: the checkout tracks .agents/hooks.json, so carbon ran with --sandbox only"
    return
  fi
  GUARD_DIR="$(mktemp -d)"
  cp "$HERE/agy-readonly-guard.mjs" "$GUARD_DIR/guard.mjs"
  # agy hands the hook command to Windows with its quotes intact, so the paths in it can have no
  # quotes and no spaces. The same rule is kept on macOS and Linux. There, the short-name fallback
  # (cygpath -d) does not exist, but temp folders have no spaces.
  local gpath glog
  gpath="$(runner_path "$GUARD_DIR/guard.mjs")"
  case "$gpath" in *" "*) gpath="$(cygpath -d "$GUARD_DIR/guard.mjs" 2>/dev/null | tr '\\' '/')" ;; esac
  case "$gpath" in ""|*" "*)
    CARBON_NOTE=" WARNING guard not installed: its temp path has spaces, so carbon ran with --sandbox only"
    return ;;
  esac
  glog="$(runner_path "$BUILD/logs/$M-carbon-guard.log")"
  case "$glog" in *" "*) GUARD_LOG_TMP="$GUARD_DIR/guard.log"; glog="$(runner_path "$GUARD_LOG_TMP")" ;; esac
  mkdir -p "$CO/.agents"
  printf '{\n  "read-only-guard": {\n    "PreToolUse": [\n      {"matcher": "*", "hooks": [{"type": "command", "command": "node %s %s", "timeout": 10}]}\n    ]\n  }\n}\n' \
    "$gpath" "$glog" > "$CO/.agents/hooks.json" && HOOKS_MADE=yes
}

carbon_once() {
  # agy's own --print-timeout is two minutes past the outer deadline, so the deadline is what stops
  # a slow run and its line says TIMEOUT, not FAIL rc=1.
  (cd "$CO" && run_deadline "$CARBON_TIMEOUT" "$AGY" -p "$ASK Shell commands are switched off for this review: use your file reading, listing and search tools." \
    --model "$CARBON_REVIEW_MODEL" --sandbox --add-dir "$BUILD_W" --print-timeout "$((CARBON_TIMEOUT + 120))s" \
    --output-format text </dev/null) > "$OUT/$M-carbon.md" 2> "$BUILD/logs/$M-carbon.log"
}
run_carbon() {
  carbon_once; local rc=$?
  # agy now and then refuses a model it lists ("is not recognized as a known model", 2026-12-07);
  # one more try a little later has worked.
  if [ "$rc" -ne 0 ] && grep -q "is not recognized as a known model" "$BUILD/logs/$M-carbon.log" "$OUT/$M-carbon.md" 2>/dev/null; then
    cp "$BUILD/logs/$M-carbon.log" "$BUILD/logs/$M-carbon-try1.log"; sleep 20; carbon_once; rc=$?
  fi
  return "$rc"
}

# "unauthorized" and "not authenticated" also turn up in a review of web code, so they count only
# as a rate limit, as before; LOGGEDOUT needs a runner's own sign-in words.
is_limited() {
  tail -c 4000 "$1" 2>/dev/null | grep -qiE "rate.?limit|usage limit|session limit|hit your( [[:alnum:]-]+)? limit|resource[_ -]?exhausted|too many requests|\b429\b|at capacity|overloaded|out of credits|credits? balance is too low|monthly cycle ends|unauthori[sz]ed|not authenticated"
}
is_logged_out() {
  tail -c 4000 "$1" 2>/dev/null | grep -qiE "not logged in|log ?in required|login required|please (log|sign) ?in|sign ?in (is )?required|(codex|cursor-agent|agy|claude|grok) (auth )?login"
}

AVOID_CLAUDE=""
if build_avoids_claude "$BUILD" || brief_avoids_claude "$BRIEF"; then AVOID_CLAUDE=yes; fi
if [ -z "$AVOID_CLAUDE" ] || ! is_claude_model "$CARBON_REVIEW_MODEL"; then
  case " $REVIEWERS " in *" carbon "*) setup_carbon_guard ;; esac
fi
if [ -z "$AVOID_CLAUDE" ] || ! is_claude_model "$CURSOR_REVIEW_MODEL"; then
  case " $REVIEWERS " in *" cursor "*) cursor_is_grok; setup_cursor_packet ;; esac
fi

model_of() { case "$1" in codex) echo "$CODEX_REVIEW_MODEL";; cursor) echo "$CURSOR_REVIEW_MODEL";; carbon) echo "$CARBON_REVIEW_MODEL";; fable) echo "$FABLE_REVIEW_MODEL";; esac; }

# Each reviewer's pid, start, exit code and end go in PID_<reviewer> and so on: the bash that macOS
# ships (3.2) has no associative arrays.
STARTED=""
for r in $REVIEWERS; do
  case "$r" in codex|cursor|carbon|fable) ;; *) echo "$M $r UNKNOWN reviewer (want codex, cursor, carbon or fable)" >&2; continue ;; esac
  if [ -n "$AVOID_CLAUDE" ] && { [ "$r" = fable ] || is_claude_model "$(model_of "$r")"; }; then
    echo "$M $r:$(model_of "$r") NOCLAUDE NOT RUN: Claude models are excluded for model-related research and work"; continue
  fi
  if [ "$r" = cursor ] && [ -n "$CURSOR_SKIP" ]; then
    echo "$M cursor:$(model_of cursor) NOT RUN:$CURSOR_SKIP"; continue
  fi
  rm -f "$BUILD/reviews/$M-$r.md"
  printf -v "START_$r" '%s' "$(date +%s)"
  # Each reviewer notes when it ended: they are collected in a fixed order, not as they finish.
  ( "run_$r"; rc=$?; date +%s > "$OUT/.$r.end"; exit "$rc" ) & printf -v "PID_$r" '%s' "$!"
  STARTED="$STARTED $r"
done
for r in $STARTED; do
  pid_var="PID_$r"
  wait "${!pid_var}"; printf -v "RC_$r" '%s' "$?"
  printf -v "END_$r" '%s' "$(cat "$OUT/.$r.end" 2>/dev/null || date +%s)"
done
move_reports

any=0
for r in $STARTED; do
  start_var="START_$r"; end_var="END_$r"; rc_var="RC_$r"; rc="${!rc_var}"
  e=$(( ${!end_var} - ${!start_var} )); dur=$(printf '%02d:%02d:%02d' $((e/3600)) $((e%3600/60)) $((e%60)))
  out="$BUILD/reviews/$M-$r.md"; log="$BUILD/logs/$M-$r.log"
  bytes=$(wc -c < "$out" 2>/dev/null || echo 0); bytes=$(echo "$bytes" | tr -d ' ')
  note=""
  if [ "$r" = carbon ]; then
    # Every change counts, tracked .agents/ files included; only the hooks.json this script wrote
    # is left out.
    changed=$(git -C "$CO" status --porcelain --untracked-files=all 2>/dev/null \
      | { if [ -n "$HOOKS_MADE" ]; then grep -vxF '?? .agents/hooks.json'; else cat; fi; } | wc -l | tr -d ' ')
    [ "$changed" != 0 ] && note=" WARNING carbon changed $changed file(s) in the review checkout"
    note="$note$CARBON_NOTE"
  fi
  if [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ]; then
    echo "$M $r:$(model_of "$r") TIMEOUT $(timeout_of "$r")s $dur log=$log$note"
  elif [ "$rc" -eq 0 ] && grep -qiE '^[[:space:]*#]*verdict' "$out" 2>/dev/null; then
    # A finished review has a verdict line, whatever its length: a clean one ("VERDICT: READY /
    # BIG: none / SMALL: none") is about 50 bytes, and a long refusal with no verdict is not one.
    echo "$M $r:$(model_of "$r") DONE $dur ${bytes} bytes file=$out$note"; any=1
  elif is_logged_out "$log" || is_logged_out "$out"; then
    echo "$M $r:$(model_of "$r") LOGGEDOUT the owner signs it in $dur log=$log$note"
  elif is_limited "$log" || is_limited "$out"; then
    echo "$M $r:$(model_of "$r") RATELIMITED $dur log=$log$note"
  elif [ "$rc" -ne 0 ]; then
    echo "$M $r:$(model_of "$r") FAIL rc=$rc $dur log=$log$note"
  else
    echo "$M $r:$(model_of "$r") EMPTY ${bytes} bytes, no verdict line $dur log=$log$note"
  fi
done
[ "$any" -eq 1 ]
