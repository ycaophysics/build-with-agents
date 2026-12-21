#!/usr/bin/env python3
"""Write one worker's brief: the skill's worker rules with this build's values filled in, then the task.

    python3 -I brief.py <build> <task> [--worktree <path> --branch <name>] [--values <file>]
                                                                               (python -I on Windows)

It reads three files:
    <SKILL>/templates/worker-rules.md   the rules every worker gets (everything above "# Your task:")
    <build>/briefs/_build.md            this build's values, one "## NAME" section each, written once
                                        at setup: WORKTREE, BRANCH, MAIN_CHECKOUT, PYTHON (write "none"
                                        when the repo has no Python), TOOL_NOTES, DATA_RULES. The last
                                        two are bullet lines ("- ...") and may run over several lines;
                                        write "none" for either when the repo has none.
    <build>/briefs/<task>.task.md       the task: it opens with a "Summary:" line and a "Tier:" line
                                        (easy, medium, hard or extra-hard, alone; "extra hard" is
                                        normalized to extra-hard), then the task section (what to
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

import re
import sys
from pathlib import Path

SKILL = Path(__file__).resolve().parent.parent
VALUES = ("WORKTREE", "BRANCH", "MAIN_CHECKOUT", "PYTHON", "TOOL_NOTES", "DATA_RULES")
LISTS = ("TOOL_NOTES", "DATA_RULES")   # may be "none"
KNOWN = VALUES + ("BUILD", "TASK")
RULES_PLACEHOLDER = re.compile(r"<[A-Z][A-Z_]{2,}>")
DRAFT_PLACEHOLDER = re.compile(r"<[A-Z][A-Z0-9]*(?:[-_ ][A-Z0-9]+)+>")


def fail(msg: str) -> int:
    print(f"brief: NOT WRITTEN, {msg}", file=sys.stderr)
    return 2


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8-sig").replace("\r\n", "\n")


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


def header(task_text: str):
    """The opening Summary and Tier lines -> (summary, tier, body); None for any that is missing.
    Only the opening lines count, so a "Tier: Pro" inside the task section stays in it."""
    lines = task_text.split("\n")
    summary = tier = None
    i = 0
    while i < len(lines):
        line = lines[i].strip()
        if not line:
            i += 1
            continue
        m = re.match(r"(?i)^summary:\s*(.+)$", line)
        t = re.match(r"(?i)^tier:\s*(.*?)\s*$", line)
        if m and summary is None:
            summary = m.group(1).strip()
        elif t and tier is None:
            tier = re.sub(r"^extra[\s_-]hard$", "extra-hard", t.group(1).strip().lower())
        else:
            break
        i += 1
    return summary, tier, "\n".join(lines[i:]).strip("\n")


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
        return fail(f"{values_file} has no value for: {', '.join(missing)} (write none where the repo has none)")

    summary, tier, body = header(task_text)
    if not summary:
        return fail(f"{task}.task.md does not open with a 'Summary:' line")
    if tier not in ("easy", "medium", "hard", "extra-hard"):
        return fail(f"{task}.task.md needs a 'Tier:' line near its top that says only easy, medium, hard or extra-hard")
    if not body.strip():
        return fail(f"{task}.task.md has no task section after its Summary and Tier lines")

    rules = template[: template.index("# Your task:")]
    fill = dict(values, BUILD=build.as_posix(), TASK=task)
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
    brief = f"{rules}# Your task: {task} — {summary}\n\nTier: {tier}\n\n{body}\n"
    out = briefs / f"{task}.md"
    out.write_text(brief, encoding="utf-8", newline="\n")
    print(f"{task} brief {out.as_posix()}: {brief.count(chr(10))} lines, tier {tier}, worktree {fill['WORKTREE']}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
