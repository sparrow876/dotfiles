#!/usr/bin/env bash
# Password-protect a folder: pack it into one encrypted file, then remove the
# readable folder. Unlock gives the folder back exactly as it was.
#
#   lockdir FOLDER              ->  FOLDER.locked   (asks for a new password twice)
#   unlockdir FILE.locked       ->  FOLDER          (asks for the password)
#   (= lockdir --unlock FILE.locked; both on PATH via ~/.local/bin)
#   --password-stdin            read the password from stdin (one line, no
#                               repeat), for scripts/lockdir-gui.sh (Nautilus)
#
# How: tar + zstd packs the folder, GnuPG encrypts it with the password
# (AES-256, slow key derivation so guessing passwords is expensive). The
# password is never cached by gpg-agent and never appears in the process list.
# Before the original is removed, the locked file is decrypted again and
# compared with the folder byte for byte; if anything differs, nothing is
# removed. Forget the password and the data is gone: there's no recovery.
#
# Limits (worth knowing):
# - /home has snapper snapshots: older snapshots still contain the readable
#   folder until they expire (see `snapper -c home list`).
# - Removing files on an SSD/btrfs doesn't overwrite them, so the old data may
#   stay recoverable on the disk for a while. Fine against people opening your
#   files; not a defense against forensic disk analysis.
set -Eeuo pipefail

die() { printf 'lockdir: %s\n' "$*" >&2; exit 1; }
# Any other failure (tar, gpg, mv) says where, so the Nautilus dialog isn't blank
trap 'die "stopped by an error at line $LINENO"' ERR
usage() { sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }

PASSWORD_STDIN=0
tmp=""   # temp file/folder, removed on exit (global: the EXIT trap runs after the function returns)
GPG=(gpg --quiet --batch --no-symkey-cache --pinentry-mode loopback --passphrase-fd 3)

ask_password() {   # ask_password VAR [confirm]
  local -n _pw=$1
  local again
  if ((PASSWORD_STDIN)); then
    IFS= read -r _pw || true
    [[ -n $_pw ]] || die "empty password"
    return
  fi
  [[ -t 0 ]] || die "needs a terminal to ask for the password"
  IFS= read -rs -p "Password: " _pw; echo >&2
  [[ -n $_pw ]] || die "empty password"
  if [[ ${2:-} == confirm ]]; then
    IFS= read -rs -p "Repeat password: " again; echo >&2
    [[ $_pw == "$again" ]] || die "passwords don't match"
  fi
}

# Stop before anything is packed if the folder couldn't be removed completely,
# or if removing it would reach into something mounted inside it.
check_removable() {   # check_removable DIR
  local mp found
  while read -r _ _ _ _ mp _; do
    printf -v mp '%b' "$mp"   # spaces etc. are octal escapes in mountinfo
    [[ $mp != "$1"/* ]] ||
      die "refusing: ${mp/#$HOME/\~} is a mount point inside the folder; lock a folder that doesn't contain it"
  done </proc/self/mountinfo
  if [[ $(stat -f -c %T -- "$1") == btrfs ]]; then
    found=$(find "$1" -mindepth 1 -type d -inum 256 -print -quit) ||
      die "can't read everything in ${1/#$HOME/\~}"
    [[ -z $found ]] ||
      die "refusing: ${found/#$HOME/\~} is a btrfs subvolume inside the folder; lock a folder that doesn't contain it"
  fi
  # Someone else's folder that we can't write in: its files can't be removed
  found=$(find "$1" -type d ! -user "$EUID" ! -writable ! -empty -print -quit) ||
    die "can't read everything in ${1/#$HOME/\~}"
  [[ -z $found ]] ||
    die "refusing: ${found/#$HOME/\~} belongs to another user, so it couldn't be removed"
}

lock() {
  local dir parent name out pw start changed
  [[ -d $1 && ! -L $1 ]] || die "not a folder: $1"
  dir="$(realpath -- "$1")"
  [[ $dir != / && $dir != "$HOME" ]] || die "refusing to lock $dir"
  # Mount points and btrfs subvolumes (Downloads, Recordings, .cache are their
  # own subvolumes) can be emptied but not removed or replaced: refuse them.
  ! mountpoint -q -- "$dir" || die "refusing: ${dir/#$HOME/\~} is a mount point; lock a folder inside it"
  [[ $(stat -f -c %T -- "$dir") != btrfs || $(stat -c %i -- "$dir") != 256 ]] ||
    die "refusing: ${dir/#$HOME/\~} is a btrfs subvolume; lock a folder inside it"
  parent="$(dirname -- "$dir")" name="$(basename -- "$dir")"
  out="$parent/$name.locked"
  [[ ! -e $out ]] || die "already exists: $out"
  [[ -w $parent ]] || die "can't write in $parent"
  check_removable "$dir"

  echo "Locking ${dir/#$HOME/\~} ($(du -sh -- "$dir" | cut -f1))"
  ask_password pw confirm

  tmp="$(mktemp -p "$parent" ".$name.locked.XXXXXX")"
  trap 'rm -f "$tmp"' EXIT
  # (--no-unquote, and cd instead of tar -C, here and below: tar would read a
  # backslash in a name as an escape and could use a different folder)
  start=$(date +%s.%N)   # anything changed in the folder after this is not in the archive
  { cd -- "$parent" && tar --no-unquote --xattrs --acls --zstd -cf - -- "$name"; } |
    "${GPG[@]}" --symmetric --cipher-algo AES256 --s2k-mode 3 \
      --s2k-digest-algo SHA512 --s2k-count 65011712 --yes -o "$tmp" 3<<<"$pw"

  echo "Checking the locked file against the folder..."
  "${GPG[@]}" --decrypt "$tmp" 3<<<"$pw" | { cd -- "$parent" && tar --zstd -df - >/dev/null; } ||
    die "check failed: the folder was NOT removed (nothing changed)"
  chmod 600 "$tmp"
  # The folder is the only other copy: the locked file and its name must be on
  # the disk, not just in memory, before anything is removed.
  sync -- "$tmp" || die "couldn't write the locked file to disk; the folder was NOT removed"
  mv -- "$tmp" "$out"
  trap - EXIT
  sync -- "$parent" ||
    die "couldn't write to disk; the folder was NOT removed (delete ${out/#$HOME/\~} before trying again)"
  check_removable "$dir"   # again: something may have been mounted meanwhile
  # The check above only compares what's IN the archive: a file saved or moved
  # into the folder while it was being packed would be deleted unseen. This comes
  # after the syncs, which can take a while for a big folder.
  changed=$(find "$dir" -newerct "@$start" -print -quit)
  if [[ -n $changed ]]; then
    rm -f -- "$out"   # out of date, and the folder is still complete
    die "the folder changed while it was being locked (${changed/#$HOME/\~}); nothing was removed, try again"
  fi

  # Read-only subfolders (copies from a disc, Go's module cache) would stop rm
  # halfway. The archive keeps their modes, so unlock brings them back.
  find "$dir" -type d -user "$EUID" ! -perm -u+w -exec chmod u+w -- {} + || true
  if ! rm -rf -- "$dir"; then
    printf 'lockdir: %s\n' "${out/#$HOME/\~} is complete, KEEP IT. The folder could not be removed completely; what is left of it may be only partial." >&2
    exit 3
  fi
  echo "Locked: ${out/#$HOME/\~}  (the readable folder was removed)"
  echo "Unlock: unlockdir '${out/#$HOME/\~}'"
  echo "Note: older /home snapshots still hold the readable folder until they expire."
}

unlock() {
  local file parent name dest pw items err cause readonly_top=0
  [[ -f $1 ]] || die "no such file: $1"
  file="$(realpath -- "$1")"
  [[ $file == *.locked ]] || die "expected a .locked file: $1"
  parent="$(dirname -- "$file")" name="$(basename -- "$file" .locked)"
  dest="$parent/$name"
  [[ ! -e $dest ]] || die "already exists: $dest (move it away first)"

  ask_password pw
  # Unpack into a hidden temporary folder first: a wrong password or a broken
  # file leaves nothing half-extracted behind.
  tmp="$(mktemp -d -p "$parent" ".$name.unlock.XXXXXX")"
  # (read-only subfolders are made writable first, or rm would leave them behind)
  trap 'find "$tmp" -type d ! -perm -u+w -exec chmod u+w -- {} + ; rm -rf "$tmp"' EXIT
  # (-p, --xattrs, --acls: permissions and attributes exactly as they were)
  # LC_ALL=C: the wrong-password test below reads gpg's message
  if ! err=$({ LC_ALL=C "${GPG[@]}" --decrypt "$file" 3<<<"$pw" | { cd -- "$tmp" && tar -p --xattrs --acls --zstd -xf -; }; } 2>&1); then
    [[ $err != *"Bad session key"* && $err != *"Bad passphrase"* ]] ||
      die "wrong password (or damaged file); nothing changed"
    # Anything else (disk full, damaged file, ...): say what really happened
    cause=$(grep -m1 -E 'No space left|quota exceeded' <<<"$err") ||
      cause=$(grep -m1 -E '^(gpg|tar|zstd)' <<<"$err") || cause=${err##*$'\n'}
    die "couldn't unpack the locked file; nothing changed. ${cause:-gpg or tar failed}"
  fi
  # The archive holds the folder under its original name; the .locked file may
  # have been renamed since (F2, "Secret (Copy).locked"): take the one folder
  # inside and give it the .locked file's name.
  shopt -s nullglob dotglob; items=("$tmp"/*); shopt -u nullglob dotglob
  [[ ${#items[@]} -eq 1 && -d ${items[0]} ]] || die "the locked file doesn't hold one folder (damaged?); nothing changed"
  # A read-only folder can't be moved to another parent: lift that for the move
  if [[ ! -w ${items[0]} ]]; then chmod u+w -- "${items[0]}"; readonly_top=1; fi
  mv -- "${items[0]}" "$dest"
  if ((readonly_top)); then chmod u-w -- "$dest"; fi
  # As in lock(): the folder must be on the disk before the only other copy goes
  sync -f -- "$parent" ||
    die "couldn't write the folder to disk; the .locked file was kept"
  rm -f -- "$file"
  echo "Unlocked: ${dest/#$HOME/\~}  (the .locked file was removed; lock it again when done)"
}

if [[ ${1:-} == --password-stdin ]]; then PASSWORD_STDIN=1; shift; fi
case "${1:-}" in
  ""|-h|--help) usage ;;
  --unlock)     [[ -n ${2:-} ]] || usage 1; unlock "$2" ;;
  -*)           usage 1 ;;
  *)            lock "$1" ;;
esac
