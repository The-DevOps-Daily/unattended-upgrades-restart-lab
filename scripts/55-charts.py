#!/usr/bin/env python3
"""Chart specs for the post (```chart JSON), from results/summary.json and the timer samples.
Writes results/charts.json.
usage: 55-charts.py [RESULTS_DIR]"""
import json, re, sys
from pathlib import Path

R = Path(sys.argv[1] if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent / "results")
S = json.loads((R / "summary.json").read_text())
LABEL = {"rdb": "Snapshots (Ubuntu default)", "aof": "AOF, just rewritten", "aof-full": "AOF, big incr file", "aof-nosave": "AOF only, no snapshots", "none": "No persistence"}
charts = {}

for keys in sorted({g["keys"] for g in S["groups"]}):
    rows = []
    for g in S["groups"]:
        if g["keys"] != keys or g["mode"] not in LABEL:
            continue
        for part, name in [("blocked_s", "blocked (final save)"), ("refused_s", "ECONNREFUSED"), ("loading_s", "LOADING")]:
            if part in g:
                rows.append({"label": LABEL[g["mode"]], "value": g[part]["median"], "series": name})
    charts[f"phases_{keys}"] = {"type": "bar", "unit": "s", "rows": rows}
    charts[f"total_{keys}"] = {"type": "bar", "unit": "s", "rows": [
        {"label": LABEL[g["mode"]], "value": g["unavailable_s"]["median"], "tick": g["unavailable_s"]["max"]}
        for g in S["groups"] if g["keys"] == keys and g["mode"] in LABEL]}


def minutes(path):
    out = []
    for line in path.read_text().split("\n"):
        m = re.search(r" (\d\d):(\d\d):(\d\d) UTC", line)
        if m:
            h, mi, s = map(int, m.groups())
            out.append(h * 60 + mi + s / 60)
    return out


up = minutes(R / "timers" / "timer-samples-apt-daily-upgrade.txt")
buckets = [0] * 6
for m in up:
    buckets[min(5, int((m - 360) // 10))] += 1
charts["timer_upgrade"] = {"type": "bar", "rows": [
    {"label": f"06:{i * 10:02d}-06:{i * 10 + 9:02d}", "value": n} for i, n in enumerate(buckets)]}
ov = R / "timers" / "timer-samples-override.txt"
if ov.exists():
    om = minutes(ov)
    ob = [0] * 3
    for m in om:
        ob[min(2, int((m - 30) // 5))] += 1
    charts["timer_override"] = {"type": "bar", "rows": [
        {"label": f"00:{30 + i * 5:02d}-00:{34 + i * 5:02d}", "value": n} for i, n in enumerate(ob)]}
json.dump(charts, open(R / "charts.json", "w"), indent=1)
print(json.dumps(charts, indent=1)[:3000])
