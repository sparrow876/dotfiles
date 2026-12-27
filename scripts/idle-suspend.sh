#!/usr/bin/env bash
# Suspend after a long idle, but ONLY on battery, never when plugged in.
# Called by hypridle (hypr/.config/hypr/hypridle.conf):
#   idle-suspend.sh start   at 20 min idle: suspend now if on battery, otherwise
#                           keep checking every 30 s while you stay idle (so
#                           unplugging the charger later still suspends)
#   idle-suspend.sh start locked   the same for a locked laptop that something
#                           (a fullscreen window) keeps awake: scripts/idle-locked.sh
#   idle-suspend.sh stop    on any input: stop checking (both)
# "On battery" = the battery reports Discharging. That covers both chargers on
# this laptop (the barrel jack ADP1 and USB-C power delivery).
set -u
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
base="${XDG_RUNTIME_DIR:-/tmp}/idle-suspend"
# still a running idle-suspend.sh? (pids get reused)
alive() { [[ -f $1 ]] && grep -qa idle-suspend "/proc/$(<"$1")/cmdline" 2>/dev/null; }
may_suspend() {
  on_battery || return 1
  [[ $mode == locked ]] || return 0
  alive "$base.pid" && return 1      # the normal check is running: leave it to that
  "$here/idle-locked.sh" suspend
}

on_battery() {
  local bat
  for bat in /sys/class/power_supply/BAT*; do
    [[ $(cat "$bat/status" 2>/dev/null) == Discharging ]] && return 0
  done
  return 1
}

case "${1:-}" in
  start)
    mode=${2:-}
    pidfile="$base${mode:+-$mode}.pid"
    echo $$ > "$pidfile"
    sleeper=
    trap '[[ -n $sleeper ]] && kill "$sleeper" 2>/dev/null; exit 0' TERM INT
    while true; do
      if may_suspend; then
        rm -f "$pidfile"
        exec systemctl suspend
      fi
      sleep 30 & sleeper=$!
      wait "$sleeper"
    done
    ;;
  stop)
    for pidfile in "$base.pid" "$base-locked.pid"; do
      alive "$pidfile" && kill "$(<"$pidfile")" 2>/dev/null
      rm -f "$pidfile"
    done
    ;;
  *)
    echo "usage: $0 start [locked]|stop" >&2
    exit 2
    ;;
esac
