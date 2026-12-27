#!/usr/bin/env bash
# Runs gpu-screen-recorder for services/Recorder.qml.
#   recorder.sh record <file> <gpu-screen-recorder options>...
#   recorder.sh replay <folder> <gpu-screen-recorder options>...
# SIGINT = stop and finish the file, SIGUSR1 = save the replay buffer.
#
# Two layers, because Quickshell kills its child processes with SIGKILL when it
# reloads: the outer one is Quickshell's child and only passes signals on. The
# inner one runs the recorder. It is told (SIGTERM, --pdeathsig) when the outer
# one is gone, lets the recorder finish the file, then sends the notification.
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

# Wait for $1, also when a signal handler interrupts the wait. Sets rc.
got=""
finish() {
  while :; do
    got=""
    wait "$1"; rc=$?
    [[ -n $got ]] || return
  done
}

if [[ ${1:-} != --inner ]]; then
  child=""
  trap 'got=1; kill -TERM "$child" 2>/dev/null' INT TERM HUP
  trap 'got=1; kill -USR1 "$child" 2>/dev/null' USR1
  setpriv --pdeathsig TERM "${BASH_SOURCE[0]}" --inner "$@" </dev/null >/dev/null 2>&1 &
  child=$!
  finish "$child"
  exit "$rc"
fi

mode=$2 target=$3; shift 3
rec="" stopping=""
trap 'got=1; stopping=1; kill -INT "$rec" 2>/dev/null' TERM
trap 'got=1; kill -USR1 "$rec" 2>/dev/null' USR1
notify_file=$HOME/dotfiles/scripts/notify-file.sh
app="Screen recording"
log=$(mktemp -p "${XDG_RUNTIME_DIR:-/tmp}" recorder.XXXXXX)
trap 'rm -f "$log"' EXIT

# Replay mode: gpu-screen-recorder prints each saved file's path. Whoever reads
# that must outlive it, also when everything gets SIGTERM at once (logout), or
# the recorder dies of a broken pipe. A normal recording is announced below.
saved_replays() {
  local path
  trap '' TERM INT
  while IFS= read -r path; do
    [[ $path == *.mp4 ]] && env --default-signal=TERM,INT \
      "$notify_file" "$app" "Replay saved" "${path##*/}" "$path" video-x-generic open folder
  done
}
if [[ $mode == replay ]]; then exec {out}> >(saved_replays); else exec {out}>/dev/null; fi
# (--default-signal: bash starts background programs with SIGINT ignored)
env --default-signal=INT setpriv --pdeathsig INT gpu-screen-recorder -v no "$@" >&"$out" 2>"$log" &
rec=$!
exec {out}>&-
[[ -n $stopping ]] && kill -INT "$rec"
finish "$rec"

error=$(grep -i error "$log" | tail -n 1)
failed() {
  notify-send -u critical -a "$app" -i dialog-error "$1" "${error:-gpu-screen-recorder stopped with code $rc}"
}
if [[ $mode == record ]]; then
  if [[ $rc == 0 && -s $target ]]; then
    "$notify_file" "$app" "Recording saved" "${target##*/}" "$target" video-x-generic open folder
  else
    failed "Recording failed"
  fi
elif [[ -n $stopping ]]; then
  notify-send -a "$app" -i media-record "Replay mode off"
else
  failed "Replay mode failed"
fi
exit "$rc"
