#!/usr/bin/env bash
# Called by hypridle. dim: save brightness, dim to 30% of it, show the idle
# screen (not behind the lock screen: it would animate there unseen all night).
# restore: put brightness back, hide the idle screen.
# The marker file says "dimmed by us" and how dark: hypridle can skip a
# restore, and a second dim must not save the dimmed value as the normal one.
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
marker="${XDG_RUNTIME_DIR:-/tmp}/idle-dimmed"
case "${1:-}" in
  dim)
    cur=$(brightnessctl g)
    if [[ $(cat "$marker" 2>/dev/null) != "$cur" ]]; then
      brightnessctl -q -s set $(( cur * 30 / 100 > 1 ? cur * 30 / 100 : 1 ))
      brightnessctl g >"$marker"
    fi
    "$here/is-locked.sh" || qs ipc call idlescreen enter >/dev/null 2>&1 ;;
  restore)
    if [[ -e $marker ]]; then
      brightnessctl -q -r
      rm -f "$marker"
    fi
    qs ipc call idlescreen leave >/dev/null 2>&1 ;;
esac
