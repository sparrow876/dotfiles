#!/usr/bin/env bash
# Notification for a saved file with buttons, handling the click in the
# background so callers don't wait.
#   notify-file.sh <app> <title> <body> <file> <icon> <action>...
# body: plain text (a file name with & < > is shown as it is)
# actions: edit (satty), open (default app / mpv), folder (file manager)
app=$1 title=$2 body=$3 file=$4 icon=$5; shift 5
body=${body//&/'&amp;'}; body=${body//</'&lt;'}; body=${body//>/'&gt;'}
args=(-A "default=Open")   # clicking the notification itself opens the file
for a in "$@"; do
  case $a in
    edit)   args+=(-A "edit=Edit") ;;
    open)   args+=(-A "open=Open") ;;
    folder) args+=(-A "folder=Open folder") ;;
  esac
done
(
  # notify-send -A waits until a button is pressed or the notification closes;
  # give up after 12 hours so old ones don't leave processes behind, and take
  # the notification away then: its buttons would do nothing any more.
  # (-p prints the notification's id first, then the button)
  reply=$(timeout 12h notify-send -p -a "$app" -i "$icon" "${args[@]}" "$title" "$body"); rc=$?
  { read -r id; read -r choice; } <<<"$reply"
  if [[ $rc == 124 && $id =~ ^[0-9]+$ ]]; then
    busctl --user call org.freedesktop.Notifications /org/freedesktop/Notifications \
      org.freedesktop.Notifications CloseNotification u "$id"
  fi
  case $choice in
    edit)   satty --filename "$file" --output-filename "$file" --early-exit --copy-command wl-copy ;;
    open|default) xdg-open "$file" ;;
    folder) xdg-open "$(dirname "$file")" ;;
  esac
) >/dev/null 2>&1 &
disown
