#!/usr/bin/env bash
# One needrestart run. Expects OpenSSL (libssl3t64, openssl) to have been put back to the
# noble release version and the droplet rebooted, so every running service maps the old
# libssl (scripts/40-needrestart.sh does both). Applies VARIANT, starts
# apt-daily-upgrade.service as the timer would, and records which services got a new PID.
# VARIANT: default | list | override | envl | policy | policy-override | blacklist
set -euo pipefail
V=$1
D=/root/lab/results/needrestart/$V; rm -rf "$D"; mkdir -p "$D"
CONF=/etc/needrestart/conf.d/50-lab.conf
DROPIN=/etc/systemd/system/apt-daily-upgrade.service.d/lab.conf
case $V in
  list) echo "\$nrconf{restart} = 'l';" > $CONF ;;
  override|policy-override) echo "\$nrconf{override_rc}{qr(^redis-server\\.service\$)} = 0;" > $CONF ;;
  envl) mkdir -p "$(dirname $DROPIN)"; printf '[Service]\nEnvironment=NEEDRESTART_MODE=l\n' > $DROPIN; systemctl daemon-reload ;;
  blacklist) printf 'Unattended-Upgrade::Package-Blacklist {\n    "redis-server";\n};\n' > /etc/apt/apt.conf.d/51lab-blacklist ;;
esac
case $V in
  policy|policy-override) cp /root/lab/policy-rc.d /usr/sbin/policy-rc.d; chmod 755 /usr/sbin/policy-rc.d ;;
esac
for f in $CONF $DROPIN /usr/sbin/policy-rc.d /etc/apt/apt.conf.d/51lab-blacklist; do [ -f "$f" ] && { echo "== $f"; cat "$f"; }; done > "$D/config.txt" || true
pids() { systemctl list-units --type=service --state=running --no-legend --plain | awk '{print $1}' | while read -r u; do echo "$u $(systemctl show -p MainPID --value "$u")"; done | sort; }
pids > "$D/pids-before.txt"
dpkg-query -W -f '${Package} ${Version}\n' redis-server libssl3t64 openssl > "$D/versions-before.txt"
needrestart -b -r l > "$D/needrestart-before.txt" 2>&1 || true
UULINES=$(wc -l < /var/log/unattended-upgrades/unattended-upgrades.log)
DPKGLINES=$(wc -l < /var/log/unattended-upgrades/unattended-upgrades-dpkg.log)
rm -f /var/lib/apt/periodic/*-stamp
CUR=$(journalctl -n0 --show-cursor --no-pager | awk '/cursor:/{print $3}')
# When needrestart re-executes systemd (restart.d/systemd-manager), systemctl loses its D-Bus
# connection and returns an error while the job keeps running, so wait for the unit instead.
systemctl start apt-daily-upgrade.service > "$D/systemctl-start.txt" 2>&1 || echo "systemctl start exited $?" >> "$D/systemctl-start.txt"
for i in $(seq 1 300); do
  case "$(systemctl is-active apt-daily-upgrade.service)" in activating|active|reloading) sleep 1 ;; *) break ;; esac
done
sleep 5
pids > "$D/pids-after.txt"
dpkg-query -W -f '${Package} ${Version}\n' redis-server libssl3t64 openssl > "$D/versions-after.txt"
needrestart -b -r l > "$D/needrestart-after.txt" 2>&1 || true
P=$(systemctl show -p MainPID --value redis-server); ls -l /proc/$P/exe > "$D/redis-exe-after.txt" 2>&1 || true
tail -n +$((UULINES + 1)) /var/log/unattended-upgrades/unattended-upgrades.log > "$D/unattended-upgrades.log"
tail -n +$((DPKGLINES + 1)) /var/log/unattended-upgrades/unattended-upgrades-dpkg.log > "$D/unattended-upgrades-dpkg.log"
journalctl --after-cursor="$CUR" --no-pager -o short-iso | grep -E 'systemd\[1\]: (Stopp|Start)|needrestart|policy-rc' > "$D/journal.txt" || true
join "$D/pids-before.txt" "$D/pids-after.txt" | awk '$2 != $3 {print $1, $2, "->", $3}' > "$D/restarted.txt"
rm -f $CONF $DROPIN /usr/sbin/policy-rc.d /etc/apt/apt.conf.d/51lab-blacklist; systemctl daemon-reload
echo "== $V: services with a new PID"; cat "$D/restarted.txt"; cat "$D/versions-after.txt"
