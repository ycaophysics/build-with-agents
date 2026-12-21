# The owner's roster: every model ID the build uses. Sourced by dispatch.sh, review.sh and preflight.sh.
# Change a model here AND in the roster table in ../SKILL.md, in the same edit. Never add a model
# the owner has not named, and never fall back to "auto".

# Where the runners live. On Windows cursor-agent and agy are usually not on Git Bash's PATH;
# their installers put them under %LOCALAPPDATA%. On macOS and Linux they are on PATH, or in
# ~/.local/bin. CURSOR_AGENT and AGY override every place below. Otherwise the first place that
# exists wins; when none does, the first one is kept, so preflight's "NOT FOUND at <path>" names
# where the installer would have put it.
# Cursor's CLI is the Grok CLI since 2026-12-05: cursor-agent.cmd (and agent.cmd) start
# ~/.grok/bin/agent-host.exe, and `cursor-agent --version` prints "grok <version> ... [unified]".
# The scripts still call it cursor-agent and the runner is still "cursor"; cursor_is_grok below
# tells the two apart where their flags differ.
_first_found() {  # _first_found <candidate>...  (an empty candidate is skipped)
  local c
  for c in "$@"; do [ -n "$c" ] && [ -e "$c" ] && { printf '%s' "$c"; return; }; done
  for c in "$@"; do [ -n "$c" ] && { printf '%s' "$c"; return; }; done
}
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    LOCAL_APPS="$(cygpath -u "${LOCALAPPDATA:-}" 2>/dev/null)"
    LOCAL_APPS="${LOCAL_APPS:-$HOME/AppData/Local}"
    CURSOR="${CURSOR_AGENT:-$(_first_found "$LOCAL_APPS/cursor-agent/cursor-agent.cmd" \
      "$(command -v cursor-agent.cmd 2>/dev/null)" "$(command -v cursor-agent 2>/dev/null)")}"
    AGY="${AGY:-$(_first_found "$LOCAL_APPS/agy/bin/agy.exe" "$(command -v agy 2>/dev/null)")}" ;;
  *)
    CURSOR="${CURSOR_AGENT:-$(_first_found "$(command -v cursor-agent 2>/dev/null)" \
      "$HOME/.local/bin/cursor-agent" /opt/homebrew/bin/cursor-agent /usr/local/bin/cursor-agent)}"
    AGY="${AGY:-$(_first_found "$(command -v agy 2>/dev/null)" "$HOME/.local/bin/agy" \
      /opt/homebrew/bin/agy /usr/local/bin/agy)}" ;;
esac

# Reviewers, run at the same time on every milestone.
CODEX_REVIEW_MODEL="${CODEX_REVIEW_MODEL:-gpt-6.2-sol}"        # never astra (owner, 2026-10-03)
CODEX_REVIEW_EFFORT="${CODEX_REVIEW_EFFORT:-xhigh}"
# Grok 4.7 is Cursor's current Grok (owner, 2026-12-09). A configuration is one
# argument: grok-4.7[context=256k|500k,reasoning_effort=low|medium|high|xhigh,fast=true|false].
# These seats use 256k. 500k costs more. Both configurations below answered on 2026-12-16.
CURSOR_REVIEW_MODEL="${CURSOR_REVIEW_MODEL:-grok-4.7[context=256k,reasoning_effort=xhigh,fast=false]}"   # extra high, fast=false
CARBON_REVIEW_MODEL="${CARBON_REVIEW_MODEL:-gemini-4-carbon-high}"    # agy's reviewer (also agy-gemini's extra-hard worker, and hard when named); Argon no longer used (owner, 2026-11-10)
# Codex's seat when Codex is out (0% left, or RATELIMITED / LOGGEDOUT; owner, 2026-11-24: "Review
# with Fable subagent if Codex is out"). review.sh runs it as "fable": claude -p, plan mode, read tools only.
FABLE_REVIEW_MODEL="${FABLE_REVIEW_MODEL:-claude-fable-5-2}"
FABLE_REVIEW_EFFORT="${FABLE_REVIEW_EFFORT:-high}"

# An override of "auto", or of a model with "astra" in its name (any case), is ignored and the
# default above is kept. Other overrides stand.
_never_a_reviewer() { case "$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')" in auto|*astra*) return 0 ;; esac; return 1; }
if _never_a_reviewer "$CODEX_REVIEW_MODEL"; then CODEX_REVIEW_MODEL="gpt-6.2-sol"; fi
if _never_a_reviewer "$CURSOR_REVIEW_MODEL"; then CURSOR_REVIEW_MODEL="grok-4.7[context=256k,reasoning_effort=xhigh,fast=false]"; fi
if _never_a_reviewer "$CARBON_REVIEW_MODEL"; then CARBON_REVIEW_MODEL="gemini-4-carbon-high"; fi
if _never_a_reviewer "$FABLE_REVIEW_MODEL"; then FABLE_REVIEW_MODEL="claude-fable-5-2"; fi
if [ "$(printf '%s' "$CODEX_REVIEW_EFFORT" | tr '[:upper:]' '[:lower:]')" = auto ]; then CODEX_REVIEW_EFFORT="xhigh"; fi
if [ "$(printf '%s' "$FABLE_REVIEW_EFFORT" | tr '[:upper:]' '[:lower:]')" = auto ]; then FABLE_REVIEW_EFFORT="high"; fi

# Workers across four tiers: easy, medium, hard and extra-hard (owner, 2026-12-21). Each tier has at
# most one peer model per allowance pool; usage.py's subscription-weighted WORKER ORDER picks which
# eligible pool goes first when outside workers are allowed. No task's fallback list holds two
# models on the same usage.py line: a line that is rate limited or LOW is marked down as a whole
# (agy has two lines, agy-claude and agy-gemini; Cursor's Opus and Fable have a monthly API
# allowance apart from Grok). "Never astra" above is a reviewer rule; Astra is Codex's worker for
# extra-hard and hard tasks.
CLAUDE_STEPUP_MODEL="claude-fable-5-2"           # claude pool: extra-hard (and a hard task's step up), effort high
CLAUDE_WORKER_MODEL="claude-opus-5-5"            # claude pool: hard (opus-high), effort high
CLAUDE_EASY_MODEL="claude-sonnet-5-5"            # claude pool: medium and easy, effort high
CURSOR_FABLE_MODEL="claude-fable-5-2-high"       # cursor API pool: extra-hard (after WORKER ORDER pools)
AGY_OPUS_MODEL="claude-opus-5-5-high"            # agy-claude pool: hard peer; extra-hard last-resort fallback
AGY_SONNET_MODEL="claude-sonnet-5-5-high"        # agy-claude pool: medium and easy peer
CURSOR_OPUS_MODEL="claude-opus-5-5-high"         # cursor API pool: hard and medium (after WORKER ORDER pools)
AGY_CARBON_HIGH_MODEL="gemini-4-carbon-high"     # agy-gemini pool: extra-hard peer; hard when named by the owner
AGY_CARBON_MODEL="gemini-4-carbon-medium"        # agy-gemini pool: hard peer
AGY_NEON_MODEL="gemini-4-neon-high"              # agy-gemini pool: medium peer
AGY_EASY_MODEL="gemini-helium-high"              # agy-gemini pool: easy peer, and quick easy jobs directly
CODEX_HARD_MODEL="gpt-6.3-astra"                 # codex pool: extra-hard and hard peer
CODEX_WORKER_MODEL="gpt-6.2-sol"                 # codex pool: medium and easy peer
CODEX_WORKER_EFFORT="xhigh"                      # every codex worker; dispatch.sh passes it
CURSOR_EASY_MODEL="grok-4.7[context=256k,reasoning_effort=high,fast=true]"    # cursor Grok pool: easy peer (owner, 2026-12-09)
# Cursor bills its API models (Opus and Fable here) from a monthly allowance of their own, apart
# from Grok: on 2026-12-16 both answered "You've hit your usage limit ... your monthly cycle ends
# on 12/21/2026" while Grok answered. A rate limit on one of them marks down only those two.

# Local models: Ollama, LM Studio, Lemonade, and any other OpenAI-compatible local server (`local`:
# llama.cpp's llama-server, vLLM, SGLang, loom-serve, and so on), each driven by a harness
# (LOCAL_HARNESS): OpenCode (v1 or v2) or Qwen Code against the server's Chat Completions endpoint,
# or Codex CLI against its Responses endpoint (supported by Ollama and LM Studio). Off unless the
# owner turns them on (LOCAL_WORKERS=on), and only for easy tasks: dispatch.sh refuses a local
# runner for a brief whose tier is not easy. The owner names each model; a runner with no model set
# is left out. Each setting comes from the environment first, then from local.env next to SKILL.md
# (git ignores it), then the default.
ROSTER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_local_env() {  # _local_env KEY -> its value in local.env (UTF-8, or the UTF-16 PowerShell writes)
  local f="$ROSTER_DIR/../local.env"
  [ -f "$f" ] || return 0
  tr -d '\000\r' < "$f" | LC_ALL=C sed '1s/^[^A-Za-z#]*//' \
    | grep -E "^[[:space:]]*$1[[:space:]]*=" | tail -1 \
    | sed -E "s/^[^=]*=[[:space:]]*//; s/[[:space:]]+$//; s/^[\"']//; s/[\"']$//"
}
_setting() {  # _setting KEY DEFAULT
  local v; eval "v=\${$1:-}"
  [ -n "$v" ] || v="$(_local_env "$1")"
  printf '%s' "${v:-$2}"
}
_default_local_harness() {  # OpenCode and Qwen Code speak Chat Completions, which every local server supports
  local h
  for h in opencode qwen codex; do command -v "$h" >/dev/null 2>&1 && { printf '%s' "$h"; return; }; done
  printf '%s' opencode
}
LOCAL_WORKERS="$(_setting LOCAL_WORKERS off)"
NO_CLAUDE="$(_setting NO_CLAUDE off)"             # on/1/avoid excludes every Claude model (model-related research/work)
LOCAL_HARNESS="$(_setting LOCAL_HARNESS "" | tr '[:upper:]' '[:lower:]')"  # opencode, qwen or codex
[ -n "$LOCAL_HARNESS" ] || LOCAL_HARNESS="$(_default_local_harness)"
OLLAMA_MODEL="$(_setting OLLAMA_MODEL "")"        # for example qwen3.8:27b
LMSTUDIO_MODEL="$(_setting LMSTUDIO_MODEL "")"
LEMONADE_MODEL="$(_setting LEMONADE_MODEL "")"
LOCAL_MODEL="$(_setting LOCAL_MODEL "")"          # any other OpenAI-compatible server (llama.cpp, vLLM, SGLang, loom-serve)
OLLAMA_URL="$(_setting OLLAMA_URL http://localhost:11434/v1)"     # Ollama's default port
LMSTUDIO_URL="$(_setting LMSTUDIO_URL http://localhost:1234/v1)"  # LM Studio's default port
LEMONADE_URL="$(_setting LEMONADE_URL http://localhost:13305/api/v1)"  # Lemonade's default; check with: lemonade status
LOCAL_URL="$(_setting LOCAL_URL http://localhost:8080/v1)"        # llama.cpp / loom-serve default (:8000/v1 for vLLM)
LOCAL_API_KEY="$(_setting LOCAL_API_KEY local)"                   # placeholder so a real OPENAI_API_KEY is never sent
LOCAL_CONTEXT="$(_setting LOCAL_CONTEXT "")"                      # optional context override in tokens
LOCAL_MAX_OUTPUT="$(_setting LOCAL_MAX_OUTPUT "")"                # optional max output tokens for OpenCode v2
LOCAL_RUNNERS="ollama lmstudio lemonade local"    # the order a task tries them in
local_on() { case "$(printf '%s' "$LOCAL_WORKERS" | tr '[:upper:]' '[:lower:]')" in on|yes|true|1) return 0 ;; esac; return 1; }
no_claude_on() { case "$(printf '%s' "$NO_CLAUDE" | tr '[:upper:]' '[:lower:]')" in on|yes|true|1|avoid|no-claude|no_claude) return 0 ;; esac; return 1; }
is_claude_model() {  # true for any Anthropic Claude model ID across claude, agy and cursor
  case "$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')" in
    claude*|*-claude-*|*/claude*|opus|opus-*|sonnet|sonnet-*|haiku|haiku-*|fable|fable-*) return 0 ;;
  esac
  return 1
}
_file_claude_avoid() {  # true when a _build*.md values file sets "## CLAUDE_POLICY" to avoid
  [ -f "$1" ] || return 1
  local v
  v="$(tr -d '\000\r' < "$1" | awk '
    /^##[[:space:]]+CLAUDE_POLICY[[:space:]]*$/ { inside=1; next }
    /^##[[:space:]]+[A-Z_]+[[:space:]]*$/ { inside=0 }
    inside && $0 !~ /^[[:space:]]*$/ { gsub(/^[[:space:]]+|[[:space:]]+$/, "", $0); print tolower($0); exit }
  ')"
  case "$v" in avoid|no-claude|no_claude) return 0 ;; esac
  return 1
}
build_avoids_claude() {  # build_avoids_claude <build-dir>: env/local.env NO_CLAUDE or _build*.md CLAUDE_POLICY=avoid
  no_claude_on && return 0
  local d="${1:-}" f
  [ -n "$d" ] && [ -d "$d/briefs" ] || return 1
  for f in "$d/briefs/_build.md" "$d/briefs"/_build-*.md; do
    _file_claude_avoid "$f" && return 0
  done
  return 1
}
brief_avoids_claude() {  # brief_avoids_claude <brief-or-review-brief>: true when a "Claude: avoid" line is present
  [ -f "${1:-}" ] || return 1
  tr -d '\000\r' < "$1" | grep -qiE '^claude(-policy)?:[[:space:]]*(avoid|no-claude|no_claude)[[:space:]]*$'
}
local_harness_ok() { case "$LOCAL_HARNESS" in codex|qwen|opencode) return 0 ;; esac; return 1; }
local_url() {  # local_url <ollama|lmstudio|lemonade|local>
  case "$1" in
    ollama)   echo "$OLLAMA_URL" ;;
    lmstudio) echo "$LMSTUDIO_URL" ;;
    lemonade) echo "$LEMONADE_URL" ;;
    local)    echo "$LOCAL_URL" ;;
  esac
}
local_configured_summary() {  # prints "runner=model, ..." for every local runner with a model named
  local r m out=""
  for r in $LOCAL_RUNNERS; do
    m="$(worker_models "$r")"
    [ -n "$m" ] && out="${out:+$out, }$r=$m"
  done
  printf '%s' "$out"
}

# Absolute paths for outside runners, which may start in another folder: C:/... on Windows.
runner_path() {
  cygpath -ma "$1" 2>/dev/null && return
  case "$1" in /*) printf '%s' "$1" ;; *) printf '%s/%s' "$PWD" "$1" ;; esac
}

_python_bin() {  # a working Python 3 interpreter (skips Windows's Microsoft Store python3 stub)
  local p
  for p in python3 python; do
    command -v "$p" >/dev/null 2>&1 && "$p" -I -c "" >/dev/null 2>&1 && { printf '%s' "$p"; return 0; }
  done
  return 1
}

# local_probe <runner>: queries <url>/models (and the loaded-model endpoint for Ollama or LM Studio)
# with LOCAL_API_KEY sent via Authorization header from the environment (never on a command line).
# Prints one line:
#   OK [context_tokens]      the server answered HTTP 200 and lists the exact model ID
#   NOTLISTED                the server answered HTTP 200 with a model list, without this model
#   DOWN <reason>            connection failure, HTTP error (such as 401/403), or unreadable JSON
# Loaded context (/api/ps for Ollama, /api/v0/models loaded_context_length for LM Studio) wins over
# a maximum advertised context in /models; LOCAL_CONTEXT overrides both when set to a positive int.
local_probe() {
  local r="$1" m u py
  m="$(worker_models "$r")"; [ -n "$m" ] || { echo "NOTLISTED"; return 1; }
  py="$(_python_bin)" || { echo "DOWN Python 3 is not on PATH"; return 1; }
  u="$(local_url "$r")"
  LOCAL_API_KEY="$LOCAL_API_KEY" LOCAL_CONTEXT="$LOCAL_CONTEXT" "$py" -I -c '
import json, os, sys, urllib.error, urllib.request

runner, url, want = sys.argv[1], sys.argv[2].rstrip("/"), sys.argv[3]
key = os.environ.get("LOCAL_API_KEY", "")
override = os.environ.get("LOCAL_CONTEXT", "").strip()

def fetch(target):
    headers = {"Accept": "application/json"}
    if key:
        headers["Authorization"] = f"Bearer {key}"
    req = urllib.request.Request(target, headers=headers)
    with urllib.request.urlopen(req, timeout=5) as resp:
        return json.loads(resp.read().decode("utf-8", errors="replace"))

def entries(doc):
    if not isinstance(doc, dict):
        return None
    for field in ("data", "models"):
        v = doc.get(field)
        if isinstance(v, list):
            return [x for x in v if isinstance(x, dict)]
    return None

def match_items(items):
    return [it for it in (items or []) if (it.get("id") or it.get("name") or it.get("key")) == want]

def pick_ctx(items, keys):
    for it in items:
        for k in keys:
            v = it.get(k)
            if isinstance(v, int) and not isinstance(v, bool) and v > 0:
                return v
    return None

try:
    doc = fetch(f"{url}/models")
except urllib.error.HTTPError as exc:
    print(f"DOWN HTTP {exc.code} at {url}/models")
    sys.exit(1)
except Exception:
    print(f"DOWN no server answers at {url}")
    sys.exit(1)

items = entries(doc)
if items is None:
    print(f"DOWN {url}/models did not return a model list")
    sys.exit(1)
matched = match_items(items)
if not matched:
    print("NOTLISTED")
    sys.exit(1)

if override.isdigit() and int(override) > 0:
    print(f"OK {int(override)}")
    sys.exit(0)

ctx = None
base = url[:-3] if url.endswith("/v1") else url
if runner == "ollama":
    try:
        ctx = pick_ctx(match_items(entries(fetch(f"{base}/api/ps"))), ("context_length",))
    except Exception:
        pass
elif runner == "lmstudio":
    try:
        extra = match_items(entries(fetch(f"{base}/api/v0/models")))
        ctx = pick_ctx(extra, ("loaded_context_length", "context_length", "max_context_length"))
    except Exception:
        pass
if ctx is None:
    ctx = pick_ctx(matched, ("loaded_context_length", "context_length", "max_model_len", "max_context_length", "n_ctx"))
print(f"OK {ctx}" if ctx else "OK")
' "$r" "$u" "$m" </dev/null 2>/dev/null
}

local_up() {  # local_up <runner>: its server answers and lists the exact model the owner named
  case "$(local_probe "$1")" in OK*) return 0 ;; *) return 1 ;; esac
}

local_context() {  # local_context <runner>: context window in tokens when known, empty otherwise
  local out
  out="$(local_probe "$1")"
  case "$out" in
    "OK "*) printf '%s' "${out#OK }" ;;
  esac
}

local_max_output() {  # local_max_output <context_tokens>: output limit for OpenCode v2
  local ctx="${1:-131072}" out
  case "$LOCAL_MAX_OUTPUT" in ''|*[!0-9]*) ;; *)
    if [ "$LOCAL_MAX_OUTPUT" -gt 0 ]; then
      if [ "$LOCAL_MAX_OUTPUT" -ge "$ctx" ] && [ "$ctx" -gt 2048 ]; then
        printf '%s' "$((ctx / 2))"
      else
        printf '%s' "$LOCAL_MAX_OUTPUT"
      fi
      return 0
    fi ;;
  esac
  out=$((ctx / 4))
  [ "$out" -gt 32768 ] && out=32768
  [ "$out" -lt 4096 ] && out=4096
  [ "$out" -ge "$ctx" ] && [ "$ctx" -gt 1024 ] && out=$((ctx / 2))
  printf '%s' "$out"
}

opencode_is_v1() {  # true for OpenCode 1.x (--pure, --dir, "provider"); false for 2.x (--standalone, "providers")
  if [ -z "${_OPENCODE_MAJOR:-}" ]; then
    case "$(run_deadline 15 opencode --version </dev/null 2>/dev/null | head -1)" in
      1.*|*v1.*|*" 1."*) _OPENCODE_MAJOR=1 ;;
      *) _OPENCODE_MAJOR=2 ;;
    esac
  fi
  [ "$_OPENCODE_MAJOR" = 1 ]
}

# run_local_harness <write|readonly> <seconds> <runner> <model> <workdir> <add_dir_or_empty> <home_dir> <title>
# Reads the prompt from stdin and runs LOCAL_HARNESS with an isolated settings home (never the
# owner's ~/.codex, ~/.qwen or ~/.config/opencode, and never a repo's .qwen or opencode.json).
# LOCAL_API_KEY is passed only through environment variables, never in config files or CLI args.
run_local_harness() {
  local mode="$1" secs="$2" runner="$3" model="$4" workdir="$5" add_dir="$6" lhome="$7" title="$8"
  local wt_w lhome_w add_w=""
  mkdir -p "$lhome"
  wt_w="$(runner_path "$workdir")"
  lhome_w="$(runner_path "$lhome")"
  [ -n "$add_dir" ] && add_w="$(runner_path "$add_dir")"
  if [ "$LOCAL_HARNESS" = qwen ]; then
    printf '%s\n' '{"privacy": {"usageStatisticsEnabled": false}, "telemetry": {"enabled": false, "logPrompts": false},' \
      ' "memory": {"enableManagedAutoMemory": false, "enableManagedAutoDream": false, "enableAutoSkill": false}}' > "$lhome/settings.json"
    local q_flags=(--bare --approval-mode plan)
    if [ "$mode" = write ]; then
      q_flags=(--bare --yolo)
      [ -n "$add_w" ] && q_flags+=(--add-dir "$add_w")
    fi
    (cd "$workdir" && OPENAI_API_KEY="$LOCAL_API_KEY" QWEN_HOME="$lhome_w" QWEN_CODE_SUPPRESS_YOLO_WARNING=1 \
      run_deadline "$secs" qwen --auth-type openai --openai-base-url "$(local_url "$runner")" \
      -m "$model" "${q_flags[@]}" --chat-recording false -o text)
  elif [ "$LOCAL_HARNESS" = opencode ]; then
    mkdir -p "$lhome/config/opencode" "$lhome/data" "$lhome/state" "$lhome/cache" "$lhome/home"
    local mid url perm="deny" cfg="$lhome/config/opencode/opencode.json"
    [ "$mode" = write ] && perm="allow"
    mid=$(printf '%s' "$model" | sed 's/\\/\\\\/g; s/"/\\"/g')
    url=$(printf '%s' "$(local_url "$runner")" | sed 's/\\/\\\\/g; s/"/\\"/g')
    if opencode_is_v1; then
      cat > "$cfg" << EOF
{
  "\$schema": "https://opencode.ai/config.json",
  "autoupdate": false,
  "share": "disabled",
  "model": "localrt/${mid}",
  "small_model": "localrt/${mid}",
  "enabled_providers": ["localrt"],
  "provider": {
    "localrt": {
      "npm": "@ai-sdk/openai-compatible",
      "name": "${runner}",
      "options": { "baseURL": "${url}", "apiKey": "{env:LOCAL_API_KEY}" },
      "models": { "${mid}": { "name": "${mid}" } }
    }
  },
  "permission": {
    "edit": "${perm}",
    "bash": "${perm}",
    "read": "allow",
    "external_directory": "${perm}",
    "task": "deny",
    "skill": "deny",
    "websearch": "deny",
    "webfetch": "deny"
  }
}
EOF
      (unset OPENCODE_CONFIG OPENCODE_CONFIG_DIR
        cd "$workdir" && LOCAL_API_KEY="$LOCAL_API_KEY" OPENCODE_TEST_HOME="$lhome_w/home" \
        XDG_CONFIG_HOME="$lhome_w/config" XDG_DATA_HOME="$lhome_w/data" \
        XDG_STATE_HOME="$lhome_w/state" XDG_CACHE_HOME="$lhome_w/cache" \
        OPENCODE_DISABLE_MODELS_FETCH=1 OPENCODE_DISABLE_AUTOUPDATE=1 \
        OPENCODE_DISABLE_PROJECT_CONFIG=1 OPENCODE_CONFIG_PROJECT_DISABLE=1 \
        OPENCODE_DISABLE_CLAUDE_CODE=1 OPENCODE_DISABLE_CLAUDE_CODE_SKILLS=1 \
        OPENCODE_CONFIG_CONTENT="$(cat "$cfg")" \
        run_deadline "$secs" opencode run --pure --auto --dir "$wt_w" --model "localrt/$model")
    else
      # OpenCode v2 runs a background service by default, which would ignore this isolated config
      # or leave a daemon holding lhome/data open; --standalone keeps the server in this run only,
      # and "worker" + modelID handles model names containing slashes (such as Qwen/Qwen4-35B-A3B).
      local ctx out
      ctx="$(local_context "$runner" </dev/null)"; [ -n "$ctx" ] || ctx=131072
      out="$(local_max_output "$ctx")"
      cat > "$cfg" << EOF
{
  "\$schema": "https://opencode.ai/config.json",
  "model": "localrt/worker",
  "small_model": "localrt/worker",
  "providers": {
    "localrt": {
      "name": "${runner}",
      "package": "@opencode/ai/providers/openai-compatible",
      "settings": { "baseURL": "${url}", "apiKey": "{env:LOCAL_API_KEY}" },
      "models": {
        "worker": {
          "name": "${mid}",
          "modelID": "${mid}",
          "capabilities": { "tools": true, "reasoning": { "supported": true } },
          "limit": { "context": ${ctx}, "output": ${out} }
        }
      }
    }
  },
  "permission": {
    "edit": "${perm}",
    "bash": "${perm}",
    "read": "allow",
    "external_directory": "${perm}",
    "task": "deny",
    "skill": "deny",
    "websearch": "deny",
    "webfetch": "deny"
  }
}
EOF
      (unset OPENCODE_CONFIG OPENCODE_CONFIG_DIR
        cd "$workdir" && LOCAL_API_KEY="$LOCAL_API_KEY" OPENCODE_TEST_HOME="$lhome_w/home" \
        XDG_CONFIG_HOME="$lhome_w/config" XDG_DATA_HOME="$lhome_w/data" \
        XDG_STATE_HOME="$lhome_w/state" XDG_CACHE_HOME="$lhome_w/cache" \
        OPENCODE_DISABLE_MODELS_FETCH=1 OPENCODE_DISABLE_AUTOUPDATE=1 \
        OPENCODE_DISABLE_PROJECT_CONFIG=1 OPENCODE_CONFIG_PROJECT_DISABLE=1 \
        OPENCODE_DISABLE_CLAUDE_CODE=1 OPENCODE_DISABLE_CLAUDE_CODE_SKILLS=1 \
        OPENCODE_CONFIG_CONTENT="$(cat "$cfg")" \
        run_deadline "$secs" opencode run --standalone --archived --auto --title "$title" -m "localrt/worker")
    fi
  else
    local c_flags=(-s read-only --skip-git-repo-check)
    [ "$mode" = write ] && c_flags=(-s danger-full-access)
    LOCAL_API_KEY="$LOCAL_API_KEY" CODEX_HOME="$lhome_w" run_deadline "$secs" codex exec - -m "$model" \
      -c "model_providers.localrt.name=\"$runner\"" -c "model_providers.localrt.base_url=\"$(local_url "$runner")\"" \
      -c 'model_providers.localrt.wire_api="responses"' -c 'model_providers.localrt.env_key="LOCAL_API_KEY"' \
      -c 'model_provider="localrt"' --disable plugins --disable remote_plugin \
      "${c_flags[@]}" -C "$wt_w" -o "$lhome_w/last.md"
  fi
}

# The worker models each runner may be given. dispatch.sh refuses any other (NOTINROSTER), so the
# roster is checked, not only written down. Built from the names above: change a model there.
worker_models() {  # worker_models <claude|agy|cursor|codex|ollama|lmstudio|lemonade|local>
  case "$1" in
    claude) echo "$CLAUDE_WORKER_MODEL $CLAUDE_EASY_MODEL $CLAUDE_STEPUP_MODEL" ;;
    agy)    echo "$AGY_OPUS_MODEL $AGY_SONNET_MODEL $AGY_CARBON_MODEL $AGY_CARBON_HIGH_MODEL $AGY_NEON_MODEL $AGY_EASY_MODEL" ;;
    cursor) echo "$CURSOR_OPUS_MODEL $CURSOR_FABLE_MODEL $CURSOR_EASY_MODEL" ;;
    codex)  echo "$CODEX_HARD_MODEL $CODEX_WORKER_MODEL" ;;
    ollama)   echo "$OLLAMA_MODEL" ;;
    lmstudio) echo "$LMSTUDIO_MODEL" ;;
    lemonade) echo "$LEMONADE_MODEL" ;;
    local)    echo "$LOCAL_MODEL" ;;
  esac
}

# The Cursor CLI's two kinds. Call these after deadline.sh is sourced.
cursor_is_grok() {  # true when $CURSOR is the Grok CLI; asked once per script
  if [ -z "${_CURSOR_FLAVOR:-}" ]; then
    case "$(run_deadline 30 "$CURSOR" --version 2>/dev/null | head -1)" in
      grok*) _CURSOR_FLAVOR=grok ;;
      *) _CURSOR_FLAVOR=classic ;;
    esac
  fi
  [ "$_CURSOR_FLAVOR" = grok ]
}
cursor_trust() {  # cursor_trust <folder>: the Grok CLI refuses an --add-dir folder it has not been
  # told to trust ("not trusted; run grok there with --trust", 2026-12-10). This records the trust
  # with no model call (checked 2026-12-16). The classic CLI needs nothing.
  cursor_is_grok || return 0
  run_deadline 60 "$CURSOR" --trust --workspace "$1" --list-models >/dev/null 2>&1
}

# git_safe_dir <path>: on a drive that keeps no file owners (exFAT, like D: on the owner's PC), git
# refuses every repository there as "dubious ownership". Then safe.directory=* is set for this
# script and the runners it starts, through git's GIT_CONFIG_* variables and never in a config
# file, as the owner's lab builds did (2026-12-02). Anywhere else it changes nothing.
git_safe_dir() {
  git -C "$1" rev-parse --git-dir >/dev/null 2>&1 && return 0
  LC_ALL=C LANGUAGE=C git -C "$1" rev-parse --git-dir 2>&1 | grep -q "dubious ownership" || return 0
  local n="${GIT_CONFIG_COUNT:-0}"
  export "GIT_CONFIG_KEY_$n=safe.directory" "GIT_CONFIG_VALUE_$n=*" "GIT_CONFIG_COUNT=$((n + 1))"
}
