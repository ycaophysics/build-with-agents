---
name: build-with-agents
description: |
  Run an implementation build the owner's way: this session leads, bounded workers write the code
  in a worktree (routed across Claude subagents, Antigravity agy (Opus, Sonnet, Gemini 4 Carbon,
  Gemini 4 Neon and Gemini Helium), Codex and Cursor's Grok CLI by subscription-weighted headroom
  when outside workers are allowed, or Claude subagents alone when not), and Codex, Cursor and agy
  Gemini 4 Carbon review each milestone read-only at the same time. For model-related research and
  AI model work (CLAUDE_POLICY: avoid / NO_CLAUDE=1), every Claude seat across lead, workers and
  reviewers is excluded and non-Claude pools run the build. It checks each runner's subscription
  size and remaining allowance, makes the highest-capacity subscribed pool the primary worker, and
  routes around any pool that is nearly out.
  It runs from setup to the final report without stopping to wait for the owner.
  Use when the owner says "build this", "implement this plan", "run the build", "start the build",
  "/build-with-agents <plan>", or pastes a plan or build prompt and asks for it to be implemented
  with subagents. Also resumes a stopped build: "/build-with-agents resume <build folder>".
  Not for a request that asks only for a plan or a prompt: that is documents only.
argument-hint: "<plan path, or paste the plan> [notes] | resume <build folder>"
---

# Build with agents

You are the **lead**. You set up, cut the plan into tasks, dispatch each task to a worker, check
what comes back, run the milestone reviews, keep the status file, and report to the owner. You do
not write the feature code yourself.

Everything reusable lives here and in this skill's `bin/` and `templates/`. The owner gives only
the plan (and any notes). `<SKILL>` below means this skill's folder,
`~/.claude/skills/build-with-agents`. Write absolute paths in briefs and commands (expand `~`).

## Four rules that shape everything

1. **Your context is the scarce resource.** You outlive every worker. Read only a worker's final
   report, never its transcript; outside runners print one line through the scripts. All state
   lives in `status.md` on disk, never only in your memory. If you are compacted or restarted, the
   status file is the truth.
2. **Something the owner can see lands early.** Order the work so the first milestone ends in a
   visible or runnable change. One outside review per milestone, not per step.
3. **Only big problems are fixed during the build.** A big problem gets one repair and no second
   review round. Everything smaller goes on the follow-up list.
4. **Never stop in between** (owner, 2026-11-10). The build runs from setup to the final report
   without waiting for the owner; only the owner's own "stop" or "wait" in this conversation pauses
   it. Never open a question dialog: it holds the whole build until the owner answers. A question
   goes in a message and in `status.md`, and the build goes on with your choice (section 6). Never
   end a turn with nothing running in the background (a worker, a review, a test run): its
   notification is what wakes you, and a turn that ends with nothing running stops the build until
   the owner types. To wait for something later (a window that resets at 16:00), start a background
   command that sleeps until then and runs `usage.py`. The final report is the only turn that ends
   with nothing running.

## 0. Read the owner's message

- **The plan**: a path, or pasted text. Pasted text is saved as `plan.md` in the build folder.
  If the plan is itself a build prompt with its own rules (reviewers, models, milestones), its
  explicit rules win and this skill fills in the rest. User instructions win over both. A stop or
  approval point in a plan becomes a message to the owner, and the build carries on (rule 4).
- **Owner instructions for this build** ("use your own opus workers", "use more workers", "hard
  work goes to agy carbon high", a reset that is coming) hold for this build only. Write each,
  verbatim where short, under "Owner answers during the build" in `status.md`.
- `resume <folder>`: go to **Resume** below.
- **Model-related research and AI model work (`CLAUDE_POLICY: avoid`, owner 2026-12-21).**
  Anthropic's Usage Policy and Terms of Service prohibit using Claude (Claude Code, `claude -p`, API
  or Claude models in third-party harnesses) to develop, train, fine-tune or distill competing AI/ML
  models or harvest synthetic training or reasoning data, and Anthropic's December 2026 AI-research
  safeguards ("Expanding our safeguards on AI research") block or downgrade LLM pretraining and
  foundational model R&D (pretraining data processing, tokenizers, model architectures, optimizers,
  scaling laws and compute multipliers) while capping public Claude models' AI-R&D capabilities from
  Fable 5.2 onward. Set `CLAUDE_POLICY` to `avoid` (`NO_CLAUDE=1`) whenever:
  1. the plan, repository or request researches, designs, pretrains, trains, fine-tunes,
     post-trains (SFT, RL, DPO), distills, quantizes, serves, routes, benchmarks or evaluates
     AI/ML/LLM models, generates or curates model-training or evaluation datasets or traces, or
     works on tokenizers, model architectures, optimizers, scaling laws or model inference
     servers/harnesses; or
  2. `NO_CLAUDE=1` (or `on`) is set in the environment or `<SKILL>/local.env`, or the owner asks to
     avoid Claude.
  Ordinary application, web, UI, database, DevOps or domain software unrelated to researching,
  training, distilling, serving or benchmarking AI models (such as financial trading rules,
  orders/accounting, CRUD screens or business workflows) uses `CLAUDE_POLICY: allow` unless the
  owner asks to avoid Claude. When a plan is borderline or mixes product code with model research,
  training, distillation or model evaluation, choose `avoid`, record it under "Lead's choices" in
  `status.md`, and never guess `allow` for work Anthropic's policies restrict.
  **If `CLAUDE_POLICY` is `avoid` and this lead session is running on a Claude model** (Claude Code,
  or `agy` or `cursor` running a `claude-*` model), **stop before setup**: create no worktree, write
  no briefs and dispatch no tasks from a Claude lead. Tell the owner in plain English why Claude is
  excluded for model-related work, and give one pasteable command to start the build under a
  non-Claude lead (`codex` `gpt-6.3-astra`, `agy` `gemini-4-carbon-high`, or `cursor-agent` Grok
  4.7) with `NO_CLAUDE=1` (see **When Codex is the lead**).
- If the owner asked only for a plan or a prompt, stop: this skill builds. Give the prompt inline
  as one pasteable block instead.
- Owner decisions the plan leaves open: make a choice for each as section 6 says, send them all in
  one message, and start.

## 1. The roster

| Seat | Pool | Runner | Model | Started by |
|---|---|---|---|---|
| Lead (`CLAUDE_POLICY: allow`) | `claude` | this Claude Code session | Opus 5.5 | |
| Lead when Claude Code is out or `CLAUDE_POLICY: avoid` (see **When Codex is the lead**; `agy` `gemini-4-carbon-high` or `cursor` Grok 4.7 may also lead) | `codex` | codex | `gpt-6.3-astra` | the owner |
| Worker, `extra-hard` peer (and a ready `hard` task that would otherwise wait, owner 2026-12-10; `allow` only) | `claude` | Claude subagent (`claude -p` when lead is not Claude Code) | Fable 5.2 (`claude-fable-5-2`): `general-purpose` with `model: "fable"`, `effort: "high"` | Agent tool / `dispatch.sh` |
| Worker, `hard` peer (`allow` only) | `claude` | Claude subagent (`claude -p`) | Opus 5.5 (`claude-opus-5-5`): the repo's `opus-high` agent if `.claude/agents/opus-high.md` exists; else `general-purpose` with `model: "opus"`, `effort: "high"` | Agent tool / `dispatch.sh` |
| Worker, `medium` and `easy` peer (`allow` only) | `claude` | Claude subagent (`claude -p`) | Sonnet 5.5 (`claude-sonnet-5-5`): `general-purpose` with `model: "sonnet"`, `effort: "high"` | Agent tool / `dispatch.sh` |
| Worker, `extra-hard` and `hard` peer | `codex` | codex | `gpt-6.3-astra`, reasoning `xhigh` | `dispatch.sh` (outside workers must be allowed) |
| Worker, `medium` and `easy` peer | `codex` | codex | `gpt-6.2-sol`, reasoning `xhigh` | `dispatch.sh` (allowed) |
| Worker, `extra-hard` peer; `hard` first when named by the owner (owner, 2026-11-17: "Hard work goes to agy carbon high") | `agy-gemini` | agy | `gemini-4-carbon-high` | `dispatch.sh` (allowed) |
| Worker, `hard` peer | `agy-gemini` | agy | `gemini-4-carbon-medium` | `dispatch.sh` (allowed) |
| Worker, `medium` peer | `agy-gemini` | agy | `gemini-4-neon-high` | `dispatch.sh` (allowed) |
| Worker, `easy` peer, and quick easy tasks directly when outside workers are allowed (owner, 2026-12-21) | `agy-gemini` | agy | `gemini-helium-high` | `dispatch.sh` (allowed) |
| Worker, `hard` peer; `extra-hard` last-resort fallback when all `extra-hard` peers are out (`allow` only) | `agy-claude` | agy | `claude-opus-5-5-high` | `dispatch.sh` (allowed) |
| Worker, `medium` and `easy` peer (`allow` only) | `agy-claude` | agy | `claude-sonnet-5-5-high` | `dispatch.sh` (allowed) |
| Worker, `easy` peer | `cursor` | cursor-agent | `grok-4.7[context=256k,reasoning_effort=high,fast=true]` (Grok 4.7, high, fast) | `dispatch.sh` (allowed) |
| Worker, `extra-hard` fallback after `WORKER ORDER` pools (`allow` only) | Cursor API | cursor-agent | `claude-fable-5-2-high` (Cursor's monthly API allowance) | `dispatch.sh` (allowed) |
| Worker, `hard` and `medium` fallback after `WORKER ORDER` pools (`allow` only) | Cursor API | cursor-agent | `claude-opus-5-5-high` (Cursor's monthly API allowance) | `dispatch.sh` (allowed) |
| Worker, `easy` only, tried first when the owner turns local models on | local | ollama, lmstudio, lemonade or local (driven by opencode, qwen or codex: `LOCAL_HARNESS`) | the model the owner names: `OLLAMA_MODEL`, `LMSTUDIO_MODEL`, `LEMONADE_MODEL`, `LOCAL_MODEL` | `dispatch.sh` (allowed) |
| Reviewer | `codex` | codex | `gpt-6.2-sol`, reasoning `xhigh`, read-only. **Never astra.** | `review.sh` |
| Reviewer | `cursor` | cursor-agent | `grok-4.7[context=256k,reasoning_effort=xhigh,fast=false]` (Grok 4.7, extra high), plan mode, no shell | `review.sh` |
| Reviewer | `agy-gemini` | agy | `gemini-4-carbon-high`, behind a read-only guard. **Never Argon** (Carbon is better: owner, 2026-11-10). | `review.sh` |
| Reviewer in Codex's seat when Codex is out and `CLAUDE_POLICY: allow` (owner, 2026-11-24: "Review with Fable subagent if Codex is out"; section 5) | `claude` | Claude subagent; `claude -p` for a lead without the Agent tool | Fable 5.2 (`claude-fable-5-2`), effort high, told to change nothing: `general-purpose` with `model: "fable"`, or `review.sh`'s `fable` (plan mode, Read, Grep and Glob only) | Agent tool, or `review.sh` (`fable`) |

The model IDs also live in `<SKILL>/bin/roster.sh`; change both in the same edit. A Grok
configuration is one argument, and it has to be quoted: the brackets are part of the id. Never pick
a model outside this table, never fall back to `auto`, never swap a reviewer's model because it is
down (the one exception: Codex's seat goes to Fable). If a task looks too big for its tier, move
it up a tier. "Never astra" is a reviewer rule: Astra is Codex's worker for `extra-hard` and `hard`
tasks and the model when Codex leads. No task's list holds two models that draw on the same
`usage.py` line (see **Allowance**), because a rate-limited or `LOW` line is marked down as a
whole. agy has two lines, so an agy Claude model (`agy-claude`) and an agy Gemini model
(`agy-gemini`) can both appear on a tier; Cursor Grok (`cursor`) and Cursor's monthly API models
(Opus and Fable) also draw on separate allowances.
Cursor's Opus and Fable bill a monthly allowance for API models that is apart from Grok's: on
2026-12-16 both were out until the cycle ended while Grok answered. A rate limit on one of them
marks down only Cursor's Opus and Fable; Cursor Grok and the Cursor reviewer keep running.

Where things are: on Windows, `cursor-agent` is `%LOCALAPPDATA%\cursor-agent\cursor-agent.cmd`
and `agy` is `%LOCALAPPDATA%\agy\bin\agy.exe`, and neither is on Git Bash's PATH. On macOS and
Linux both are on PATH, or in `~/.local/bin`. The `CURSOR_AGENT` and `AGY` environment variables
override either. The scripts run in Git Bash on Windows and in any bash 3.2 or later elsewhere,
macOS's own included. Only the owner logs a runner in (`codex login`, `cursor-agent login`, opening
`agy` once); never handle the owner's credentials.

**Cursor's CLI is the Grok CLI** since 2026-12-05: `cursor-agent.cmd` starts
`~/.grok/bin/agent-host.exe`, and `cursor-agent --version` prints `grok <version> ... [unified]`.
It ignores the old `--mode` and `--force`, refuses an `--add-dir` folder it has not been told to
trust, and a headless run cannot approve a shell command or a read outside its workspace: it
waits, then ends with no report. The scripts handle all of this (review.sh copies the review
packet into the checkout, removes the reviewer's shell, subagent and web tools and uses plan mode;
dispatch.sh trusts the build folder with no model call and passes `--always-approve`). Run Cursor
only through them.

**Outside workers need the owner's permission.** cursor-agent, agy, codex and `claude -p` editing
files unattended are refused by Claude Code's auto mode ("Create Unsafe Agents") unless the owner
has added a permission rule for `<SKILL>/bin/dispatch.sh`. Look for one in
`~/.claude/settings.json` and the repo's `.claude/settings*.json`. Without it, every task in a
`CLAUDE_POLICY: allow` build goes to a Claude subagent; do not try an outside worker, and never
work around a refusal. Reviews are read-only and need no rule.

**Claude exclusion for model-related work (`CLAUDE_POLICY: avoid` / `NO_CLAUDE=1`).** When a build
touches model-related research or AI model work (section 0), **every** Anthropic Claude seat across
every runner is off: `claude` (lead, subagents, `claude -p`, the `fable` review seat, and any
plan-named Claude reviewer), `agy-claude` (`claude-opus-5-5-high`, `claude-sonnet-5-5-high`), and
Cursor's monthly API Claude models (`claude-fable-5-2-high`, `claude-opus-5-5-high`). Write
`## CLAUDE_POLICY` as `avoid` in `briefs/_build.md`, record `avoid` in `status.md`, and pass
`NO_CLAUDE=1` to `preflight.sh` (or `--no-claude`), `usage.py` (or `--no-claude` / `--build <build>`),
`dispatch.sh` and `review.sh`. `brief.py` stamps `Claude: avoid` and a no-Claude worker rule into
every brief, `dispatch.sh` refuses any Claude runner or Claude model with `NOCLAUDE` (exit 2), and
`review.sh` skips `fable` (and any Claude override) with `NOCLAUDE`. In a mixed `CLAUDE_POLICY:
allow` build led by a non-Claude session, an individual task that touches model serving, evaluation
or prompts may also open with `Claude: avoid` in `<task>.task.md` so `dispatch.sh` blocks Claude
for that task alone. If a Claude worker or reviewer in an `allow` build ever triggers an Anthropic
AI-research or usage-policy refusal or fallback, never rephrase or retry around it: mark the task
`Claude: avoid` (or switch `_build.md`'s `CLAUDE_POLICY` to `avoid` if the build itself is
model-related; if the active lead is Claude, record state in `status.md`, stop, and print the
non-Claude resume command) and route the task to a non-Claude pool.

**Local models** (Ollama, LM Studio, Lemonade, or any other OpenAI-compatible local server such as
`llama.cpp`, vLLM, SGLang or `loom-serve` under the `local` runner) run on the owner's own machine
and cost no allowance. They are off unless the owner turns them on: `LOCAL_WORKERS=on` in
`<SKILL>/local.env`, or the owner's own words in this conversation ("use local models"), in which
case pass `LOCAL_WORKERS=on` in the environment of `preflight.sh` and each `dispatch.sh` call (along
with any local model, URL or harness the owner explicitly named in the message). The owner also
names the model for each server (`OLLAMA_MODEL`, `LMSTUDIO_MODEL`, `LEMONADE_MODEL`, `LOCAL_MODEL`);
a server without one is not used, and you never pick one. Server addresses default to `OLLAMA_URL`,
`LMSTUDIO_URL`, `LEMONADE_URL` and `LOCAL_URL` (`http://localhost:8080/v1`) in `roster.sh`.
`LOCAL_HARNESS` (`opencode` for OpenCode v1 or v2, `qwen` for Qwen Code, or `codex` for Codex CLI;
defaults to the first of those on `PATH`) is the program that drives every local model; when set,
that too is the owner's choice, never yours (`opencode` and `qwen` speak Chat Completions, which
every local server supports; `codex` requires the `/responses` endpoint, supported by Ollama and LM
Studio). They go through `dispatch.sh`, so the permission rule above applies.
- **Easy tasks only**, never medium or hard, and never a review or a repair of a review finding.
  `dispatch.sh` refuses a brief without a `Tier: easy` line.
- **First on the easy list** when on: the first of `ollama`, `lmstudio`, `lemonade`, `local` that
  preflight shows `ok`. Verified finished work with a written report and `PASS` verdict is kept even
  if the runner hung or errored after handoff (**Work finished before the runner did**, section 4);
  anything else, or a `PASS` whose claims do not hold up, goes straight to the first available
  `easy` worker from `WORKER ORDER:` (after undoing any unverified edits in the worktree), with no
  follow-up dispatch and no second local runner for the same task.
- **One local worker per server at a time**: each server shares one machine's memory. A parallel
  batch gives at most one task to each server and the rest to their usual runners; `dispatch.sh`
  refuses a second one (`LOCALBUSY`).

**Allowance.** `python3 -I <SKILL>/bin/usage.py` (`python` on Windows) prints one line per runner:
the share left in each window and when it resets. It takes about 10 seconds (80 at the very most:
every outside call has a deadline), only reads, writes nothing, and never stops a build.

| Line | Governs |
|---|---|
| `claude` | the lead and every Claude subagent, the Fable seat included |
| `codex` | the Codex reviewer and Codex as a worker |
| `cursor` | Cursor's monthly plan: the Cursor reviewer and Cursor Grok. Not Cursor's Opus and Fable (above) |
| `agy-gemini` | agy Carbon (worker and reviewer), Gemini 4 Neon and Gemini Helium |
| `agy-claude` | agy Opus and agy Sonnet |

A line is `LOW` when any window has 10% or less left, `RESERVE` when one has 25% or less and none is
`LOW`, `unknown` when it could not be read (a tool is missing or logged out), and `ok` otherwise.
Because 80% left on a 20x Ultra, Max-20x or ProLite subscription is far more headroom than 80% left
on a $20 1x Pro subscription, `usage.py` also reads each runner's subscription tier from the CLI
when reported (`quota-cli`'s `accountLabel`, `cursor-agent`'s `plan`, Hermes's `plan`) or from
`CLAUDE_PLAN`, `CODEX_PLAN`, `CURSOR_PLAN` and `AGY_PLAN` in `<SKILL>/local.env` (for example
`AGY_PLAN=ultra` for 20x, `max_5x` for 5x, `pro` for 1x, or an explicit `<N>x`), multiplies that
plan weight by the tightest remaining window share (`~<eff>x left`, in Pro-plan equivalents), and
ends with `LOW:`, `RESERVE:`, `UNKNOWN:` and **`WORKER ORDER:`** (highest effective headroom first).
It reads `quota-cli` for every runner, agy included (`install.sh` installs it). Hermes (`hermes
usage`) is optional: when it is installed, it fills in agy's lines if quota-cli cannot read them.
quota-cli cannot find the Grok CLI's login, so the `cursor` line comes from `cursor-agent usage
--json`. The settings and their overrides are described at the top of `usage.py` and go in
`<SKILL>/local.env`, which git ignores.

- **When to run it**: at setup after the preflight, before each milestone review, right after the
  last milestone's review finishes when BIG repairs remain (with `USAGE_RESERVE_PCT=0`, so
  `RESERVE` pools are released for those repairs while `LOW` pools stay held back), after any
  `RATELIMITED` line, upon resume, and once at the end. Pass `USAGE_LEAD=<your pool>` when the lead
  is not Claude Code (`codex`, `agy-gemini`, `agy-claude`, or `cursor`), and pass `NO_CLAUDE=1` (or
  `--build <build>`) whenever `CLAUDE_POLICY` is `avoid` so `claude` and `agy-claude` are left out
  of `WORKER ORDER:` and `RESERVE` protection. Copy its lines and `WORKER ORDER:` into the Runners
  section in `status.md`; the first and last run also go under Measurements.
- **Primary worker follows subscription headroom (`WORKER ORDER:`, owner 2026-12-21)**:
  - When outside workers are allowed, each task's tier (`extra-hard`, `hard`, `medium`, `easy`)
    decides **which models are qualified** (section 3), and the latest **`WORKER ORDER:`** from
    `usage.py` decides **which qualified pool runs first**: walk `WORKER ORDER:` from left to right
    and pick the first pool that has a peer model in that tier (skipping any runner `preflight.sh`
    showed down or missing, and skipping all Claude models when `CLAUDE_POLICY` is `avoid` or the
    brief says `Claude: avoid`). When two pools in `WORKER ORDER:` have nearly the same `~<eff>x`
    score and one carries your own lead session, prefer the other pool first so the lead saves its
    own window. A parallel batch may spread tasks across multiple high-capacity `ok` pools near the
    top of `WORKER ORDER:`.
  - After the `WORKER ORDER:` pools come any `unknown` pools that have a peer model for that tier
    (in order `agy-claude`, `agy-gemini`, `codex`, `claude`, `cursor`, omitting `agy-claude` and
    `claude` when `CLAUDE_POLICY` is `avoid` or the brief says `Claude: avoid`, and omitting any
    runner preflight showed down), then when Claude is allowed for the task, Cursor's monthly API
    models (`claude-fable-5-2-high` on `extra-hard`, `claude-opus-5-5-high` on `hard` and `medium`,
    when `preflight.sh --live` showed them up), and finally on `extra-hard` only (when Claude is
    allowed), `agy claude-opus-5-5-high` if every `extra-hard` peer is out.
  - When outside workers are **not** allowed (Claude Code without a `dispatch.sh` permission rule),
    only the `claude` pool runs workers (for `CLAUDE_POLICY: allow` builds only; a `CLAUDE_POLICY:
    avoid` build never falls back to Claude subagents). When the owner names a specific runner or
    model for a tier in this build, it goes first (unless excluded by `CLAUDE_POLICY: avoid`) and
    `WORKER ORDER:` orders the remaining pools.
- **`LOW` and `RESERVE`**: a pool omitted from `WORKER ORDER:` because of `LOW` or protected
  `RESERVE` is skipped for workers before any model on it is tried, and returns once a later
  `usage.py` run puts it back in `WORKER ORDER:` (if `claude` goes `LOW` in an `allow` build, tell
  the owner in one line what is left and when it resets). `RESERVE` keeps what is left for the three
  milestone reviewers (`codex`, `cursor`, `agy-gemini`), the active lead (`USAGE_LEAD`, `claude` by
  default unless `NO_CLAUDE` is set), and `claude` whenever `codex` is out in an `allow` build (`0%`
  or `unknown`, since Fable on `claude` takes Codex's review seat only when Claude is allowed); any
  eligible pool carrying none of those (such as `agy-claude` under a Claude or Codex lead in an
  `allow` build) stays in `WORKER ORDER:` at `RESERVE`. If **no eligible worker** remains for a task
  after filtering by `CLAUDE_POLICY`, permission, tier, preflight availability, `WORKER ORDER:`,
  `unknown` pools and (when allowed) Cursor API:
  - when Claude is allowed for the task and `claude` is at `RESERVE` (not `LOW`), run Claude workers
    one at a time, never in parallel;
  - when Claude is excluded for the task (`CLAUDE_POLICY: avoid` or `Claude: avoid`) and at least
    one qualified non-Claude pool (`agy-gemini`, `codex`, or `cursor` on `easy`) is at `RESERVE`
    (not `LOW`), pick the highest-`~<eff>x` qualified non-Claude `RESERVE` pool (preferring one that
    does not carry the active lead) and run one worker at a time, never in parallel;
  - if outside workers are not permitted, Claude is allowed, and `claude` is `LOW` (above `0%`),
    tell the owner in one line and run one Claude worker at a time until `claude` hits `0%` or is
    rate limited;
  - otherwise record the task under section 6.
- **Spend what would expire.** The owner corrected two leads that held Claude workers back before
  a reset: on 2026-11-13, with 8% of the week left ("Your opus model still has lots to use until it
  refresh this morning at 7am"), and on 2026-12-10, at `RESERVE` ("Use more workers. I have a full
  reset expiring at 4pm today."). When any pool is `LOW` or `RESERVE` only because of a weekly or
  monthly window with `>0%` left that resets within 8 hours (while every shorter window on that pool
  has a known percentage above `RESERVE`), `usage.py` keeps it in `WORKER ORDER:` so that expiring
  quota is spent rather than wasted, and dispatch treats it as eligible until an actual runtime
  `RATELIMITED` occurs (the owner saying a reset is coming counts the same way). The 5-hour window
  still counts, because running it out stops a lead on that pool too (owner, 2026-11-26: "be aware
  of running out of 5 hour limit").
- **Never wait when another seat can take the task.** Reroute at once; when Claude is allowed for
  the task, a ready `hard` task whose `hard` pools are all rate limited, `LOW` or busy may step up
  to `claude-fable-5-2` if `claude` can still run a worker.
- **Reviewers** always run, a `LOW` one included; only a Codex that is out gives its seat to Fable,
  and only when `CLAUDE_POLICY` is `allow` (under `avoid`, an unavailable Codex review seat stays
  empty; section 5). Write a `LOW` or `RESERVE` reviewer's line next to its review in `status.md`,
  so a failure there explains itself.
- **`unknown` changes nothing.** An `unknown` line is never treated as `LOW`; it stays available
  after known higher-capacity `WORKER ORDER:` pools unless `preflight.sh` showed its runner down.
- **What usage.py cannot see**: Cursor's Opus and Fable (`preflight.sh --live` checks them), and
  agy's AI credits, which can run out while its windows show room ("AI credits balance is too
  low"; `dispatch.sh` reports it as `RATELIMITED`).

## 2. Setup (you, in order; record each in `status.md`)

`<base>` below is the branch the plan builds on; when the plan names none, the repo's default
branch (`main` or `master`, whichever exists).

1. **Resume check.** If the build folder already has a `status.md`, go to **Resume**.
2. **Where the build runs.** On a remote or cluster machine, run `hostname` first. A name that
   starts with `login` is a shared login node (the owner's rule, 2026-12-08, after a NERSC account
   was suspended for agents run there): on it, only read and edit files, use git, submit and watch
   jobs (`sbatch`, `squeue`, `sacct`, `scancel`), and run short single-process commands. No
   workers, no reviewers, no parallel pools, no `pytest -n auto`: that work goes into an `sbatch`
   job or a `salloc` session. If you are unsure, say so in a message and do only that light work
   meanwhile. This overrides every other step here. GPU checks from the owner's Windows PC go
   through `<target> gpu-up`, `gpu-exec` and `gpu-down` (the `hpc-gpu-access` skill).
3. **Nothing else is building here.** In the main checkout: `git status`, `git log <base> -5`,
   `git worktree list`, and the running python, node, codex, cursor-agent, agy and claude
   processes with their command lines (`ps -Ao pid,command` on macOS and Linux). If another
   process is editing this repo now, write it in `status.md`, tell the owner in one line, and carry
   on: the build works only in its own worktree.
   The owner's own running app and scheduled jobs are expected (see **Repo notes**).
4. **Worktree and branch.** Never build in the main checkout. From the main checkout:
   `git worktree add ../<repo-short>-wt-<slug> -b <branch> <base>`. Record the base commit. A repo
   on a drive that keeps no file owners (exFAT, such as D: on the owner's PC) makes git refuse it
   as "dubious ownership": the scripts handle that themselves; your own git commands there use
   `git -c safe.directory='*'`, and the brief's tool notes tell workers the same. Never write it
   into a git config file.
5. **Build folder**: `~/.claude/plans/<slug>-build/` with `logs/`, `reviews/`,
   `briefs/`, `reports/`. Copy the plan in as `plan.md` so reviewers read the same text you do.
6. **Tools in the worktree** (see **Repo notes**): which interpreter, `npm ci`, links. When the
   repo's tests run with pytest, make sure pytest-xdist is installed in the interpreter the
   worktree uses (`<python> -m pip install pytest-xdist` when it is missing; the owner's rule is
   that a suite never runs serially) and record that you installed it.
7. **Runners**: `bash <SKILL>/bin/preflight.sh --live` (add `--no-claude` or `NO_CLAUDE=1` when
   `CLAUDE_POLICY` is `avoid`). One line per runner. A logged-out or missing runner does not stop
   the build: mark it down in `status.md`, tell the owner it needs their login, and route around it.
   A `WORKER MODEL OUT` model is skipped on its tier's list until its cycle ends. An `agy's copy ...
   OUT OF DATE` line goes to the owner in one line (`install.sh` refreshes it). Then run `usage.py`
   (with `NO_CLAUDE=1` and `USAGE_LEAD=<your pool>` when applicable; see **Allowance**).
8. **Status file** from `<SKILL>/templates/status.md`; copy into it what you noted in steps 3 to 7,
   including `Claude policy: allow` or `avoid (NO_CLAUDE: model-related research and work)`.
9. **Baseline**: run the repo's checks once on the untouched worktree, pytest with `-n auto`. The
   commands that ran here are the ones every brief names. If something already fails,
   record it in `status.md` as failing before the build, tell the owner in one line, and carry on;
   it is not yours to fix and does not count against the build.
10. **Brief values**: write `<build>/briefs/_build.md` once, one `## NAME` section each:
    `WORKTREE`, `BRANCH`, `MAIN_CHECKOUT`, `PYTHON` (`none` when the repo has no Python),
    `CLAUDE_POLICY` (`avoid` when the build touches model-related research or work, `allow`
    otherwise; section 0), `TOOL_NOTES` (the commands from step 9 and the repo notes' tool rules,
    as `- ` lines) and `DATA_RULES` (the repo notes' data rules, as `- ` lines, or `none` when
    there are none). `brief.py` fills every brief from it (section 4).

## 3. Cut the plan into milestones and tasks

- Use the plan's own milestones and task list when it has them. Otherwise make two to four
  milestones; each ends in something the owner can see or run, visible work first.
- Each task: one bounded job, the files it owns, the plan sections that bind it, its exact
  verification commands, what it waits on (the tasks whose code it needs), and one of four tiers
  (owner, 2026-12-21). Within a tier, **pick the peer model whose pool comes first in `usage.py`'s
  `WORKER ORDER:`** (section 1, **Allowance**; when outside workers are not allowed in an `allow`
  build, use the `claude` peer; when `CLAUDE_POLICY` is `avoid` or the task says `Claude: avoid`,
  **exclude every `claude`, `agy-claude` and Cursor API `claude-*` entry below**):
  - **extra-hard**: deep architectural redesigns, tricky concurrency or race bugs, complex security
    or money invariants across modules, multi-repo or subtle algorithmic problems, or a `hard` task
    still blocked after its follow-up. Qualified peers by pool: `claude` Fable 5.2 (`high`, `allow`
    only), `codex` `gpt-6.3-astra` (`xhigh`), `agy-gemini` `gemini-4-carbon-high`, then (`allow`
    only) Cursor API `claude-fable-5-2-high` (and `agy-claude` `claude-opus-5-5-high` only as a last
    resort if every `extra-hard` peer is out). If still blocked after its follow-up, go to section 6
    rather than a weaker model.
  - **hard**: money, orders, broker or account paths, state machines, migrations, cross-module
    refactors, anything where a mistake loses money or data. Qualified peers by pool: `claude` Opus
    5.5 (`high`, `allow` only), `agy-claude` `claude-opus-5-5-high` (`allow` only), `agy-gemini`
    `gemini-4-carbon-medium` (or `gemini-4-carbon-high` first when the owner names it, omitting
    `gemini-4-carbon-medium`), `codex` `gpt-6.3-astra` (`xhigh`), then (`allow` only) Cursor API
    `claude-opus-5-5-high`. Its step up, when it stays blocked, is `extra-hard` (section 4). When
    Claude is allowed for the task, a ready `hard` task whose `hard` pools are all rate limited,
    `LOW` or busy may use `claude` Fable 5.2 rather than wait, when `claude` can still run a worker.
    Never a fast or lower-tier model.
  - **medium**: standard feature code, UI screens, endpoints, localized bug fixes, plumbing with
    real edge cases, tests that need thought. Qualified peers by pool: `claude` Sonnet 5.5 (`high`,
    `allow` only), `agy-gemini` `gemini-4-neon-high`, `codex` `gpt-6.2-sol` (`xhigh`), `agy-claude`
    `claude-sonnet-5-5-high` (`allow` only), then (`allow` only) Cursor API `claude-opus-5-5-high`.
    Its step up, when it stays blocked, is `hard`.
  - **easy**: mechanical and fully specified (copy edits from given text, renames, a constant, a
    test from a given table, quick one-file repairs). When the owner has turned local models on, an
    `ok` local server is tried first (section 1, **Local models**); otherwise pick from the
    qualified peers by `WORKER ORDER:`: `claude` Sonnet 5.5 (`high`, `allow` only), `agy-gemini`
    `gemini-helium-high`, `agy-claude` `claude-sonnet-5-5-high` (`allow` only), `cursor` Grok 4.7
    high fast (`grok-4.7[context=256k,reasoning_effort=high,fast=true]`), `codex` `gpt-6.2-sol`
    (`xhigh`). A quick, easy job (the quick repair of a BIG finding, a rename, a copy edit) may go
    directly to `agy` `gemini-helium-high` whenever outside workers are allowed and `agy-gemini` is
    `ok` (owner, 2026-12-21). Fable and Opus never take easy work.
- **Parallel**: mark a task parallel when no other task in its group edits any of its files and
  none of them waits on another. Disjoint files are the rule, not a guess: name every file each
  task may touch, as a path regex for `task.sh merge`. A shared file (a router, an index, a
  lockfile, a migration list) makes the tasks that touch it run one after the other; pull the
  shared edit into its own small task when that frees the rest.
  - **A list every task adds to** (a registry, a list of limits, an index): no task in the batch
    edits it. Each report gives its line, and you add them all in one commit after the batch.
    Hand-resolved cherry-pick conflicts came from such lists (2026-12-10).
  - **Ports**: when a task's checks start a server or a browser, its brief names ports of its own,
    away from the owner's running app and from the other tasks.
  - **Memory**: eight workers each running a whole suite left 0.2 GB of 112 GB free (2026-12-10),
    and tests failed only under that load. In a batch, each brief names only the tests its task
    touches, capped with `-n auto --maxprocesses=<N>` (N about the machine's cores divided by the
    workers in the batch); you run the whole suite once after the batch.
- Write the milestones and tasks into `status.md` before the first dispatch. Smallest build that
  meets the plan: no extra features, refactors or extra review rounds.

## 4. Dispatch

- **Claim the row first**: mark it `running <time> <runner>` in `status.md`, then dispatch. A row
  left at `todo` while a worker was editing is how the same task gets run twice.
- **Brief**: write the task to `<build>/briefs/<task>.task.md` (a `Summary:` line, a `Tier:` line
  saying `easy`, `medium`, `hard` or `extra-hard`, an optional `Claude: avoid` line if a single task
  in an `allow` build touches model work, then the task section), then run
  `python3 -I <SKILL>/bin/brief.py <build> <task>` (`python` on Windows; add
  `--worktree <path> --branch <name>` for a parallel task in its own worktree). It writes
  `<build>/briefs/<task>.md` from `<SKILL>/templates/worker-rules.md` and `_build.md`, stamping
  `Claude: avoid` and the no-Claude worker rule whenever `_build.md`, `NO_CLAUDE` or `<task>.task.md`
  avoids Claude, and refuses (exit 2) a brief with any value missing or any `<PLACEHOLDER>` left.
  Workers read the brief from disk.
- **Claude worker** (`CLAUDE_POLICY: allow` and no `Claude: avoid` on the brief): Agent tool, prompt
  "Read `<brief>` and follow it exactly. Your final message is your report." Name the tier's model
  and effort from the roster on every call (never let a worker inherit this session's model):
  `model: "fable"` and `effort: "high"` for `extra-hard` (and a `hard` task's step up), Opus
  (`opus-high` or `model: "opus"`, `effort: "high"`) for `hard`, `model: "sonnet"` and
  `effort: "high"` for `medium` and `easy`. Let it run in the background and wait for its
  notification. Never start a Claude worker when `CLAUDE_POLICY` is `avoid` or the brief says
  `Claude: avoid`.
- **Outside worker** (only when allowed):
  `bash <SKILL>/bin/dispatch.sh <task> <runner> <model> <brief> <worktree> <build>`, runner one of
  `claude`, `agy`, `cursor`, `codex`, or a local `ollama`, `lmstudio`, `lemonade`, `local` (pass
  `NO_CLAUDE=1` when `CLAUDE_POLICY` is `avoid`). Its deadline
  comes from the brief's tier: `extra-hard` 120 minutes, `hard` 90, `medium` 60, `easy` 40. It prints one line: `PASS`, `VERIFYFAIL`, `NOVERDICT`, `FAIL`, `EMPTY`,
  `RATELIMITED` or `LOGGEDOUT` (exit 86), or `TIMEOUT` (exit 87). An agy worker still running
  three minutes after its report, verdict and log all stopped changing is stopped, and its line
  says so (agy sat idle after finishing; no other runner has). Read
  `<build>/reports/<task>.md`, not the log; on a failure read only `tail -c 2000` of the log, never
  `tail -n`. It refuses to start (exit 2) a model that is not that runner's worker model in
  `roster.sh` (`NOTINROSTER`, listing the allowed ones: correct the call, never the roster), any
  `claude` runner or Claude model when the build, brief or `NO_CLAUDE` excludes Claude (`NOCLAUDE`:
  pick a non-Claude runner for the tier), or a runner that is not installed (`NORUNNER`: mark it
  down and take the next entry on the list). A
  local runner also refuses while local models are off (`LOCALOFF`), for a brief that is not
  `Tier: easy` (`NOTEASY`), or while its server runs another task (`LOCALBUSY`); each means the
  task goes to its usual list.
- **Rate limited, logged out, or excluded from the latest `usage.py` `WORKER ORDER:`**: reroute the
  same task to the next eligible entry for its tier at once; do not wait (a pool that `usage.py`
  kept in `WORKER ORDER:` under **Spend what would expire** stays eligible until an actual runtime
  `RATELIMITED` occurs). Mark a runtime `RATELIMITED` or `LOGGEDOUT` allowance line down in
  `status.md` with the time (for agy, `agy-claude` or `agy-gemini`, whichever the model draws on;
  for Cursor's Opus or Fable, only those two), run `usage.py` to see when its window resets, and
  look at it again then (after 30 minutes if that is `unknown`). `LOGGEDOUT` also goes to the
  owner in one line: it needs their login.
- **Work finished before the runner did.** A `TIMEOUT` whose line says a report and a PASS verdict
  were written, or a `FAIL` whose line says the verdict is `PASS` and the report is written, often
  comes from a worker that finished and then hung or ran out of allowance. Check that work as you
  would a `PASS`; if it holds up, keep it, mark the task done, and credit the worker's model in
  `status.md` and its commits.
- **One code-changing worker at a time** in the build worktree: workers share its files and its
  git index. Run workers in parallel only for tasks marked parallel in section 3, **at most eight
  at once**, each in its own worktree from the build branch head:
  `bash <SKILL>/bin/task.sh start <build worktree> <repos folder>/<repo-short>-wt-<slug>-<task> <task-branch>`
  prints the commit it started from; record it as the task's start. Set up the task worktree's
  tools as in setup step 6. Its brief (`brief.py --worktree --branch`) names that worktree and
  branch, not the build worktree's, and its row in `status.md` names the worktree and its start,
  so a resume can find them. (The Agent tool's own worktree option starts from the main checkout's
  HEAD, not the build branch.)
  - **How many**: one per ready parallel task, up to eight; fewer when fewer are ready. Never split
    a task just to fill seats. After a runtime `RATELIMITED` line or when `usage.py` excludes a pool
    from `WORKER ORDER:`, start no new worker on that allowance line until `usage.py` puts it back in
    `WORKER ORDER:`. If Claude Code's Agent tool refuses a start because too many subagents are
    running, give the task to the next eligible outside pool for its tier when outside workers are
    allowed; otherwise leave the row `todo` and start it when a subagent finishes.
  - **Bring each back** one at a time, in the order they finish:
    `bash <SKILL>/bin/task.sh merge <build worktree> <task worktree> <task-branch> <start> '<owned paths regex>'`.
    It merges and removes nothing when the folder is not a task worktree (`NOTATASK`: the build
    worktree, the main checkout, or another repository), the task worktree is not on its task
    branch (`WRONGBRANCH`: its commits would be lost), `<start>` is not where the task began
    (`BADSTART`: give the commit `task.sh start` printed), the task worktree has uncommitted files
    (`UNCOMMITTED`), the build worktree is not clean (`NOTCLEAN`), or the task changed a file
    outside its paths (`OUTSIDE`, listing them: check that no other running task owns them, then
    run it again with a regex that includes them). Otherwise it cherry-picks the task's commits
    onto the build branch, removes the task worktree and branch, and confirms the folder is gone.
    On a conflict it aborts the
    cherry-pick (`CONFLICT`, exit 4), so the build worktree is never left in the middle of one:
    record the task as not merged in `status.md`; it may be dispatched once more from the new head.
  - **After a batch is back**, run the repo's checks once in the build worktree, the whole suite
    included, before starting any task that depends on the batch: tasks with disjoint files can
    still break each other.
- **Check every claim yourself** after each worker: `git -C <worktree> log` and `show --stat` for
  its commits, rerun the tests it says passed, and confirm the main checkout is still clean and
  `<base>` has not moved. A worker exiting cleanly proves nothing. A report whose STATUS says DONE
  while its OPEN ITEMS list work the task asked for is PARTIAL.
- **PARTIAL or BLOCKED**: one follow-up dispatch on the same worker that names the gap (other pools
  on a tier are for unavailable, rate-limited, `LOW` or `RESERVE` runners, not extra retries of a
  failed task). Still `PARTIAL` or `BLOCKED` after that follow-up: move the task up one tier once
  (`easy` -> `medium` -> `hard` -> `extra-hard`). Record every model already tried on the task's row
  in `status.md` and skip any underlying model that already failed on it across provider aliases
  (for example `claude-sonnet-5-5` and `agy`'s `claude-sonnet-5-5-high` are both Sonnet 5.5;
  `claude-opus-5-5` and `claude-opus-5-5-high` are both Opus 5.5); try an untried eligible peer on
  the new tier first, and move straight to the next higher tier only when no untried eligible peer
  remains on the new tier (for example, in a Claude-only build where Sonnet 5.5 failed on `easy`,
  move straight to `hard` on Opus 5.5). An `extra-hard` task (whether it began at `extra-hard` or
  stepped up into it) has no higher tier: once it stays `PARTIAL` or `BLOCKED` after its one
  follow-up, or if no `extra-hard` runner can run, stop and handle it as section 6 says rather than
  trying a weaker model. Never a third attempt on the same model or tier.

## 5. Milestone review

1. **Full checks** at the milestone head: the repo's whole test suite (pytest as section 7 says),
   frontend tests and build, doc checks. Record exit codes and counts.
2. **Pin**: record the head as `<pin>` in `status.md`, then make a detached, throwaway checkout:
   `git -C <worktree> worktree add <repos folder>/<repo-short>-review-m<N> <pin> --detach`
   (`<repos folder>` is the folder that holds the main checkout).
   You may keep working in the build worktree meanwhile, on work that does not depend on this
   review.
3. **Packet** in `<build>/reviews/`: `m<N>.diff` (`git diff <last pin or base>..<pin>`; the last
   milestone also gets `m<N>-full.diff` from the base), `m<N>-commits.txt` (`git log --oneline`),
   and `m<N>-brief.md` from `<SKILL>/templates/review-brief.md` with every angle bracket filled in.
   Its reading order names the files that carry money, records or state first: a reviewer that
   reads everything runs out of time before it writes (a Carbon review did, 2026-11-10). The
   repairs of the last milestone's BIG findings are part of this packet and named in its brief, so
   they are reviewed here. Every file the brief names is in `<build>/reviews/`, or is `plan.md` or
   `status.md`: review.sh copies the brief and each file it names (never a reviewer's report) into
   the Cursor reviewer's checkout, and Cursor can read nothing else.
4. **Run** `usage.py` first (with `NO_CLAUDE=1` or `--build <build>` when `CLAUDE_POLICY` is
   `avoid`) and write each reviewer's line in `status.md`. Then, in the background,
   `bash <SKILL>/bin/review.sh m<N> <review checkout> <build>`: it runs Codex, Cursor and agy Carbon
   at the same time and prints one line each when all are done. Every reviewer runs when `LOW`,
   Codex included: in one build Codex finished its review with 10% of its week left (2026-11-27).
   **When Codex is out** (a window at 0% left, or its review line says `RATELIMITED` or
   `LOGGEDOUT`): if `CLAUDE_POLICY` is `allow`, its seat goes to Fable (owner, 2026-11-24: "Review
   with Fable subagent if Codex is out"): a Fable subagent (Agent tool, `model: "fable"`,
   `effort: "high"`, told to read `m<N>-brief.md` and change nothing), whose final message you save
   as `<build>/reviews/m<N>-fable.md`, or `review.sh m<N> <review checkout> <build> fable` for a
   lead without the Agent tool (Fable draws on `claude`; if that is out too, the seat stays empty).
   **If `CLAUDE_POLICY` is `avoid`, Codex's seat stays empty when Codex is out** (`review.sh` skips
   `fable` with `NOCLAUDE`), and Cursor and Carbon review the milestone. A review usually takes 10
   to 30 minutes; Carbon is stopped at 90 minutes, the others at 45. Name reviewers after the build
   folder to run only some (for example `... <build> carbon` when the owner asks for a Carbon review
   alone). Read only `<build>/reviews/m<N>-<reviewer>.md`. If the plan names another reviewer (for
   example a Claude Opus 5.5 `xhigh` review), run it in a fresh read-only subagent **only when
   `CLAUDE_POLICY` is `allow`**; under `avoid`, skip any Claude reviewer, record it under `Not read`
   in `status.md`, and tell the owner in one line.
5. **Check every finding against the code yourself.** Reviewers are wrong sometimes; say which
   findings held up.
6. **BIG** = money moving wrongly, data lost or written where it must not be, a false or
   misleading sentence on a screen, a security hole, failing tests or build, a screen that visibly
   misses its approved design, or the change not doing what the plan says. Each BIG that holds up
   gets one repair task; rerun its tests; record the repair commit against the finding. No second
   review round: the repair is reviewed with the next milestone's packet. For the last milestone's
   repairs, run `USAGE_RESERVE_PCT=0 python3 -I <SKILL>/bin/usage.py` (`python` on Windows) first so
   `RESERVE` pools are released into `WORKER ORDER:` while `LOW` pools stay held back; check those
   repairs yourself (their diff and tests), and list them in the final report.
7. **SMALL** findings that hold up go on the follow-up list in `status.md`.
8. **A reviewer that cannot run** (logged out, rate limited, timed out, empty): go on with the
   others and write down what it did not read; `LOGGEDOUT` also goes to the owner in one line.
   Codex out during the run: its seat goes to Fable now when `CLAUDE_POLICY` is `allow`, and stays
   empty when `CLAUDE_POLICY` is `avoid` (step 4). A reviewer that failed at startup
   or on a connection error, not a timeout, may run once more
   (`review.sh m<N> <review checkout> <build> <that reviewer>`), as leads did by hand. Never write
   a review in its place and never swap in another model, except Codex's seat under `allow` (step 4).
9. **Remove the review checkout**: `git -C <worktree> worktree remove --force <review checkout>`
   (`--force` because agy's guard and Cursor's packet copy leave untracked files in it).
10. **Tell the owner in three lines**: what now works, a screenshot or before/after when the
    milestone is visible, and what comes next. Start the next milestone's work in the same turn;
    never wait for a reply.

## 6. Problems that do not stop the build

Nothing here pauses the build (rule 4). Each goes into `status.md` and the final report.

- **A decision the plan does not make, a plan that cannot be built as written, or code that
  contradicts it.** Choose the option the plan, the repo's docs or the code already point to;
  otherwise the one easiest to undo. Where money, records or credentials are involved, choose the
  option that does less and stays safe: leave a step out rather than guess how it moves money.
  Write it under "Lead's choices" in `status.md` and say "lead's choice" in its commit message.
  Tell the owner in plain English: what you saw, what you chose, and the other options. If the
  owner answers differently, that answer becomes a task.
- **A big problem whose repair failed, or a task still blocked after its tier move (or after its
  follow-up at `extra-hard`).** Keep the branch's tests passing (undo a failed attempt with
  `git revert`, never `reset`), record the task as not done, hold any task that depends on it, carry
  on with everything independent, and report NOT READY with the evidence.
- **Another process editing the repo, or a runner logged out.** Work only in the build's own
  worktree; give each task to any runner on its tier that can do it. A task no runner can do is
  recorded as not done.
- **Push, merge, deploy, a pull request, real money, real credentials.** None of these happens
  during the build without the owner's word, and none of them is a reason to stop: the final report
  names them as the next step the owner can take.

## 7. Rules for the whole build

- Commit each logical step as it goes green, not a whole milestone at once. Every commit message
  ends with a `Co-Authored-By:` line naming the model that actually did that work.
- Never push, merge, rebase onto `<base>`, open a PR or deploy unless the owner says so.
- Tests run with the command the repo's `CLAUDE.md` and `AGENTS.md` name; that command wins. When
  it is pytest, add `-n auto` (setup step 6 installed pytest-xdist). A suite never runs serially:
  if `-n auto` still fails at the baseline (for example the repo's config turns xdist off), that
  is a lead's choice (section 6), told to the owner, and the baseline's command is then the
  build's. `--maxprocesses=<N>` next to `-n auto` caps the workers when memory or a virus scanner
  needs it, and is still parallel. Workers run the commands their brief names and never drop `-n`
  on their own.
- Owner-facing words are plain English: what a person sees and can do. No "gate", no invented
  shorthand, no internal codes on screen.
- Docs are edited in place; obsolete text is deleted, not corrected below.
- Never stage with `git add -A` or `.`; never `reset --hard`, `clean`, or stash someone else's
  work.

## 8. The final report (to the owner, plain English, short)

First, in this order (the owner's rule for every worktree):
- Write the follow-up list into the repo's `TODOS.md` (or its deferred-work file) and commit it as
  the build's last commit on the build branch.
- Remove any parallel task worktree still left (after checking it for unmerged work, which goes in
  the report).
- Look in the build worktree for uncommitted files, then remove the worktree, and confirm with
  `git worktree list` that it is gone and that its folder is gone from disk (`git worktree remove`
  can leave `node_modules` behind).
- Switch the main checkout to the build branch, so the owner can run the work from the folder they
  already use. If the main checkout has uncommitted work, leave it where it is and say so. A clean
  tree is not enough: if a python, node, codex, cursor-agent, agy or claude process has a command
  line that names the main checkout, also leave it on its current branch and say so.

Then the report:

1. What now works, as the owner would see it, with screenshots for screen changes.
2. Every lead's choice, with the other options, for the owner to confirm or reverse.
3. The branch, its head, the commit list, that nothing was merged or pushed, and whether the main
   checkout is now on the branch (or why not).
4. Test results you ran yourself at the end (commands, counts, exit codes).
5. Each milestone review: the pin, each reviewer's verdict, each big problem and its repair commit,
   and what any missing reviewer did not read.
6. Allowance left on each runner at the start and at the end (the first and last `usage.py` runs),
   so the owner sees what the build cost, and any runner that was `LOW` and what moved off it.
7. What was not done and why, and the follow-up list (already committed in `TODOS.md`).
8. READY or NOT READY, and the one next step the owner can take (for example "say merge").

## Resume

Read `status.md` and `briefs/_build.md`. Trust them over memory. If `_build.md` (or `status.md`, or
the plan) marks `CLAUDE_POLICY` as `avoid` (model-related research or work) and this session is
running on a Claude model, **stop before running anything** and give the owner the pasteable
non-Claude resume command below (with `NO_CLAUDE=1`). If an older build's `_build.md` predates
`CLAUDE_POLICY`, add `## CLAUDE_POLICY` (`avoid` for model-related work, `allow` otherwise) before
writing new briefs. Run `usage.py` first (with `USAGE_LEAD=<your pool>` when the lead is not Claude
Code, and `NO_CLAUDE=1` or `--build <build>` when `CLAUDE_POLICY` is `avoid`) to refresh
`WORKER ORDER:` in `status.md` before redispatching anything.
For a row left `running`: check `git -C <worktree> log`, `git status` and `<build>/reports/<task>.md`,
in the task's own worktree when its row names one (`git worktree list` shows any that are left). If
the work landed, verify it and mark it done. If not, first check that no worker is still running for
the task (a python, node, codex, cursor-agent, agy, claude, opencode or qwen process whose command
line names the task or the worktree); if one is, wait for it and do not dispatch. Only then delete
`<build>/logs/<task>.lock` (and `<build>/logs/local-<runner>.lock` when the row ran on a local
server and no other task is running on that server) if present and dispatch the task again. Never
redo a finished item.

If Claude Code's own usage ran out (or if `CLAUDE_POLICY` is `avoid`), this Claude session does not
run the build: either resume in Claude Code after a reset (`allow` builds only), or the owner hands
the lead to Codex (or `agy` on `gemini-4-carbon-high`, or `cursor` on Grok 4.7), which reads this
same file, from a terminal in the repo or worktree (prepend `NO_CLAUDE=1` when `CLAUDE_POLICY` is
`avoid`):

```
NO_CLAUDE=1 codex exec -m gpt-6.3-astra -s danger-full-access -C "<worktree>" "Read <SKILL>/SKILL.md and act as the lead with CLAUDE_POLICY=avoid (NO_CLAUDE=1). Resume the build whose status file is <build>/status.md. You are the lead described in its section 'When Codex is the lead'."
```

To start a fresh model-related (`CLAUDE_POLICY: avoid`) build from the main checkout instead of
resuming:

```
NO_CLAUDE=1 codex exec -m gpt-6.3-astra -s danger-full-access -C "<main-checkout>" "Read <SKILL>/SKILL.md and act as the lead with CLAUDE_POLICY=avoid (NO_CLAUDE=1). Build the plan at <plan-path>. You are the lead described in its section 'When Codex is the lead'."
```

(Or start `agy` on `gemini-4-carbon-high` or `cursor-agent` on Grok 4.7 and pass
`/build-with-agents <plan-path>`.)

## When Codex is the lead

The roster's non-Claude lead seat is Codex `gpt-6.3-astra`; Cursor (on Grok 4.7) or agy (on
`gemini-4-carbon-high`) may lead the same way if the owner starts one with this skill, and **one of
these non-Claude leads is required whenever `CLAUDE_POLICY` is `avoid` (`NO_CLAUDE=1`)**. A lead
without Claude Code's Agent tool follows the **exact same tier peers and `usage.py`
`WORKER ORDER:`** as sections 1, 3 and 4, sending every eligible worker through `dispatch.sh`
(Codex launched with `-s danger-full-access` may run it), passing `USAGE_LEAD=codex` (or
`agy-gemini`, `cursor`, or `agy-claude` in an `allow` build) whenever it runs `usage.py` so
`RESERVE` protects the active lead's pool. In a `CLAUDE_POLICY: allow` build, the `claude` pool is
included through `dispatch.sh` (`claude claude-fable-5-2` for `extra-hard`,
`claude claude-opus-5-5` for `hard`, `claude claude-sonnet-5-5` for `medium` and `easy`) and
Codex's fallback review seat is `review.sh`'s `fable`. **In a `CLAUDE_POLICY: avoid` (`NO_CLAUDE=1`)
build, pass `NO_CLAUDE=1` to `preflight.sh`, `usage.py`, `dispatch.sh` and `review.sh`, write
`## CLAUDE_POLICY` as `avoid` in `briefs/_build.md`, and never dispatch `claude`, `agy-claude`,
Cursor's Claude API models, or `review.sh`'s `fable` seat.** When two pools in `WORKER ORDER:` have
nearly the same score and one carries this lead, prefer the other pool first so the lead preserves
its own window. Its own built-in subagents are not on the roster and take no task. Reviews still
run through `review.sh`. Keep `status.md` from the template like any lead.

**Codex Desktop** has an approval check that may stop `review.sh` or `dispatch.sh`, because they
send the repository's code to other providers (it did, 2026-12-15). Codex Desktop can ask the owner
without stopping: at setup, ask once which providers may receive this build's code, naming only the
providers eligible for this build (OpenAI for Codex; Cursor and xAI for the Grok CLI; Google for
agy Gemini; and Anthropic for Claude **only when `CLAUDE_POLICY` is `allow`**), and write the
answer in `status.md`. Do the setup work, which sends nothing, meanwhile. Until the owner
answers, nothing can be sent: that wait belongs to the approval check, and this skill never works
around it. **`codex exec`** (the command under **Resume**) cannot ask anything: a question printed
there reaches nobody, so it follows rule 4 and section 6 (a lead's choice in `status.md`) and stops
only at the final report. If an approval check refuses a step there, that step is recorded as not
done, with the refusal, in `status.md` and the final report.

## Other tools

Codex, Cursor and agy load this skill too. `bash ~/.claude/skills/build-with-agents/install.sh`
puts it in each one's skills folder (links for Codex and Cursor; a copy for agy, refreshed by
running it again after an edit; `preflight.sh` says when that copy is out of date), and installs
quota-cli if it is missing. Edit only `~/.claude/skills/build-with-agents`. If `usage.py` says
quota-cli is not found, tell the owner to run the installer; do not install software yourself
during a build.

## Repo notes

Read the repo's own `CLAUDE.md` and `AGENTS.md`: they are binding and name the test commands. If
`<SKILL>/repo-notes.local.md` exists (the owner's machine-specific notes, kept out of git), read
the section for the repo you are building in, and copy its tool rules into `TOOL_NOTES` and its
data rules into `DATA_RULES` in `_build.md`. Deferred work goes in the repo's `TODOS.md`.

A plan that changes two repositories (a lab and its shared records, say) gets a worktree and a
branch in each, and a values file for each (`<build>/briefs/_build-<repo>.md`, given to `brief.py`
with `--values`); each task names its repository. Each milestone gets a review checkout per
repository and one `review.sh` run per checkout, the milestone named for both (`m1-lab`,
`m1-records`, each with its own brief and diff), and the final report covers both.
