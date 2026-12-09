#!/usr/bin/env python3
"""Why ioredis sometimes waited 10 s: restart Redis (plain systemctl restart, current dataset)
and poll INFO persistence every 10 ms on fresh connections, printing loading_eta_seconds
while the new process loads. ioredis waits (loading_eta_seconds || 1) * 1000 ms, capped at
maxLoadingRetryTime (default 10000), before it checks again.
usage: 38-loading-eta.py"""
import socket, subprocess, time

def info():
    s = socket.create_connection(("127.0.0.1", 6379), timeout=2)
    s.sendall(b"*2\r\n$4\r\nINFO\r\n$11\r\npersistence\r\n")
    buf = b""
    while b"\r\n" not in buf:
        buf += s.recv(65536)
    head, rest = buf.split(b"\r\n", 1)
    if head.startswith(b"-"):  # -LOADING is not expected for INFO, but do not crash on errors
        s.close(); return {"error": head.decode()}
    n = int(head[1:])
    while len(rest) < n + 2:
        rest += s.recv(65536)
    s.close()
    return dict(l.split(":", 1) for l in rest[:n].decode().split("\r\n") if ":" in l)

subprocess.Popen(["systemctl", "restart", "redis-server"])
t0 = time.time(); seen_loading = False
while time.time() - t0 < 30:
    try:
        d = info()
    except OSError:
        time.sleep(0.01); continue
    if d.get("loading") == "1":
        seen_loading = True
        print(f"{time.time() - t0:6.3f}s loading=1 loaded_perc={d.get('loading_loaded_perc')} loading_eta_seconds={d.get('loading_eta_seconds')}")
    elif seen_loading:
        print(f"{time.time() - t0:6.3f}s loading=0"); break
    time.sleep(0.01)
