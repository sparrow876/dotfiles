#!/usr/bin/env bash
# Save a dark copy of a PDF that looks exactly like zathura's dark mode
# (Ctrl+R): same Nord colors (read from the zathura config), same recolor
# formula (scripts/pdf-nord-recolor.py, ported from zathura). Like zathura,
# the pages become images (300 dpi); an OCR text layer (tesseract) keeps the
# copy searchable. Shows a notification when done (Open / Open folder).
#
#   pdf-nord FILE.pdf [-r DPI]        -> FILE-nord.pdf next to FILE.pdf
#   pdf-nord --zathura BUS [-r DPI]   (zathura Ctrl+E: the open document)
#
# An older FILE-nord.pdf is replaced (re-export after recompiling LaTeX).
# Folder not writable -> saved in ~/Downloads instead.
set -euo pipefail
here=$(dirname "$(readlink -f "$0")")
app="PDF dark copy"
icon=x-office-document
dpi=300 src="" bus=""

# (notification bodies are markup: show & < > in a file name as they are)
esc() { local t=${1//&/'&amp;'}; t=${t//</'&lt;'}; t=${t//>/'&gt;'}; printf '%s' "$t"; }
note() { notify-send -a "$app" -i "$icon" "$@" 2>/dev/null || true; }
die() {
  echo "pdf-nord: $1" >&2
  note -u critical "Dark copy failed" "$(esc "$1")"
  exit 1
}
usage() { awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; exit "${1:-0}"; }

while (($#)); do
  case $1 in
    -r|--dpi)  dpi=${2:?}; shift 2 ;;
    --zathura) bus=${2:?}; shift 2 ;;
    -h|--help) usage ;;
    -*)        echo "pdf-nord: unknown option $1" >&2; usage 2 ;;
    *)         src=$1; shift ;;
  esac
done
[[ $dpi =~ ^[0-9]+$ ]] && ((dpi >= 72 && dpi <= 600)) || die "DPI must be 72–600"

if [[ -n $bus ]]; then
  # the open document's path, over zathura's D-Bus (no quoting problems with
  # spaces, unlike zathura's $FILE)
  src=$(busctl --user --json=short get-property "$bus" /org/pwmt/zathura \
          org.pwmt.zathura filename | jq -r .data) || die "couldn't ask zathura for the file"
fi
[[ -n $src ]] || usage 2
src=$(readlink -f -- "$src")
[[ -f $src ]] || die "no such file: $src"
[[ ${src,,} == *.pdf ]] || die "$(basename "$src"): only PDFs can be exported"

name=$(basename "${src%.*}")
[[ $name == *-nord ]] && die "$(basename "$src") is already a dark copy"
dir=$(dirname "$src")
[[ -w $dir ]] || dir=$(xdg-user-dir DOWNLOAD 2>/dev/null || echo "$HOME/Downloads")
out=$dir/$name-nord.pdf

# Colors and options from the zathura config. glass-off.conf (included after
# zathurarc's own settings) has the solid page color; glass.conf may be the
# see-through variant, which a file can't have.
cfg=${XDG_CONFIG_HOME:-$HOME/.config}/zathura
setting() {
  local v
  v=$(cat "$cfg/zathurarc" "$cfg/glass-off.conf" 2>/dev/null |
      awk -v n="$1" '$1 == "set" && $2 == n { v = $3 } END { print v }' | tr -d '"')
  echo "${v:-$2}"
}
dark=$(setting recolor-darkcolor "#FFFFFF")    # zathura's defaults
light=$(setting recolor-lightcolor "#000000")
keephue=$(setting recolor-keephue false)
adjust=$(setting recolor-adjust-lightness false)
for c in "$dark" "$light"; do
  [[ $c =~ ^#[0-9A-Fa-f]{6}$ ]] || die "zathura color '$c' isn't #RRGGBB"
done

# One export per output file at a time (Ctrl+E pressed twice)
lock=${XDG_RUNTIME_DIR:-/tmp}/pdf-nord-$(printf %s "$out" | md5sum | cut -c1-16).lock
exec 9>"$lock"
flock -n 9 || { note "Already making this dark copy" "$(esc "$(basename "$out")")"; exit 0; }

# Work in ~/.cache (outside snapshots; a long PDF's page images get big)
work=${XDG_CACHE_HOME:-$HOME/.cache}/pdf-nord
mkdir -p "$work"
tmp=$(mktemp -d "$work/job.XXXXXX")
progress=""
cleanup() {
  rm -rf "$tmp"
  rm -f "$out.part"
  [[ -n $progress ]] && busctl --user call org.freedesktop.Notifications \
    /org/freedesktop/Notifications org.freedesktop.Notifications \
    CloseNotification u "$progress" >/dev/null 2>&1 || true
}
trap cleanup EXIT

pages=$(pdfinfo "$src" 2>/dev/null | awk '/^Pages:/ { print $2 }') ||
  die "couldn't read $(basename "$src") (damaged or password-protected?)"
[[ -n $pages ]] || die "couldn't read $(basename "$src") (damaged or password-protected?)"
progress=$(notify-send -a "$app" -i "$icon" -p "Making a dark copy…" \
             "$(esc "$(basename "$src")") · $pages page(s)" 2>/dev/null || true)

# 1. pages -> images
pdftoppm -r "$dpi" -png "$src" "$tmp/page" 2>"$tmp/pdftoppm.log" ||
  die "couldn't render $(basename "$src"): $(tail -1 "$tmp/pdftoppm.log")"

# 2. recolor, one page per process, 4 at a time (~0.3 GB RAM each at 300 dpi)
for p in "$tmp"/page-*.png; do
  printf '%s\0%s\0' "$p" "$tmp/nord-${p##*/page-}"
done | xargs -0 -n 2 -P 4 python3 -I "$here/pdf-nord-recolor.py" \
         "$dark" "$light" "$keephue" "$adjust" ||
  die "recoloring failed (python-numpy / python-pillow installed?)"

# 3. images -> PDF with an invisible OCR text layer (search, copy text)
ls "$tmp"/nord-*.png | sort -V >"$tmp/list.txt"
tesseract "$tmp/list.txt" "$tmp/out" -l eng --dpi "$dpi" pdf >"$tmp/tesseract.log" 2>&1 ||
  die "building the PDF failed: $(tail -1 "$tmp/tesseract.log")"

cp "$tmp/out.pdf" "$out.part"
mv -f "$out.part" "$out"
echo "$out"
"$here/notify-file.sh" "$app" "Dark copy saved" "$(basename "$out")" "$out" "$icon" open folder 9>&-   # (not the lock: the notification waits for a click)
