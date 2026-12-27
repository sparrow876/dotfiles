#!/usr/bin/env bash
# Exit 0 while the lock screen (qylock, scripts/lock.sh) is up.
# (anchored to the start of the command line, so e.g. `nvim .../lock_shell.qml`
# doesn't count as "locked")
pgrep -f '^([^ ]*/)?(quickshell|qs) .*quickshell-lockscreen/lock_shell\.qml' >/dev/null
