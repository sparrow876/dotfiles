#!/usr/bin/env bash
# IISc VPN (Sophos SSL VPN = OpenVPN) through NetworkManager, set up as in IISc
# DIGITS' "Linux: OpenVPN on NetworkManager" guide: only IISc's internal
# networks (10.0.0.0/8, 172.16.0.0/16) go through the VPN, everything else
# stays on your own connection. For use from OUTSIDE the campus network.
#   iisc-vpn                 set up (first time), then connect / disconnect
#                            (a dead tunnel is reconnected, not disconnected)
#   iisc-vpn setup [file]    (re)import the .ovpn file from the IISc portal
#   iisc-vpn up | down | status
# While it connects and while it's on, a Wi-Fi that offers both 2.4 and 5 GHz is
# kept on 2.4 GHz (see "Wi-Fi band" below); off the VPN it's automatic again.
# Your config file comes from https://login.iisc.ac.in → Single sign-on →
# VPN configuration → SSL VPN configuration → the first "Download for Windows,
# macOS, Linux" (sslvpn-<you>@iisc.ac.in-client-config.ovpn). It holds your
# personal VPN key: it never goes into this repo (.gitignore: *.ovpn).
# Password: asked by nmcli itself (hidden) on the first connect; NetworkManager
# keeps it in its own root-only connection file. This script never sees it.
# DNS: this laptop has no systemd-resolved, so while connected NetworkManager
# puts IISc's DNS server first in /etc/resolv.conf: all name lookups go to IISc
# then (the guide's IISc-only "~iisc.ac.in" domains need systemd-resolved).
# No sudo needed (NetworkManager lets the wheel group add connections).
set -uo pipefail

name=IISc-VPN
tmp="" partial=""   # removed on exit: temporary folder, connection being set up
cleanup() {
  [[ -n $tmp ]] && rm -rf -- "$tmp"
  [[ -n $partial ]] && drop "$partial"
}
trap cleanup EXIT
# Delete a connection and the certificate/key copies NetworkManager made for it
drop() {
  local files f
  files=$(nmcli -g vpn.data connection show id "$1" 2>/dev/null | tr ',' '\n' \
    | sed -nE 's/^ *(ca|cert|key|ta|tls-crypt|tls-crypt-v2|extra-certs|pkcs12|crl-verify-file) ?= ?//p')
  nmcli connection delete id "$1" >/dev/null 2>&1 || return 1
  while IFS= read -r f; do
    [[ $f == "$HOME/.cert/nm-openvpn/"* && $f != *..* ]] && rm -f -- "$f"
  done <<<"$files"
  return 0
}
portal=https://login.iisc.ac.in
b=$'\e[1m'; dim=$'\e[2m'; off=$'\e[0m'; yellow=$'\e[33m'; red=$'\e[31m'; green=$'\e[32m'
say()  { printf '%s\n' "$*"; }
ok()   { printf '%s✓%s %s\n' "$green" "$off" "$*"; }
warn() { printf '%s!%s %s\n' "$yellow" "$off" "$*"; }
die()  { printf '%s✗%s %s\n' "$red" "$off" "$*"; exit 1; }
ask()  { local a; read -r -p "$1 [y/N] " a; [[ ${a,,} == y || ${a,,} == yes ]]; }

exists() { nmcli -g NAME connection show | grep -qxF -- "$name"; }
active() { nmcli -g NAME connection show --active | grep -qxF -- "$name"; }
# Active but dead: when OpenVPN restarts by itself (server silent for 2 min,
# Wi-Fi blip) and IISc hands out a new address, it re-creates tun0 and
# NetworkManager keeps configuring the old, deleted device (old upstream
# NetworkManager-openvpn bug). It then still says "connected" while nothing
# goes through. Check that the address NetworkManager reports really exists.
tunnel_ok() {
  local addr; addr=$(nmcli -g IP4.ADDRESS connection show id "$name" 2>/dev/null | head -1)
  [[ -n $addr ]] && ip -4 -o addr show | grep -qF "inet $addr "
}
newest_ovpn() {
  find "$HOME/Downloads" -maxdepth 1 -type f -iname 'sslvpn-*.ovpn' -printf '%T@ %p\n' 2>/dev/null \
    | sort -rn | head -1 | cut -d' ' -f2-
}

# Wi-Fi band. The home router keeps moving the laptop between its 2.4 and 5 GHz
# radios, which freezes the tunnel, and throws it off 2.4 GHz when 5 GHz is strong
# (2026-12-28/29, MAINTENANCE §9).
# The change is --temporary (not saved: a reboot also ends it), only made if
# the Wi-Fi has both bands and no band set by you; $band_file remembers it.
# wifi-auto is also called by the watcher when the VPN ends some other way.
band=bg   # bg = 2.4 GHz, a = 5 GHz
band_file=${XDG_STATE_HOME:-$HOME/.local/state}/iisc-vpn/wifi-band
active_wifi() {
  nmcli -t -f STATE,TYPE,UUID connection show --active | sed -n 's/^activated:802-11-wireless://p' | head -1
}
wifi_pin() {
  local id ssid bands
  id=$(active_wifi); [[ -n $id ]] || return 0
  [[ -z $(nmcli -g 802-11-wireless.band connection show uuid "$id") ]] || return 0
  ssid=$(nmcli -e no -g 802-11-wireless.ssid connection show uuid "$id")
  bands=$(nmcli -e no -t -f FREQ,SSID device wifi list 2>/dev/null \
    | S=$ssid awk '{ i = index($0, ":"); if (substr($0, i + 1) == ENVIRON["S"]) print ($1 < 3000 ? "bg" : "a") }' | sort -u | tr '\n' ' ')
  [[ $bands == "a bg " ]] || return 0
  say "${dim}Keeping the Wi-Fi on one band for the VPN (it reconnects for a moment)…${off}"
  mkdir -p -- "${band_file%/*}" && printf '%s\n' "$id" > "$band_file"
  if ! { nmcli connection modify --temporary uuid "$id" 802-11-wireless.band "$band" \
         && nmcli --wait 30 connection up uuid "$id"; } >/dev/null 2>&1; then
    warn "That didn't work; the Wi-Fi stays automatic."
    wifi_auto
  fi
}
wifi_auto() {
  local id now
  [[ -s $band_file ]] || return 0
  id=$(<"$band_file"); : > "$band_file"
  [[ $(nmcli -g 802-11-wireless.band connection show uuid "$id" 2>/dev/null) == "$band" ]] || return 0
  nmcli connection modify uuid "$id" 802-11-wireless.band "" >/dev/null || return 0
  # takes effect on the next connect; leave another network alone
  now=$(active_wifi)
  [[ -n $now && $now != "$id" ]] || nmcli --wait 30 connection up uuid "$id" >/dev/null 2>&1
  say "${dim}Wi-Fi band: automatic again.${off}"
}

setup() {
  local file=${1:-} user guess out replace=0 new
  if [[ -z $file ]]; then
    file=$(newest_ovpn)
    if [[ -z $file ]]; then
      say "${b}First download your VPN config file${off} (needs your IISc login):"
      say "  $portal → Single sign-on → VPN configuration → SSL VPN configuration"
      say "  → the first \"Download for Windows, macOS, Linux\". It lands in ~/Downloads."
      if ask "Open the portal in the browser now?"; then xdg-open "$portal" >/dev/null 2>&1 & fi
      read -r -p "Press Enter once it's downloaded. " _
      file=$(newest_ovpn)
      [[ -n $file ]] || die "No sslvpn-*.ovpn in ~/Downloads. Run 'iisc-vpn setup <file>' with its path."
    fi
  fi
  file=${file/#\~/$HOME}
  [[ -f $file ]] || die "No such file: $file"
  grep -qE '^[[:space:]]*remote[[:space:]]' "$file" || die "$file doesn't look like an OpenVPN config."
  say "Config: ${dim}${file/#$HOME/~}${off}"

  if exists; then
    ask "A saved \"$name\" exists. Replace it?" || { say "Kept the existing one."; return 0; }
    replace=1
  fi

  # Username = your IISc email; the file name normally contains it
  # (a second download is called "…-client-config(1).ovpn")
  guess=$(basename "$file" | sed -nE 's/^sslvpn-(.+@.+)-client-config ?(\([0-9]+\))?\.ovpn$/\1/p')
  read -r -p "IISc email (name@iisc.ac.in)${guess:+ [Enter = $guess]}: " user
  [[ -z $user ]] && user=$guess
  [[ -n $user ]] || die "No username given; nothing was changed."

  # Everything below works on a new connection under a temporary name. The old
  # one is only replaced once the new one is complete.
  new="$name-$(date +%Y%m%d-%H%M%S)"

  # NetworkManager can't import "route remote_host 255.255.255.255 net_gateway"
  # (guide step 4): comment it out in a private temporary copy. The copy's name
  # becomes the connection's name. NetworkManager stores the certificates and
  # key from the file in ~/.cert/nm-openvpn/.
  tmp=$(mktemp -d) || die "Couldn't create a temporary folder."
  sed 's/^route remote_host 255.255.255.255 net_gateway/;&/' "$file" > "$tmp/$new.ovpn"
  partial=$new
  out=$(nmcli connection import type openvpn file "$tmp/$new.ovpn" 2>&1) || die "Import failed, nothing was changed: $out"
  rm -rf -- "$tmp"; tmp=""

  # Guide steps 7–8, plus: not started automatically, and no IPv6 default
  # route through the VPN either. password-flags=0: NetworkManager stores the
  # password (asked on the first connect) instead of asking every time.
  nmcli connection modify id "$new" connection.autoconnect no \
    +vpn.data "username=$user" +vpn.data password-flags=0 \
    ipv4.never-default yes +ipv4.routes 10.0.0.0/8 +ipv4.routes 172.16.0.0/16 \
    ipv4.dns-search "~iisc.ac.in,~iisc.in,~iisc.ernet.in,~10.in-addr.arpa,~16.172.in-addr.arpa" \
    ipv6.never-default yes >/dev/null \
    || die "NetworkManager refused the settings; nothing was changed."
  if ((replace)); then
    systemctl --user stop iisc-vpn-watch.service 2>/dev/null   # or it would reconnect
    active && nmcli connection down id "$name" >/dev/null 2>&1
    drop "$name" || die "Couldn't remove the old connection; it was kept."
  fi
  nmcli connection modify id "$new" connection.id "$name" >/dev/null \
    || { partial=""; die "Saved as \"$new\", but couldn't rename it to \"$name\"."; }
  partial=""
  nmcli -g vpn.data connection show id "$name" | grep -qE 'connection-type ?= ?password' \
    || warn "This config doesn't ask for a username/password (unexpected for IISc); connecting may still work."
  ok "Saved \"$name\" (only IISc addresses go through it; connect with: iisc-vpn)."

  if ask "Delete the downloaded file? It holds your VPN key, and NetworkManager has its own copy now."; then
    rm -f -- "$file" && ok "Deleted ${file/#$HOME/~}."
  fi
  if ask "Connect now?"; then up; else wifi_auto; fi
  return 0
}

# The watcher (scripts/iisc-vpn-watch.sh, user service iisc-vpn-watch):
# while connected it reconnects cleanly within ~20 s when the tunnel dies.
watch_on() { systemctl --user start iisc-vpn-watch.service 2>/dev/null || warn "Couldn't start the watcher."; }

up() {
  exists || die "Not set up yet: run 'iisc-vpn setup'."
  if active; then
    tunnel_ok && { ok "Already connected."; watch_on; status; return 0; }
    warn "Connected on paper, but the tunnel is dead (the VPN restarted by itself). Reconnecting."
    nmcli connection down id "$name" >/dev/null 2>&1
  fi
  if nmcli -t -f TYPE,NAME connection show --active | grep -qiE '^wireguard:|proton'; then
    warn "Another VPN (ProtonVPN?) is connected. Disconnect it first: its kill switch can block this one."
    ask "Try anyway?" || return 1
  fi
  wifi_pin
  local start; start=$(date '+%F %T')
  say "Connecting… ${dim}(the first time nmcli asks for your IISc email password)${off}"
  if nmcli --ask --wait 60 connection up id "$name"; then
    ok "Connected."
    watch_on
    # whether NetworkManager kept the password (the value itself is never shown)
    if nmcli -s -g vpn.secrets connection show id "$name" 2>/dev/null | grep -q 'password'; then
      say "${dim}Password saved: next time it won't ask.${off}"
    else
      say "${dim}NetworkManager didn't keep the password: it will ask each time.${off}"
    fi
    status
  else
    warn "Couldn't connect. What the VPN client logged:"
    journalctl -t nm-openvpn --since "$start" --no-pager -o cat 2>/dev/null \
      | grep -iE 'auth|tls|error|fail|cipher|resolv|timeout|refused' | tail -8 | sed 's/^/    /'
    say "  AUTH_FAILED = wrong email or password. On campus? This VPN is for outside the campus network."
    say "  Ask Claude to look: it can read these logs (your password isn't in them)."
    wifi_auto
    return 1
  fi
}

down() {
  # the watcher first, or it would reconnect
  systemctl --user stop iisc-vpn-watch.service 2>/dev/null
  active || { say "Not connected."; wifi_auto; return 0; }
  nmcli connection down id "$name" >/dev/null && ok "Disconnected." && wifi_auto
}

status() {
  if ! exists; then say "Not set up (run: iisc-vpn setup)."; return 0; fi
  if active && ! tunnel_ok; then
    warn "$name says connected, but the tunnel is dead. Fix: iisc-vpn up"
  elif active; then
    ok "$name connected: $(nmcli -g IP4.ADDRESS connection show id "$name" | head -1)"
    if systemctl --user is-active --quiet iisc-vpn-watch.service; then
      say "${dim}Watcher on: reconnects by itself if the tunnel dies.${off}"
    else
      warn "Watcher off (it reconnects if the tunnel dies). Start it: iisc-vpn up"
    fi
    if getent hosts sap.iisc.ac.in >/dev/null 2>&1; then
      say "${dim}IISc names resolve (sap.iisc.ac.in).${off}"
    else
      warn "IISc names don't resolve yet (sap.iisc.ac.in)."
    fi
  else
    say "$name: not connected."
  fi
}

case ${1:-} in
  setup)  shift; setup "${1:-}" ;;
  up)     up ;;
  down)   down ;;
  status) status ;;
  wifi-auto) wifi_auto ;;
  "")     if ! exists; then setup; elif active && tunnel_ok; then down; else up; fi ;;
  *)      sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
