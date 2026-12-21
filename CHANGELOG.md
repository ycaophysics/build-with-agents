# Changelog

## 0.2.0 — 2026-12-21

- **Subscription-weighted primary workers (`WORKER ORDER:`)**: `bin/usage.py` parses allowlisted subscription tiers reported by each CLI (`quota-cli` `accountLabel`, `cursor-agent` `plan`, Hermes `plan`) or configured via `CLAUDE_PLAN`, `CODEX_PLAN`, `CURSOR_PLAN` and `AGY_PLAN` in `local.env` (`0.25x` to `50x`, or explicit `<N>x`), multiplies each pool's weight by its tightest remaining window share, and prints `WORKER ORDER:` so the highest-capacity active subscription leads on each tier. Protects reviewer pools, the active lead pool (`USAGE_LEAD`), and `claude` when Codex is out at `RESERVE`, and supports `USAGE_RESERVE_PCT=0` to release `RESERVE` pools for post-final-review repairs.
- **Four worker tiers (`easy`, `medium`, `hard`, `extra-hard`)**: splits worker sizing into four tiers with 40, 60, 90 and 120 minute deadlines (`brief.py` and `dispatch.sh` normalize `extra hard` to `extra-hard`), adds `claude-sonnet-5-5-high` to `agy`'s worker roster, skips already-failed underlying models across tier promotions, and unifies `extra-hard`'s terminal section-6 rule.
- **Gemini Helium (`gemini-helium-high`)**: replaces deprecated Gemini Hydrogen (`gemini-4-hydrogen-high`) on `agy`'s `easy` tier and direct quick-job slot.
- **Generic OpenAI-compatible local AI & OpenCode v2**: adds a `local` worker runner (`LOCAL_MODEL`, `LOCAL_URL`, `LOCAL_API_KEY`, `LOCAL_CONTEXT`, `LOCAL_MAX_OUTPUT`) alongside `ollama`, `lmstudio` and `lemonade`, supports OpenCode 2.x (`--standalone --archived --auto`, `providers` schema, sized context/output limits, subagent/skill isolation) alongside 1.x, isolates Qwen Code with `--bare`, passes `LOCAL_API_KEY` only via environment variables, unifies authenticated `/models` and loaded-context checks, and adds `--live` local probes in `bin/preflight.sh`.

## 0.1.0 — 2026-12-17

- Initial multi-agent build workflow: worktree isolation, parallel task worktrees (`bin/task.sh`), validated worker briefs (`bin/brief.py`), three-model read-only milestone reviews (`bin/review.sh` across Codex, Cursor Grok CLI and Antigravity Gemini 4 Carbon, with Fable in Codex's seat when Codex is out), cross-platform process-tree deadlines (`bin/deadline.sh`), allowance checks via `quota-cli` / Hermes / `cursor-agent`, and `install.sh` for Codex, Cursor and Antigravity.
