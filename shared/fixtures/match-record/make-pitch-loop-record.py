#!/usr/bin/env python3
"""Builds valid-pitch-loop.json (task 2.7) from ../routes/pitch-loop.gpx and ../hr/match-hr.csv.
Deterministic: rerunning gives the same file. Synthetic data only.

The Match is a Wear record with 2 x 7 min halves and a 1 min Break, laid over the
900 s route: 1st half 10:00:00-10:07:00Z, Break, 2nd half 10:08:00-10:15:00Z, so the
Break points lie outside every Period (the heatMap vectors use that).
Route speed follows the Wear fallback with no SPEED capability: the speed computed from
this and the previous fix, null for the first point (no previous fix).
HR is the CSV from offset 600 (its kickoff) at 1 Hz.

Usage: python3 make-pitch-loop-record.py > valid-pitch-loop.json
"""
import json
import math
import os
import re
import sys
from datetime import datetime, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
R = 6371008.8          # mean Earth radius, as make-pitch-loop.py
ACCURACY_M = 4.0
HR_OFFSET_S = 600      # kickoff in match-hr.csv


def load_route():
    pts = []
    pat = re.compile(r'<wpt lat="([^"]+)" lon="([^"]+)"><time>([^<]+)</time></wpt>')
    with open(os.path.join(HERE, "..", "routes", "pitch-loop.gpx")) as f:
        for line in f:
            m = pat.search(line)
            if m:
                t = datetime.strptime(m.group(3), "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
                pts.append((int(t.timestamp() * 1000), float(m.group(1)), float(m.group(2))))
    return pts


def load_hr():
    with open(os.path.join(HERE, "..", "hr", "match-hr.csv")) as f:
        rows = [line.strip().split(",") for line in f][1:]
    return {int(o): int(b) for o, b in rows}


def dist(a, b):
    la1, lo1, la2, lo2 = map(math.radians, (a[1], a[2], b[1], b[2]))
    h = math.sin((la2 - la1) / 2) ** 2 + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    return 2 * R * math.asin(math.sqrt(h))


def fmt(v, ind=0):
    """JSON with objects expanded and short arrays or objects kept on one line."""
    flat = json.dumps(v, separators=(", ", ": "))
    if len(flat) + ind <= 110 and not (isinstance(v, list) and v and isinstance(v[0], list)):
        return flat
    pad, inner = " " * ind, " " * (ind + 2)
    if isinstance(v, dict):
        body = ",\n".join(f"{inner}{json.dumps(k)}: {fmt(x, ind + 2)}" for k, x in v.items())
        return "{\n" + body + "\n" + pad + "}"
    if isinstance(v, list):
        body = ",\n".join(inner + fmt(x, ind + 2) for x in v)
        return "[\n" + body + "\n" + pad + "]"
    return flat


def main():
    pts = load_route()
    hr_csv = load_hr()
    start = pts[0][0]
    end = pts[-1][0]
    halves = [(1, start, start + 420_000), (2, start + 480_000, start + 900_000)]

    route, prev = [], None
    for p in pts:
        speed = None if prev is None else round(dist(prev, p) / ((p[0] - prev[0]) / 1000), 2)
        route.append([p[0], p[1], p[2], ACCURACY_M, speed])
        prev = p
    hr = [[start + i * 1000, hr_csv[HR_OFFSET_S + i]] for i in range(len(pts))]

    def stats(t0, t1):
        seg = [p for p in pts if t0 <= p[0] <= t1]
        d = sum(dist(a, b) for a, b in zip(seg, seg[1:]))
        sp = [r[4] for r in route if t0 <= r[0] <= t1 and r[4] is not None]
        bpm = [b for t, b in hr if t0 <= t <= t1]
        return {"distanceM": round(d, 1), "avgHr": round(sum(bpm) / len(bpm)), "maxHr": max(bpm),
                "maxSpeedMps": max(sp)}

    periods = []
    for n, k, e in halves:
        periods.append({"period": n, "kickoffEpochMs": k, "endEpochMs": e, "durationMs": e - k,
                        "stoppageMs": 0, "playingMs": e - k, "sidelineMs": 0, **stats(k, e)})
    whole = stats(start, end)
    rec = {
        "schema": 1,
        "id": "5e1d0c4a-0000-4000-8000-000000000901",
        "app": "wear",
        "appVersion": "0.1.0",
        "startEpochMs": start,
        "endEpochMs": end,
        "endReason": "FINISHED",
        "settings": {"halfLen": 7, "numPeriods": 2, "etLen": 7, "knockoutAtKickoff": False,
                     "scoreOn": False, "position": 3},
        "periods": periods,
        "totals": {"playingMs": 840_000, "sidelineMs": 0, "elapsedMs": end - start,
                   "distanceM": round(sum(p["distanceM"] for p in periods), 1),
                   "avgHr": whole["avgHr"], "maxHr": whole["maxHr"],
                   "maxSpeedMps": max(p["maxSpeedMps"] for p in periods), "calories": 118.0},
        "route": route,
        "hr": hr,
    }
    sys.stdout.write(fmt(rec) + "\n")


if __name__ == "__main__":
    main()
