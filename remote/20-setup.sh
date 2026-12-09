#!/usr/bin/env bash
# Prepare the lab: install every pending update now (so later runs upgrade only what each
# experiment downgrades), stop the apt timers so they cannot fire in the middle of a run,
# install the OLD redis-server from the noble release pocket, and Node.js + ioredis for the
# worker-style client. Reboot afterwards.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a
OLD=5:7.0.15-1build2
systemctl stop apt-daily.timer apt-daily-upgrade.timer
apt-get -o DPkg::Lock::Timeout=600 update -qq
apt-get -o DPkg::Lock::Timeout=600 -y -q upgrade
apt-get -o DPkg::Lock::Timeout=600 -y -q install python3-redis "redis-server=$OLD" "redis-tools=$OLD"
cd /opt && curl -fsSLO https://nodejs.org/dist/v22.12.0/node-v22.12.0-linux-x64.tar.xz
tar xf node-v22.12.0-linux-x64.tar.xz && rm node-v22.12.0-linux-x64.tar.xz
ln -sf /opt/node-v22.12.0-linux-x64/bin/node /usr/local/bin/node
cd /root/lab && /opt/node-v22.12.0-linux-x64/bin/npm install --silent --no-audit --no-fund ioredis@5.4.1
dpkg -l redis-server | tail -1; node -v; ls node_modules/ioredis/package.json
