#!/usr/bin/env bash
# May the laptop turn its screen off / suspend although something asks it to
# stay awake? Exit 0 = yes. Called by hypridle (condition_cmd) and
# idle-suspend.sh: a fullscreen window keeps the screen on, but it can't be seen
# behind the lock screen, so it doesn't count once the laptop is locked.
#   idle-locked.sh screen    locked, and the coffee cup is off
#   idle-locked.sh suspend   the same, and no app is playing or recording sound
#                            (a call or music goes on while locked)
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
"$here/is-locked.sh" || exit 1
[[ $(qs ipc call idle status 2>/dev/null) == on ]] && exit 1
if [[ ${1:-} == suspend ]]; then
  busy=$(pw-dump 2>/dev/null | jq '[.[] | select(.type == "PipeWire:Interface:Node"
           and .info.state == "running"
           and (.info.props["media.class"] // "" | test("^Stream/(Input|Output)/Audio")))] | length')
  [[ ${busy:-0} == 0 ]] || exit 1
fi
exit 0
