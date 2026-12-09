#!/bin/sh
# policy-rc.d: invoke-rc.d and deb-systemd-invoke call this before they start, stop or
# restart a service from a package script. Exit 101 means "action forbidden".
# Here: never let a package script restart or stop Redis; allow everything else.
case "$1" in
  redis-server|redis-server.service) exit 101 ;;
esac
exit 0
