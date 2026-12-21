# Build with agents

A Claude Code skill that takes a plan and builds it. The session you start becomes the lead. It splits the plan into milestones and tasks, hands each task to a worker, checks what comes back, and has three other models review each milestone. The lead does not write feature code. Workers do, on a new branch in a separate git worktree, so the folder you work in is left alone until the build ends.

Start a build with a plan file, or paste the plan:

```
/build-with-agents path/to/plan.md
```

Resume a build that stopped:

```
/build-with-agents resume <build folder>
```

The skill only builds. If you ask it for a plan or a prompt, it gives you the prompt as one block you can paste and stops.

Every rule the lead follows is in [SKILL.md](SKILL.md).

## Requirements

- Windows with Git Bash, macOS, or Linux. The scripts need bash 3.2 or later, so the bash that ships with macOS is enough.
- Claude Code.
- Python 3, for the allowance check and for writing worker briefs (`python3`, or `python` on Windows).
- quota-cli for the allowance check. The installer installs it (see below).
- Optional: the Codex CLI, cursor-agent (Cursor's CLI, which is the Grok CLI since December 2026) and agy as reviewers and outside workers; Claude Code's own CLI (`claude -p`) for the Fable review seat; Node.js for the agy review guard; Hermes as a second source for agy's allowance; a local model server (Ollama, LM Studio, Lemonade, or any OpenAI-compatible server such as `llama.cpp`, vLLM, SGLang or `loom-serve`) with OpenCode, Qwen Code or the Codex CLI to drive it, for easy tasks. A missing tool is reported, and the build goes on without it.

## Install

### Ask Claude Code to install it

Open a Claude Code session and paste this:

```
Install the build-with-agents skill from https://github.com/ycaophysics/build-with-agents.

1. If ~/.claude/skills/build-with-agents does not exist, clone the repo there. If it exists and is
   a clone of that repo, run `git pull --ff-only` in it instead. If it exists and is anything else,
   stop and tell me what is there.
2. Run `bash ~/.claude/skills/build-with-agents/install.sh` (from Git Bash on Windows). It links the
   skill into Codex, Cursor and agy where they are installed, and installs quota-cli.
3. Show me what install.sh printed, and tell me which tools got the skill and which were skipped.

Do not change my Claude Code settings or permissions, and do not log in to any tool for me.
```

When it finishes, type `/build-with-agents` to check that the skill is there. If it isn't listed, start a new session. Outside workers still need a permission rule and their own logins, which you set up yourself (see [Sign-in and permissions](#sign-in-and-permissions)).

### Install by hand

Claude Code reads `~/.claude/skills/build-with-agents` on its own. Clone the repo to that path:

```
git clone https://github.com/ycaophysics/build-with-agents.git ~/.claude/skills/build-with-agents
```

Codex, Cursor and agy need the installer. Run it from Git Bash on Windows, or from any terminal on macOS and Linux:

```
bash ~/.claude/skills/build-with-agents/install.sh
```

Codex gets a link at `~/.codex/skills/build-with-agents`, and Cursor gets one at `~/.cursor/skills/build-with-agents`, so an edit in the Claude Code folder shows up in both at once. The link is a directory junction on Windows and a symbolic link on macOS and Linux. agy skips linked folders, so the script copies the skill to `~/.gemini/config/skills/build-with-agents` instead. After you edit the skill, run the installer again or agy keeps the old copy.

A tool that is not installed is skipped. If a tool is installed and only its `skills` folder is missing, the script creates that folder. It never changes the folder it installs from. Edit the skill in `~/.claude/skills/build-with-agents`, not in the other tools' folders.

The installer also installs [quota-cli](https://github.com/pinkpixel-dev/quota) 0.4.0 for the allowance check, unless you already have it. An older copy that cargo installed is upgraded, because quota-cli reads agy only from 0.4.0.

- **Linux (x86_64) and Windows:** it downloads the prebuilt binary to `~/.local/bin`, after checking it against a SHA-256 hash pinned in the script.
- **macOS, and other Linux machines:** there is no prebuilt binary, so it builds quota-cli with `cargo install`. This takes under a minute on a recent Mac and needs [Rust](https://rustup.rs) and a C compiler.

To skip this step, pass `--no-quota-cli`.

To remove the skill from Codex, Cursor and agy and keep the Claude Code copy (quota-cli stays installed):

```
bash ~/.claude/skills/build-with-agents/install.sh --remove
```

## How a build runs

1. Setup. On a shared cluster's login node the lead runs nothing heavy (see below). It checks that nothing else is editing the repo, makes a branch and a worktree from the base branch, checks every runner's login, models and allowance, runs the repo's tests once to record anything that already failed before the build started, and writes the values every worker brief shares.
2. Planning. It uses the plan's own milestones when there are any. Otherwise it makes two to four, ordered so the first one ends in something you can see or run. Each task is sized `extra-hard`, `hard`, `medium` or `easy`.
3. Work. Each task goes to a worker with a written brief. When the worker finishes, the lead checks its commits and reruns its tests.
4. Review. At the end of each milestone, three reviewers read the change at the same time. Problems that matter get one repair, and the rest go on a follow-up list.
5. Report. The lead commits the follow-up list to the repo's `TODOS.md`, removes the worktree, switches your checkout to the build branch, and tells you what works and whether it is ready.

## Features

### The lead keeps its own context small

The lead has to last the whole build, so it reads each worker's final report and never the transcript. Outside workers and reviewers each print a single line through the scripts in `bin/`. The build's state lives in `status.md` in the build folder: each runner and its allowance, every task and its state, the lead's choices, and the review results. If the lead is compacted or restarted, it trusts that file over its memory.

### Work stays out of your checkout

The build happens on a new branch in its own worktree next to your repo (`../<repo>-wt-<slug>`). Workers may not edit the main checkout, push, merge, open a pull request, or stage with `git add -A`. Only one worker edits the build worktree at a time. Tasks that touch separate files and do not wait on each other can run in parallel, up to eight at once, each in its own worktree. [bin/task.sh](bin/task.sh) starts each one from the build branch's head and brings it back: it checks that the task stayed inside its own files, cherry-picks its commits, removes its worktree and branch, and confirms the folder is gone. If a cherry-pick conflicts it aborts it, and the lead records that task as not merged. Once a batch is back, the lead runs the repo's whole test suite before any task that depends on it starts.

A batch of parallel workers can exhaust a machine: eight workers each running a whole test suite once left 0.2 GB of 112 GB free. So in a batch each worker runs only the tests its task touches, capped with `--maxprocesses`, and the lead runs the whole suite once afterwards. Each task that starts a server gets ports of its own, and a list that every task adds a line to (a registry, an index) is left to the lead, who adds all the lines in one commit.

Build files go in `~/.claude/plans/<slug>-build/`: a copy of the plan, `status.md`, and folders for briefs, worker reports, logs and reviews.

A repo on a drive that does not record file owners (exFAT) makes git refuse it as "dubious ownership". The scripts then allow it for their own run through git's `GIT_CONFIG_*` variables, never in a config file.

### Briefs

Every worker gets a brief: the skill's worker rules ([templates/worker-rules.md](templates/worker-rules.md)) with this build's values filled in, then its task. The lead writes the values once (`briefs/_build.md`: the worktree, branch, main checkout, Python, Claude policy `allow` or `avoid`, tool notes and data rules) and a short file per task, and [bin/brief.py](bin/brief.py) puts them together. When `CLAUDE_POLICY` is `avoid` (or `NO_CLAUDE=1` is set, or a task opens with `Claude: avoid`), `brief.py` stamps `Claude: avoid` and a no-Claude rule into the brief so `dispatch.sh` and `review.sh` enforce it mechanically. It refuses to write a brief with a missing value (the lead writes `none` where the repo has none) or an unfilled placeholder such as `<SOME_PATH>`, which a worker would otherwise read as an instruction it cannot follow; code such as `Option<UUID>` in a task is left alone.

### Tasks are sized, and subscription headroom picks the primary worker

Each task's size decides **which models are qualified** for it, and [bin/usage.py](bin/usage.py)'s subscription-weighted **`WORKER ORDER:`** (`plan_multiplier × tightest_remaining_share`, with `LOW` and protected `RESERVE` pools held out) decides **which qualified pool runs first** whenever outside workers are allowed (so an active 20x Ultra, Max-20x or ProLite subscription with higher remaining effective capacity leads over a $20 1x Pro subscription; without the outside-worker permission rule, Claude subagents run every task):

| Size | What it covers | Qualified peers by allowance pool (ordered at runtime by `WORKER ORDER:`; Claude entries run only when `CLAUDE_POLICY` is `allow`) | After `WORKER ORDER:` pools (`allow` only) |
|---|---|---|---|
| Extra-hard | Deep architectural redesigns, tricky concurrency or race bugs, complex security or money invariants across modules, multi-repo or subtle algorithmic problems, or a hard task that stayed blocked | `claude`: Fable 5.2 (`high`, `allow` only); `codex`: `gpt-6.3-astra` (`xhigh`); `agy-gemini`: Gemini 4 Carbon (`high`) | Cursor API Fable 5.2, then `agy-claude` Opus 5.5 as last resort |
| Hard | Money, orders, accounts, state machines, migrations, cross-module refactors: anything where a mistake loses money or data | `claude`: Opus 5.5 (`high`, `allow` only); `agy-claude`: Opus 5.5 (`high`, `allow` only); `agy-gemini`: Gemini 4 Carbon (`medium`, or `high` first when you name it, omitting `medium`); `codex`: `gpt-6.3-astra` (`xhigh`) | Cursor API Opus 5.5 |
| Medium | Standard feature code, UI screens, endpoints, localized bug fixes, plumbing with real edge cases, tests that need thought | `claude`: Sonnet 5.5 (`high`, `allow` only); `agy-gemini`: Gemini 4 Neon (`high`); `codex`: `gpt-6.2-sol` (`xhigh`); `agy-claude`: Sonnet 5.5 (`high`, `allow` only) | Cursor API Opus 5.5 |
| Easy | Mechanical, fully specified changes such as renames, copy edits from given text, constants, or a test from a given table | Local model first when turned on; else `claude`: Sonnet 5.5 (`high`, `allow` only); `agy-gemini`: Gemini Helium (`gemini-helium-high`); `agy-claude`: Sonnet 5.5 (`high`, `allow` only); `cursor`: Grok 4.7 (`high,fast=true`); `codex`: `gpt-6.2-sol` (`xhigh`) | — |

If the repo has `.claude/agents/opus-high.md`, hard tasks on the `claude` pool use that agent. Codex uses GPT-6.3 Astra when it leads a build or takes an `extra-hard` or `hard` task, and GPT-6.2 Sol for `medium` and `easy`. A quick, easy job, such as the quick repair of a review finding or a rename, may go directly to agy Gemini Helium (`gemini-helium-high`) whenever outside workers are allowed and `agy-gemini` is `ok`. When two pools in `WORKER ORDER:` have nearly the same score and one carries the lead session, the lead prefers the other pool first so it preserves its own window. A task that comes back partial or blocked gets one follow-up attempt on the same worker, then moves up one size once (`easy` -> `medium` -> `hard` -> `extra-hard`), skipping any underlying model that already failed on that task across providers (moving straight to the next higher size if every available entry at the new size already ran on it, such as an `easy` task on Claude Sonnet 5.5 stepping straight to `hard` on Opus 5.5 when no other `medium` peer is available); it never gets a third try on the same model or size. An `extra-hard` task (whether it started there or moved up into it) has no bigger size: once it stays blocked after its one follow-up, or if no `extra-hard` runner can run, the lead records it as not done, holds tasks that depend on it, finishes independent work, and reports NOT READY rather than trying a weaker model. Fable also takes a ready `hard` task that would otherwise wait for a runner, as long as Claude's allowance rules let a Claude worker run, and never takes easy work.

No fallback list holds two models that draw on the same allowance. When an allowance is rate limited or nearly used up, the lead marks it down as a whole, so a second model on it would never be tried. agy's Claude and Gemini models have separate allowances, which is why agy can appear twice on a list; Cursor and Codex appear once per list. Cursor bills its Opus and Fable from a monthly allowance for API models that is apart from Grok's, so a rate limit on one of them marks down only those two.

Every model ID is in [bin/roster.sh](bin/roster.sh) and in the roster table in SKILL.md. The lead never picks a model outside that list and never falls back to `auto`.

### Outside workers

With your permission, Antigravity `agy`, Codex and Cursor take tasks alongside Claude subagents in the order `usage.py` ranks their subscription headroom (or whenever you name one for a build). They edit files unattended, so Claude Code's auto mode refuses to start them until you allow `bin/dispatch.sh` with a permission rule (see [Sign-in and permissions](#sign-in-and-permissions)). Without that rule, every task goes to a Claude subagent.

[bin/dispatch.sh](bin/dispatch.sh) starts one outside worker on one task and prints one line:

| Result | Meaning |
|---|---|
| `PASS` | The worker wrote its report, says its verification commands passed, and exited cleanly or was stopped after its handoff (the line says which) |
| `VERIFYFAIL` | The worker finished and says its checks failed |
| `FAIL`, `NOVERDICT`, `EMPTY` | The runner crashed, finished without a verdict, or printed nothing |
| `RATELIMITED`, `LOGGEDOUT` (exit 86) | Rate limited or out of credit, or the runner needs your login. The lead moves the task to the next runner at once |
| `TIMEOUT` (exit 87) | Still running at the deadline and stopped. The line says when the worker had already written its report and verdict |
| `NOTINROSTER`, `NOCLAUDE`, `NORUNNER` (exit 2) | Nothing was started: the model is not one of that runner's worker models in [bin/roster.sh](bin/roster.sh) (the line lists the allowed ones), a Claude runner or Claude model was given while Claude is excluded for model-related work (`NO_CLAUDE=1`, `_build.md` `CLAUDE_POLICY: avoid`, or `Claude: avoid` in the brief), or the runner is not installed. For a local model, also: no model named, the server does not answer or does not list the model, or the harness is missing |
| `LOCALOFF`, `NOTEASY`, `LOCALBUSY` (exit 2) | Nothing was started: local models are off, the brief is not `Tier: easy`, or that server is already running a task of this build |

The deadline follows the task's size: 120 minutes for `extra-hard`, 90 for `hard`, 60 for `medium`, 40 for `easy`. An agy worker that is still running three minutes after its report, verdict and log all stopped changing is stopped, since agy has sat idle after finishing until its deadline; the prompt tells every worker to write those two files last. A `PASS` verdict with an error exit or a missing report counts as `FAIL`. When the report and verdict were written before a timeout or a crash, the lead checks the work as it would a `PASS`, and keeps it if it holds up. A lock keeps the same task from being dispatched twice. The full transcript goes to a log file; the lead reads the short report the worker writes.

### Model-related research and AI model work

Anthropic's Usage Policy and Terms of Service prohibit using Claude (Claude Code, `claude -p`, API, or Claude models through third-party tools) to develop, train, fine-tune or distill competing AI/ML models or harvest synthetic training or reasoning data, and Anthropic's December 2026 AI-research safeguards block or downgrade LLM pretraining and foundational model R&D (pretraining data processing, tokenizers, model architectures, optimizers, scaling laws and compute multipliers) and cap public Claude models' AI-R&D progression from Fable 5.2 onward.

Whenever a plan, repository or request researches, designs, pretrains, trains, fine-tunes, post-trains, distills, quantizes, serves, routes, benchmarks or evaluates AI/ML/LLM models, generates or curates model-training or evaluation datasets, or works on tokenizers, model architectures, optimizers, scaling laws or model inference servers/harnesses — or whenever `NO_CLAUDE=1` (`on`) is set — the skill sets `CLAUDE_POLICY` to `avoid`:

- **Non-Claude lead required:** if the build is started inside Claude Code (or an `agy` or `cursor` session running a Claude model), it stops before setup and gives a single pasteable command to run the build under Codex `gpt-6.3-astra`, `agy` Gemini 4 Carbon (`high`), or `cursor-agent` Grok 4.7 with `NO_CLAUDE=1`.
- **Every Claude seat across every pool is off:** `claude` (subagents, `claude -p`, `fable` review fallback, plan-named Claude reviewers), `agy-claude` (`claude-opus-5-5-high`, `claude-sonnet-5-5-high`), and Cursor's monthly API Claude models (`claude-fable-5-2-high`, `claude-opus-5-5-high`) are all excluded. Every tier still has non-Claude peers across `codex` and `agy-gemini` (plus `cursor` Grok and local models on `easy`).
- **Enforced on disk by the scripts:** `briefs/_build.md` records `## CLAUDE_POLICY` as `avoid`, [bin/brief.py](bin/brief.py) writes `Claude: avoid` and a no-Claude worker rule into every brief, [bin/usage.py](bin/usage.py) (`NO_CLAUDE=1`, `--no-claude`, or `--build <build>`) excludes `claude` and `agy-claude` from `WORKER ORDER:`, [bin/preflight.sh](bin/preflight.sh) (`--no-claude` or `NO_CLAUDE=1`) skips all Claude checks and live probes, [bin/dispatch.sh](bin/dispatch.sh) refuses any Claude runner or model with `NOCLAUDE` (exit 2), and [bin/review.sh](bin/review.sh) skips `fable` with `NOCLAUDE` so an unavailable Codex review seat stays empty rather than falling back to Claude. In a non-Claude-led mixed `allow` build, an individual task file (`<task>.task.md`) can also add `Claude: avoid` to block Claude on that task alone.

Ordinary application, web, UI, database, DevOps and domain builds unrelated to building, training, distilling, serving or researching AI models use `CLAUDE_POLICY: allow`.

### Cursor's CLI is now the Grok CLI

Since December 2026, `cursor-agent` starts the Grok CLI (`cursor-agent --version` prints `grok ...`). It ignores the old `--mode` and `--force` flags, refuses an `--add-dir` folder it has not been told to trust, and a headless run cannot approve a shell command or a read outside its workspace, so it waits and ends with no report. The scripts work around each of these. The Cursor reviewer gets the review packet copied into its checkout, plan mode, and no shell, subagent or web tools. A Cursor worker's build folder is trusted first, with no model call, and the worker runs with `--always-approve`. With the classic Cursor CLI, the scripts use the old flags.

### Local models

A model on your own machine can take easy tasks, at no cost in allowance. This is off until you turn it on with `LOCAL_WORKERS=on` in `local.env`, or by telling the lead to use local models. You also name the model for the server you run (`OLLAMA_MODEL`, `LMSTUDIO_MODEL`, `LEMONADE_MODEL`, or `LOCAL_MODEL` for any other OpenAI-compatible `/v1` server such as `llama.cpp`'s `llama-server`, vLLM, SGLang or `loom-serve`); a server with no model named is not used, and the lead never picks one. Name at most one server per GPU, so two servers do not compete for the same memory.

- Only easy tasks. `dispatch.sh` refuses a brief without a `Tier: easy` line.
- The local model is tried first. Anything other than a verified `PASS` sends the task straight to the first available `easy` worker from `WORKER ORDER:`, with no second local attempt.
- One task per server at a time, since a server shares one machine's memory.

A harness drives the model: OpenCode (`LOCAL_HARNESS=opencode`, supporting both OpenCode 1.x and 2.x with `--standalone`) or Qwen Code (`LOCAL_HARNESS=qwen`), through the server's Chat Completions endpoint, or the Codex CLI (`LOCAL_HARNESS=codex`), through its Responses endpoint. When `LOCAL_HARNESS` is not set, the first of `opencode`, `qwen` and `codex` on your `PATH` is used. OpenCode and Qwen Code work with every OpenAI-compatible local server; recent Codex CLI releases (`0.178+`) removed Chat Completions support and require `/responses` (supported by Ollama and LM Studio, not by most standalone `/v1/chat/completions` servers or Lemonade's cloud proxy). Each harness runs with a temporary, isolated settings folder made fresh for each task and removed afterwards, never your `~/.codex`, `~/.qwen` or `~/.config/opencode` (nor OpenCode v2's background service or external skills, nor a repository's `.qwen` or `opencode.json`), and `LOCAL_API_KEY` is passed only through environment variables rather than written into configuration files or CLI arguments. Your own settings would bring along skills, MCP servers and memories: Codex with a full `~/.codex` once sent a 137,599-token request, more than a small model's context holds. Workers still read the repository's `CLAUDE.md` and `AGENTS.md` as their brief instructs. OpenCode's subagent, skill, web search and web fetch tools are off, and in OpenCode v2 the model's `limit` (`context` and `output`) is sized from the server's reported context (preferring loaded context over maximum context, or `LOCAL_CONTEXT` and `LOCAL_MAX_OUTPUT`) so a 128K server does not compact early and a 32K server is not sent an oversized output limit. The server's context must hold the harness's first request (3,000 to 15,000 tokens) plus the work; `preflight.sh` checks context when the server reports it (Ollama's `/api/ps`, LM Studio's `/api/v0/models`, or `/models`) and flags anything under 32,768.

A local model does not know its own name, and its harness tells it that it is Codex, Qwen or OpenCode, so `dispatch.sh` gives it the exact `Co-Authored-By:` line for its commits.

Tested on Windows with `qwen3.8:27b` on Ollama (Codex and Qwen Code, 2026-11-17) and with `Qwen/Qwen4-35B-A3B` on a direct OpenAI-compatible server (`loom-serve`, `:8080/v1`) and Lemonade (`:13305/api/v1`) driven by OpenCode v2 (`2.5.1`) and Qwen Code (`0.27.4`) (2026-12-20). LM Studio has only had its preflight checked (see [TODOS.md](TODOS.md)).

### Allowance check

[bin/usage.py](bin/usage.py) shows how much each runner has left in each window (5-hour, weekly, monthly), when it resets, its subscription tier multiplier, and the resulting `WORKER ORDER:` from most effective headroom left to least.

| Line | Read from | Covers |
|---|---|---|
| `claude` | quota-cli | the lead and every Claude subagent, the Fable review seat included |
| `codex` | quota-cli | Codex as reviewer and as worker |
| `cursor` | quota-cli, or `cursor-agent usage --json` when quota-cli cannot read it | Cursor's monthly plan: the Cursor reviewer and Cursor Grok |
| `agy-gemini` | quota-cli (Gemini pool) | agy Gemini 4 Carbon, Gemini 4 Neon and Gemini Helium |
| `agy-claude` | quota-cli (Claude/GPT pool) | agy Opus and Sonnet |

quota-cli reads each tool's saved login without changing it. It reads agy's own login from version 0.4.0. If quota-cli cannot read agy and Hermes is installed, Hermes (`hermes usage`) fills in the two agy lines, so you don't need Hermes. quota-cli cannot find the Grok CLI's login, so the `cursor` line then comes from `cursor-agent usage --json`. Each runner's subscription tier is read from the CLI when reported (`quota-cli`'s `accountLabel`, `cursor-agent`'s `plan`, Hermes's `plan`) or from `CLAUDE_PLAN`, `CODEX_PLAN`, `CURSOR_PLAN` and `AGY_PLAN` in `local.env` (for example `AGY_PLAN=ultra` for 20x, `max_5x` for 5x, `pro` for 1x, or an explicit `<N>x`), and multiplied by its tightest remaining window share (`~<eff>x left`, in $20-Pro equivalents) so a 20x subscription with 60% left (`~12.0x`) ranks ahead of a 1x Pro subscription with 95% left (`~1.0x`). Two allowances show in no line: Cursor's Opus and Fable, which Cursor bills monthly apart from Grok (`preflight.sh --live` checks them), and agy's AI credits, which can run out while its windows show room. A line is `LOW` when any window has 10% or less left, `RESERVE` when one has 25% or less and none is `LOW`, `unknown` when its numbers could not be read, and `ok` otherwise. The check only reads, usually takes about 10 seconds (80 at most), and never stops a build. Anything in the tools' output that looks like an email address, a login token or a home folder is hidden.

The lead runs the check at setup, before each milestone review, after any `RATELIMITED` result, and at the end. For each task, the lead picks the first pool in `WORKER ORDER:` that has a qualified model for that task's size. A `LOW` pool is omitted from `WORKER ORDER:` and treated as rate limited before it is tried, returning once a later check shows it `ok`. `RESERVE` keeps what is left for the seats that must not run dry: while a milestone review is still to come, `usage.py` holds `RESERVE` pools that carry a reviewer or lead (`codex`, `cursor`, `agy-gemini`, `claude`) out of `WORKER ORDER:` (`agy-claude` carries neither, so it stays in `WORKER ORDER:`). If `WORKER ORDER:` is `none` and `claude` is at `RESERVE` rather than `LOW`, Claude workers run one at a time so the lead has enough to finish. Reviewers run even when `LOW`, Codex included; only a Codex that is out (a window at 0%, or rate limited during its review) gives its seat to Fable. An `unknown` line is never treated as `LOW` and remains available after known higher-capacity `WORKER ORDER:` pools. The first and last checks go in the final report, so you can see what the build used.

Allowance that is about to reset is spent, not saved: when any pool is `LOW` or `RESERVE` only because of a weekly or monthly window with `>0%` left that resets within 8 hours (while its 5-hour window, if any, is `ok`), `usage.py` keeps it in `WORKER ORDER:` so that expiring quota is used rather than lost. The 5-hour window still counts, because running it out stops a lead on that pool as well. And nothing waits for a runner while another seat can take the task: a ready `hard` task whose `hard` pools are all unavailable or busy may step up to a Claude Fable 5.2 worker when `claude` can still run one.

### Rate limits partway through a task

A runner can still run out between allowance checks. When a worker hands back no verdict, `dispatch.sh` searches the last 4,000 bytes of its log for messages such as "rate limit", "usage limit", "You've hit your 5-hour limit", "429", "out of credits" or "AI credits balance is too low". A match makes the result `RATELIMITED`, and the lead moves the task to the next runner without waiting. A login message ("not logged in", "authentication required") makes it `LOGGEDOUT`, rerouted the same way. [bin/review.sh](bin/review.sh) does the same for reviewers.

### Milestone reviews

At the end of each milestone the lead runs the full test suite, pins the head commit, and makes a throwaway checkout of it. It writes a review packet with the diff, the commit list and a brief. The brief lists the files that carry money, records or state first, so a reviewer that runs short of time has already read those. [bin/review.sh](bin/review.sh) then runs three reviewers at the same time:

| Reviewer | Model | Kept read-only by | Stopped after |
|---|---|---|---|
| Codex | `gpt-6.2-sol`, reasoning `xhigh` | Codex's read-only sandbox | 45 minutes |
| Cursor | `grok-4.7[context=256k,reasoning_effort=xhigh,fast=false]` | plan mode, with its shell, subagent and web tools removed; it reads a copy of the packet placed in its checkout | 45 minutes |
| agy | Gemini 4 Carbon (high) | a hook, [bin/agy-readonly-guard.mjs](bin/agy-readonly-guard.mjs), that allows only file reading, listing and search tools | 90 minutes |
| Fable, in Codex's seat when Codex is out (`CLAUDE_POLICY: allow` only) | Claude Fable 5.2, effort high: a subagent of the lead, or `claude -p` through `review.sh` for a lead without subagents | told to change nothing; through `review.sh`, plan mode with only the Read, Grep and Glob tools | 45 minutes |

A review usually takes 10 to 30 minutes. Reviewers are sometimes wrong, so the lead checks each finding against the code itself. A big problem gets one repair and no second review round; the repair is reviewed with the next milestone, and the lead checks the last milestone's repairs itself. Big means money moving wrongly, data lost or written where it must not be, a false or misleading sentence on a screen, a security hole, failing tests or build, a screen that visibly misses its approved design, or a change that does not do what the plan says. Smaller findings go on the follow-up list.

If a reviewer cannot run, the others carry on and the lead records what that reviewer did not read. A reviewer that failed at startup or on a connection error, not a timeout, may run once more. The lead never writes the missing review itself or swaps in another model, except Codex's seat when `CLAUDE_POLICY` is `allow` (under `avoid`, an unavailable Codex seat stays empty and `review.sh` skips `fable` with `NOCLAUDE`). Reviewers run at the same time, and each report reaches `reviews/` only when all of them have finished, so none can read another's. You can run some of the reviewers by naming them, for example `review.sh m1 <checkout> <build> carbon` for a Carbon review alone, or `review.sh m1 <checkout> <build> fable cursor carbon` when Codex is out in an `allow` build and the lead has no subagents. If the plan names an extra reviewer, such as Claude Opus 5.5, the lead runs it only when `CLAUDE_POLICY` is `allow`.

### The lead checks what workers claim

A clean exit proves nothing, so after each task the lead reads the worker's commits and reruns the tests the worker says passed. It also confirms that your main checkout is still clean and that the base branch has not moved.

### It runs to the end without asking

The build runs from setup to the final report without waiting for you. When the plan leaves a decision open, the lead picks the option the plan, the repo's docs or the code already point to, and otherwise the one easiest to undo. Where money, records or credentials are involved, it picks the option that does less. Each choice goes under "Lead's choices" in `status.md`, is marked in its commit message, and is sent to you in a message with the other options. If you answer differently, your answer becomes a new task.

Saying "stop" or "wait" in the conversation pauses the build. Pushing, merging, deploying, opening a pull request, and anything involving real money or real credentials wait for your word; the final report lists them as next steps you can take.

A task that stays blocked, or a repair that fails, does not stop the build either. The lead undoes the failed attempt with `git revert`, carries on with everything else, and reports the build as NOT READY with the evidence.

### Resume, or hand the lead to Codex

Since the state is on disk, `/build-with-agents resume <build folder>` picks a build up where it stopped. For each task still marked as running, the lead checks whether the work landed and verifies it if so. If not, it makes sure no worker is still running that task before it dispatches it again. Finished work is never redone.

If Claude Code's own usage runs out, the lead stops along with its workers. You can resume when the window resets, or start Codex as the lead from a terminal in the worktree. Codex reads the same SKILL.md and status file and sends every task through `dispatch.sh`. The command is in SKILL.md under "Resume". Cursor or agy can lead the same way. Codex's approval check may stop the reviews because they send your code to other providers, so a Codex lead asks you once, at setup, which providers may receive it.

### Shared clusters

On a shared cluster's login node (a host name that starts with `login`, as on NERSC or TACC), the lead only reads and edits files, uses git, and submits and watches jobs. Workers, reviewers, parallel pools and `pytest -n auto` go into an `sbatch` job or a `salloc` session instead.

### Final report

Before reporting, the lead commits the follow-up list to the repo's `TODOS.md`, checks the worktree for uncommitted files, removes it, and confirms its folder is gone. It then switches your main checkout to the build branch, so you can run the work from the folder you already use. If that checkout has uncommitted work, or a running program is using it, the lead leaves it on its current branch and says so.

The report covers what now works (with screenshots for screen changes), every choice the lead made, the branch and its commits, the test results the lead ran itself, each review and its repairs, the allowance used, what was not done, and a READY or NOT READY verdict with the one next step you can take.

### Runner checks and deadlines

[bin/preflight.sh](bin/preflight.sh) prints one line per runner: whether it is installed and logged in, its version (for Cursor, whether it is the Grok CLI), and whether every model in the roster is available to it. When local models are on, it adds one line per configured server: whether it answers and lists the named model, which harness drives it and its version, and the context window when the server reports it. It also says when agy's copy of the skill is out of date. With `--live` it also asks each reviewer model, `claude -p`, Cursor's Opus and Fable, and each enabled local server for one word, which takes two to four minutes; a Cursor model that is out of its monthly allowance answers at once and costs nothing. A runner that is down is marked in `status.md` and routed around.

Every outside call has a deadline. GNU `timeout` is not used: on Windows it often stops only the wrapper and leaves agy, Node or Codex running, and macOS does not have it. [bin/deadline.sh](bin/deadline.sh) stops the whole process tree instead. Under Git Bash it uses `taskkill`. On Linux and macOS it starts each call in a process group of its own and stops the group. Linux does this with `setsid`; macOS has no `setsid`, so it uses the Perl that ships with macOS.


## Sign-in and permissions

You log each runner in yourself: `codex login`, `cursor-agent login`, and opening `agy` once. The skill never handles those credentials.

Reviews need no extra permission. Outside workers do: Claude Code's auto mode will not let cursor-agent, agy, codex or `claude -p` edit files on their own until you allow `bin/dispatch.sh` with a permission rule in `~/.claude/settings.json` or the repo's `.claude/settings*.json`. Without that rule, every task stays with a Claude subagent.

On Windows, cursor-agent is expected at `%LOCALAPPDATA%\cursor-agent\cursor-agent.cmd` and agy at `%LOCALAPPDATA%\agy\bin\agy.exe`. On macOS and Linux they are looked for on your PATH, then in `~/.local/bin`, where their installers put them. Set `CURSOR_AGENT` or `AGY` if yours are somewhere else.

## Settings

The allowance check reads these from the environment, or from `local.env` next to SKILL.md (git ignores that file):

| Setting | Default | What it does |
|---|---|---|
| `USAGE_LOW_PCT` | 10 | A runner is `LOW` at or below this percent left in any window |
| `USAGE_RESERVE_PCT` | 25 | A runner is `RESERVE` at or below this percent left in any window, when none is `LOW`. Set it at or below `USAGE_LOW_PCT` (for example `0` after the last milestone review) to turn `RESERVE` off |
| `CLAUDE_PLAN`, `CODEX_PLAN`, `CURSOR_PLAN`, `AGY_PLAN` | from CLI, or `1x` | Subscription tier or multiplier (`pro_500` = `50x`; `ultra` / `max_20x` / `chatgpt_pro` / `pro_200` / `prolite` / `enterprise` = `20x`; `max_5x` / `pro_100` / `team_premium` = `5x`; `pro+` = `3x`; `team` / `business` = `2x`; `pro` / `plus` = `1x`; `free` = `0.25x`; or an explicit `0.1x` to `100x`). Useful when a CLI does not report its plan tier (as `agy` does not today) |
| `USAGE_LEAD` | `claude` (`none` when `NO_CLAUDE` is on) | Pool carrying the active lead session (`claude`, `codex`, `cursor`, `agy-gemini`, `agy-claude`, or `none`), so `RESERVE` protects the lead's own pool |
| `NO_CLAUDE` | `off` | `on` / `1` / `avoid` excludes every Claude runner and model (`claude`, `agy-claude`, Cursor's Opus and Fable, and the `fable` review seat), as required for model-related research and AI model work |
| `QUOTA_CLI` | `quota-cli` on PATH, then `~/.cargo/bin`, then `~/.local/bin` | Path to quota-cli |
| `QUOTA_WATCH` | none | A Python file defining `run_quota_cli(None)`, tried before quota-cli. Useful when quota-cli misreads Cursor on Windows |
| `HERMES` | `hermes` on PATH, then `%LOCALAPPDATA%\hermes\bin` on Windows or `~/.local/bin` elsewhere | Path to Hermes, which is optional |
| `CURSOR_AGENT` | where `bin/roster.sh` looks | Path to cursor-agent, asked for Cursor's allowance when quota-cli cannot read it |

Local models are set the same way, from the environment or `local.env`:

| Setting | Default | What it does |
|---|---|---|
| `LOCAL_WORKERS` | `off` | `on` lets local models take easy tasks |
| `LOCAL_HARNESS` | first of `opencode`, `qwen`, `codex` on `PATH` | `opencode`, `qwen` or `codex`: the program that drives every local model |
| `OLLAMA_MODEL`, `LMSTUDIO_MODEL`, `LEMONADE_MODEL`, `LOCAL_MODEL` | none | The model each server runs, exactly as it lists it at `<url>/models`, for example `qwen3.8:27b` or `Qwen/Qwen4-35B-A3B`. A server with none is not used |
| `OLLAMA_URL` | `http://localhost:11434/v1` | Ollama's OpenAI-compatible address |
| `LMSTUDIO_URL` | `http://localhost:1234/v1` | LM Studio's |
| `LEMONADE_URL` | `http://localhost:13305/api/v1` | Lemonade's |
| `LOCAL_URL` | `http://localhost:8080/v1` | Any other OpenAI-compatible local server (`llama.cpp`, vLLM, SGLang, `loom-serve`) |
| `LOCAL_API_KEY` | `local` | API key sent to the local server (keeps a real `OPENAI_API_KEY` from being sent) |
| `LOCAL_CONTEXT`, `LOCAL_MAX_OUTPUT` | from server, or `131072` / `min(32768, context/4)` | Context and max output token limits passed to OpenCode v2 |

The other scripts read these environment variables:

| Variable | Default | What it does |
|---|---|---|
| `DISPATCH_TIMEOUT` | by the brief's tier: 7200 extra-hard, 5400 hard, 3600 medium, 2400 easy | Seconds before an outside worker is stopped; set, it applies to every tier |
| `DISPATCH_DONE_GRACE` | 180 | Seconds an agy worker may keep running after its report, verdict and log stop changing; 0 turns this off |
| `DISPATCH_EFFORT` | `high` | Effort for `claude -p` workers |
| `REVIEW_TIMEOUT` | 2700 | Seconds before the Codex, Cursor and Fable reviews are stopped |
| `CARBON_REVIEW_TIMEOUT` | 5400 | Seconds before the agy Carbon review is stopped |
| `CODEX_REVIEW_MODEL`, `CODEX_REVIEW_EFFORT`, `CURSOR_REVIEW_MODEL`, `CARBON_REVIEW_MODEL`, `FABLE_REVIEW_MODEL`, `FABLE_REVIEW_EFFORT` | see `bin/roster.sh` | Reviewer models. `auto`, and any model with "astra" in its name, are ignored |
| `CURSOR_AGENT`, `AGY` | under `%LOCALAPPDATA%` on Windows; on PATH, then in `~/.local/bin`, elsewhere | Where cursor-agent and agy are installed |

If `repo-notes.local.md` exists next to SKILL.md, the lead reads the section for the repo it is building and copies its tool notes and data rules into the build's brief values (`briefs/_build.md`), so every worker's brief carries them. Git ignores this file too.

## Files

| Path | What it is |
|---|---|
| `SKILL.md` | The runbook the lead follows |
| `bin/dispatch.sh` | Runs one task on one outside worker |
| `bin/brief.py` | Writes a worker's brief from the worker rules, the build's values and the task |
| `bin/task.sh` | Starts a parallel task in its own worktree, and brings it back |
| `bin/review.sh` | Runs the milestone reviewers |
| `bin/usage.py` | The allowance check |
| `bin/preflight.sh` | Checks each runner before a build |
| `bin/roster.sh` | Every model ID, where cursor-agent and agy live, and the local-model settings |
| `bin/deadline.sh` | Deadlines that stop a whole process tree |
| `bin/agy-readonly-guard.mjs` | Keeps the agy reviewer read-only |
| `templates/` | The status file, worker rules and review brief that the lead fills in |
| `install.sh` | Installs the skill for Codex, Cursor and agy, and installs quota-cli |
| `VERSION`, `CHANGELOG.md` | Current release version and release history |
| `TODOS.md` | Known follow-ups |
