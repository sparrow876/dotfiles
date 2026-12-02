-- Environment variables for apps started by Hyprland. `true` as third argument
-- also exports one to systemd / D-Bus, so apps started that way (portals,
-- a file chooser, Nautilus opened by another app) get it too.
--
-- GPU: Hyprland renders on the Intel iGPU. Aquamarine (Hyprland's backend) puts
-- the GPU with boot_vga=1 first and prefers the GPU driving the built-in panel;
-- on this laptop both are the iGPU, so no AQ_DRM_DEVICES is needed. The RTX 3050
-- is still attached as a secondary GPU (it drives the HDMI port).
-- Do NOT set the NVIDIA-only variables (GBM_BACKEND, __GLX_VENDOR_LIBRARY_NAME,
-- LIBVA_DRIVER_NAME=nvidia) here: they would push every app onto the RTX 3050.
-- Apps that should use NVIDIA are started with `prime-run`.

-- Tearing in fullscreen games (conf/games.lua) needs "async" page flips, and the
-- Intel iGPU only allows those for some buffer layouts (the kernel lists them in
-- the plane's IN_FORMATS_ASYNC). Aquamarine 0.16 ignores that list and picked
-- Y_TILED_GEN12_RC_CCS_CC, which isn't on it: every tearing flip failed
-- ("failed to commit: Invalid argument ... PAGE_FLIP_ASYNC" in hyprland.log) and
-- fullscreen games were choppy. Without explicit modifiers Mesa allocates the
-- screen buffers X-tiled, which can tear-flip. Read by aquamarine at startup
-- (config is loaded before the backend), so it needs a log-out/in to apply.
hl.env("AQ_NO_MODIFIERS", "1")

-- Cursor
hl.env("XCURSOR_THEME", "Bibata-Modern-Ice", true)
hl.env("XCURSOR_SIZE", "24", true)
hl.env("HYPRCURSOR_SIZE", "24", true)

-- Toolkits: prefer Wayland, fall back to X11
hl.env("GDK_BACKEND", "wayland,x11,*", true)
hl.env("QT_QPA_PLATFORM", "wayland;xcb", true)
hl.env("CLUTTER_BACKEND", "wayland")
-- SDL_VIDEODRIVER=wayland is deliberately NOT set: it breaks some games/Proton.

-- Qt look: qt6ct (palette from scripts/qt-config.sh). Qt5 apps would stay unthemed
-- (they only load "qt5ct"); none are installed, only the qt5ct tool itself.
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct", true)
hl.env("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1", true)
hl.env("QT_AUTO_SCREEN_SCALE_FACTOR", "1")

-- GTK4 apps (Nautilus, Loupe, ...): use the OpenGL renderer. The default Vulkan
-- renderer enumerates every GPU at startup, which wakes the sleeping RTX 3050 and
-- adds ~1.6 s to every launch (measured: Nautilus 2.3 s -> 0.64 s).
-- Also set in systemd/.config/environment.d for D-Bus-started apps.
hl.env("GSK_RENDERER", "ngl", true)

-- Electron apps (Teams, Discord, Claude, ...) run as native Wayland -> sharp text
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "auto", true)
