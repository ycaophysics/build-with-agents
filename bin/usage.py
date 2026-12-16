#!/usr/bin/env python3
"""How much allowance each build runner has left: one line per runner. Read-only; never blocks a build.

    python3 -I usage.py      (python -I usage.py on Windows)

Every runner is read from quota-cli (install.sh installs it), which reads each CLI's stored login
read-only and never refreshes it. agy-gemini is agy's Gemini pool, which Gemini Carbon, Hydrogen and
Neon use; agy-claude is its Claude/GPT pool. quota-cli reads agy from version 0.4.0. When it cannot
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
SETTINGS = ("USAGE_LOW_PCT", "USAGE_RESERVE_PCT", "QUOTA_CLI", "QUOTA_WATCH", "HERMES", "CURSOR_AGENT")
PATH_SETTINGS = ("QUOTA_CLI", "QUOTA_WATCH", "HERMES", "CURSOR_AGENT")
QUOTA_RUNNERS = ("claude", "codex", "cursor")
AGY_RUNNERS = ("agy-gemini", "agy-claude")
RUNNERS = QUOTA_RUNNERS + AGY_RUNNERS
WINDOW_NAMES = {"5h": "5-hour", "wk": "week", "weekly": "week", "plan": "plan period",
                "month": "month", "monthly": "month"}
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


def unknown(why: str, runners) -> dict:
    return {r: {"windows": [], "problem": why} for r in runners}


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
        if provider in QUOTA_RUNNERS:
            wins = [window(w.get("label"), w.get("remainingPercent"), w.get("resetAt")) for w in raw]
            out[provider] = {"windows": wins, "problem": None if wins else note}
        elif provider == "antigravity":
            for r in AGY_RUNNERS:
                out[r] = {"windows": [], "problem": note}
            for w in raw:
                split = agy_window(w.get("label"))
                if split:
                    out[split[0]]["windows"].append(window(split[1], w.get("remainingPercent"), w.get("resetAt")))
    for r in QUOTA_RUNNERS:
        out.setdefault(r, {"windows": [], "problem": errors.get(r) or "not reported"})
    for r in AGY_RUNNERS:
        out.setdefault(r, {"windows": [], "problem": errors.get("antigravity") or "not reported (quota-cli reads agy from 0.4.0)"})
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
                return {**result, **{r: direct[r] for r in AGY_RUNNERS if not has_numbers(result.get(r))}}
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
    out = {r: {"windows": [], "problem": str(doc.get("unavailable_reason") or "Hermes reported no windows for it")[:140]}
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
    used = percent(doc.get("usedPercent"))
    if str(doc.get("status") or "ok").lower() != "ok" or used is None:
        return unknown("cursor-agent usage: " + str(doc.get("status") or "no percentage")[:100], ("cursor",))
    period = str(doc.get("period") or "plan")
    return {"cursor": {"windows": [window(period, 100 - used, iso_epoch(doc.get("resetsAt")))], "problem": None}}


def has_numbers(info) -> bool:
    return any(w["left"] is not None for w in (info or {}).get("windows") or [])


def merge(quota: dict, hermes: dict, cursor: dict | None = None) -> dict:
    """quota-cli's lines, with Hermes filling in an agy line and cursor-agent the cursor line, when
    quota-cli could not read them."""
    out = dict(quota)
    for r, other, source in [(r, hermes, "Hermes") for r in AGY_RUNNERS] + [("cursor", cursor or {}, "cursor-agent")]:
        if has_numbers(out.get(r)) or r not in other:
            continue
        if has_numbers(other[r]):
            out[r] = other[r]
        else:
            problem = (out.get(r) or {}).get("problem") or "not reported"
            out[r] = {"windows": [], "problem": f"{problem}; {source}: {other[r].get('problem')}"}
    return out


# ----------------------------------------------------------------------------- the report
def fmt_pct(x: float) -> str:
    return f"{x:.0f}%" if abs(x - round(x)) < 0.05 else f"{x:.1f}%"


def fmt_reset(ts) -> str:
    try:
        return datetime.fromtimestamp(ts).strftime("%a %b %d %H:%M")
    except (OverflowError, OSError, ValueError):
        return ""


def describe(info: dict, low_pct: float, reserve_pct: float | None = None):
    """-> (state, detail). state is ok, RESERVE, LOW or unknown. LOW means 'low_pct or less left' in a
    window, RESERVE 'reserve_pct or less' in one and LOW in none; both unrounded."""
    reserve_pct = low_pct if reserve_pct is None else max(reserve_pct, low_pct)
    wins = info.get("windows") or []
    if not wins or all(w["left"] is None for w in wins):
        return "unknown", scrub(info.get("problem") or "no data")
    # quota-cli sometimes adds a second window of the same name with no numbers (Codex: "week 83%
    # left; week ? left", 2026-12-16); it says nothing, so it is left out.
    named = {w["name"] for w in wins if w["left"] is not None}
    wins = [w for w in wins if w["left"] is not None or w["name"] not in named]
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
    return ("LOW" if low else "RESERVE" if reserve else "ok"), scrub("; ".join(parts))


def safe(fn, cfg: dict, runners) -> dict:
    try:
        return fn(cfg)
    except Exception as exc:  # one source failing must not take the others down with it
        return unknown(f"{fn.__name__} failed: {type(exc).__name__}", runners)


def main() -> int:
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(errors="replace")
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
    band = f"; RESERVE = {reserve_pct:g}% or less" if reserve_pct > low_pct else ""
    print(f"usage checked {datetime.now().strftime('%a %b %d %H:%M')}; LOW = {low_pct:g}% or less left in any window{band}")
    low, reserved, unsure = [], [], []
    for runner in RUNNERS:
        try:
            state, detail = describe(results.get(runner) or {}, low_pct, reserve_pct)
        except Exception:
            state, detail = "unknown", "its numbers could not be read"
        print(f"{runner:<11} {state:<8} {detail}")
        {"LOW": low, "RESERVE": reserved, "unknown": unsure}.get(state, []).append(runner)
    print("LOW: " + (", ".join(low) or "none"))
    print("RESERVE: " + (", ".join(reserved) or "none"))
    print("UNKNOWN: " + (", ".join(unsure) or "none"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
