#!/usr/bin/env python3
"""A worker-style Redis client with no retry logic: one connection, GET every 5 ms.

It records every state change with a wall-clock timestamp, so the log shows exactly what a
naive client saw while the package upgrade restarted Redis:
  ok          reply in under 100 ms
  slow        reply took 100 ms or more (Redis busy, e.g. saving the final snapshot)
  timeout     no reply within 2 s
  closed      the server closed the connection
  ECONNREFUSED  nothing listening on the port
  LOADING     Redis is up but still loading the dataset
usage: probe.py OUT.json STOPFILE
"""
import json, os, socket, sys, time

OUT, STOP = sys.argv[1], sys.argv[2]
INTERVAL, SLOW, TIMEOUT = 0.005, 0.100, 2.0
CMD = b"*2\r\n$3\r\nGET\r\n$7\r\nprobe:k\r\n"


def read_reply(sock):
    buf = b""
    while b"\r\n" not in buf:
        chunk = sock.recv(4096)
        if not chunk:
            raise ConnectionResetError("closed")
        buf += chunk
    line = buf.split(b"\r\n", 1)[0]
    if line.startswith(b"$") and int(line[1:]) >= 0:  # bulk string: read the body too
        need = len(line) + 2 + int(line[1:]) + 2
        while len(buf) < need:
            chunk = sock.recv(4096)
            if not chunk:
                raise ConnectionResetError("closed")
            buf += chunk
    return line


events, counts, state, sock = [], {}, None, None
t_start = time.time()
while not os.path.exists(STOP):
    t0 = time.time()
    try:
        if sock is None:
            sock = socket.create_connection(("127.0.0.1", 6379), timeout=TIMEOUT)
        sock.sendall(CMD)
        line = read_reply(sock)
        dt = time.time() - t0
        if line.startswith(b"-LOADING"):
            new = "LOADING"
        elif line.startswith(b"-"):
            new = "error:" + line[1:40].decode(errors="replace")
        else:
            new = "slow" if dt >= SLOW else "ok"
    except ConnectionRefusedError:
        new, sock = "ECONNREFUSED", None
    except socket.timeout:
        new, sock = "timeout", None
    except (ConnectionResetError, BrokenPipeError, OSError) as e:
        new, sock = "closed", None
    dt = time.time() - t0
    counts[new] = counts.get(new, 0) + 1
    if new != state:
        events.append({"t": round(t0, 4), "state": new, "took_ms": round(dt * 1000, 1)})
        state = new
    elif new == "slow":  # keep every slow reply, they are the blocked commands
        events.append({"t": round(t0, 4), "state": new, "took_ms": round(dt * 1000, 1)})
    if new != "ok":
        time.sleep(0.005)
    else:
        time.sleep(max(0, INTERVAL - dt))

bad = [e for e in events if e["state"] != "ok"]
summary = {"start": t_start, "end": time.time(), "counts": counts, "events": events}
if bad:
    first_bad = bad[0]["t"]
    after = [e for e in events if e["state"] == "ok" and e["t"] > bad[-1]["t"]]
    first_ok = after[0]["t"] if after else None
    summary["first_bad"] = first_bad
    summary["first_ok_after"] = first_ok
    summary["unavailable_s"] = round(first_ok - first_bad, 3) if first_ok else None
    # time spent in each state = from its first event until the next state change
    spans = {}
    for a, b in zip(events, events[1:]):
        if a["state"] != "ok":
            spans[a["state"]] = round(spans.get(a["state"], 0) + (b["t"] - a["t"]), 3)
    summary["spans_s"] = spans
else:
    summary["unavailable_s"] = 0.0
json.dump(summary, open(OUT, "w"), indent=1)
