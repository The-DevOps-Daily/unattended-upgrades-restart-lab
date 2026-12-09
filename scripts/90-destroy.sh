#!/usr/bin/env bash
# Delete the lab droplet and its firewall, then show that neither is left.
. "$(dirname "$0")/lib.sh"
doctl compute droplet delete "$NAME" --force || true
FW=$(doctl compute firewall list --format ID,Name --no-header | awk -v n="$NAME" '$2 == n {print $1}')
[ -n "$FW" ] && doctl compute firewall delete "$FW" --force
sleep 10
echo "droplets named $NAME:"; doctl compute droplet list --format Name --no-header | grep -x "$NAME" || echo none
echo "firewalls named $NAME:"; doctl compute firewall list --format Name --no-header | grep -x "$NAME" || echo none
