#!/usr/bin/env python3
"""Print one run as a timeline: the Redis log lines that matter, then each state change the
raw client recorded (UTC time, state, how long that command took, how many in a row).
usage: 52-timeline.py results/runs/<run>"""
import datetime, json, re, sys
from pathlib import Path

d = Path(sys.argv[1])
keep = ("User requested shutdown", "Saving the final", "Calling fsync", "DB saved", "ready to exit",
        "Redis is starting", "Loading RDB", "DB loaded from", "Ready to accept")
print("# redis-server.log")
for line in (d / "redis-server.log").read_text().splitlines():
    m = re.match(r"\d+:([A-Z]) \d\d \w{3} \d{4} ([\d:.]+) ([*#]) (.*)", line)
    if m and any(k in m.group(4) for k in keep):
        print(f"{m.group(2)} {m.group(4)}")
p = json.loads((d / "probe.json").read_text())
ev = p["events"]
print("# raw client (probe.json)")
for i, e in enumerate(ev):
    t = datetime.datetime.fromtimestamp(e["t"], datetime.timezone.utc).strftime("%H:%M:%S.%f")[:-3]
    print(f"{t} {e['state']:<13} {e['took_ms']:>7.1f} ms")
print("counts:", ", ".join(f"{k} {v}" for k, v in p["counts"].items()), f"| unavailable {p['unavailable_s']} s")
