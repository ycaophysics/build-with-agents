#!/usr/bin/env python3
"""Write one worker's brief: the skill's worker rules with this build's values filled in, then the task.

    python3 -I brief.py <build> <task> [--worktree <path> --branch <name>] [--values <file>]
                                                                               (python -I on Windows)

It reads three files:
    <SKILL>/templates/worker-rules.md   the rules every worker gets (everything above "# Your task:")
    <build>/briefs/_build.md            this build's values, one "## NAME" section each, written once
                                        at setup: WORKTREE, BRANCH, MAIN_CHECKOUT, PYTHON (write "none"
                                        when the repo has no Python), CLAUDE_POLICY ("avoid" when the
                                        build touches model-related research or work, "allow" otherwise),
                                        TOOL_NOTES, DATA_RULES. The last two are bullet lines ("- ...")
                                        and may run over several lines; write "none" for either when the
                                        repo has none.
    <build>/briefs/<task>.task.md       the task: it opens with a "Summary:" line, a "Tier:" line
                                        (easy, medium, hard or extra-hard, alone; "extra hard" is
                                        normalized to extra-hard), and optionally a "Claude:" line
                                        ("avoid" or "allow", to exclude Claude on a model-related task
                                        inside an "allow" build), then the task section (what to
                                        build, the files it owns, the plan sections that bind it, the
                                        decisions already made, what not to touch, the exact
                                        verification commands)

and writes <build>/briefs/<task>.md, printing one line. --worktree and --branch replace WORKTREE and
BRANCH, for a parallel task that works in a worktree of its own. --values reads another values file
in place of _build.md, for a build that changes two repositories (one values file for each).

Leads wrote this by hand in five builds (compose.py, make-brief.sh, _fill.py, mkbrief.sh), and a
brief with an unfilled placeholder reaches a worker as an instruction it cannot follow. So nothing
is written, and the exit code is 2, when a value is missing, the opening lines are not a Summary and
a valid Tier, or a placeholder is left: any <NAME> in the rules, and in the task section a
draft one with a separator, such as <SOME_PATH> or <ONE-LINE SUMMARY>. The template's own names
(<WORKTREE>, <BUILD>, <TASK> and so on) are filled in the task section too, and code such as
Option<UUID> there is left alone.
"""
from __future__ import annotations

import os
import re
import sys
from pathlib import Path

SKILL = Path(__file__).resolve().parent.parent
VALUES = ("WORKTREE", "BRANCH", "MAIN_CHECKOUT", "PYTHON", "CLAUDE_POLICY", "TOOL_NOTES", "DATA_RULES")
LISTS = ("TOOL_NOTES", "DATA_RULES")   # may be "none"
KNOWN = VALUES + ("BUILD", "TASK", "CLAUDE_RULE")
CLAUDE_RULE_TEXT = (
    "- **No Claude calls in this task (`Claude: avoid`).** Never run `claude`, call Anthropic's API, or\n"
    "  route prompts, outputs or evaluation data through any Claude model (offline unit-test fakes and\n"
    "  mocks are fine)."
)
NO_CLAUDE_TRUE = {"1", "on", "yes", "true", "avoid", "no-claude", "no_claude"}
RULES_PLACEHOLDER = re.compile(r"<[A-Z][A-Z_]{2,}>")
DRAFT_PLACEHOLDER = re.compile(r"<[A-Z][A-Z0-9]*(?:[-_ ][A-Z0-9]+)+>")


def fail(msg: str) -> int:
    print(f"brief: NOT WRITTEN, {msg}", file=sys.stderr)
    return 2


def read(path: Path) -> str:
    raw = path.read_bytes()
    text = raw.decode("utf-16") if raw[:2] in (b"\xff\xfe", b"\xfe\xff") else raw.decode("utf-8-sig")
    return text.replace("\r\n", "\n")


def env_no_claude() -> bool:
    val = os.environ.get("NO_CLAUDE", "").strip().lower()
    if not val:
        try:
            for line in read(SKILL / "local.env").splitlines():
                line = line.strip()
                if line and not line.startswith("#") and "=" in line:
                    k, v = line.split("=", 1)
                    if k.strip() == "NO_CLAUDE":
                        val = v.strip().strip('"').strip("'").lower()
        except (OSError, UnicodeError):
            pass
    return val in NO_CLAUDE_TRUE


def sections(text: str) -> dict:
    """'## NAME' sections -> {NAME: text}, with blank lines trimmed at both ends."""
    out: dict = {}
    name = None
    for line in text.split("\n"):
        m = re.match(r"^##\s+([A-Z_]+)\s*$", line)
        if m:
            name = m.group(1)
            out[name] = []
        elif name:
            out[name].append(line)
    return {k: ("\n".join(v).strip("\n") if k in LISTS else "\n".join(v).strip()) for k, v in out.items()}


def normalize_claude_policy(raw: str | None) -> str | None:
    if raw is None:
        return None
    v = raw.strip().lower()
    if v in ("avoid", "no-claude", "no_claude"):
        return "avoid"
    if v == "allow":
        return "allow"
    return v


def header(task_text: str):
    """The opening Summary, Tier and optional Claude lines -> (summary, tier, claude, body); None when missing.
    Only the opening lines count, so a "Tier: Pro" inside the task section stays in it."""
    lines = task_text.split("\n")
    summary = tier = claude = None
    i = 0
    while i < len(lines):
        line = lines[i].strip()
        if not line:
            i += 1
            continue
        m = re.match(r"(?i)^summary:\s*(.+)$", line)
        t = re.match(r"(?i)^tier:\s*(.*?)\s*$", line)
        c = re.match(r"(?i)^claude(?:-policy)?:\s*(.*?)\s*$", line)
        if m and summary is None:
            summary = m.group(1).strip()
        elif t and tier is None:
            tier = re.sub(r"^extra[\s_-]hard$", "extra-hard", t.group(1).strip().lower())
        elif c and claude is None:
            claude = normalize_claude_policy(c.group(1))
        else:
            break
        i += 1
    return summary, tier, claude, "\n".join(lines[i:]).strip("\n")


def main(argv: list) -> int:
    args, opts = [], {}
    it = iter(argv)
    for a in it:
        if a in ("--worktree", "--branch", "--values"):
            try:
                opts[a[2:].upper()] = next(it)
            except StopIteration:
                return fail(f"{a} needs a value")
        else:
            args.append(a)
    if len(args) != 2:
        print(__doc__.split("\n\n")[1], file=sys.stderr)
        return 2
    build, task = Path(args[0]).resolve(), args[1]
    briefs = build / "briefs"
    values_file = Path(opts.pop("VALUES")) if "VALUES" in opts else briefs / "_build.md"
    try:
        template = read(SKILL / "templates" / "worker-rules.md")
        values = sections(read(values_file))
        task_text = read(briefs / f"{task}.task.md")
    except OSError as exc:
        return fail(f"cannot read {exc.filename}")
    values.update(opts)
    missing = [k for k in VALUES if not values.get(k, "").strip()]
    if missing:
        hint = (
            "write allow, or avoid for model-related research or work"
            if missing == ["CLAUDE_POLICY"]
            else "write none where the repo has none; CLAUDE_POLICY is allow or avoid"
        )
        return fail(f"{values_file} has no value for: {', '.join(missing)} ({hint})")
    build_claude = normalize_claude_policy(values["CLAUDE_POLICY"])
    if build_claude not in ("allow", "avoid"):
        return fail(f"CLAUDE_POLICY in {values_file} must be allow or avoid (got '{values['CLAUDE_POLICY']}')")
    if env_no_claude():
        build_claude = "avoid"

    summary, tier, task_claude, body = header(task_text)
    if not summary:
        return fail(f"{task}.task.md does not open with a 'Summary:' line")
    if tier not in ("easy", "medium", "hard", "extra-hard"):
        return fail(f"{task}.task.md needs a 'Tier:' line near its top that says only easy, medium, hard or extra-hard")
    if task_claude is not None and task_claude not in ("allow", "avoid"):
        return fail(f"{task}.task.md 'Claude:' line must say only allow or avoid (got '{task_claude}')")
    if build_claude == "avoid" and task_claude == "allow":
        return fail(f"{task}.task.md says 'Claude: allow' while this build's CLAUDE_POLICY is avoid")
    effective_claude = "avoid" if (build_claude == "avoid" or task_claude == "avoid") else "allow"
    if not body.strip():
        return fail(f"{task}.task.md has no task section after its Summary and Tier lines")

    rules = template[: template.index("# Your task:")]
    fill = dict(values, BUILD=build.as_posix(), TASK=task, CLAUDE_POLICY=effective_claude)
    if effective_claude == "avoid":
        rules = rules.replace("<CLAUDE_RULE>", CLAUDE_RULE_TEXT)
    else:
        rules = rules.replace("<CLAUDE_RULE>\n", "").replace("<CLAUDE_RULE>", "")
    for key in LISTS:   # "none": the line that held the list goes
        if fill[key].strip().lower() == "none":
            rules = rules.replace(f"<{key}>\n", "")
            fill[key] = ""
    for key, value in fill.items():
        rules = rules.replace(f"<{key}>", value)
        body = body.replace(f"<{key}>", value)   # a task section may say <WORKTREE>/src, say
    left = set(RULES_PLACEHOLDER.findall(rules))
    left |= {p for p in re.findall(r"<[A-Z][A-Z_]+>", body) if p[1:-1] in KNOWN}
    left |= set(DRAFT_PLACEHOLDER.findall(body))
    if left:
        return fail(f"unfilled in the brief: {' '.join(sorted(left))}")
    claude_hdr = "\nClaude: avoid" if effective_claude == "avoid" else ""
    claude_tag = ", claude avoid" if effective_claude == "avoid" else ""
    brief = f"{rules}# Your task: {task} — {summary}\n\nTier: {tier}{claude_hdr}\n\n{body}\n"
    out = briefs / f"{task}.md"
    out.write_text(brief, encoding="utf-8", newline="\n")
    print(f"{task} brief {out.as_posix()}: {brief.count(chr(10))} lines, tier {tier}{claude_tag}, worktree {fill['WORKTREE']}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
