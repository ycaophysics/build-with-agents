#!/usr/bin/env python3
"""How much allowance each build runner has left: one line per runner. Read-only; never blocks a build.

    python3 -I usage.py [--no-claude] [--build <build-dir>]      (python -I usage.py on Windows)

Every runner is read from quota-cli (install.sh installs it), which reads each CLI's stored login
read-only and never refreshes it. agy-gemini is agy's Gemini pool, which Gemini Carbon, Neon and
Helium use; agy-claude is its Claude/GPT pool. quota-cli reads agy from version 0.4.0. When it cannot
read agy, Hermes is asked instead if it is installed (`hermes usage --provider
antigravity-subscription-directsdk --json`); Hermes is optional. Cursor's CLI is the Grok CLI since
2026-12-05 and keeps its login where quota-cli 0.4.0 does not look, so when quota-cli cannot read
Cursor, `cursor-agent usage --json` is asked: Cursor's monthly plan allowance, which Grok uses.
Cursor's API models (Opus, Fable) have a monthly allowance of their own that no source here shows;
`preflight.sh --live` checks them. Every source is optional: a source that is missing, slow or
failing makes its runners "unknown", never "low".

A runner is LOW when any of its windows has USAGE_LOW_PCT percent or less left, and RESERVE when one
has USAGE_RESERVE_PCT or less but no window is LOW. RESERVE keeps what is left for the seats that must
not run dry: the reviewers and the lead (SKILL.md, Allowance, says what moves).

Because 80% left on a $200/month 20x plan is far more headroom than 80% left on a $20/month 1x Pro
plan, each runner's subscription tier is read from the CLI when reported (quota-cli's accountLabel,
cursor-agent's plan, Hermes's plan) or from *_PLAN overrides below, mapped to a quota multiplier
(free 0.25x, pro/plus 1x, team/business 2x, pro+ 3x, max_5x/pro_100/team_premium 5x,
ultra/max_20x/chatgpt_pro/pro_200/prolite/enterprise 20x, or an explicit <N>x), and multiplied by
the runner's tightest remaining window share to print WORKER ORDER from most effective capacity left
to least.

It always exits 0 and never prints a traceback. Every outside call has a deadline, so the whole check
ends in about 80 seconds at the very most (usually 10): the quota side tries the optional QUOTA_WATCH
helper for up to 40 seconds and then quota-cli for up to 40, while Hermes, when installed, gets up to
60 and cursor-agent up to 40 at the same time. It writes nothing, not even a Python cache file.
Anything a tool says that looks like an email address, a login token or a home folder is hidden.

Settings come from the environment, or from local.env next to SKILL.md (git ignores that file; save it
as UTF-8 or as PowerShell's UTF-16). A leading ~ or %VAR% in a path is expanded.
    USAGE_LOW_PCT      0 to 100, default 10
    USAGE_RESERVE_PCT  0 to 100, default 25: about one milestone's reviews on top of LOW. Set it at or
                       below USAGE_LOW_PCT to turn RESERVE off.
    CLAUDE_PLAN, CODEX_PLAN, CURSOR_PLAN, AGY_PLAN
                       optional subscription tier or multiplier override (for example ultra, max_20x,
                       max_5x, prolite, chatgpt_pro, pro_200, pro_100, pro_500, enterprise, pro+,
                       team, pro, plus, free, or an explicit positive multiplier 0.1x to 100x).
                       Useful when a CLI does not report its plan tier (as agy does not today).
    USAGE_LEAD         pool carrying the current lead session (claude by default, or codex, cursor,
                       agy-gemini, agy-claude, none), so RESERVE holds back the active lead's pool.
    NO_CLAUDE          on / 1 / avoid (or --no-claude, or --build <build-dir> whose _build*.md sets
                       CLAUDE_POLICY to avoid): excludes claude and agy-claude from WORKER ORDER and
                       RESERVE protection for model-related research and work.
    QUOTA_CLI      path to quota-cli                       (default: PATH, ~/.cargo/bin, ~/.local/bin)
    QUOTA_WATCH    optional path to a Python file that defines run_quota_cli(None) -> {stdout,
                   stderr, returncode}: a drop-in for quota-cli that works around its Windows
                   problem with Cursor. It runs in a separate Python process, so a hang, a crash or a
                   sys.exit in it cannot hurt this check; if it fails, quota-cli is used instead.
    HERMES         path to hermes                          (default: PATH, then %LOCALAPPDATA%/hermes/bin on
                                                            Windows or ~/.local/bin elsewhere)
    CURSOR_AGENT   path to cursor-agent                    (default: where bin/roster.sh looks)
"""
from __future__ import annotations

import json
import math
import os
import re
import shutil
import signal
import subprocess
import sys
import threading
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from pathlib import Path

SKILL = Path(__file__).resolve().parent.parent
PLAN_SETTINGS = ("CLAUDE_PLAN", "CODEX_PLAN", "CURSOR_PLAN", "AGY_PLAN", "USAGE_LEAD")
SETTINGS = ("USAGE_LOW_PCT", "USAGE_RESERVE_PCT", "NO_CLAUDE", "QUOTA_CLI", "QUOTA_WATCH", "HERMES", "CURSOR_AGENT") + PLAN_SETTINGS
PATH_SETTINGS = ("QUOTA_CLI", "QUOTA_WATCH", "HERMES", "CURSOR_AGENT")
QUOTA_RUNNERS = ("claude", "codex", "cursor")
AGY_RUNNERS = ("agy-gemini", "agy-claude")
CLAUDE_POOLS = ("claude", "agy-claude")
NO_CLAUDE_TRUE = {"1", "on", "yes", "true", "avoid", "no-claude", "no_claude"}
RUNNERS = QUOTA_RUNNERS + AGY_RUNNERS
REVIEWER_POOLS = ("codex", "cursor", "agy-gemini")
TIE_ORDER = ("agy-claude", "agy-gemini", "codex", "claude", "cursor")
PLAN_KEY_FOR = {
    "claude": "CLAUDE_PLAN", "codex": "CODEX_PLAN", "cursor": "CURSOR_PLAN",
    "agy-gemini": "AGY_PLAN", "agy-claude": "AGY_PLAN",
}
NAMED_PLANS = {  # allowlisted normalized plan token -> (short label, baseline Pro-equivalent multiplier)
    "free": ("free", 0.25), "hobby": ("hobby", 0.25), "starter": ("starter", 0.25), "trial": ("trial", 0.25),
    "pro": ("pro", 1.0), "plus": ("plus", 1.0), "ai_plus": ("plus", 0.25),
    "ai_pro": ("pro", 1.0), "google_ai_pro": ("pro", 1.0), "team_standard": ("team-std", 1.0),
    "team": ("team", 2.0), "business": ("business", 2.0),
    "pro+": ("pro+", 3.0), "pro_plus": ("pro+", 3.0),
    "max": ("max", 5.0), "max_5x": ("max-5x", 5.0), "max5x": ("max-5x", 5.0),
    "ultra_5x": ("ultra-5x", 5.0), "ultra5x": ("ultra-5x", 5.0),
    "pro_100": ("pro-100", 5.0), "pro100": ("pro-100", 5.0), "team_premium": ("team-prem", 5.0),
    "ultra": ("ultra", 20.0), "ultra_20x": ("ultra", 20.0), "ultra20x": ("ultra", 20.0),
    "ai_ultra": ("ultra", 20.0), "google_ai_ultra": ("ultra", 20.0),
    "max_20x": ("max-20x", 20.0), "max20x": ("max-20x", 20.0),
    "chatgpt_pro": ("chatgpt-pro", 20.0), "pro_200": ("pro-200", 20.0), "pro200": ("pro-200", 20.0),
    "self_serve_business_pro": ("business-pro", 20.0),
    "self_serve_business_prolite": ("prolite", 20.0), "business_prolite": ("prolite", 20.0), "prolite": ("prolite", 20.0),
    "enterprise": ("enterprise", 20.0), "gemini_enterprise": ("enterprise", 20.0),
    "pro_500": ("pro-500", 50.0), "pro500": ("pro-500", 50.0),
}
LONG_WINDOWS = ("week", "month")
EXPIRING_SOON_SECS = 8 * 3600   # a weekly/monthly window resetting within 8h is spent, not held back
WINDOW_NAMES = {"5h": "5-hour", "5-hour": "5-hour", "5 hours": "5-hour", "5_hour": "5-hour",
                "wk": "week", "weekly": "week", "week": "week",
                "plan": "plan period", "month": "month", "monthly": "month"}
WATCH_TIMEOUT = 40    # seconds for the QUOTA_WATCH helper
QUOTA_TIMEOUT = 40    # seconds for quota-cli
HERMES_TIMEOUT = 60   # seconds for hermes usage
CURSOR_TIMEOUT = 40   # seconds for cursor-agent usage --json

# Runs in its own Python process: imports the helper by file name and prints its answer as one JSON line.
WATCH_HELPER = (
    "import importlib, json, sys\n"
    "sys.path.insert(0, sys.argv[1])\n"
    "raw = importlib.import_module(sys.argv[2]).run_quota_cli(None)\n"
    "print(json.dumps({'stdout': raw.get('stdout'), 'stderr': raw.get('stderr')}))\n"
)

# What must never reach the output: an email address, a home folder (C:\Users\<name>,
# /Users/<name>, /home/<name>), a long token.
HIDE = re.compile(
    r"[\w.+-]+@[\w-]+(?:\.[\w-]+)+"
    r"|[A-Za-z]:[\\/]+Users[\\/]+[^\\/\s]+"
    r"|/(?:Users|home)/[^/\s]+"
    r"|\b(?=[\w-]*\d)(?=[\w-]*[A-Za-z])[\w-]{24,}\b"
)


def scrub(text: str) -> str:
    return HIDE.sub("<hidden>", str(text))


# ----------------------------------------------------------------------------- settings
def read_text(path: Path) -> str:
    raw = path.read_bytes()
    if raw[:2] in (b"\xff\xfe", b"\xfe\xff"):  # UTF-16, which Windows PowerShell 5.1 writes by default
        return raw.decode("utf-16")
    return raw.decode("utf-8-sig")  # also drops a UTF-8 byte-order mark


def load_settings() -> dict:
    cfg: dict = {}
    try:
        for line in read_text(SKILL / "local.env").splitlines():
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                key, value = line.split("=", 1)
                cfg[key.strip()] = value.strip().strip('"').strip("'")
    except (OSError, UnicodeError):
        pass
    cfg.update({k: os.environ[k] for k in SETTINGS if os.environ.get(k)})  # the real environment wins
    for key in PATH_SETTINGS:
        if cfg.get(key):
            cfg[key] = os.path.expandvars(os.path.expanduser(cfg[key]))
    return cfg


def _file_claude_avoid(path: Path) -> bool:
    try:
        inside = False
        for raw in read_text(path).splitlines():
            line = raw.strip()
            if re.match(r"^##\s+CLAUDE_POLICY\s*$", line):
                inside = True
            elif re.match(r"^##\s+[A-Z_]+\s*$", line):
                inside = False
            elif inside and line:
                return line.lower() in ("avoid", "no-claude", "no_claude")
    except (OSError, UnicodeError):
        pass
    return False


def resolve_no_claude(argv: list[str], cfg: dict) -> bool:
    if str(cfg.get("NO_CLAUDE") or "").strip().lower() in NO_CLAUDE_TRUE:
        return True
    it = iter(argv)
    for arg in it:
        if arg == "--no-claude":
            return True
        build_arg = None
        if arg == "--build":
            build_arg = next(it, None)
        elif arg.startswith("--build="):
            build_arg = arg.split("=", 1)[1]
        if build_arg:
            try:
                briefs = Path(os.path.expandvars(os.path.expanduser(build_arg))) / "briefs"
                candidates = [briefs / "_build.md"] + sorted(briefs.glob("_build-*.md"))
                if any(_file_claude_avoid(p) for p in candidates if p.is_file()):
                    return True
            except OSError:
                pass
    return False


def threshold(cfg: dict, key: str, default: float) -> float:
    try:
        value = float(cfg.get(key, default))
    except (TypeError, ValueError):
        return default
    return value if math.isfinite(value) and 0 <= value <= 100 else default


def low_threshold(cfg: dict) -> float:
    return threshold(cfg, "USAGE_LOW_PCT", 10.0)


def reserve_threshold(cfg: dict, low_pct: float) -> float:
    """Never below LOW: a reserve level at or under it means no RESERVE band at all."""
    return max(threshold(cfg, "USAGE_RESERVE_PCT", 25.0), low_pct)


# ----------------------------------------------------------------------------- numbers
def number(value):
    """A finite number, or None. A boolean, a string and NaN are not numbers here."""
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
        return None
    return float(value)


def percent(value):
    v = number(value)
    return v if v is not None and 0 <= v <= 100 else None


def epoch(value):
    """Seconds since 1970, or None. A value in milliseconds is converted; only 2000 to 2100 is believed."""
    v = number(value)
    if v is None:
        return None
    if v > 1e11:
        v /= 1000
    return v if 946684800 <= v <= 4102444800 else None


def iso_epoch(value):
    try:
        return epoch(datetime.fromisoformat(str(value).replace("Z", "+00:00")).timestamp())
    except (ValueError, OverflowError, OSError):
        return None


def window(label, left, reset) -> dict:
    name = str(label or "?").strip()
    return {"name": WINDOW_NAMES.get(name.lower(), name), "left": percent(left), "reset": epoch(reset)}


def fmt_mult(x: float) -> str:
    return f"{x:g}x"


def fmt_eff(x: float) -> str:
    return f"~{x:.2f}x" if 0 < x < 0.1 else f"~{x:.1f}x"


def parse_cli_plan(value) -> tuple[str, float] | None:
    """Recognized plan from a CLI's JSON -> (short label, multiplier), or None.
    Strict allowlist only: unrecognized accountLabel strings (display names like 'Jane Doe', emails,
    tokens, or numeric account IDs like '16982') are dropped so they never leak or distort ranking."""
    if not isinstance(value, str):
        return None
    s = value.strip()
    if not s or "@" in s or "/" in s or "\\" in s or "<hidden>" in s or HIDE.search(s):
        return None
    norm = re.sub(r"[^a-z0-9+]+", "_", s.lower()).strip("_")
    return NAMED_PLANS.get(norm)


def parse_override_plan(value) -> tuple[str, float] | None:
    """Explicit *_PLAN setting from local.env/env -> (short label, multiplier), or None if unset/invalid.
    Accepts allowlisted plan names or an explicit positive multiplier 0.1x to 100x (e.g. '20x', 'ultra 20x')."""
    if not isinstance(value, str) or not value.strip():
        return None
    s = value.strip()
    if "@" in s or "/" in s or "\\" in s or "-" in s.split()[0][:1] or HIDE.search(s):
        return None
    norm = re.sub(r"[^a-z0-9+]+", "_", s.lower()).strip("_")
    if norm in NAMED_PLANS:
        return NAMED_PLANS[norm]
    # Bare positive number or '<N>x' (0.1 to 100), optionally preceded by an allowlisted plan word.
    m = re.fullmatch(r"(?:([A-Za-z][A-Za-z0-9_+ -]*?)[\s_-]+)?(\d+(?:\.\d+)?)\s*[xX]?", s)
    if not m:
        return None
    prefix_raw, num_raw = m.group(1), m.group(2)
    if prefix_raw and not s.lower().endswith("x"):
        return None   # avoid reading an arbitrary number without 'x' after a word as a multiplier
    mult = float(num_raw)
    if not (0.1 <= mult <= 100.0):
        return None
    if not prefix_raw:
        return fmt_mult(mult), mult
    pnorm = re.sub(r"[^a-z0-9+]+", "_", prefix_raw.lower()).strip("_")
    if pnorm not in NAMED_PLANS:
        return fmt_mult(mult), mult
    base_label = NAMED_PLANS[pnorm][0]
    label = f"max-{fmt_mult(mult)}" if base_label == "max" else base_label
    return label, mult


def resolve_plan(runner: str, cli_plan: tuple[str, float] | None, cfg: dict) -> tuple[str | None, float]:
    """-> (short plan label or None, Pro-equivalent quota multiplier). Explicit *_PLAN wins over CLI."""
    over = parse_override_plan(cfg.get(PLAN_KEY_FOR.get(runner, "")))
    if over:
        return over
    if cli_plan:
        return cli_plan
    return None, 1.0


def unknown(why: str, runners, cli_plan=None) -> dict:
    return {r: {"windows": [], "problem": why, "cli_plan": cli_plan} for r in runners}


def first_line(text: str, limit: int = 140) -> str:
    for line in (text or "").splitlines():
        if line.strip():
            return line.strip()[:limit]
    return ""


def load_json(text, opener: str):
    """The first JSON value in text that starts at `opener` ("[" or "{"); text around it is ignored,
    including a stray bracket in a banner before it."""
    text = text or ""
    start = text.find(opener)
    while start >= 0:
        try:
            return json.JSONDecoder().raw_decode(text, start)[0]
        except ValueError:
            start = text.find(opener, start + 1)
    raise ValueError("no JSON")


def _kill_tree(proc) -> None:
    try:
        if os.name == "nt":
            subprocess.call(["taskkill", "/PID", str(proc.pid), "/T", "/F"],
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=15)
        else:
            os.killpg(proc.pid, signal.SIGKILL)
    except (OSError, subprocess.SubprocessError):
        pass
    try:
        proc.kill()
    except OSError:
        pass


def run(cmd, timeout, env=None):
    """subprocess.run with a deadline that holds. subprocess.run on Windows kills only the program it
    started and then waits, with no limit, for output that a grandchild can hold open forever
    (cursor-agent.cmd starts agent-host.exe, which can start Grok's background service). Here the
    output is read on background threads, the whole process tree is stopped at the deadline, and
    whatever was read is used. Raises subprocess.TimeoutExpired at the deadline, like subprocess.run."""
    proc = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                            env=env, start_new_session=(os.name != "nt"))
    chunks = {"out": [], "err": []}

    def drain(stream, key):
        try:
            for block in iter(lambda: stream.read1(65536), b""):
                chunks[key].append(block)
        except (OSError, ValueError):
            pass

    readers = [threading.Thread(target=drain, args=(proc.stdout, "out"), daemon=True),
               threading.Thread(target=drain, args=(proc.stderr, "err"), daemon=True)]
    for t in readers:
        t.start()
    try:
        proc.wait(timeout=timeout)
    except subprocess.TimeoutExpired:
        _kill_tree(proc)
        raise
    finally:
        for t in readers:
            t.join(timeout=2)   # a grandchild may still hold the pipes: never wait for it

    def text(key):
        return b"".join(chunks[key]).decode("utf-8", errors="replace")

    return subprocess.CompletedProcess(cmd, proc.returncode, text("out"), text("err"))


# ----------------------------------------------------------------------------- quota-cli
AGY_WINDOWS = {  # quota-cli's antigravity labels (0.4.0) -> (runner, window)
    "5h": ("agy-gemini", "5h"), "Wk": ("agy-gemini", "Wk"),
    "Claude/GPT 5h": ("agy-claude", "5h"), "Claude/GPT Wk": ("agy-claude", "Wk"),
}


def agy_window(label):
    """quota-cli's label for an antigravity window -> (runner, window label), or None to leave it out.
    Any other label is left out, Argon's allowance ("Argon 5h", "Argon Wk") included: the build no
    longer uses Argon, and a pool this does not know must not make an agy line LOW."""
    return AGY_WINDOWS.get(str(label or "").strip())


def parse_quota(stdout, stderr) -> dict:
    """quota-cli's JSON array -> {runner: {"windows": [...], "problem": ...}} for every runner."""
    errors = {}
    for line in (stderr or "").splitlines():
        m = re.match(r"^([a-z][a-z0-9_-]*):\s*(.+)$", line.strip())
        if m:
            errors[m.group(1)] = m.group(2)[:140]
    try:
        data = load_json(stdout, "[")
    except ValueError:
        data = None
    if not isinstance(data, list):
        return unknown(first_line(stderr) or "quota-cli gave no usable answer", RUNNERS)
    out: dict = {}
    for rec in data:
        if not isinstance(rec, dict):
            continue
        provider = rec.get("provider")
        raw = [w for w in (rec.get("windows") or []) if isinstance(w, dict)]
        note = str(rec.get("note") or "no windows reported")[:140]
        cli_plan = (parse_cli_plan(rec.get("plan")) or parse_cli_plan(rec.get("tier"))
                    or parse_cli_plan(rec.get("accountLabel")))
        if provider in QUOTA_RUNNERS:
            wins = [window(w.get("label"), w.get("remainingPercent"), w.get("resetAt")) for w in raw]
            out[provider] = {"windows": wins, "problem": None if wins else note, "cli_plan": cli_plan}
        elif provider == "antigravity":
            for r in AGY_RUNNERS:
                out[r] = {"windows": [], "problem": note, "cli_plan": cli_plan}
            for w in raw:
                split = agy_window(w.get("label"))
                if split:
                    out[split[0]]["windows"].append(window(split[1], w.get("remainingPercent"), w.get("resetAt")))
    for r in QUOTA_RUNNERS:
        out.setdefault(r, {"windows": [], "problem": errors.get(r) or "not reported", "cli_plan": None})
    for r in AGY_RUNNERS:
        out.setdefault(r, {"windows": [], "problem": errors.get("antigravity") or "not reported (quota-cli reads agy from 0.4.0)", "cli_plan": None})
    return out


def via_watch_script(watch: Path) -> dict:
    cp = run([sys.executable, "-B", "-c", WATCH_HELPER, str(watch.resolve().parent), watch.stem], WATCH_TIMEOUT)
    raw = json.loads(cp.stdout.strip().splitlines()[-1])
    return parse_quota(raw.get("stdout"), raw.get("stderr"))


def via_quota_cli(cfg: dict) -> dict:
    name = "quota-cli.exe" if os.name == "nt" else "quota-cli"
    defaults = [Path.home() / ".cargo" / "bin" / name, Path.home() / ".local" / "bin" / name]  # where install.sh puts it
    exe = cfg.get("QUOTA_CLI") or shutil.which("quota-cli") or next((str(d) for d in defaults if d.is_file()), str(defaults[0]))
    if not (Path(exe).is_file() or shutil.which(exe)):
        return unknown("quota-cli not found (run install.sh, or cargo install quota-cli)", RUNNERS)
    env = dict(os.environ)
    if os.name == "nt" and not env.get("XDG_CONFIG_HOME") and env.get("APPDATA"):
        env["XDG_CONFIG_HOME"] = env["APPDATA"]  # where the Cursor CLI keeps its login on Windows
    try:
        cp = run([exe, "usage", "--json"], QUOTA_TIMEOUT, env)
    except subprocess.TimeoutExpired:
        return unknown("quota-cli timed out", RUNNERS)
    except OSError as exc:
        return unknown(f"quota-cli would not start: {exc}", RUNNERS)
    return parse_quota(cp.stdout, cp.stderr)


def collect_quota(cfg: dict) -> dict:
    watch = cfg.get("QUOTA_WATCH")
    if watch and Path(watch).is_file():
        try:
            result = via_watch_script(Path(watch))
            if any(info["windows"] for info in result.values()):
                if all(has_numbers(result.get(r)) for r in AGY_RUNNERS):
                    return result
                # A helper written before quota-cli read agy reports no agy lines: take those
                # from quota-cli itself, still inside the 80-second limit.
                direct = via_quota_cli(cfg)
                merged = dict(result)
                for r in RUNNERS:
                    if r in direct and not (merged.get(r) or {}).get("cli_plan") and direct[r].get("cli_plan"):
                        merged[r] = {**merged[r], "cli_plan": direct[r]["cli_plan"]}
                for r in AGY_RUNNERS:
                    if not has_numbers(merged.get(r)) and r in direct:
                        plan = (merged.get(r) or {}).get("cli_plan") or direct[r].get("cli_plan")
                        merged[r] = {**direct[r], "cli_plan": plan}
                return merged
        except Exception:  # it hung, crashed or answered with nonsense: ask quota-cli itself
            pass
    return via_quota_cli(cfg)


# ----------------------------------------------------------------------------- Hermes, for agy
def collect_hermes(cfg: dict) -> dict:
    """agy's two pools from Hermes, or {} when Hermes is not installed: it is optional."""
    if os.name == "nt":
        local = os.environ.get("LOCALAPPDATA") or str(Path.home() / "AppData" / "Local")
        default = Path(local) / "hermes" / "bin" / "hermes.exe"
    else:
        default = Path.home() / ".local" / "bin" / "hermes"
    exe = cfg.get("HERMES") or shutil.which("hermes") or str(default)
    if not (Path(exe).is_file() or shutil.which(exe)):
        return {}
    try:
        cp = run([exe, "usage", "--provider", "antigravity-subscription-directsdk", "--json"], HERMES_TIMEOUT)
    except subprocess.TimeoutExpired:
        return unknown("hermes usage timed out", AGY_RUNNERS)
    except OSError as exc:
        return unknown(f"Hermes would not start: {exc}", AGY_RUNNERS)
    if cp.returncode != 0:
        return unknown("hermes usage failed: " + (first_line(cp.stderr) or f"exit {cp.returncode}"), AGY_RUNNERS)
    try:
        doc = load_json(cp.stdout, "{")
    except ValueError:
        return unknown("hermes usage gave no usable answer", AGY_RUNNERS)
    if not isinstance(doc, dict):
        return unknown("hermes usage gave no usable answer", AGY_RUNNERS)
    cli_plan = parse_cli_plan(doc.get("plan"))
    out = {r: {"windows": [], "problem": str(doc.get("unavailable_reason") or "Hermes reported no windows for it")[:140],
               "cli_plan": cli_plan}
           for r in AGY_RUNNERS}
    windows = doc.get("windows")
    for w in windows if isinstance(windows, list) else []:
        if not isinstance(w, dict):
            continue
        m = re.match(r"^\s*(Gemini|Claude/GPT)\s*\((.+)\)\s*$", str(w.get("label")))
        if not m:
            continue
        used = percent(w.get("used_percent"))
        runner = "agy-gemini" if m.group(1) == "Gemini" else "agy-claude"
        out[runner]["windows"].append(window(m.group(2), None if used is None else 100 - used, iso_epoch(w.get("resets_at"))))
    return out


# ----------------------------------------------------------------------------- cursor-agent, for cursor
def cursor_agent(cfg: dict):
    """cursor-agent's path, looked for where bin/roster.sh looks; None when it is not installed.
    CURSOR_AGENT may be a full path, a Git Bash path (/c/...), or a name on PATH."""
    if cfg.get("CURSOR_AGENT"):
        p = cfg["CURSOR_AGENT"]
        if os.name == "nt" and re.match(r"^/[A-Za-z]/", p):
            p = f"{p[1]}:{p[2:]}"
        return p if Path(p).is_file() else shutil.which(p)
    if os.name == "nt":
        local = os.environ.get("LOCALAPPDATA") or str(Path.home() / "AppData" / "Local")
        places = [Path(local) / "cursor-agent" / "cursor-agent.cmd", shutil.which("cursor-agent.cmd"),
                  shutil.which("cursor-agent")]
    else:
        places = [shutil.which("cursor-agent"), Path.home() / ".local" / "bin" / "cursor-agent",
                  "/opt/homebrew/bin/cursor-agent", "/usr/local/bin/cursor-agent"]
    return next((str(p) for p in places if p and Path(p).is_file()), None)


def collect_cursor_cli(cfg: dict) -> dict:
    """Cursor's plan allowance from the Grok CLI (`usage --json`: usedPercent, resetsAt, period), or {}
    when cursor-agent is not installed or is the classic CLI, which has no such command."""
    exe = cursor_agent(cfg)
    if not exe:
        return {}
    try:
        cp = run([exe, "usage", "--json"], CURSOR_TIMEOUT)
    except subprocess.TimeoutExpired:
        return unknown("cursor-agent usage timed out", ("cursor",))
    except OSError as exc:
        return unknown(f"cursor-agent would not start: {exc}", ("cursor",))
    try:
        doc = load_json(cp.stdout, "{")
    except ValueError:
        return {}
    if not isinstance(doc, dict):
        return {}
    cli_plan = parse_cli_plan(doc.get("plan"))
    used = percent(doc.get("usedPercent"))
    if str(doc.get("status") or "ok").lower() != "ok" or used is None:
        return unknown("cursor-agent usage: " + str(doc.get("status") or "no percentage")[:100], ("cursor",), cli_plan)
    period = str(doc.get("period") or "plan")
    return {"cursor": {"windows": [window(period, 100 - used, iso_epoch(doc.get("resetsAt")))],
                       "problem": None, "cli_plan": cli_plan}}


def has_numbers(info) -> bool:
    return any(w["left"] is not None for w in (info or {}).get("windows") or [])


def merge(quota: dict, hermes: dict, cursor: dict | None = None) -> dict:
    """quota-cli's lines, with Hermes filling in an agy line and cursor-agent the cursor line, when
    quota-cli could not read them, while preserving recognized plan metadata from either source."""
    out = dict(quota)
    for r, other, source in [(r, hermes, "Hermes") for r in AGY_RUNNERS] + [("cursor", cursor or {}, "cursor-agent")]:
        if r not in other:
            continue
        plan = (out.get(r) or {}).get("cli_plan") or other[r].get("cli_plan")
        if has_numbers(out.get(r)):
            if plan and not out[r].get("cli_plan"):
                out[r] = {**out[r], "cli_plan": plan}
            continue
        if has_numbers(other[r]):
            out[r] = {**other[r], "cli_plan": other[r].get("cli_plan") or plan}
        else:
            problem = (out.get(r) or {}).get("problem") or "not reported"
            out[r] = {"windows": [], "problem": f"{problem}; {source}: {other[r].get('problem')}",
                      "cli_plan": plan}
    return out


# ----------------------------------------------------------------------------- the report
def fmt_pct(x: float) -> str:
    if 0 < x < 0.05:
        return "<0.1%"
    return f"{x:.0f}%" if abs(x - round(x)) < 0.05 else f"{x:.1f}%"


def fmt_reset(ts) -> str:
    try:
        return datetime.fromtimestamp(ts).strftime("%a %b %d %H:%M")
    except (OverflowError, OSError, ValueError):
        return ""


def dedupe_windows(wins: list) -> list:
    # quota-cli sometimes adds a second window of the same name with no numbers (Codex: "week 83%
    # left; week ? left", 2026-12-16); it says nothing, so it is left out.
    named = {w["name"] for w in wins if w["left"] is not None}
    return [w for w in wins if w["left"] is not None or w["name"] not in named]


def describe(info: dict, low_pct: float, reserve_pct: float | None = None,
             plan_tag: str = ""):
    """-> (state, detail). state is ok, RESERVE, LOW or unknown. LOW means 'low_pct or less left' in a
    window, RESERVE 'reserve_pct or less' in one and LOW in none; both unrounded."""
    reserve_pct = low_pct if reserve_pct is None else max(reserve_pct, low_pct)
    prefix = f"[{plan_tag}] " if plan_tag else ""
    wins = dedupe_windows(info.get("windows") or [])
    if not wins or all(w["left"] is None for w in wins):
        return "unknown", scrub(prefix + (info.get("problem") or "no data"))
    low, reserve, parts = False, False, []
    for w in sorted(wins, key=lambda w: {"5-hour": 0, "week": 1, "month": 2}.get(w["name"], 3)):  # short window first
        if w["left"] is None:
            parts.append(f"{w['name']} ? left")
            continue
        is_low = w["left"] <= low_pct
        is_reserve = not is_low and w["left"] <= reserve_pct
        low, reserve = low or is_low, reserve or is_reserve
        mark = " LOW" if is_low else " RESERVE" if is_reserve else ""
        when = fmt_reset(w["reset"]) if w["reset"] else ""
        parts.append(f"{w['name']} {fmt_pct(w['left'])} left{mark}{f' (resets {when})' if when else ''}")
    return ("LOW" if low else "RESERVE" if reserve else "ok"), scrub(prefix + "; ".join(parts))


def protected_reserve_pools(results: dict, cfg: dict, no_claude: bool = False) -> set[str]:
    """Pools held back at RESERVE: the three milestone reviewers, whichever pool carries the active lead
    (USAGE_LEAD, default 'claude' unless no_claude is set), and 'claude' whenever Codex is out and Claude
    is allowed (since Fable on claude takes Codex's review seat only when Claude is allowed)."""
    protected = set(REVIEWER_POOLS)
    default_lead = "none" if no_claude else "claude"
    lead = str(cfg.get("USAGE_LEAD") or default_lead).strip().lower()
    if lead in RUNNERS and not (no_claude and lead in CLAUDE_POOLS):
        protected.add(lead)
    if not no_claude:
        codex_wins = [w for w in dedupe_windows((results.get("codex") or {}).get("windows") or []) if w["left"] is not None]
        if not codex_wins or any(w["left"] <= 0 for w in codex_wins):
            protected.add("claude")
    return protected


def worker_capacity(runner: str, info: dict, mult: float, low_pct: float,
                    reserve_pct: float, now_ts: float,
                    protected: set[str] | None = None) -> tuple[bool, float | None]:
    """-> (eligible_for_worker_order, effective_pro_equiv_left).
    Effective capacity is plan_multiplier * tightest_window_share (for example 61% of a 20x Ultra
    plan = 12.2x Pro-plans' worth of headroom). LOW pools and protected RESERVE pools are held back,
    except a weekly or monthly window with >0% left that resets within 8 hours is spent rather than
    held back when every non-long window on that pool has a known percentage above reserve_pct."""
    all_wins = dedupe_windows(info.get("windows") or [])
    wins = [w for w in all_wins if w["left"] is not None]
    if not wins:
        return False, None
    tightest = min(w["left"] for w in wins)
    eff = mult * (tightest / 100.0)
    if tightest <= 0:
        return False, 0.0
    short_healthy = all(w["left"] is not None and w["left"] > reserve_pct
                        for w in all_wins if w["name"] not in LONG_WINDOWS)
    prot = set(REVIEWER_POOLS) | {"claude"} if protected is None else protected
    for w in wins:
        expiring_long = (short_healthy and w["name"] in LONG_WINDOWS and w["reset"] is not None
                         and 0 < (w["reset"] - now_ts) <= EXPIRING_SOON_SECS)
        if expiring_long:
            continue
        if w["left"] <= low_pct:
            return False, eff
        if reserve_pct > low_pct and w["left"] <= reserve_pct and runner in prot:
            return False, eff
    return True, eff


def safe(fn, cfg: dict, runners) -> dict:
    try:
        return fn(cfg)
    except Exception as exc:  # one source failing must not take the others down with it
        return unknown(f"{fn.__name__} failed: {type(exc).__name__}", runners)


def main(argv: list[str] | None = None) -> int:
    try:
        if hasattr(sys.stdout, "reconfigure"):
            sys.stdout.reconfigure(errors="replace")
        cfg: dict = {}
        try:
            cfg = load_settings()
            low_pct = low_threshold(cfg)
            reserve_pct = reserve_threshold(cfg, low_pct)
            with ThreadPoolExecutor(max_workers=3) as pool:
                quota = pool.submit(safe, collect_quota, cfg, RUNNERS)
                hermes = pool.submit(safe, collect_hermes, cfg, AGY_RUNNERS)
                cursor = pool.submit(safe, collect_cursor_cli, cfg, ("cursor",))
                results = merge(quota.result(), hermes.result(), cursor.result())
        except Exception as exc:  # advisory only: whatever went wrong, say so and carry on
            low_pct, reserve_pct = 10.0, 25.0
            results = unknown(f"usage check failed: {type(exc).__name__}", RUNNERS)
        no_claude = resolve_no_claude(sys.argv[1:] if argv is None else argv, cfg)
        band = f"; RESERVE = {reserve_pct:g}% or less" if reserve_pct > low_pct else ""
        nc_band = "; NO_CLAUDE = on" if no_claude else ""
        now_dt = datetime.now()
        now_ts = now_dt.timestamp()
        protected = protected_reserve_pools(results, cfg, no_claude=no_claude)
        print(f"usage checked {now_dt.strftime('%a %b %d %H:%M')}; LOW = {low_pct:g}% or less left in any window{band}{nc_band}")
        low, reserved, unsure, ranked = [], [], [], []
        for runner in RUNNERS:
            try:
                info = results.get(runner) or {}
                plan_label, mult = resolve_plan(runner, info.get("cli_plan"), cfg)
                eligible, eff = worker_capacity(runner, info, mult, low_pct, reserve_pct, now_ts, protected)
                if no_claude and runner in CLAUDE_POOLS:
                    eligible = False
                plan_head = f"{plan_label} {fmt_mult(mult)}" if (plan_label and plan_label != fmt_mult(mult)) else fmt_mult(mult)
                tag = f"{plan_head}, {fmt_eff(eff)} left" if eff is not None else (plan_head if plan_label else "")
                state, detail = describe(info, low_pct, reserve_pct, tag)
                if no_claude and runner in CLAUDE_POOLS:
                    detail = f"{detail}; excluded (NO_CLAUDE)"
                if eligible and eff is not None:
                    ranked.append((-eff, -mult, TIE_ORDER.index(runner), runner, eff))
            except Exception:
                state, detail = "unknown", "its numbers could not be read"
            print(f"{runner:<11} {state:<8} {detail}")
            {"LOW": low, "RESERVE": reserved, "unknown": unsure}.get(state, []).append(runner)
        ranked.sort()
        print("LOW: " + (", ".join(low) or "none"))
        print("RESERVE: " + (", ".join(reserved) or "none"))
        print("UNKNOWN: " + (", ".join(unsure) or "none"))
        if no_claude:
            print("NO_CLAUDE: " + ", ".join(CLAUDE_POOLS) + " excluded from WORKER ORDER")
        print("WORKER ORDER: " + (", ".join(f"{r} ({fmt_eff(e)})" for _, _, _, r, e in ranked) or "none"))
    except OSError:  # BrokenPipeError or closed stdout: exit 0 quietly per contract
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
