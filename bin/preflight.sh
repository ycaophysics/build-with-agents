#!/usr/bin/env bash
# Check every runner before a build, one line each. Nothing here edits a file.
#
#   preflight.sh [--no-claude]         logins, versions, that every roster model is listed, and that
#                                      agy's copy of this skill is current (--no-claude, or
#                                      NO_CLAUDE=1, skips every Claude runner and Claude worker model)
#   preflight.sh --live [--no-claude]  also asks each reviewer model, claude -p, and Cursor's Opus and
#                                      Fable worker models for one word, read-only (about 2-4 min;
#                                      Claude probes are skipped when --no-claude or NO_CLAUDE=1 is set).
#                                      Cursor's Opus and Fable have a monthly allowance of their own
#                                      that usage.py cannot see.
#
# A runner that is down does not stop the build: the lead routes around it and writes it in
# status.md. Only the owner logs a runner in; never handle the owner's credentials.

set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=roster.sh
. "$HERE/roster.sh"
# shellcheck source=deadline.sh
. "$HERE/deadline.sh"  # run_deadline: the checks below need no GNU timeout
LIVE=""
for arg in "$@"; do
  case "$arg" in
    --live) LIVE=yes ;;
    --no-claude) NO_CLAUDE=on ;;
    *) echo "usage: preflight.sh [--live] [--no-claude]" >&2; exit 2 ;;
  esac
done
T="$(mktemp -d)"; CACHE_TMP=""
trap 'rm -rf "$T" ${CACHE_TMP:+"$CACHE_TMP"}' EXIT

listed() {  # listed <file> <model>...  -> names the models missing from the list
  local f="$1" miss=""; shift
  for m in "$@"; do grep -qE "(^|[[:space:]])$m([[:space:]]|$)" "$f" || miss="$miss $m"; done
  echo "$miss"
}

# cursor-agent --list-models prints a base id (grok-4.7, claude-opus-5-5). The roster names a
# configuration: grok-4.7[context=256k,reasoning_effort=high,fast=true], or a variant slug such
# as claude-opus-5-5-high. The base id is what the list is checked for.
cursor_base() {
  local m="${1%%[*}"
  case "$m" in
    cursor-grok-*) m="grok-${m#cursor-grok-}" ;;
  esac
  case "$m" in
    *-fast) m="${m%-fast}" ;;
  esac
  case "$m" in
    *-xhigh) m="${m%-xhigh}" ;;
    *-high) m="${m%-high}" ;;
    *-medium) m="${m%-medium}" ;;
    *-low) m="${m%-low}" ;;
    *-max) m="${m%-max}" ;;
  esac
  printf '%s' "$m"
}
cursor_missing() {  # cursor_missing <file> <roster model>... -> those whose base id is not listed
  local f="$1" miss="" m
  shift
  for m in "$@"; do
    [ -n "$(listed "$f" "$(cursor_base "$m")")" ] && miss="$miss $m"
  done
  printf '%s' "$miss"
}

# Before the runner checks, so a missing timeout is not mistaken for anything a runner printed.
if command -v timeout >/dev/null 2>&1; then
  echo "timeout: available"
else
  echo "timeout: MISSING (not needed: these checks, dispatch.sh and review.sh use bin/deadline.sh)"
fi

# Claude Code. Its CLI (claude -p) runs the fable review seat, and workers when the lead is not
# Claude Code. Skipped completely when Claude is excluded for model-related research and work.
if no_claude_on; then
  echo "claude : skipped (NO_CLAUDE: Claude models are excluded for model-related research and work)"
elif command -v claude >/dev/null 2>&1; then
  line="claude : ok, $(claude --version 2>/dev/null | head -1); workers run as subagents of this session"
  if [ -n "$LIVE" ]; then
    if run_deadline 120 claude -p "Reply with the single word READY." --model "$CLAUDE_EASY_MODEL" --tools "" \
         </dev/null >"$T/claude.txt" 2>&1 && grep -qi ready "$T/claude.txt"; then
      line="$line; claude -p answered"
    else
      line="$line; claude -p DID NOT ANSWER (the fable review seat and claude -p workers cannot run): $(tail -c 200 "$T/claude.txt" | tr '\n' ' ')"
    fi
  fi
  echo "$line"
else
  echo "claude : NOT on PATH"
fi

# Codex
if command -v codex >/dev/null 2>&1; then
  st="$(codex login status 2>&1 | head -1)"
  case "$st" in
    *"Logged in"*)
      line="codex  : ok, $(codex --version 2>/dev/null | head -1), $st; review model $CODEX_REVIEW_MODEL at $CODEX_REVIEW_EFFORT"
      # Codex has no command that lists models; the cache it keeps of them is the best check there is.
      cache="${CODEX_HOME:-$HOME/.codex}/models_cache.json"
      if [ -f "$cache" ]; then
        rmiss=""; grep -qF "\"$CODEX_REVIEW_MODEL\"" "$cache" || rmiss=" $CODEX_REVIEW_MODEL"
        miss=""; for m in "$CODEX_WORKER_MODEL" "$CODEX_HARD_MODEL"; do grep -qF "\"$m\"" "$cache" || miss="$miss $m"; done
        [ -n "$rmiss" ] && line="$line; REVIEW MODEL NOT IN CODEX'S MODEL CACHE:$rmiss (the Codex reviewer may be unavailable; do not replace it with another model)"
        [ -n "$miss" ] && line="$line; WORKER MODEL NOT IN CODEX'S MODEL CACHE:$miss (skip that entry on its tier's list and tell the owner; never substitute)"
      else
        line="$line; models NOT CHECKED: Codex has no model cache yet"
      fi
      if [ -n "$LIVE" ]; then
        if echo "Reply with the single word READY." | run_deadline 300 codex exec - -s read-only -m "$CODEX_REVIEW_MODEL" \
             -c "model_reasoning_effort=\"low\"" --skip-git-repo-check -o "$T/codex.txt" >"$T/codex.log" 2>&1 \
           && grep -qi ready "$T/codex.txt"; then line="$line; answered"
        else line="$line; DID NOT ANSWER: $(tail -c 300 "$T/codex.log" | tr '\n' ' ')"; fi
      fi
      echo "$line" ;;
    *) echo "codex  : NOT LOGGED IN ($st). The owner runs: codex login" ;;
  esac
else
  echo "codex  : NOT on PATH"
fi

# cursor-agent (-e, not -x: Git Bash reads the executable bit as false on a .cmd)
if [ -e "$CURSOR" ]; then
  run_deadline 90 "$CURSOR" --list-models >"$T/cursor.txt" 2>&1; rc=$?
  if [ "$rc" -eq 124 ]; then
    echo "cursor : NOT CHECKED, its model list did not come back within 90 s (not read as logged out); run preflight again"
  elif grep -qiE "authentication required|not logged in|login" "$T/cursor.txt" && ! grep -q " - " "$T/cursor.txt"; then
    if command -v cygpath >/dev/null 2>&1; then login="& '$(cygpath -w "$CURSOR")' login"   # PowerShell
    else login="'$CURSOR' login"; fi
    echo "cursor : LOGGED OUT. The owner runs: $login"
  else
    rmiss="$(cursor_missing "$T/cursor.txt" "$CURSOR_REVIEW_MODEL")"
    if no_claude_on; then
      miss="$(cursor_missing "$T/cursor.txt" "$CURSOR_EASY_MODEL")"
    else
      miss="$(cursor_missing "$T/cursor.txt" "$CURSOR_EASY_MODEL" "$CURSOR_OPUS_MODEL" "$CURSOR_FABLE_MODEL")"
    fi
    if cursor_is_grok; then kind="the Grok CLI, $(run_deadline 30 "$CURSOR" --version 2>/dev/null | head -1 | cut -d' ' -f1-2)"
    else kind="the classic Cursor CLI"; fi
    line="cursor : ok, $kind; review model $CURSOR_REVIEW_MODEL"
    no_claude_on && line="$line; Cursor Claude models skipped (NO_CLAUDE)"
    [ -n "$rmiss" ] && line="$line; REVIEW MODEL NOT LISTED:$rmiss (the Cursor reviewer is unavailable; do not replace it with another model)"
    [ -n "$miss" ] && line="$line; WORKER MODEL NOT LISTED:$miss (skip that entry on its tier's list and tell the owner; never substitute)"
    if [ -n "$LIVE" ]; then
      # Each probe runs in an empty folder of its own, read-only: the Grok CLI ignores the classic
      # CLI's --mode, and --trust records the folder it runs in.
      mkdir -p "$T/cursorws"; cws="$(cygpath -ma "$T/cursorws" 2>/dev/null || printf '%s' "$T/cursorws")"
      if cursor_is_grok; then ro=(--permission-mode plan --disallowed-tools "run_terminal_cmd,task,web_search,web_fetch")
      else ro=(--mode ask); fi
      if run_deadline 300 "$CURSOR" -p "${ro[@]}" --model "$CURSOR_REVIEW_MODEL" --trust --workspace "$cws" --output-format text \
           "Reply with the single word READY." </dev/null >"$T/cursor-live.txt" 2>&1 && grep -qi ready "$T/cursor-live.txt"; then
        line="$line; answered"
      else line="$line; DID NOT ANSWER: $(tail -c 300 "$T/cursor-live.txt" | tr '\n' ' ')"; fi
      # Cursor's Opus and Fable draw on Cursor's monthly allowance for API models, not Grok's: both
      # were out until the cycle ended while Grok answered (2026-12-16). A model that is out
      # answers at once and costs nothing. Skipped when NO_CLAUDE is on.
      if ! no_claude_on; then
        wout=""
        for m in "$CURSOR_OPUS_MODEL" "$CURSOR_FABLE_MODEL"; do
          run_deadline 300 "$CURSOR" -p "${ro[@]}" --model "$m" --trust --workspace "$cws" --output-format text \
            "Reply with the single word READY." </dev/null >"$T/cursor-w.txt" 2>&1
          if grep -qiE "usage limit|hit your( [[:alnum:]-]+)? limit" "$T/cursor-w.txt"; then
            wout="$wout $m (out of allowance$(grep -oiE 'cycle ends on [0-9/]+' "$T/cursor-w.txt" | head -1 | sed 's/^/; /'))"
          elif ! grep -qi ready "$T/cursor-w.txt"; then
            wout="$wout $m (did not answer: $(tail -c 120 "$T/cursor-w.txt" | tr '\n' ' '))"
          fi
        done
        [ -n "$wout" ] && line="$line; WORKER MODEL OUT:$wout (skip it on its tier's list; Cursor Grok and the Cursor reviewer are not affected)"
      fi
    fi
    echo "$line"
  fi
else
  echo "cursor : NOT FOUND at $CURSOR"
fi

# agy (Antigravity CLI)
if [ -e "$AGY" ]; then
  run_deadline 90 "$AGY" models >"$T/agy.txt" 2>&1; rc=$?
  if [ "$rc" -eq 124 ]; then
    echo "agy    : NOT CHECKED, its model list did not come back within 90 s (not read as logged out); run preflight again"
  elif ! grep -qE "^(gemini|claude|gpt)" "$T/agy.txt"; then
    echo "agy    : NO MODEL LIST ($(tail -c 200 "$T/agy.txt" | tr '\n' ' ')). The owner opens agy once and signs in"
  else
    rmiss="$(listed "$T/agy.txt" "$CARBON_REVIEW_MODEL")"
    if no_claude_on; then
      miss="$(listed "$T/agy.txt" "$AGY_CARBON_MODEL" "$AGY_CARBON_HIGH_MODEL" "$AGY_NEON_MODEL" "$AGY_EASY_MODEL")"
    else
      miss="$(listed "$T/agy.txt" "$AGY_OPUS_MODEL" "$AGY_SONNET_MODEL" "$AGY_CARBON_MODEL" "$AGY_CARBON_HIGH_MODEL" "$AGY_NEON_MODEL" "$AGY_EASY_MODEL")"
    fi
    line="agy    : ok, $(run_deadline 30 "$AGY" --version 2>/dev/null | head -1); review model $CARBON_REVIEW_MODEL"
    no_claude_on && line="$line; agy-claude models skipped (NO_CLAUDE)"
    [ -n "$rmiss" ] && line="$line; REVIEW MODEL NOT LISTED:$rmiss (the Carbon reviewer is unavailable; do not replace it with another model)"
    [ -n "$miss" ] && line="$line; WORKER MODEL NOT LISTED:$miss (skip that entry on its tier's list and tell the owner; never substitute)"
    if [ -n "$LIVE" ]; then
      mkdir -p "$T/agyws" && (cd "$T/agyws" && run_deadline 300 "$AGY" -p "Reply with the single word READY. Do not use any tools." \
           --model "$CARBON_REVIEW_MODEL" --sandbox --print-timeout 240s --output-format text </dev/null) >"$T/agy-live.txt" 2>&1
      if grep -qi ready "$T/agy-live.txt"; then line="$line; answered"
      else line="$line; DID NOT ANSWER: $(tail -c 300 "$T/agy-live.txt" | tr '\n' ' ')"; fi
    fi
    echo "$line"
  fi
else
  echo "agy    : NOT FOUND at $AGY"
fi

# agy loads a copy of this skill, not a link, and an agy lead with an old copy follows old rules: an
# agy-led build met "REVIEW MODEL NOT LISTED: grok-4.7-xhigh" from a stale roster (2026-12-10).
SKILL_VER="$(tr -d '[:space:]' < "$HERE/../VERSION" 2>/dev/null || true)"
VER_TAG="${SKILL_VER:+v$SKILL_VER; }"
AGY_COPY="$HOME/.gemini/config/skills/build-with-agents"
if [ -d "$AGY_COPY" ]; then
  stale=""
  for f in $(cd "$HERE/.." && ls VERSION SKILL.md bin/*.sh bin/*.py bin/*.mjs templates/*.md 2>/dev/null); do
    cmp -s "$HERE/../$f" "$AGY_COPY/$f" || stale="$stale $f"
  done
  if [ -n "$stale" ]; then
    echo "skill  : ${VER_TAG}agy's copy at $AGY_COPY is OUT OF DATE ($stale ). Tell the owner; bash install.sh refreshes it"
  else
    echo "skill  : ${VER_TAG}agy's copy is current"
  fi
elif [ -n "$SKILL_VER" ]; then
  echo "skill  : v$SKILL_VER"
fi

# Local models (Ollama, LM Studio, Lemonade, or any OpenAI-compatible `local` server): easy tasks
# only, and only when the owner turns them on.
LOCAL_CFG="$(local_configured_summary)"
if ! local_on; then
  if [ -n "$LOCAL_CFG" ]; then
    echo "local  : off (configured: $LOCAL_CFG; turn on with LOCAL_WORKERS=on; easy tasks only)"
  else
    echo "local  : off (the owner turns local workers on with LOCAL_WORKERS=on; easy tasks only)"
  fi
elif [ -z "$LOCAL_CFG" ]; then
  echo "local  : NO MODEL SET (name one with OLLAMA_MODEL, LMSTUDIO_MODEL, LEMONADE_MODEL or LOCAL_MODEL)"
else
  # The harness drives every local server (LOCAL_HARNESS: opencode, qwen or codex).
  if ! local_harness_ok; then harness=""; hnote="LOCAL_HARNESS is '$LOCAL_HARNESS'; it must be opencode, qwen or codex"
  elif ! command -v "$LOCAL_HARNESS" >/dev/null 2>&1; then harness=""; hnote="$LOCAL_HARNESS (LOCAL_HARNESS) is not on PATH"
  else harness="$LOCAL_HARNESS $(run_deadline 30 "$LOCAL_HARNESS" --version </dev/null 2>/dev/null | tail -1 | sed 's/^codex-cli //; s/^opencode //')"; fi
  local_ready() {  # local_ready <log> <lhome>: checks that the model's reply itself is READY
    if [ "$LOCAL_HARNESS" = codex ]; then
      [ -f "$2/last.md" ] && tr -d '\r' < "$2/last.md" | grep -qiE '^[[:space:]]*ready[.!]?[[:space:]]*$'
    else
      local esc; esc="$(printf '\033')"
      LC_ALL=C tr '\r' '\n' < "$1" \
        | LC_ALL=C sed -E "s/${esc}\\[[0-9;]*[A-Za-z]//g; s/^[[:space:]]*>[^[:cntrl:]]*worker[[:space:]]*//" \
        | grep -qiE '^[[:space:]]*ready[.!]?[[:space:]]*$'
    fi
  }
  for r in $LOCAL_RUNNERS; do
    m="$(worker_models "$r")"; [ -n "$m" ] || continue
    u="$(local_url "$r")"
    if [ -z "$harness" ]; then
      echo "$(printf '%-7s' "$r"): DOWN, $hnote"
      continue
    fi
    probe="$(local_probe "$r")"
    case "$probe" in
      DOWN*)
        why="${probe#DOWN }"
        echo "$(printf '%-7s' "$r"): DOWN, $why (start it, check LOCAL_API_KEY, or set $(printf '%s' "$r" | tr '[:lower:]' '[:upper:]')_URL)" ;;
      NOTLISTED*)
        echo "$(printf '%-7s' "$r"): MODEL NOT LISTED: $m is not served at $u (load or pull it; never substitute)" ;;
      OK*)
        ctx=""; case "$probe" in "OK "*) ctx="${probe#OK }" ;; esac
        if [ -z "$ctx" ]; then
          if [ "$r" = ollama ]; then cnote="; context not known until the model is loaded"
          else cnote=""; fi
        elif [ "$ctx" -lt 32768 ]; then
          cnote="; CONTEXT SMALL: $ctx tokens (a worker needs 32768 or more)"
        else
          cnote="; context $ctx tokens"
        fi
        if [ -z "$LIVE" ]; then
          echo "$(printf '%-7s' "$r"): ok, $m at $u$cnote; driven by $harness; easy tasks only"
        else
          mkdir -p "$T/localws"
          # Codex on Windows refuses a CODEX_HOME inside %TEMP%, so its throwaway home goes under ~/.cache.
          if [ "$LOCAL_HARNESS" = codex ]; then
            [ -n "$CACHE_TMP" ] || { mkdir -p "$HOME/.cache" && CACHE_TMP="$(mktemp -d "$HOME/.cache/bwa-preflight.XXXXXX")"; }
            lhome="$CACHE_TMP/$r"
          else
            lhome="$T/lhome-$r"
          fi
          if printf 'Reply with the single word READY. Use no tools.' \
               | run_local_harness readonly 180 "$r" "$m" "$T/localws" "" "$lhome" "preflight" >"$T/$r-live.log" 2>&1 \
             && local_ready "$T/$r-live.log" "$lhome"; then
            echo "$(printf '%-7s' "$r"): ok, $m at $u$cnote; driven by $harness; easy tasks only; answered"
          else
            hint=""
            if [ "$LOCAL_HARNESS" = codex ] && grep -qiE "404|/responses|stream closed before response" "$T/$r-live.log" 2>/dev/null; then
              hint=" (Codex requires /responses; set LOCAL_HARNESS=opencode or qwen for Chat Completions servers)"
            fi
            echo "$(printf '%-7s' "$r"): DOWN, $m at $u$cnote; driven by $harness; DID NOT ANSWER$hint: $(tail -c 240 "$T/$r-live.log" | tr '\n\r' '  ')"
          fi
          rm -rf "$lhome" 2>/dev/null || (sleep 1; rm -rf "$lhome" 2>/dev/null) || true
        fi ;;
    esac
  done
fi
