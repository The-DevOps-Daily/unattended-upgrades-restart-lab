# unattended-upgrades-restart-lab

```bash
# from a workstation with doctl (one s-1vcpu-512mb-10gb droplet, about $0.006 an hour)
SSH_KEY_ID=<your DigitalOcean key id> scripts/00-provision.sh   # droplet + firewall attached by droplet ID
scripts/05-prove-closed.sh                                      # ufw, then prove from outside that test ports time out
. scripts/lib.sh; ssh_to mkdir -p /root/lab/results; scp remote/* root@$(host):/root/lab/
ssh_to /root/lab/10-timers.sh 500                               # stock apt timers + 500 sampled fire times
ssh_to /root/lab/20-setup.sh                                    # all updates, timers off, OLD redis-server, Node + ioredis
ssh_to /root/lab/35-matrix.sh 5                                 # 4 persistence modes x 2 sizes x 5 runs (~45 min)
ssh_to /root/lab/36-extra.sh                                    # AOF-only runs + a second ioredis client (~12 min)
ssh_to /root/lab/38-loading-eta.py                              # loading_eta_seconds during a restart
scripts/40-needrestart.sh default list override envl policy policy-override blacklist
ssh_to /root/lab/60-timer-override.sh 300
ssh_to /root/lab/65-reboot-time.sh
ssh_to 'ldd /usr/bin/redis-server | grep ssl; grep -l "deb-systemd-invoke \$_dh_action" /var/lib/dpkg/info/*.postinst'
scp -r root@$(host):/root/lab/results/* results/                # then scripts/50-summarize.py
scripts/90-destroy.sh
```

On Ubuntu 24.04, `apt-daily-upgrade.timer` starts `unattended-upgrades` between 06:00 and 07:00
server time every day. When a security update for `redis-server` is in the archive, the
package's `postinst` restarts Redis, and when a library such as OpenSSL is updated,
`needrestart` restarts every service that uses it. This repo measures both on a throwaway
droplet, measures what a Redis client sees during the restart for four persistence setups,
and tests the controls: moving the timer, needrestart settings, a `policy-rc.d`, a
`Package-Blacklist` and `Automatic-Reboot-Time`.

The claim and what would prove it wrong are in [CLAIM.md](CLAIM.md).

## What each script does

| Script | Where | What it records |
| --- | --- | --- |
| `scripts/00-provision.sh` | workstation | One `s-1vcpu-512mb-10gb` Ubuntu 24.04 droplet and a DigitalOcean firewall attached by droplet ID, SSH from your IP only. |
| `scripts/05-prove-closed.sh` | workstation | Adds `ufw` (default deny, SSH from your IP), opens listeners on 0.0.0.0:8099 and 0.0.0.0:6379 and proves from outside that they time out. Destroys the lab if not. `results/05-firewall.txt` |
| `remote/10-timers.sh` | lab | The stock apt timers, then 500 restarts of an identical copy of each timer (pointing at a no-op unit) with the next fire time, and 20 restarts of the real `apt-daily-upgrade.timer`. `results/10-timers.txt`, `results/timers/` |
| `remote/20-setup.sh` | lab | Installs all pending updates, stops the apt timers so they cannot fire during a run, installs `redis-server=5:7.0.15-1build2` (noble release pocket), Node.js 22.12.0 and ioredis 5.4.1. |
| `remote/25-mode.sh` | lab | Sets a persistence mode (a marked block at the end of `/etc/redis/redis.conf`) and loads N keys with `remote/populate.py` (seeded, 100 random characters per value). |
| `remote/30-run.sh` | lab | One run: downgrade Redis to the release version, start both probes, `systemctl start apt-daily-upgrade.service` (what the timer starts), collect probe output and the Redis, unattended-upgrades and dpkg logs. `results/runs/<mode>-<keys>-r<n>/` |
| `remote/probe.py` | lab | Raw RESP client, no retries: `GET` every 5 ms on one connection, every state change timestamped (`ok`, `slow`, `timeout`, `closed`, `ECONNREFUSED`, `LOADING`). |
| `remote/probe-ioredis.js` | lab | ioredis with default options, `GET` every 10 ms; latency and outcome of each command, connection events. Optional `maxLoadingRetryTime`. |
| `remote/35-matrix.sh` | lab | rdb, aof, aof-full, none at 10,000 and 400,000 keys, 5 runs each. |
| `remote/36-extra.sh` | lab | Added after the matrix: aof-nosave at 400,000 keys, and aof-full at 400,000 keys with a second ioredis client using `maxLoadingRetryTime: 1000`. |
| `remote/38-loading-eta.py` | lab | Restarts Redis and polls `INFO persistence` every 10 ms during the load: `loading_eta_seconds`, which ioredis uses to decide how long to wait. `results/38-loading-eta.txt` |
| `scripts/40-needrestart.sh` + `remote/40-needrestart.sh` | both | needrestart and policy-rc.d variants: put OpenSSL (or Redis) back to the release version, reboot when needed, run `apt-daily-upgrade.service`, compare every running service's PID before and after. `results/needrestart/<variant>/` |
| `remote/60-timer-override.sh` | lab | The timer drop-in without and with an empty `OnCalendar=`, then 300 restarts with the override. `results/60-timer-override.txt` |
| `remote/65-reboot-time.sh` | lab | What `Automatic-Reboot-Time` schedules, with a faked `/var/run/reboot-required`. `results/65-reboot-time.txt` |
| `scripts/50-summarize.py` | anywhere | Per-run rows and per-group medians. `results/summary.{md,json}` |
| `scripts/52-timeline.py` | anywhere | One run as a timeline: Redis log next to the raw client's state changes. |
| `scripts/55-charts.py` | anywhere | Chart data for the post. `results/charts.json` |
| one `ssh_to` command (top of this README) | lab | `results/70-postinst-restart-on-upgrade.txt`: `ldd /usr/bin/redis-server \| grep ssl`, then the 34 installed packages whose `postinst` contains `deb-systemd-invoke $_dh_action`. |
| `scripts/90-destroy.sh` | workstation | Deletes the droplet and the firewall and shows that neither is left. `results/90-destroy.txt` |

## Results

Post: [Ubuntu's Auto-Updates Restarted Redis at 9 AM: How to Control When Security Updates Restart Your Services](https://devops-daily.com/posts/unattended-upgrades-restarted-redis-control-service-restarts).

Droplet: DigitalOcean `s-1vcpu-512mb-10gb` in ams3, Ubuntu 24.04, kernel 6.8.0-155-generic, no swap, `unattended-upgrades 2.9.1+nmu4ubuntu1`, `needrestart 3.6-7ubuntu4.6`. Redis 7.0.15 from Ubuntu: `5:7.0.15-1build2` upgraded to `5:7.0.15-1ubuntu0.24.04.6` from `noble-security`. 400,000 keys (plus one probe key) = 72 MiB in memory (`used_memory_human:72.06M`), a 45.6 MB RDB file.

**Timers.** `apt-daily-upgrade.timer`: `OnCalendar=*-*-* 6:00`, `RandomizedDelaySec=60m`, `Persistent=true`, time zone `Etc/UTC`. 500 sampled schedule times (NextElapseUSecRealtime) between 06:00:03 and 06:59:57 UTC (84, 88, 84, 93, 74, 77 per 10 minutes). With the override (`OnCalendar=` reset, `00:30`, `RandomizedDelaySec=15m`): 300 of 300 scheduled between 00:30:13 and 00:44:58. Without the reset, systemd keeps both `00:30` and `06:00`.

**Client gap.** [results/summary.md](results/summary.md). Redis got a new PID in 50 of 50 runs, `SIGTERM` 10 to 19 s after the job started. Medians of 5 runs, raw client:

| Setup | 10,000 keys | 400,000 keys | of which blocked in the final save | LOADING |
| --- | --- | --- | --- | --- |
| Snapshots (Ubuntu default) | 0.217 s | 2.949 s (2.633 to 3.152) | 1.857 s | 0.732 s |
| AOF, just rewritten (snapshots on) | 0.218 s | 2.671 s (2.601 to 2.900) | 1.729 s | 0.832 s |
| AOF, 33 MB incremental file (snapshots on) | 0.248 s | 3.716 s (3.635 to 4.033) | 1.760 s | 1.787 s |
| AOF only, `save ""` | - | 0.987 s (0.949 to 1.026) | 0.029 s | 0.807 s |
| No persistence (data lost in 10 of 10 runs) | 0.174 s | 0.184 s (0.178 to 0.302) | 0.040 s | 0 |

ioredis with defaults: 0 failed commands in all 50 runs. In 2 of 5 aof-full runs at 400,000 keys one command waited 12.3 s, because ioredis connected while Redis was loading and waited `min(loading_eta_seconds, maxLoadingRetryTime = 10 s)` before checking again; Redis had been ready for 8.5 to 8.7 s by then. `results/38-loading-eta.txt`: 1 of 3 restarts reported `loading_eta_seconds:17` at 5% loaded. In the 5 extra runs with a second client using `maxLoadingRetryTime: 1000`, neither client hit the long wait, so those runs neither confirm nor refute the setting.

**needrestart** (OpenSSL `3.0.13-0ubuntu3` to `3.0.13-0ubuntu3.18` via `apt-daily-upgrade.service`, after a reboot so every service mapped the old library):

| Variant | Services with a new PID |
| --- | --- |
| defaults (Ubuntu mode, restart `a`) | redis-server, ssh, systemd-journald, systemd-networkd, systemd-resolved, systemd-timesyncd, systemd-udevd, udisks2, plus a systemd re-exec; logind and apt-daily-upgrade deferred |
| `$nrconf{restart} = 'l'` | none (all listed) |
| `override_rc` for redis-server | the same minus Redis (Redis deferred) |
| `Environment=NEEDRESTART_MODE=l` in an apt-daily-upgrade.service drop-in | none |

**Redis update controls** (redis-server release version to `0ubuntu0.24.04.6`):

| Variant | Result |
| --- | --- |
| `policy-rc.d` returning 101 for redis-server | postinst restart denied, then needrestart restarted Redis anyway |
| `policy-rc.d` + `override_rc` | Redis kept its PID, running the deleted old binary; needrestart lists it as deferred |
| `Package-Blacklist { "redis-server"; }` | not upgraded; redis-tools kept back with it; the update fixes 8 CVEs ([results/redis-server-changelog-head.txt](results/redis-server-changelog-head.txt)) |

**Automatic-Reboot-Time** only schedules a reboot when `/var/run/reboot-required` exists and `Automatic-Reboot` is `"true"` (Ubuntu default: not set, false).

## Runs and files that are not in the tables

- `results/runs/rdb-400000-r0`: the trial run. Its upgrade job also removed an old kernel (six packages), so Redis got its SIGTERM 68 s after the job started. Same outage shape (2.5 s).
- `results/needrestart/default-attempt1-interrupted` and `results/40-needrestart-attempt1.log`: the first default needrestart run. needrestart re-executes systemd (`/etc/needrestart/restart.d/systemd-manager`), `systemctl start apt-daily-upgrade.service` then fails with `Failed to wait for response: Connection reset by peer` while the job keeps running, and our script stopped there under `set -e`. The script now waits for the unit instead. The second default run is the one in the table.
- `results/needrestart/policy-attempt1-after-envl`: the first policy-rc.d run came right after the `NEEDRESTART_MODE=l` run, which had left every service on the old OpenSSL, so needrestart restarted all of them too. Rerun after a reboot: only Redis restarted.
- The aof-full-tuned group (`results/runs/aof-full-tuned-400000-*`) rebuilt the dataset and ran a third client; its LOADING times (2.1 to 3.0 s) are not comparable with the aof-full group.

## Limits

One droplet, 1 vCPU, local SSD, one Redis version, two dataset sizes. A larger dataset, a slower disk or a busier host makes every phase longer. The clients ran on the same host as Redis. We did not test replicas, Sentinel or Valkey.

## License

MIT
