#!/usr/bin/env bash
# Added after the matrix, before looking at anything but its per-run summary lines:
#  - aof-nosave: AOF on and snapshots off, to check whether the final snapshot at shutdown
#    is what blocks clients (the matrix showed ~1.8 s blocked in both rdb and aof)
#  - aof-full with a second ioredis client (maxLoadingRetryTime=1000), because 2 of 5
#    aof-full runs at 400k keys showed one ioredis command waiting 12 s
set -euo pipefail
cd /root/lab
./25-mode.sh aof-nosave 400000 > results/mode-aof-nosave-400000.txt 2>&1
for REP in 1 2 3 4 5; do ./30-run.sh aof-nosave 400000 "$REP"; done
./25-mode.sh aof-full 400000 > results/mode-aof-full-tuned-400000.txt 2>&1
for REP in 1 2 3 4 5; do TUNED=1000 ./30-run.sh aof-full 400000 "$REP"; done
echo EXTRA DONE
