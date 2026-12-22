#!/usr/bin/env python3
"""stats.py — how the brigade is doing, from .brigade/runs/log.csv.

Tickets approved at the first pass, refires, 86'd and time from station to
merge, overall and by risk and cook model. Run it from anywhere in the repo.
"""
from __future__ import annotations

import csv
import os
import sys
from datetime import datetime
from statistics import median

from house import main_checkout

VERDICTS = ("APPROVE", "REFIRE", "86D")


def tickets(lines) -> list[dict]:
    """One entry per run and ticket; a line cut short or out of shape is skipped."""
    found: dict[tuple, dict] = {}
    for row in csv.reader(lines):
        if len(row) != 8 or row[0] == "time":
            continue
        time, run, ticket, event, _, risk, model, _ = row
        try:
            at = datetime.strptime(time, "%Y-%m-%dT%H:%M:%SZ")
        except ValueError:
            continue
        t = found.setdefault((run, ticket), {
            "run": run, "risk": "unknown", "model": "unknown", "last": "",
            "first": None, "refires": 0, "out": False, "opened": None, "minutes": None})
        t["risk"], t["model"] = risk or t["risk"], model or t["model"]
        if event in VERDICTS:
            t["first"] = t["first"] or event
            # Two passes saying REFIRE on one plate are one refire.
            t["refires"] += event == "REFIRE" and t["last"] != "REFIRE"
            t["out"] = event == "86D"
        elif event == "open":
            t["opened"] = at
        elif event == "merged" and t["opened"]:
            t["minutes"] = (at - t["opened"]).total_seconds() / 60
        t["last"] = event
    return list(found.values())


def line(name: str, group: list[dict]) -> str:
    judged = [t for t in group if t["first"]]
    times = [t["minutes"] for t in group if t["minutes"] is not None]
    first = sum(t["first"] == "APPROVE" for t in judged)
    share = f"{100 * first / len(judged):.0f}%" if judged else "-"
    refires = f"{sum(t['refires'] for t in judged) / len(judged):.2f}" if judged else "-"
    time = f"{median(times):.0f}m" if times else "-"
    return f"{name:<24}{len(judged):>8}{share:>12}{refires:>10}{sum(t['out'] for t in judged):>7}{time:>8}"


def main() -> int:
    root = main_checkout(os.getcwd())
    path = root / ".brigade" / "runs" / "log.csv" if root else None
    if path is None or not path.exists():
        print("no brigade run logged in this repo yet")
        return 0
    with path.open(encoding="utf-8", errors="replace", newline="") as log:
        every = tickets(log)
    judged = sum(bool(t["first"]) for t in every)
    print(f"{len({t['run'] for t in every})} runs, {len(every)} tickets, {judged} judged\n")
    print(f"{'':<24}{'judged':>8}{'first pass':>12}{'refires':>10}{'86d':>7}{'time':>8}")
    print(line("all", every))
    for key in ("risk", "model"):
        for value in sorted({t[key] for t in every}):
            print(line(f"{key} {value}", [t for t in every if t[key] == value]))
    if judged < 20:
        print("\nFewer than 20 judged tickets: too few to compare groups.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
