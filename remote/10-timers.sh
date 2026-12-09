#!/usr/bin/env bash
# Record the stock apt timers on a fresh Ubuntu 24.04 droplet, then sample the randomized
# delay: start an identical copy of each timer N times (pointing at a no-op service) and
# record when it would fire. Also restarts the real apt-daily-upgrade.timer 20 times
# (2.1 s apart, to stay under systemd's default start limit of 5 starts in 10 s).
# usage: 10-timers.sh [N]
set -euo pipefail
N=${1:-500}
echo "## date and time zone"; date -u; timedatectl show -p Timezone
echo; echo "## systemctl list-timers 'apt-daily*' --all"; systemctl list-timers 'apt-daily*' --all
for t in apt-daily apt-daily-upgrade; do
  echo; echo "## systemctl cat $t.timer"; systemctl cat $t.timer | grep -v '^#' | grep -v '^$'
  echo "## systemctl show $t.timer (timer properties)"
  systemctl show $t.timer -p TimersCalendar -p RandomizedDelayUSec -p FixedRandomDelay -p Persistent -p AccuracyUSec
done
echo; echo "## systemctl cat apt-daily-upgrade.service"; systemctl cat apt-daily-upgrade.service | grep -v '^#' | grep -v '^$'

printf '[Service]\nType=oneshot\nExecStart=/bin/true\n' > /run/systemd/system/sample-noop.service
for t in apt-daily apt-daily-upgrade; do
  { printf '[Unit]\nStartLimitIntervalSec=0\n[Timer]\n'; systemctl cat $t.timer | grep -E '^(OnCalendar|RandomizedDelaySec|Persistent)='; echo 'Unit=sample-noop.service'; } > /run/systemd/system/sample-$t.timer
done
systemctl daemon-reload
for t in apt-daily apt-daily-upgrade; do
  out=/root/lab/results/timer-samples-$t.txt; : > "$out"
  for i in $(seq 1 "$N"); do
    systemctl restart sample-$t.timer
    systemctl show sample-$t.timer -p NextElapseUSecRealtime --value >> "$out"
  done
  systemctl stop sample-$t.timer
  echo; echo "## $N samples of sample-$t.timer (same [Timer] settings), fire times as HH:MM UTC, sorted"
  sed -E 's/^[A-Za-z]+ [0-9-]+ ([0-9]{2}:[0-9]{2}):.*/\1/' "$out" | sort | uniq -c | awk '{print $2, $1}' | awk 'NR==1{print "first:", $0} END{print "last: ", $0}'
done
rm -f /run/systemd/system/sample-*; systemctl daemon-reload
echo; echo "## the real apt-daily-upgrade.timer, restarted 20 times"
for i in $(seq 1 20); do sleep 2.1; systemctl restart apt-daily-upgrade.timer; systemctl show apt-daily-upgrade.timer -p NextElapseUSecRealtime --value; done
