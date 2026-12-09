#!/usr/bin/env python3
"""Load N keys (k:00000000 ...) with 100-character values from a seeded generator into the
local Redis through redis-cli --pipe, plus the probe key. The values are random text, so the
RDB file does not compress them away.
usage: populate.py N [SEED] [START]"""
import random, string, subprocess, sys
n = int(sys.argv[1]); seed = int(sys.argv[2]) if len(sys.argv) > 2 else 1; start = int(sys.argv[3]) if len(sys.argv) > 3 else 0
rng = random.Random(seed)
alpha = (string.ascii_letters + string.digits).encode()
p = subprocess.Popen(["redis-cli", "--pipe"], stdin=subprocess.PIPE, stdout=subprocess.DEVNULL)
def cmd(*args):
    out = b"*%d\r\n" % len(args)
    for a in args:
        out += b"$%d\r\n%s\r\n" % (len(a), a)
    return out
buf = [cmd(b"SET", b"probe:k", b"hello")]
for i in range(start, start + n):
    buf.append(cmd(b"SET", b"k:%08d" % i, bytes(rng.choices(alpha, k=100))))
    if len(buf) >= 10000:
        p.stdin.write(b"".join(buf)); buf = []
p.stdin.write(b"".join(buf)); p.stdin.close(); p.wait()
