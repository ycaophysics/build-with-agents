# <BUILD NAME> build status

Plan: `plan.md` here (copy of `<ORIGINAL PLAN PATH>`). <WHICH SECTION IS THE AUTHORITY>
Started: <YYYY-MM-DD HH:MM> by <LEAD AND MODEL>.

- Main checkout: `<MAIN_CHECKOUT>` (the owner's; never edited by the build)
- Worktree: `<WORKTREE>`, branch `<BRANCH>`
- Base branch `<BASE>`, its commit: `<FULL SHA>`
- Claude policy: `<allow | avoid (NO_CLAUDE: model-related research and work)>`

**READY / NOT READY: NOT READY** — <one line, rewritten in place as the build moves>

## Runners

| Runner | Model | State | Since | Allowance left (usage.py line and time checked) |
|---|---|---|---|---|
| Claude subagent / `claude -p` (extra-hard) | claude-fable-5-2, high | <up / claude -p state / excluded (NO_CLAUDE)> | | <claude line> |
| Claude subagent / `claude -p` (hard) | claude-opus-5-5, high | <up / claude -p state / excluded (NO_CLAUDE)> | | (same line) |
| Claude subagent / `claude -p` (medium, easy) | claude-sonnet-5-5, high | <up / claude -p state / excluded (NO_CLAUDE)> | | (same line) |
| codex (Sol review; Astra/Sol workers) | gpt-6.2-sol (review, medium/easy), gpt-6.3-astra (extra-hard/hard), xhigh | <up / logged out / down> | | <codex line> |
| fable (review, Codex's seat when Codex is out and Claude allowed) | claude-fable-5-2, high | <claude -p answered / did not / excluded (NO_CLAUDE)> | | (the claude line) |
| cursor (review; Grok easy worker) | grok-4.7[context=256k,reasoning_effort=xhigh,fast=false] (review), grok-4.7[context=256k,reasoning_effort=high,fast=true] (easy) | | | <cursor line> |
| cursor Opus and Fable (workers) | claude-opus-5-5-high, claude-fable-5-2-high | <up / out until ... / excluded (NO_CLAUDE)> | | not in usage.py: preflight --live |
| agy Gemini (Carbon review; Carbon/Neon/Helium workers) | gemini-4-carbon-high (review, extra-hard), gemini-4-carbon-medium (hard), gemini-4-neon-high (medium), gemini-helium-high (easy) | | | <agy-gemini line> |
| agy Opus and Sonnet (workers) | claude-opus-5-5-high, claude-sonnet-5-5-high | <up / excluded (NO_CLAUDE)> | | <agy-claude line> |
| Local (easy only; <on / off>) | <ollama / lmstudio / lemonade / local and the model the owner named> | | | none: runs on the owner's machine |

Worker order (from `usage.py`): `<WORKER ORDER line>`

## Owner answers during the build

- <date>: <question> -> <the owner's answer, verbatim where short>

## Lead's choices (made instead of waiting; for the owner to confirm or reverse)

| Decision | Chosen, and why | Other options | Told the owner |
|---|---|---|---|

## Items

States: todo, running <time> <runner> [<task worktree> from <start sha>, for a parallel task],
done, partial, not merged (conflict), not done (why).

| Item | Tier | Worker | State | Commits | Tests |
|---|---|---|---|---|---|
| 0.1 Resume check | | lead | | | |
| 0.2 Where the build runs (hostname, if remote) | | lead | | | |
| 0.3 Nothing else building | | lead | | | |
| 0.4 Worktree + branch | | lead | | | |
| 0.5 Build folder | | lead | | | |
| 0.6 Tools in the worktree | | lead | | | |
| 0.7 Runner preflight + usage | | lead | | | |
| 0.8 Status file | | lead | | | |
| 0.9 Baseline tests | | lead | | | |
| 0.10 Brief values (`briefs/_build.md`) | | lead | | | |
| M1.1 <task> | | | | | |
| M1.R Milestone 1 checks + review | | lead | | | |

## Reviews

| Milestone | Pin | Codex (or Fable when allow) | Cursor | Carbon | BIG -> repair commit | Not read |
|---|---|---|---|---|---|---|

## Follow-up list (SMALL findings and observations; they become TODOS.md lines at the end)

-

## Measurements

-
