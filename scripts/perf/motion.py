#!/usr/bin/env python3
"""Counts the visual faults of the player's open and close animations from `PLAID_DEBUG_MOTION` lines.

Usage: xcrun simctl spawn <sim> log show --last 2m --predicate 'eventMessage CONTAINS "plaid-motion"' \
       | python3 scripts/perf/motion.py

One line per animation (a run ends after 0.25 s without a frame):
- frames, duration, longest gap between two frames, frames dropped at 60 Hz;
- reversals: the progress turning back mid-way (a bounce past the whole screen redraws the rounded corners);
- outside: frames drawn past the end values (0 or 1), where the clipping and the corners switch.
"""
import re
import sys

FRAME = 1 / 60
lines = [tuple(map(float, m.groups())) for m in
         (re.search(r"plaid-motion ([\d.]+) (-?[\d.]+)", line) for line in sys.stdin) if m]

runs, current = [], []
for time, progress in lines:
    if current and time - current[-1][0] > 0.25:
        runs.append(current)
        current = []
    current.append((time, progress))
if current:
    runs.append(current)

totals = {"reversals": 0, "outside": 0, "dropped": 0}
for run in runs:
    if len(run) < 3:
        continue
    gaps = [b[0] - a[0] for a, b in zip(run, run[1:])]
    steps = [b[1] - a[1] for a, b in zip(run, run[1:]) if abs(b[1] - a[1]) > 1e-4]
    reversals = sum(1 for a, b in zip(steps, steps[1:]) if a * b < 0)
    outside = sum(1 for _, p in run if p > 1.0005 or p < -0.0005)
    dropped = sum(round(g / FRAME) - 1 for g in gaps if g > 1.5 * FRAME)
    kind = "open" if run[-1][1] > run[0][1] else "close"
    print(f"{kind:5} {run[0][1]:.2f}->{run[-1][1]:.2f}  frames {len(run):3}  {1000 * (run[-1][0] - run[0][0]):4.0f} ms  "
          f"longest gap {1000 * max(gaps):3.0f} ms  dropped {dropped:2}  reversals {reversals}  outside {outside}")
    totals["reversals"] += reversals
    totals["outside"] += outside
    totals["dropped"] += dropped

print("total", " ".join(f"{k} {v}" for k, v in totals.items()))
