#!/usr/bin/env python3
"""house.py — the house rules: what .brigade/config.json and .brigade/rules/ say.

  house.py check           validate the config, print what is in force
  house.py paths < list    for repo paths on stdin: risk, matching rule files;
                           exit 1 if one is protected
  house.py guard           PreToolUse hook: deny cooks and passes any call that
                           names a protected path (exit 2, reason on stderr)

The guard stops slips, not an agent determined to get around it. The second net
is station.sh diff, which refuses a ticket that changed a protected path.
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from pathlib import Path

# Config the brigade runs on is the chef's: no ticket may change it.
ALWAYS_PROTECTED = ["/.brigade/config.json", "/.brigade/rules/"]
PROVIDERS = ("anthropic", "openai", "ollama")
LISTS = ("checks", "high_risk", "protected")
COUNTS = {"max_parallel_cooks": 1, "max_refires": 0}
KNOWN = {"cook", "pass", "use_stations", *LISTS, *COUNTS}


class ConfigError(Exception):
    pass


def git(cwd: str, *args: str) -> str:
    try:
        out = subprocess.run(["git", "-C", cwd, *args], capture_output=True, text=True)
    except OSError:  # no git: nothing here is a brigade
        return ""
    return out.stdout.strip() if out.returncode == 0 else ""


def main_checkout(cwd: str) -> Path | None:
    """The main checkout, also when cwd is inside a station."""
    first = git(cwd, "worktree", "list", "--porcelain").split("\n")[0]
    return Path(first[len("worktree "):]) if first.startswith("worktree ") else None


def read_config(root: Path) -> dict:
    """The config as written: only the lists are checked, which is all the guard needs."""
    path = root / ".brigade" / "config.json"
    try:
        config = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return {}
    except (OSError, ValueError) as err:
        raise ConfigError(f"{path}: {err}")
    if not isinstance(config, dict):
        raise ConfigError(f"{path}: must be a JSON object")
    for key in LISTS:
        value = config.get(key, [])
        if not isinstance(value, list) or not all(isinstance(v, str) and v for v in value):
            raise ConfigError(f"{path}: {key} must be a list of strings")
    return config


def load(root: Path) -> dict:
    """The config, fully validated: what a run needs."""
    config = read_config(root)
    path = root / ".brigade" / "config.json"
    for key, low in COUNTS.items():
        value = config.get(key, low)
        if type(value) is not int or value < low:
            raise ConfigError(f"{path}: {key} must be a whole number, {low} or more")
    if config.get("use_stations", "auto") not in ("auto", "always", "never"):
        raise ConfigError(f"{path}: use_stations must be auto, always or never")
    for role in ("cook", "pass"):
        value = config.get(role)
        if value is None:
            continue
        if not isinstance(value, dict) or value.get("provider") not in PROVIDERS or not value.get("model"):
            raise ConfigError(f"{path}: {role} needs a model and a provider among {', '.join(PROVIDERS)}")
    return config


def to_regex(pattern: str) -> re.Pattern:
    """gitignore-style: no inner slash = any depth; a folder covers its content."""
    anchored = "/" in pattern.rstrip("/")
    out, i, body = "", 0, pattern.strip("/")
    while i < len(body):
        if body.startswith("**/", i):
            out, i = out + "(?:.*/)?", i + 3
        elif body.startswith("**", i):
            out, i = out + ".*", i + 2
        elif body[i] == "*":
            out, i = out + "[^/]*", i + 1
        elif body[i] == "?":
            out, i = out + "[^/]", i + 1
        else:
            out, i = out + re.escape(body[i]), i + 1
    # Case-insensitive: on macOS and Windows .ENV opens .env.
    return re.compile(("" if anchored else "(?:.*/)?") + out + "(?:/.*)?", re.I)


def matches(path: str, patterns: list[str]) -> bool:
    """Last matching pattern wins; a leading ! makes an exception."""
    hit = False
    for pattern in patterns:
        if to_regex(pattern.lstrip("!")).fullmatch(path):
            hit = not pattern.startswith("!")
    return hit


def rule_files(root: Path, paths: list[str]) -> list[Path]:
    """Rules whose `paths:` first line matches; no such line = always loaded."""
    found = []
    for rule in sorted((root / ".brigade" / "rules").glob("*.md")):
        first = rule.read_text(encoding="utf-8").split("\n", 1)[0]
        if first.startswith("paths:"):
            patterns = first[len("paths:"):].replace(",", " ").split()
            if not any(matches(p, patterns) for p in paths):
                continue
        found.append(rule)
    return found


def cmd_check(root: Path) -> int:
    config = load(root)
    if not config:
        print("no .brigade/config.json: defaults in force")
    for key in sorted(set(config) - KNOWN):
        print(f"ignored key: {key}")
    for role in ("cook", "pass"):
        if role in config:
            print(f"{role}: {config[role]['provider']} {config[role]['model']}")
    print(f"read-only for cooks: {' '.join(ALWAYS_PROTECTED)}")
    for key in ("protected", "high_risk", "checks"):
        print(f"{key}: {' · '.join(config.get(key, [])) or 'none'}")
    print(f"rules: {len(list((root / '.brigade' / 'rules').glob('*.md')))}")
    return 0


def cmd_paths(root: Path) -> int:
    config = load(root)
    paths = [line for line in sys.stdin.read().splitlines() if line]
    protected = [p for p in paths if matches(p, ALWAYS_PROTECTED + config.get("protected", []))]
    if protected:
        print("protected paths changed: " + ", ".join(protected), file=sys.stderr)
        return 1
    risky = [p for p in paths if matches(p, config.get("high_risk", []))]
    print("risk high: " + ", ".join(risky) if risky else "risk standard")
    for rule in rule_files(root, paths):
        print(f"rule {rule}")
    return 0


def in_brigade(event: dict, cwd: str) -> bool:
    """A subagent, or a headless cook at a station. Never the user's own session."""
    return bool(event.get("agent_id")) or git(cwd, "branch", "--show-current").startswith("brigade/")


def cmd_guard() -> int:
    event = json.load(sys.stdin)
    cwd = event.get("cwd") or os.getcwd()
    root = main_checkout(cwd)
    if root is None or not (root / ".brigade" / "config.json").exists() or not in_brigade(event, cwd):
        return 0
    # Not load(): an old or odd value elsewhere must never stop every agent in the repo.
    protected = read_config(root).get("protected", [])
    given = event.get("tool_input") or {}
    tool = event.get("tool_name", "")
    named = [str(given[k]) for k in ("file_path", "notebook_path", "path", "glob") if given.get(k)]
    if tool in ("Edit", "Write", "NotebookEdit"):
        protected = ALWAYS_PROTECTED + protected
    named += [w for w in re.split(r"[\s\"'`;|&<>()=:,]+", str(given.get("command", ""))) if w]
    tops = {os.path.realpath(t) for t in (git(cwd, "rev-parse", "--show-toplevel"), str(root)) if t}
    for name in named:
        full = os.path.normpath(os.path.join(cwd, os.path.expanduser(name)))
        for candidate in {full, os.path.realpath(full)}:
            # Relative to the checkout that holds it; elsewhere, the whole path.
            rel = candidate.lstrip("/")
            for top in tops | {git(os.path.dirname(candidate), "rev-parse", "--show-toplevel")} - {""}:
                if candidate.startswith(top + "/"):
                    rel = candidate[len(top) + 1:]
            if matches(rel, protected):
                print(f"brigade: {name} is protected by .brigade/config.json. "
                      "Do not look for another way in: report it to the chef.", file=sys.stderr)
                return 2
    return 0


def main() -> int:
    command = sys.argv[1] if len(sys.argv) == 2 else ""
    if command == "guard":
        try:
            return cmd_guard()
        except Exception as err:  # any other exit code would let the call through
            print(f"brigade guard: {err}", file=sys.stderr)
            return 2
    if command not in ("check", "paths"):
        print(__doc__, file=sys.stderr)
        return 2
    root = main_checkout(os.getcwd())
    if root is None:
        print("house: not in a git repository", file=sys.stderr)
        return 1
    try:
        return cmd_check(root) if command == "check" else cmd_paths(root)
    except ConfigError as err:
        print(f"house: {err}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
