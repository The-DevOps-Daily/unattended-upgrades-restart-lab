#!/usr/bin/env bash
# Runs remote/40-needrestart.sh for each VARIANT after the right preparation:
#   default | list | override | envl   OpenSSL back to the noble release version, then a
#                                      reboot so every service maps the old libssl. Redis
#                                      stays current, so only needrestart can restart it.
#   policy | policy-override | blacklist   redis-server back to the release version (its
#                                      postinst restarts it on the old binary); OpenSSL current.
# usage: 40-needrestart.sh VARIANT...
. "$(dirname "$0")/lib.sh"
for V in "$@"; do
  case $V in
    default|list|override|envl)
      ssh_to 'export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=l; apt-get -o DPkg::Lock::Timeout=600 -q -y --allow-downgrades install libssl3t64=3.0.13-0ubuntu3 openssl=3.0.13-0ubuntu3 >/dev/null 2>&1'
      ssh_to 'systemctl reboot' || true
      sleep 40
      for i in $(seq 1 30); do ssh_to true 2>/dev/null && break; sleep 5; done ;;
    *)
      ssh_to 'export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=l; apt-get -o DPkg::Lock::Timeout=600 -q -y --allow-downgrades install redis-server=5:7.0.15-1build2 redis-tools=5:7.0.15-1build2 >/dev/null 2>&1' ;;
  esac
  ssh_to 'dpkg-query -W -f "\${Package} \${Version}\n" libssl3t64 redis-server'
  # Detached: in the first attempt needrestart's restarts dropped the SSH session that ran
  # the job, which killed the script half-way (see README).
  ssh_to "rm -f /root/lab/results/needrestart-$V.done; cd /root/lab && (nohup setsid sh -c './40-needrestart.sh $V > results/needrestart-$V.out 2>&1; touch results/needrestart-$V.done' < /dev/null > /dev/null 2>&1 &)"
  for i in $(seq 1 60); do ssh_to "test -f /root/lab/results/needrestart-$V.done" 2>/dev/null && break; sleep 10; done
  ssh_to "cat /root/lab/results/needrestart-$V.out"
done
