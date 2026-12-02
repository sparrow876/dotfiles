-- Games: Steam games (class steam_app_<id>) and anything in gamescope.
-- No blur/rounding/animations/shadows, fullscreen, and tearing ("immediate")
-- for lower latency. Tearing only kicks in while the game is fullscreen and is
-- the only thing on screen (`hyprctl monitors` shows tearingBlockedBy otherwise).
-- With this hybrid setup (rendered on the RTX 3050 via prime-run, shown through
-- the Intel iGPU) tearing needs AQ_NO_MODIFIERS (conf/env.lua); without it every
-- tearing flip is rejected and fullscreen games are choppy (2026-12-02).
-- activelyTearing in `hyprctl monitors -j` only means Hyprland tries; failures
-- show in hyprland.log as "failed to commit ... PAGE_FLIP_ASYNC".
-- The laptop panel has no VRR, so there is no VRR rule.
-- Auto-DND while a game is fullscreen is handled by Quickshell (step 7).

local game = "^(steam_app_.*|gamescope)$"

hl.window_rule({
    name  = "games",
    match = { class = game },
    fullscreen  = true,
    immediate   = true,
    no_blur     = true,
    no_anim     = true,
    no_shadow   = true,
    rounding    = 0,
    border_size = 0,
    -- Keep drawing the game (at misc:render_unfocused_fps, 15) while its
    -- workspace isn't shown. Without it Hyprland holds back hidden windows'
    -- frames (render:not_shown_fifo_lock), an XWayland game on the RTX 3050
    -- stalls on its next frame, and ACC quits after 2 min ("GameThread timed
    -- out waiting for RenderThread"): e.g. when it opens on Steam's workspace
    -- while you're on another one.
    render_unfocused = true,
})

-- Anything that tells Hyprland it is a game (content-type protocol) also tears.
hl.window_rule({
    name  = "game-content",
    match = { content = "game" },
    immediate = true,
})
