#!/usr/bin/env python3
"""Generates match-hr.csv (task 2.8). Deterministic (fixed seed): rerunning gives the same file.

Synthetic heart rate for one player, 1 Hz, offsets in seconds from the start of the trace:
    0..600      warm-up (10 min), from rest to about 130 bpm
    600..3300   first half (45 min), 150-170 bpm with sprint peaks up to about 190
    3300..4200  half-time (15 min), drops to about 95-100 bpm
    4200..6900  second half (45 min), slightly higher than the first (cardiac drift)
    6900..7200  cool-down (5 min)

Usage: python3 make-match-hr.py > match-hr.csv
"""
import random

WARMUP_END, H1_END, HT_END, H2_END, END = 600, 3300, 4200, 6900, 7200
rng = random.Random(20250101)


def target(t, sprint_until):
    if t < WARMUP_END:
        return 70 + 60 * (t / WARMUP_END) + (10 if 300 <= t < 330 or 480 <= t < 500 else 0)
    if t < H1_END or HT_END <= t < H2_END:
        base = 155 if t < H1_END else 160
        # Slow waves of play: a few bpm up and down over a few minutes.
        wave = 8 if (t // 150) % 3 == 0 else (-6 if (t // 150) % 3 == 1 else 2)
        return base + wave + (30 if t < sprint_until else 0)
    if t < HT_END:
        return 95
    return 105 - 15 * (t - H2_END) / (END - H2_END)


def main():
    hr, sprint_until = 65.0, -1
    print("offset_s,bpm")
    for t in range(END + 1):
        in_play = WARMUP_END <= t < H1_END or HT_END <= t < H2_END
        if in_play and t >= sprint_until + 20 and rng.random() < 0.012:
            sprint_until = t + rng.randint(5, 12)       # a 5-12 s sprint
        goal = target(t, sprint_until)
        tau = 12.0 if goal > hr else 35.0               # HR rises faster than it falls
        hr += (goal - hr) / tau
        bpm = round(hr + rng.uniform(-1.5, 1.5))
        print(f"{t},{max(60, min(200, bpm))}")


if __name__ == "__main__":
    main()
