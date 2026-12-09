#!/usr/bin/env bash
# One measured run: put the old redis-server back, start both probes, then start
# apt-daily-upgrade.service exactly as the timer would (unattended-upgrades installs the
# security update and the package's postinst restarts Redis). Collects the probe output and
# the Redis, unattended-upgrades and dpkg logs for the run window.
# usage: [TUNED=ms] 30-run.sh MODE KEYS REP      MODE: see 25-mode.sh
# TUNED adds a second ioredis client with maxLoadingRetryTime set to that many ms.
set -euo pipefail
MODE=$1 KEYS=$2 REP=$3
OLD=5:7.0.15-1build2
export DEBIAN_FRONTEND=noninteractive
D=/root/lab/results/runs/$MODE${TUNED:+-tuned}-$KEYS-r$REP; rm -rf "$D"; mkdir -p "$D"
APT="apt-get -o DPkg::Lock::Timeout=600 -q -y"
ready() { for i in $(seq 1 600); do [ "$(redis-cli info persistence 2>/dev/null | tr -d '\r' | awk -F: '/^loading:/{print $2}')" = 0 ] && return; sleep 0.1; done; echo "redis not ready" >&2; exit 1; }

# 1. back to the old package (its postinst restarts Redis; not measured)
NEEDRESTART_MODE=l $APT --allow-downgrades install "redis-server=$OLD" "redis-tools=$OLD" > "$D/downgrade.log" 2>&1
ready
[ "$MODE" = none ] && python3 /root/lab/populate.py "$KEYS"
sleep 5
{
  echo "before_version=$(dpkg-query -W -f '${Version}' redis-server)"
  echo "before_pid=$(systemctl show -p MainPID --value redis-server)"
  echo "before_dbsize=$(redis-cli dbsize)"
  redis-cli info memory | tr -d '\r' | grep -E '^used_memory_human'
  { ls -l /var/lib/redis /var/lib/redis/appendonlydir 2>/dev/null || true; } | awk 'NF > 5 {print "file", $5, $NF}'
  echo "mem_available_kb=$(awk '/MemAvailable/{print $2}' /proc/meminfo)"
} > "$D/before.txt"

# 2. probes
rm -f /tmp/stop-probe
LOGLINES=$(wc -l < /var/log/redis/redis-server.log)
UULINES=$(wc -l < /var/log/unattended-upgrades/unattended-upgrades.log 2>/dev/null || echo 0)
DPKGLINES=$(wc -l < /var/log/dpkg.log)
python3 /root/lab/probe.py "$D/probe.json" /tmp/stop-probe &
P1=$!
(cd /root/lab && node probe-ioredis.js "$D/ioredis.json" /tmp/stop-probe) &
P2=$!
P3=
if [ -n "${TUNED:-}" ]; then  # a second ioredis client with maxLoadingRetryTime=$TUNED ms
  (cd /root/lab && node probe-ioredis.js "$D/ioredis-tuned.json" /tmp/stop-probe "$TUNED") &
  P3=$!
fi
sleep 3

# 3. the real daily upgrade job, as the timer starts it
rm -f /var/lib/apt/periodic/*-stamp
T0=$(date +%s.%N)
systemctl start apt-daily-upgrade.service
T1=$(date +%s.%N)
ready; sleep 3
touch /tmp/stop-probe; wait $P1 $P2 $P3

# 4. evidence
{
  echo "service_start=$T0"; echo "service_end=$T1"
  echo "after_version=$(dpkg-query -W -f '${Version}' redis-server)"
  echo "after_pid=$(systemctl show -p MainPID --value redis-server)"
  echo "after_dbsize=$(redis-cli dbsize)"
  echo "oom_kills=$(journalctl -k -b --no-pager | grep -c 'Out of memory' || true)"
} > "$D/after.txt"
tail -n +$((LOGLINES + 1)) /var/log/redis/redis-server.log > "$D/redis-server.log"
tail -n +$((UULINES + 1)) /var/log/unattended-upgrades/unattended-upgrades.log > "$D/unattended-upgrades.log"
tail -n +$((DPKGLINES + 1)) /var/log/dpkg.log > "$D/dpkg.log"
python3 -c "import json;d=json.load(open('$D/probe.json'));i=json.load(open('$D/ioredis.json'));print('$MODE $KEYS r$REP', 'raw unavailable_s', d['unavailable_s'], d.get('spans_s'), '| ioredis failed', i['failed'], 'max_ms', i['max_ms'])"
