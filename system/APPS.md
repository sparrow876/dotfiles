# Apps: install notes, sign-in, limitations

Install the chat apps (AUR, PKGBUILDs reviewed; notes in `packages/aur.txt`):
```sh
yay -S --needed teams-for-linux-bin vesktop-bin claude-desktop-extra
```
None of them autostart. All of them: native Wayland (sharp text; Teams too since
November 2026, when its package dropped the switch that forced XWayland. If
screen sharing in Teams ever misbehaves, start it once with
`teams-for-linux --ozone-platform=x11` to compare), tray icon,
notifications through the bar's notification server, screen sharing through
the Wayland portal (xdg-desktop-portal-hyprland: you pick a screen or window in
the share dialog), mic + camera through PipeWire.
Clicking one of their notifications brings the app forward; they can't steal
focus or switch your workspace by themselves.

**Logins are kept in GNOME Keyring.** Apps built on Chrome's engine (Teams,
Vesktop, Claude, Chromium for Outlook, Obsidian, Antigravity, Motrix) only use
the system keyring on desktops they recognise; on Hyprland they would fall
back to "basic" storage, which is effectively plain text. Each one is told
`--password-store=gnome-libsecret` (files in `electron/`, Antigravity through
its launcher in `applications/`). Logins saved before the switch keep working.

## Microsoft Outlook (web app)

No Linux app exists, so **Outlook** in the launcher is Outlook on the web in its
own Chromium window (own profile in `~/.local/share/webapps/outlook`, separate
from Zen). Sign in once; it stays signed in.
- Dark mode: Outlook → Settings → General → Appearance → Dark (Chromium also
  asks sites for dark mode).
- Notifications: allow them when Outlook asks (or the padlock → Notifications).
- Window class `chrome-outlook.office.com__mail_-Default` (taskbar matching and
  notification clicks; no Hyprland rule needs it yet).

## Microsoft Teams (teams-for-linux)

Microsoft retired its Linux client; **teams-for-linux** is an unofficial
wrapper around Teams on the web.
- Sign in with your work/school account. Some organizations block unmanaged
  devices or "unsupported clients"; if sign-in is refused, use Teams on the web
  in a Chromium app window instead:
  `chromium --user-data-dir="$HOME/.local/share/webapps/teams" --app=https://teams.microsoft.com`
- Closing the window keeps it in the tray (it keeps notifying); quit from the
  tray icon.
- Screen sharing: Share → pick a screen/window in the portal dialog.
- Settings file: `~/.config/teams-for-linux/config.json`, linked from this repo
  (`electron/`), so changes to it show up in git; keep nothing private in it.
- `msteams:` links open it.

## Discord (Vesktop)

**Vesktop** is a third-party Discord client (Vencord built in) with better
Wayland screen sharing **including audio**. Discord's terms technically don't
allow third-party clients (you chose it knowing that).
- Palette theme: Settings → Vencord → **Themes** → enable **rice** (once). It
  has the Blue Ice colours.
- Closing the window minimizes to the tray (Settings → Vesktop → "Minimize to
  tray" if you want to change it).
- Screen share with audio: in the share dialog pick the window/screen and the
  audio source.
- `discord:` links open it.

## Claude (desktop)

`claude-desktop-extra` (chosen 2026-12-24) is Claude Desktop with additions by a
third party: Computer Use, themes, several profiles. The app comes prebuilt and
checksum-pinned from that project's GitHub releases, **not from Anthropic**.
- To go back to the plain repackage of Anthropic's own .deb:
  `yay -S claude-desktop` (it asks to replace this one; your sign-in stays).
- The app's "Cowork" feature can run tasks in a small VM on this laptop. That
  needs QEMU, which this package doesn't install by itself:
  `sudo pacman -S --needed --asdeps qemu-system-x86 edk2-ovmf virtiofsd`.
- Extra launch flags: `~/.config/claude-desktop-flags.conf` (in this repo:
  `electron/`). It holds `--password-store=gnome-libsecret`, so Claude keeps
  its secrets (SSH passwords, environment variables, extension secrets) in
  GNOME Keyring; without it Claude warns at start, because Electron doesn't
  recognise Hyprland and falls back to unencrypted storage.
- The Cowork VM's disks (`~/.config/Claude/vm_bundles`) are their own btrfs
  subvolume, so home snapshots skip them.
- Sign-in data stays in `~/.config/Claude` (app-owned, never in this repo).

## Testing checklist (step 17)

1. Launch each from ALT + D: correct icon in the launcher, sharp text.
2. Tray icon appears (Teams, Vesktop, Claude); right-click opens the themed menu.
3. Send yourself a message: the notification shows top-right; clicking it
   focuses the app (even from another workspace).
4. Calls (Teams + Vesktop): mic, camera, screen share (a window and the whole
   screen; Vesktop with audio). If a call opens a small pop-out window, tell
   Claude its title so the "call-popouts" rule (float, pin, bottom-right) can
   match it exactly.

## Google Drive (rclone)

GNOME's own Google Drive support (Online Accounts + gvfs) was removed in GNOME 50,
so Drive is mounted with **rclone** at `~/GoogleDrive` and shows up in Nautilus's
sidebar as **Google Drive**.

**One-time sign-in** (you, no sudo):
```sh
rclone config
#  n  (new remote)  ->  name: gdrive  ->  storage: drive (Google Drive)
#  client_id / client_secret: leave empty  ->  scope: 1 (full access)
#  service_account_file: empty  ->  advanced config: n  ->  auto config: y
#  (a browser opens: sign in, allow)  ->  shared drive: n  ->  y (keep)  ->  q
systemctl --user enable --now rclone-gdrive.service
```
Your token is stored in `~/.config/rclone/rclone.conf`. It is **never** in this
repo (`.gitignore` blocks `rclone.conf` and any `rclone/` folder).

**How it behaves**
- Google Docs / Sheets / Slides appear as exported files (`.docx`, `.xlsx`,
  `.pptx`). Editing them locally uploads a *new* Office file next to the original;
  edit real Google Docs in the browser.
- The first time you open a big file it's downloaded (slower); after that it's
  served from the cache in `~/.cache/rclone` (max 10 GB, files unused for 72 h are
  dropped). Saving writes to the cache first and uploads in the background.
- Changes made elsewhere (phone, web) show up within about a minute.
- Without internet the mount is still there but only cached files open.

**Check it**
```sh
systemctl --user status rclone-gdrive     # running? errors?
journalctl --user -u rclone-gdrive -n 50  # recent log
ls ~/GoogleDrive                          # your Drive's top level
findmnt ~/GoogleDrive                     # shows fuse.rclone when mounted
```
If it says the token expired: `rclone config reconnect gdrive:` then
`systemctl --user restart rclone-gdrive`.

Snapshots never include it (FUSE mount; the cache is inside the `~/.cache`
subvolume), and the stats panel skips it.

## LocalSend (phone ↔ laptop)

AirDrop-style sharing over Wi-Fi. Open **LocalSend** from the launcher (not
autostarted). Phone and laptop must be on the same network; the firewall allows
port 53317 (TCP + UDP) **only from the local subnet** you added in ROOT-STEPS §7.
On a different network (e.g. home Wi-Fi), add that subnet the same way.
The window floats centered (Hyprland rule).

## IISc VPN (Sophos SSL VPN / OpenVPN)

For reaching IISc-internal sites and services from **outside** the campus
network. Set up as in IISc DIGITS' guide "Linux: OpenVPN on NetworkManager"
(digits.iisc.ac.in → *Instruction on how to download and connect VPN*), with
the same split routing: only IISc's internal networks (10.0.0.0/8,
172.16.0.0/16) go through the VPN; YouTube, Steam etc. stay on your own
connection. Packages: `openvpn`, `networkmanager-openvpn` (already installed).

1. Download your personal config file: <https://login.iisc.ac.in> →
   **Single sign-on** → **VPN configuration → SSL VPN configuration** → the
   first **Download for Windows, macOS, Linux**
   (`sslvpn-<you>@iisc.ac.in-client-config.ovpn`, lands in ~/Downloads).
2. In a terminal: **`iisc-vpn`**. It imports the file as the connection
   `IISc-VPN`, asks your IISc email (suggests the one in the file name), offers
   to delete the downloaded file (it holds your personal VPN key;
   NetworkManager keeps its own copy in `~/.cert/nm-openvpn/`), and connects.
   The first connect asks your **IISc email password** (typed hidden, asked by
   NetworkManager's own tool); NetworkManager stores it in its root-only
   connection file, so later connects don't ask.
3. Afterwards **`iisc-vpn`** connects / disconnects; `iisc-vpn status` shows
   the state and whether IISc names resolve. It never starts by itself.

Notes:
- **DNS:** this laptop doesn't run systemd-resolved, so while connected *all*
  name lookups go to IISc's DNS server (the guide's "IISc names only" DNS
  setting needs systemd-resolved). Your traffic itself still doesn't go
  through the VPN. Ask Claude if you want IISc-only DNS (one root step).
- **ProtonVPN:** disconnect it first; its kill switch can block this VPN.
- **One device at a time.** IISc's server keeps one session per account: the
  same IISc VPN on the iPad/phone at the same time (also an app that
  reconnects on its own) makes the two kick each other off every few
  minutes. After a crash or reboot the old session may linger on IISc's
  side for a few minutes (`AUTH_FAILED`, short drops); it settles by itself.
- **Drops are handled by a watcher.** IISc's server sometimes stops
  answering a working session after a few minutes, and the VPN can't recover
  from that by itself. While the VPN is on, a small watcher (user service
  `iisc-vpn-watch`, started by `iisc-vpn`) checks the tunnel every 10 s and
  reconnects cleanly within ~20 s; you get a low-priority notification
  "IISc VPN reconnected". Connections open through the VPN at that moment
  (SSH etc.) break and need reopening; web pages just reload. After 5
  reconnects that don't hold it gives up and tells you.
- **Wi-Fi band:** the home router keeps moving the laptop between its 2.4 and
  5 GHz radios ("band steering"), which freezes the VPN for ~20 s each time. So
  `iisc-vpn` keeps the Wi-Fi on 2.4 GHz while it connects and while the VPN is
  on, and makes it automatic again when the VPN goes off (the Wi-Fi reconnects
  for a moment both times). Only on a Wi-Fi with both bands and no band set by
  you; a reboot also resets it. Other band: `band=` in `scripts/iisc-vpn.sh`
  (`bg` = 2.4 GHz, `a` = 5 GHz).
- Which band holds depends on where you sit: the router throws the laptop off
  2.4 GHz when 5 GHz is strong (signal ~87) and off 5 GHz when it's weak (~45).
  Near the router `band=a` is the better one, further away `band=bg`.
  If the Wi-Fi drops, the VPN reconnects as soon as the same Wi-Fi is back.
- The real fix is turning band steering off in the router (made by GX). Its Net
  menu has no switch, and the two bands can't get different names: changing
  the name on the WLAN or WLAN5G page changes both. Ask Airtel to turn it off.
- `iisc-vpn status` shows whether the tunnel really works and whether the
  watcher is on; `iisc-vpn` / `iisc-vpn up` reconnects a dead tunnel by hand.
  Watcher log: `journalctl --user -u iisc-vpn-watch`.
- `AUTH_FAILED` = wrong email or password. The script prints the VPN client's
  log lines on failure (no password in them).
- Re-download and run `iisc-vpn setup` if IISc issues a new config file.
- Problems on IISc's side: IISc network support (contact on the DIGITS VPN page).
