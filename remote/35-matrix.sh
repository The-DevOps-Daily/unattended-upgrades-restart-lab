#!/usr/bin/env bash
# Every persistence mode at two dataset sizes, 5 runs each. Run r0 of rdb-400000 was a trial
# and is not part of the matrix (its upgrade job also removed old kernels, see the README).
# usage: 35-matrix.sh [REPS]
set -euo pipefail
REPS=${1:-5}
cd /root/lab
for KEYS in 10000 400000; do
  for MODE in rdb aof aof-full none; do
    ./25-mode.sh "$MODE" "$KEYS" > "results/mode-$MODE-$KEYS.txt" 2>&1
    for REP in $(seq 1 "$REPS"); do ./30-run.sh "$MODE" "$KEYS" "$REP"; done
  done
done
echo MATRIX DONE
