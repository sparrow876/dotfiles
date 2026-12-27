# System profile (for judging "can this machine run program X?")

Facts measured on the machine on 2026-12-10. Arch Linux is rolling: versions
move with every update; if a version matters, ask the owner for
`pacman -Q <package>`.

## Hardware
- **Laptop:** HP Victus 15 (15-fa0xxx), single built-in screen 1920×1080, 144 Hz, scale 1, no VRR.
- **CPU:** Intel Core i5-12450H (Alder Lake), x86_64, 8 cores (4P + 4E) / 12 threads.
  ISA level **x86-64-v3** (AVX2, FMA, BMI2, F16C, AVX-VNNI, SHA, AES, VT-x).
  **No AVX-512** (not v4).
- **RAM:** 16 GB (15 GiB usable) + 4 GB zram swap.
- **Disk:** 512 GB NVMe, btrfs (snapper snapshots), ~297 GB free.
- **GPUs (hybrid, PRIME offload):**
  - Intel UHD Graphics (Alder Lake-P): drives the screen and the desktop.
  - NVIDIA GeForce RTX 3050 Laptop, **4 GB VRAM**, compute capability **8.6**
    (Ampere GA107). It sleeps when idle; programs use it via `prime-run <cmd>`
    (Steam: `prime-run %command%`). The HDMI port is wired to it.
- **Other:** Wi-Fi, Bluetooth, microphone. **No working webcam** (hardware fault).

## Operating system
- Arch Linux (rolling), kernel **7.3.11**, glibc **2.44**, systemd 263,
  systemd-boot, **Secure Boot off** (unsigned/DKMS kernel modules can load).
- Packages: pacman + AUR (yay); multilib enabled (32-bit libraries available).
- **AppImage:** works (fuse2 installed). **Flatpak, Snap, Docker, Podman,
  distrobox: not installed** (Flatpak/Docker/Podman are installable from the
  official repos).
- **Virtual machines:** QEMU with KVM (`/dev/kvm` usable); no libvirt/virt-manager,
  no VirtualBox.
- Installing anything needs the owner (sudo); preference: official repos →
  AUR → AppImage.

## Desktop
- **Wayland only:** Hyprland 0.57.2 (tiling compositor). There is no X11 session
  and no GNOME or KDE Plasma desktop.
- X11 apps run through **XWayland 24.1**.
- Portals: xdg-desktop-portal 1.22 with the **hyprland** backend (screen sharing
  and screenshots via PipeWire) and the **gtk** backend (file chooser).
- Available: freedesktop notifications, system tray (StatusNotifierItem),
  polkit agent, Secret Service (gnome-keyring).
- Toolkits: Qt 6.12, GTK 4.24, GTK 3. Electron/Chromium apps run as native
  Wayland apps.

## Audio
- PipeWire 1.6.12 with PulseAudio, JACK and ALSA compatibility; WirePlumber 0.5.19.

## Graphics and compute
- **Vulkan 1.4** on both GPUs (Mesa 26.3 / NVIDIA 620.85.02).
- **OpenGL 4.6** and OpenGL ES 3.2 on both GPUs.
- **CUDA:**
  - toolkit 13.5 (`/opt/cuda`, nvcc), driver 620.85.02;
  - cuDNN 9.29;
  - **PyTorch 2.15 with CUDA** (Arch package `python-pytorch-cuda`);
  - OpenCL (NVIDIA ICD).
- **No ROCm** (no AMD GPU). No native DirectX; Windows games use DXVK/VKD3D
  through Proton.
- **Video:** VA-API on Intel (intel-media-driver: H.264, HEVC, VP9 and AV1
  decode). NVENC/NVDEC on the RTX 3050: H.264/HEVC encode, AV1 decode, **no
  AV1 encode**.

## Languages and tools installed
- **Installed:**
  - Python 3.14 (system `pip` is blocked by the PEP 668 marker; use a venv);
  - Node.js 26;
  - GCC 16 and Clang/LLVM 23;
  - Rust 1.99 (rustup);
  - Perl 5.44;
  - Lua 5.5 / LuaJIT;
  - TeX Live 2026 (partial);
  - CUDA 13.5.
- **Not installed:** Java, .NET, Go, Ruby, Julia, R, Docker.

## Games and Windows software
- **Installed:**
  - Steam with Proton, plus GE-Proton (via ProtonUp-Qt);
  - GameMode and MangoHud;
  - an 8BitDo controller (xpad, XInput);
  - standalone Wine, for Windows programs that aren't games.
- **Anti-cheat:** games with **kernel-level anti-cheat** (e.g. Valorant, League
  of Legends) do not run on Linux. EAC and BattlEye games run only if the
  developer enabled Proton support.

## Network
- NetworkManager.
- **Firewall:** ufw, incoming connections blocked by default. The only opening
  is LocalSend (53317) from the local subnet. Anything that must *accept*
  connections from other machines needs a firewall rule, added by the owner.
- **VPN:** ProtonVPN app.

## Decision checklist
1. **Platform:** Linux x86_64 build → yes, if it needs glibc ≤ 2.44 and at
   most x86-64-v3 (no AVX-512). ARM-only or macOS-only → no.
2. **Packaging:** in the Arch repos or AUR → yes (the owner installs).
   AppImage → yes. Flatpak/Snap/Docker only → yes after installing that tool.
   Only .deb/.rpm → usually repackaged in the AUR; otherwise extract it.
3. **Windows-only:** games → Steam Proton (check ProtonDB). Other apps → Wine
   (installed; check the WineHQ AppDB). Kernel-level anti-cheat → no.
4. **GUI:** a Wayland-native or X11 app → yes (via XWayland). Apps that rely on
   GNOME Shell, KDE Plasma or KWin parts → partial or no. Apps that need X11
   global hotkeys, other windows' input or screen capture via X APIs (xdotool,
   AutoHotkey-style) → limited. Wayland allows these only through portals.
5. **GPU:** needs CUDA ≤ 13.5, compute capability ≤ 8.6, ≤ 4 GB VRAM,
   Vulkan ≤ 1.4, OpenGL ≤ 4.6 → yes (on the RTX via `prime-run`). Needs
   ROCm, more VRAM, or a native DirectX runtime → no (or only through Proton).
6. **Resources:** about 16 GB RAM and ~297 GB free disk.
7. **Kernel modules:** Secure Boot is off, so DKMS modules load. Very new
   kernels (7.3) can lag behind third-party modules.
8. **Network servers:** incoming access needs a firewall rule (owner).
