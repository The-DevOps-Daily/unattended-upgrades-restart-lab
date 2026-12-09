#!/usr/bin/env bash
# Move apt-daily-upgrade.timer to 00:30 UTC with a drop-in, first the common wrong way
# (without resetting OnCalendar), then the right way, and sample the new fire window.
# usage: 60-timer-override.sh [N]
set -eu
N=${1:-300}
DIR=/etc/systemd/system/apt-daily-upgrade.timer.d
systemctl enable --now apt-daily-upgrade.timer >/dev/null 2>&1
echo "## stock"; { systemctl list-timers apt-daily-upgrade.timer --all || true; } | head -2

mkdir -p $DIR
printf '[Timer]\nOnCalendar=*-*-* 00:30\nRandomizedDelaySec=15m\n' > $DIR/override.conf
systemctl daemon-reload; systemctl restart apt-daily-upgrade.timer
echo; echo "## WRONG: drop-in without an empty OnCalendar= line"; cat $DIR/override.conf
echo "\$ systemctl show apt-daily-upgrade.timer -p TimersCalendar -p RandomizedDelayUSec"
systemctl show apt-daily-upgrade.timer -p TimersCalendar -p RandomizedDelayUSec

printf '[Timer]\nOnCalendar=\nOnCalendar=*-*-* 00:30\nRandomizedDelaySec=15m\n' > $DIR/override.conf
systemctl daemon-reload; systemctl restart apt-daily-upgrade.timer
echo; echo "## RIGHT: reset OnCalendar first"; cat $DIR/override.conf
echo "\$ systemctl show apt-daily-upgrade.timer -p TimersCalendar -p RandomizedDelayUSec"
systemctl show apt-daily-upgrade.timer -p TimersCalendar -p RandomizedDelayUSec
echo "\$ systemctl list-timers apt-daily-upgrade.timer"; { systemctl list-timers apt-daily-upgrade.timer || true; } | head -2

# Sampling only: lift the start rate limit so the timer can be restarted N times quickly.
printf '[Unit]\nStartLimitIntervalSec=0\n' > $DIR/zz-lab-sampling.conf; systemctl daemon-reload
out=/root/lab/results/timer-samples-override.txt; : > $out
for i in $(seq 1 "$N"); do systemctl restart apt-daily-upgrade.timer; systemctl show apt-daily-upgrade.timer -p NextElapseUSecRealtime --value >> $out; done
rm -f $DIR/zz-lab-sampling.conf; systemctl daemon-reload
echo; echo "## $N restarts with the override, fire times HH:MM UTC"
sed -E 's/^[A-Za-z]+ [0-9-]+ ([0-9]{2}:[0-9]{2}):.*/\1/' $out | sort | awk 'NR==1{print "first:", $0} END{print "last: ", $0}'
systemctl disable --now apt-daily-upgrade.timer >/dev/null 2>&1
