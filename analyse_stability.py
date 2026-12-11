#!/usr/bin/env python3
"""Analyse a small Fizzle vs AFLNet stability experiment.

Reads the queue file names written by the Fizzle artifact
(id:...,time:<s>,execs:<n>,unstable:<n>,reached:<n>,edges:<n>,...)
and prints, for each output folder: final stability, unstable edges,
reached edges, queue size and executions per second.

Usage:
    python3 analyse_stability.py out-fizzle/lightftp out-aflnet/lightftp
"""
import os
import sys


def parse(name):
    fields = {}
    for part in name.split(","):
        if ":" in part:
            key, value = part.split(":", 1)
            fields[key] = value
    return fields


def analyse(folder):
    queue = os.path.join(folder, "queue")
    if not os.path.isdir(queue):
        queue = folder
    entries = []
    keys = ("id", "time", "execs", "unstable", "reached")
    for name in os.listdir(queue):
        # LibAFL also stores hidden metadata/lock files (".id:...") next to
        # each test case: skip them and keep only the test cases themselves.
        if name.startswith("."):
            continue
        f = parse(name)
        if not all(k in f for k in keys):
            continue
        try:
            entries.append({k: int(f[k]) for k in keys})
        except ValueError:
            continue
    if not entries:
        print(f"{folder}: no queue entries with stability data found")
        return
    entries.sort(key=lambda e: e["id"])
    last = entries[-1]
    reached = last["reached"]
    stability = 100.0 * (1 - last["unstable"] / reached) if reached else float("nan")
    speed = last["execs"] / last["time"] if last["time"] else float("nan")
    print(f"\n== {folder}")
    print(f"  queue entries     : {len(entries)}")
    print(f"  edges reached     : {reached}")
    print(f"  unstable edges    : {last['unstable']}")
    print(f"  stability         : {stability:.1f} %")
    print(f"  executions / s    : {speed:.1f}  (at last queue entry, t = {last['time']} s)")
    print("  stability over time (every ~10% of the queue):")
    step = max(1, len(entries) // 10)
    for e in entries[::step]:
        s = 100.0 * (1 - e["unstable"] / e["reached"]) if e["reached"] else float("nan")
        print(f"    t = {e['time']:>6} s   reached = {e['reached']:>6}   unstable = {e['unstable']:>5}   stability = {s:5.1f} %")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(1)
    for path in sys.argv[1:]:
        analyse(path)
