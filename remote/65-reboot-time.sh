#!/usr/bin/env bash
# What Automatic-Reboot-Time controls: fake "an update needs a reboot", run unattended-upgrade
# with the Ubuntu default (no automatic reboot) and then with Automatic-Reboot "true" and a
# time, read the scheduled shutdown, cancel it.
set -euo pipefail
touch /var/run/reboot-required
echo "## Ubuntu default: Automatic-Reboot is false"
apt-config dump | grep -E 'Unattended-Upgrade::Automatic-Reboot' || echo "(not set)"
unattended-upgrade -v 2>&1 | tail -2
cat /run/systemd/shutdown/scheduled 2>/dev/null || echo "no shutdown scheduled"
printf 'Unattended-Upgrade::Automatic-Reboot "true";\nUnattended-Upgrade::Automatic-Reboot-Time "02:30";\n' > /etc/apt/apt.conf.d/52lab-reboot
echo; echo "## with /etc/apt/apt.conf.d/52lab-reboot"; cat /etc/apt/apt.conf.d/52lab-reboot
unattended-upgrade -v 2>&1 | tail -2
usec=$(awk -F= '/^USEC=/{print $2}' /run/systemd/shutdown/scheduled)
echo "scheduled for: $(date -u -d "@$((usec / 1000000))" '+%F %T UTC')"
shutdown -c; rm -f /etc/apt/apt.conf.d/52lab-reboot /var/run/reboot-required
echo "cancelled"
