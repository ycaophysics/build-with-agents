# Follow-up list

The follow-ups the Codex and Carbon reviews of commit 6aba0fb found (2026-11-11) are fixed. The
items below are still open.

## From the December 2026 update (2026-12-16)
- Cursor workers on the Grok CLI have not run end to end. dispatch.sh now trusts the build folder
  first (`--trust --workspace <build> --list-models`, which records trust with no model call) and
  passes `--always-approve`, the Grok CLI's documented flag for an unattended run, in place of
  `--force`. A scratch test of auto-approved runs was refused by Claude Code's auto mode. The first
  Cursor worker in a build will show whether it works.
- dispatch.sh stops an agy worker 180 seconds after its report, verdict and log all stop changing
  (agy is the only runner seen idling after it finished). The grace is a guess; watch for a worker
  stopped while it was still committing, and for other runners that idle.
- review.sh's `fable` seat ran on a scratch repo with Sonnet 5.5 in its place. It has not yet run
  in a build on Fable 5.2. A Claude Code lead uses a Fable subagent for that seat first.
- The agy Carbon review of this update (2026-12-16) asked for an automatic second run of a
  reviewer that fails at startup; SKILL.md leaves that to the lead, once. Its other findings were
  fixed, except two the lead kept on purpose: the spend-before-reset rule (two owner corrections)
  and the manual rerun of a failed reviewer.
- A build that changes two repositories has runbook guidance only (a values file and a review run
  per repository). Most of December's lab builds spanned two (the lab and its records), so a
  script may be worth it.
- Leads that were not Claude Code (Codex and agy) drifted from the status template in December.
  No script keeps `status.md` for them.
- Not decided: on 2026-12-16 the owner asked a research session to run Codex with "fast" on. Codex
  CLI 0.178 lists `fast_mode` and `ultrafast_mode`. Whether builds should use it was not said.

## From the Fable 5.2 and GPT-6 Astra reviews of the roster (2026-11-12)
- Allowance is tracked per runner, not per billing pool. Cursor bills its API models (Opus, Fable)
  from a monthly allowance apart from Grok's: on 2026-12-16 both were out until 12/21 while Grok
  answered. The rules now mark down only Cursor's Opus and Fable on their rate limit, and
  `preflight.sh --live` checks them, but no source gives their allowance as a number:
  `cursor-agent usage --json` reports one monthly figure for the plan.
- GPT-6.1 Terra at high had the highest bug recall on MacroscopeBench in November; worth a
  side-by-side review trial before it takes any seat.

## Local models (2026-11-17)
- LM Studio and Lemonade have never run a task end to end, with Codex or Qwen Code. Only their
  preflight lines were seen (LM Studio answered without the model; Lemonade was not running). To
  be tested on their newer versions.
- Tested only on Windows, and only with Ollama. Not run on macOS or Linux.
- Codex and Qwen Code each ran the three easy tasks once, and one or two of them again; that is too few to
  say how often a local model's PASS is wrong. Once, the model copied its commit line as `<noreply @localhost>`.
- Qwen Code was tested at 0.27.4 only. Its flags (`--auth-type`, `--openai-base-url`,
  `--add-dir`, `QWEN_HOME`) and the settings in the throwaway home (`memory.*`) may change.
- OpenCode was checked at 1.19.6 only, and only that a fresh config resolves the named model
  (`opencode models` listed `localrt/qwen3.8:27b`) and ignores a project `opencode.json`. It has
  not run a task. Its flags (`--pure`, `--auto`, `--dir`, `OPENCODE_CONFIG_CONTENT`,
  `OPENCODE_DISABLE_PROJECT_CONFIG`) and the `provider` config shape may change.
- Preflight shows the loaded context for Ollama only; LM Studio and Lemonade do not report it the
  same way.
