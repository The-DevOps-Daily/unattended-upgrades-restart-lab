# Claim

Written on 2026-12-09, after one trial run (`results/runs/rdb-400000-r0`) and while the
persistence matrix was running, before reading any of its results. The needrestart,
policy-rc.d, Package-Blacklist, timer and reboot predictions were written before those
experiments ran.

## What the reader should believe afterwards

On a stock Ubuntu 24.04 server, a security update to `redis-server` restarts Redis with no
human involved, inside a 60-minute window that starts at 06:00 in the server's time zone
(UTC on most cloud images). Two separate mechanisms do it: the package's own `postinst`
(`deb-systemd-invoke restart`) when Redis itself is updated, and `needrestart`, which on
24.04 restarts services automatically when a library they use (OpenSSL here) is updated.
needrestart settings do not stop the first; a policy-rc.d or a blacklist does, but each
leaves you running unpatched code. Moving `apt-daily-upgrade.timer` is the control that keeps
the security updates and only changes when the restart happens.

## Predictions

| Experiment | Prediction | What would prove it wrong |
| --- | --- | --- |
| Timer samples | `apt-daily-upgrade` fires between 06:00 and 07:00 UTC, uniformly | a fire time outside that window |
| Redis update via `apt-daily-upgrade.service` | Redis gets a new PID in every run | a run where the PID survives |
| Client gap, snapshots (Ubuntu default) | a few seconds for 400k keys: the final snapshot at shutdown, then the load | a gap under 0.5 s |
| Client gap, AOF just rewritten | about the same as snapshots: the AOF base is an RDB file | AOF much faster or much slower |
| Client gap, AOF with a large incremental file | longer than snapshots: replaying commands is slower than loading RDB | shorter than snapshots |
| Client gap, no persistence | shortest, and the data is gone | data survives |
| ioredis defaults | no failed commands, only latency, because of the offline queue | failed commands |
| libssl update, needrestart defaults, via unattended-upgrades | Redis and the other services using libssl are restarted automatically | Redis keeps its PID |
| `$nrconf{restart} = 'l'` in conf.d | nothing restarted, listed only | any service restarted by needrestart |
| `override_rc` for redis-server | everything except Redis restarted | Redis restarted |
| `NEEDRESTART_MODE=l` in an apt-daily-upgrade.service drop-in | nothing restarted | any service restarted |
| policy-rc.d denying redis-server, needrestart defaults | the postinst restart is skipped, then needrestart restarts Redis anyway | Redis keeps its PID |
| policy-rc.d plus `override_rc` | Redis keeps its PID and runs the deleted old binary | Redis restarted |
| `Package-Blacklist` redis | the security update is not installed at all | redis-server upgraded |
| Timer drop-in without an empty `OnCalendar=` | both 06:00 and 00:30 stay scheduled | only one schedule |
| Timer drop-in with `OnCalendar=` reset | fires only between 00:30 and 00:45 | a fire time outside that window |
