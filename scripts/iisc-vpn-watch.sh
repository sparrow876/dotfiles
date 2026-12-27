#!/usr/bin/env bash
# Keeps the IISc VPN usable while it's on: the user service iisc-vpn-watch
# runs this (started by `iisc-vpn up`, stopped by `iisc-vpn down`; it also
# stops by itself when the VPN is switched off any other way).
# Why (2026-12-12): IISc's server sometimes goes silent on a working session
# (after 3–11 minutes). OpenVPN then waits 120 s and restarts by itself, which
# never recovers: IISc still holds the old session (one per account), and
# NetworkManager loses the re-created tun0. A clean NetworkManager reconnect
# closes the old session first and works. So: every 10 s, open a TCP
# connection to IISc's DNS server through the tunnel; after 2 failures in a
# row (or when tun0 is lost), reconnect. Log: journalctl --user -u iisc-vpn-watch
set -uo pipefail

name=IISc-VPN
interval=10
log() { printf '%s\n' "$*"; }
notify() { notify-send -a "IISc VPN" -i network-vpn "$@" 2>/dev/null || true; }

active() { nmcli -g NAME connection show --active | grep -qxF -- "$name"; }
# NetworkManager's address for the VPN really exists on an interface
tunnel_ok() {
  local addr; addr=$(nmcli -g IP4.ADDRESS connection show id "$name" 2>/dev/null | head -1)
  [[ -n $addr ]] && ip -4 -o addr show | grep -qF "inet $addr "
}
# Something answers through the tunnel: TCP to any of the DNS servers IISc
# pushed (they sit on the 10.x network, reached only through the tunnel)
probe() {
  local dns
  for dns in $(nmcli -g IP4.DNS connection show id "$name" 2>/dev/null | tr '|' ' '); do
    timeout 4 bash -c "</dev/tcp/$dns/53" 2>/dev/null && return 0
  done
  return 1
}
reconnect() {
  nmcli connection down id "$name" >/dev/null 2>&1
  nmcli --wait 60 connection up id "$name" >/dev/null 2>&1
}

# Switched off by someone (nmcli, the connection editor, a menu), or did it drop?
# NetworkManager logs who asks for a disconnect. $seen = when it was last on.
switched_off() {
  journalctl -u NetworkManager --since "@$seen" -o cat --no-pager 2>/dev/null \
    | grep -qE "audit: op=\"connection-(deactivate|delete)\".* name=\"$name\".*result=\"success\""
}

active || { log "$name isn't connected; nothing to watch."; exit 0; }
seen=$(date +%s)
log "watching $name (check every ${interval}s)"
fails=0      # failed checks in a row
streak=0     # reconnects without a healthy 2 minutes in between
healthy_since=$SECONDS
while sleep "$interval"; do
  if ! active; then
    if switched_off; then log "$name was switched off; stopping."; exit 0; fi
    log "$name dropped (network lost, suspend, or IISc ended it); stopping"
    notify "IISc VPN disconnected" "The connection dropped. Run 'iisc-vpn' to connect again."
    exit 0
  fi
  seen=$(date +%s)
  if tunnel_ok && probe; then
    fails=0
    (( SECONDS - healthy_since >= 120 )) && streak=0
    continue
  fi
  fails=$((fails + 1))
  if tunnel_ok && (( fails < 2 )); then continue; fi   # one miss: look again

  why="no answer through the tunnel"; tunnel_ok || why="tun0 lost after OpenVPN restarted itself"
  if (( streak >= 5 )); then
    log "gave up: $why, and 5 reconnects in a row didn't hold"
    notify -u critical "IISc VPN keeps failing" "Stopped reconnecting. Try 'iisc-vpn' later, or ask Claude to look at the logs."
    exit 1
  fi
  streak=$((streak + 1))
  log "$why: reconnecting (attempt $streak)"
  tries=0
  until reconnect; do
    tries=$((tries + 1))
    if (( tries >= 3 )); then
      log "couldn't reconnect (3 tries); stopping"
      notify -u critical "IISc VPN is down" "Reconnecting failed. Run 'iisc-vpn' to try again."
      exit 1
    fi
    sleep 30
  done
  log "reconnected: $(nmcli -g IP4.ADDRESS connection show id "$name" | head -1)"
  notify -u low "IISc VPN reconnected" "It had stopped working. Open IISc connections (SSH etc.) may need reopening."
  fails=0
  healthy_since=$SECONDS
  seen=$(date +%s)
done
