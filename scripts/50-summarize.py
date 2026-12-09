#!/usr/bin/env python3
"""Summarize results/runs/*: one row per run, then the median/min/max per mode and size.
Reads only files written by remote/30-run.sh. Skips r0 (the trial run, see README).
Writes results/summary.md and results/summary.json.
usage: 50-summarize.py [RESULTS_DIR]"""
import json, re, statistics, sys
from datetime import datetime
from pathlib import Path

R = Path(sys.argv[1] if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent / "results")
ORDER = ["rdb", "aof", "aof-full", "aof-full-tuned", "aof-nosave", "none"]


def kv(path):
    return dict(l.split("=", 1) for l in path.read_text().splitlines() if "=" in l and not l.startswith("file"))


def log_times(path):
    """Shutdown (SIGTERM to 'ready to exit') and load ('Server initialized' to 'Ready to accept') in s."""
    ts = {}
    for line in path.read_text().splitlines():
        m = re.match(r"\d+:[A-Z] (\d\d \w{3} \d{4} [\d:.]+) [*#] (.*)", line)
        if not m:
            continue
        t = datetime.strptime(m.group(1), "%d %b %Y %H:%M:%S.%f").timestamp()
        msg = m.group(2)
        for key, pat in [("shutdown_begin", "User requested shutdown"), ("shutdown_end", "ready to exit"),
                         ("init", "Server initialized"), ("ready", "Ready to accept connections")]:
            if pat in msg and key not in ts:
                ts[key] = t
        m2 = re.search(r"DB loaded from (?:disk|append only file): ([\d.]+) seconds", msg)
        if m2:
            ts["load_reported"] = float(m2.group(1))
    out = {}
    if "shutdown_begin" in ts and "shutdown_end" in ts:
        out["shutdown_s"] = round(ts["shutdown_end"] - ts["shutdown_begin"], 3)
    if "init" in ts and "ready" in ts:
        out["start_to_ready_s"] = round(ts["ready"] - ts["init"], 3)
    if "shutdown_end" in ts and "init" in ts:
        out["exit_to_init_s"] = round(ts["init"] - ts["shutdown_end"], 3)
    out["load_reported_s"] = ts.get("load_reported")
    return out


def job_times(d, a):
    """Seconds from the start of apt-daily-upgrade.service to the SIGTERM Redis logged, and job length."""
    m = re.search(r"signal-handler \((\d+)\) Received SIGTERM", (d / "redis-server.log").read_text())
    t0, t1 = float(a["service_start"]), float(a["service_end"])
    return {"sigterm_after_job_start_s": round(int(m.group(1)) - t0) if m else None, "job_s": round(t1 - t0, 1)}


def tuned(d, p):
    f = d / "ioredis-tuned.json"
    if not f.exists():
        return {}
    t = json.loads(f.read_text())
    ready = [e["t"] for e in t["events"] if e["ev"] == "ready"]
    return {"tuned_failed": t["failed"], "tuned_max_ms": t["max_ms"],
            "tuned_ready_after_raw_ok_s": round(ready[-1] - p["first_ok_after"], 3) if ready and p.get("first_ok_after") else None}


rows = []
for d in sorted((R / "runs").iterdir()):
    m = re.match(r"(.+)-(\d+)-r(\d+)$", d.name)
    if not m or m.group(3) == "0":
        continue
    mode, keys, rep = m.group(1), int(m.group(2)), int(m.group(3))
    p = json.loads((d / "probe.json").read_text())
    io = json.loads((d / "ioredis.json").read_text())
    b, a = kv(d / "before.txt"), kv(d / "after.txt")
    ready = [e["t"] for e in io["events"] if e["ev"] == "ready"]
    row = {
        "mode": mode, "keys": keys, "rep": rep,
        "pid_changed": b["before_pid"] != a["after_pid"],
        "upgraded": b["before_version"] != a["after_version"],
        "dbsize_before": int(b["before_dbsize"]), "dbsize_after": int(a["after_dbsize"]),
        "unavailable_s": p["unavailable_s"],
        "blocked_s": round(sum(p.get("spans_s", {}).get(k, 0) for k in ("closed", "slow", "timeout")), 3),
        "refused_s": p.get("spans_s", {}).get("ECONNREFUSED", 0),
        "loading_s": p.get("spans_s", {}).get("LOADING", 0),
        "counts": p["counts"],
        "ioredis_failed": io["failed"], "ioredis_max_ms": io["max_ms"],
        "ioredis_ready_after_raw_ok_s": round(ready[-1] - p["first_ok_after"], 3) if ready and p.get("first_ok_after") else None,
        "oom_kills": int(a.get("oom_kills", 0)),
        **tuned(d, p),
        **log_times(d / "redis-server.log"),
        **job_times(d, a),
    }
    rows.append(row)

med = lambda xs: round(statistics.median(xs), 3)
groups = []
for keys in sorted({r["keys"] for r in rows}):
    for mode in ORDER:
        g = [r for r in rows if r["mode"] == mode and r["keys"] == keys]
        if not g:
            continue
        s = {"mode": mode, "keys": keys, "runs": len(g),
             "pid_changed": sum(r["pid_changed"] for r in g), "upgraded": sum(r["upgraded"] for r in g),
             "data_kept": sum(r["dbsize_after"] == r["dbsize_before"] for r in g),
             "ioredis_failed_total": sum(r["ioredis_failed"] for r in g),
             "oom_kills": sum(r["oom_kills"] for r in g),
             "tuned_failed_total": sum(r.get("tuned_failed", 0) for r in g)}
        for f in ["unavailable_s", "blocked_s", "refused_s", "loading_s", "shutdown_s", "start_to_ready_s", "ioredis_max_ms", "ioredis_ready_after_raw_ok_s", "tuned_max_ms", "tuned_ready_after_raw_ok_s", "sigterm_after_job_start_s", "job_s"]:
            xs = [r[f] for r in g if r.get(f) is not None]
            if xs:
                s[f] = {"median": med(xs), "min": min(xs), "max": max(xs)}
        groups.append(s)

json.dump({"runs": rows, "groups": groups}, open(R / "summary.json", "w"), indent=1)
with open(R / "summary.md", "w") as f:
    f.write("Median (min to max) over the runs in each group. Times in seconds unless noted.\n\n")
    f.write("| mode | keys | runs | Redis restarted | data kept | raw client unavailable | blocked in shutdown | ECONNREFUSED | LOADING | Redis shutdown (log) | Redis start to ready (log) | ioredis failed cmds | ioredis max latency ms | ioredis ready after Redis was (s) |\n")
    f.write("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|\n")
    fmt = lambda s, k: f"{s[k]['median']} ({s[k]['min']} to {s[k]['max']})" if k in s else "-"
    for s in groups:
        f.write(f"| {s['mode']} | {s['keys']} | {s['runs']} | {s['pid_changed']}/{s['runs']} | {s['data_kept']}/{s['runs']} | {fmt(s,'unavailable_s')} | {fmt(s,'blocked_s')} | {fmt(s,'refused_s')} | {fmt(s,'loading_s')} | {fmt(s,'shutdown_s')} | {fmt(s,'start_to_ready_s')} | {s['ioredis_failed_total']} | {fmt(s,'ioredis_max_ms')} | {fmt(s,'ioredis_ready_after_raw_ok_s')} |\n")
    tuned_groups = [s for s in groups if "tuned_max_ms" in s]
    if tuned_groups:
        f.write("\nSecond ioredis client with maxLoadingRetryTime=1000 (runs with TUNED=1000):\n\n| mode | keys | runs | failed cmds | max latency ms | ready after Redis was (s) |\n|---|---|---|---|---|---|\n")
        for s in tuned_groups:
            f.write(f"| {s['mode']} | {s['keys']} | {s['runs']} | {s['tuned_failed_total']} | {fmt(s,'tuned_max_ms')} | {fmt(s,'tuned_ready_after_raw_ok_s')} |\n")
print(open(R / "summary.md").read())
