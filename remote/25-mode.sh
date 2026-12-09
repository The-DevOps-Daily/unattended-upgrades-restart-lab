#!/usr/bin/env bash
# Switch Redis persistence and load a dataset of KEYS keys. The settings go in a marked block
# at the end of /etc/redis/redis.conf (later lines win), the way most people edit it.
#   rdb       Ubuntu default: snapshots (save 3600 1 300 100 60 10000), no AOF
#   aof       appendonly yes (snapshots still on), AOF just rewritten: base file only
#   aof-full  as aof, then 60% of the keys rewritten, so the incremental AOF file holds
#             about as many commands as the auto-rewrite threshold allows
#   aof-nosave  appendonly yes and save "": AOF only, no snapshot at shutdown
#   none      save "" and appendonly no: a cache, restarts empty
# usage: 25-mode.sh MODE KEYS
set -euo pipefail
MODE=$1 KEYS=$2
CONF=/etc/redis/redis.conf
systemctl stop redis-server
sed -i '/^# lab-mode-begin/,/^# lab-mode-end/d' $CONF
rm -rf /var/lib/redis/dump.rdb /var/lib/redis/appendonlydir
case $MODE in
  rdb) ;;
  aof|aof-full) printf '# lab-mode-begin\nappendonly yes\n# lab-mode-end\n' >> $CONF ;;
  aof-nosave) printf '# lab-mode-begin\nappendonly yes\nsave ""\n# lab-mode-end\n' >> $CONF ;;
  none) printf '# lab-mode-begin\nsave ""\nappendonly no\n# lab-mode-end\n' >> $CONF ;;
esac
systemctl start redis-server
python3 /root/lab/populate.py "$KEYS"
case $MODE in
  aof|aof-full|aof-nosave)
    redis-cli bgrewriteaof >/dev/null; sleep 1
    while redis-cli info persistence | grep -q 'aof_rewrite_in_progress:1'; do sleep 0.5; done ;;
esac
[ "$MODE" = aof-full ] && python3 /root/lab/populate.py $((KEYS * 6 / 10)) 2
case $MODE in none|aof-nosave) ;; *) redis-cli save >/dev/null ;; esac
redis-cli config get save | tail -1; redis-cli config get appendonly | tail -1; redis-cli dbsize
{ ls -l /var/lib/redis /var/lib/redis/appendonlydir 2>/dev/null || true; } | awk 'NF > 5 {print $5, $NF}'
