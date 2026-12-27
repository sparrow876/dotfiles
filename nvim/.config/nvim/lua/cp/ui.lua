-- CP mode, the panel: CP Editor's window layout rebuilt with Neovim windows.
--
--   ┌──────────────────┬───────────────────────────────────────────┐
--   │                  │ Messages            A.cpp · TL 2000 ms · … │ compiler + runner log
--   │                  ├───────────────────────────────────────────┤
--   │  your code       │  #1  AC  12ms    #2  WA  8ms    #3  **   + │ test cases, verdicts
--   │                  ├──────────────┬──────────────┬─────────────┤
--   │                  │ Input #2     │ Output #2 WA │ Expected #2 │ the selected test
--   └──────────────────┴──────────────┴──────────────┴─────────────┘
--
-- Input and Expected are the test files themselves (A_2.in / A_2.ans, saved as
-- you edit). Output is filled in by a run and can't be edited.
local api = vim.api
local M = { win = {}, buf = {}, hits = {} }
local ns = api.nvim_create_namespace("rice-cp")

-- CP Editor's verdict colours (green AC, red WA, yellow TLE, purple RE), Nord shades
M.VERDICT_HL = { AC = "CpAC", WA = "CpWA", TLE = "CpTLE", RE = "CpRE", ["**"] = "CpNone" }
local LEVEL_HL = { info = "CpInfo", warn = "CpWarn", error = "CpError" }

function M.highlights()
  local set = function(name, val) api.nvim_set_hl(0, name, val) end
  set("CpAC", { fg = "#2E3440", bg = "#A3BE8C", bold = true })
  set("CpWA", { fg = "#2E3440", bg = "#BF616A", bold = true })
  set("CpTLE", { fg = "#2E3440", bg = "#EBCB8B", bold = true })
  set("CpRE", { fg = "#2E3440", bg = "#B48EAD", bold = true })
  set("CpNone", { fg = "#D8DEE9", bg = "#4C566A" })
  set("CpSel", { fg = "#2E3440", bg = "#88C0D0", bold = true })
  set("CpTest", { fg = "#D8DEE9" })
  set("CpAdd", { fg = "#88C0D0", bold = true })
  set("CpBtnMain", { fg = "#2E3440", bg = "#88C0D0", bold = true })
  set("CpBtn", { fg = "#ECEFF4", bg = "#4C566A" })
  set("CpTime", { link = "Comment" })
  set("CpStamp", { link = "Comment" })
  set("CpInfo", { fg = "#81A1C1", bold = true })
  set("CpWarn", { fg = "#EBCB8B", bold = true })
  set("CpError", { fg = "#BF616A", bold = true })
end

-- One hidden scratch buffer per panel part (kept between on/off)
local function scratch(name, ft)
  local b = M.buf[name]
  if b and api.nvim_buf_is_valid(b) then return b end
  b = api.nvim_create_buf(false, true)
  api.nvim_buf_set_name(b, "cp://" .. name)
  vim.bo[b].filetype = ft or "cptest"
  vim.bo[b].modifiable = false
  vim.b[b].completion = false
  M.buf[name] = b
  if name == "tests" then
    -- Enter or a click on a test case shows it; on "+" adds one
    local function pick()
      local col = api.nvim_win_get_cursor(0)[2]
      for _, h in ipairs(M.hits) do
        if col >= h[1] and col < h[2] then
          if M.on_pick then M.on_pick(h[3]) end
          return
        end
      end
    end
    vim.keymap.set("n", "<CR>", pick, { buffer = b, desc = "Show this test case" })
    vim.keymap.set("n", "<LeftRelease>", function()
      pick()
      if api.nvim_get_current_win() == M.win.strip then vim.cmd("wincmd p") end
    end, { buffer = b })
  end
  return b
end

local function style(win, wrap)
  if not api.nvim_win_is_valid(win) then return end
  local o = vim.wo[win]
  o.number, o.relativenumber, o.cursorline = false, false, false
  o.signcolumn, o.foldcolumn, o.statuscolumn, o.colorcolumn = "no", "0", "", ""
  o.list, o.spell, o.wrap = false, false, wrap or false
  o.winfixwidth = true -- opening/closing splits on the left keeps the panel's width
  o.winfixbuf = true   -- :edit / Telescope can't replace a panel part by accident
end

-- Show a buffer in a panel window (winfixbuf is lifted just for this)
local function set_buf(win, buf)
  if not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win) == buf then return end
  local diff = vim.wo[win].diff -- (belongs to the old buffer: carry it over)
  if diff then api.nvim_win_call(win, function() vim.cmd("diffoff") end) end
  vim.wo[win].winfixbuf = false
  api.nvim_win_set_buf(win, buf)
  style(win, false)
  if diff then api.nvim_win_call(win, function() vim.cmd("diffthis") end) end
end

function M.is_open()
  if not M.win.msg then return false end
  for _, w in pairs(M.win) do
    if not api.nvim_win_is_valid(w) then return false end
  end
  return true
end

function M.is_panel_win(win)
  for _, w in pairs(M.win) do
    if w == win then return true end
  end
  return false
end

-- CP Editor's buttons, in the Messages title: clicking runs on_button(id)
local BUTTONS = table.concat({
  "%1@v:lua.CpPanelClick@%#CpBtnMain# ▶ Compile and Run %*%X",
  "%2@v:lua.CpPanelClick@%#CpBtn# Run %*%X",
  "%3@v:lua.CpPanelClick@%#CpBtn# Compile %*%X",
}, " ")

-- on_pick(test number | "add"): a click/Enter in the test strip
-- on_button(1 | 2 | 3): Compile and Run / Run / Compile clicked
function M.open(on_pick, on_button)
  M.on_pick = on_pick
  _G.CpPanelClick = function(id, _, button)
    if button == "l" then vim.schedule(function() on_button(id) end) end
  end
  local width = math.max(50, math.floor(vim.o.columns * 0.45))
  local msg = api.nvim_open_win(scratch("messages", "cpmessages"), false, { split = "right", win = -1, width = width })
  local inp = api.nvim_open_win(scratch("blank"), false, { split = "below", win = msg })
  local strip = api.nvim_open_win(scratch("tests", "cpstrip"), false, { split = "above", win = inp, height = 1 })
  local out = api.nvim_open_win(scratch("output"), false, { split = "right", win = inp })
  local ans = api.nvim_open_win(scratch("blank"), false, { split = "right", win = out })
  M.win = { msg = msg, strip = strip, inp = inp, out = out, ans = ans }
  for name, w in pairs(M.win) do style(w, name == "msg") end
  vim.wo[msg].winfixheight = true
  vim.wo[strip].winfixheight = true
  M.resize()
end

-- Panel = 45% of the screen; Messages = top 30% of it; three equal test columns
function M.resize()
  if not M.is_open() then return end
  local w = M.win
  local width = math.max(50, math.floor(vim.o.columns * 0.45))
  api.nvim_win_set_width(w.msg, width)
  local column = api.nvim_win_get_height(w.msg) + api.nvim_win_get_height(w.inp) + api.nvim_win_get_height(w.strip)
  api.nvim_win_set_height(w.strip, 1)
  api.nvim_win_set_height(w.msg, math.max(4, math.floor(column * 0.3)))
  local third = math.floor((width - 2) / 3)
  api.nvim_win_set_width(w.inp, third)
  api.nvim_win_set_width(w.out, third)
end

-- Close the panel. If the code window is already gone, the last panel window
-- becomes an empty editor window instead (Neovim can't close its last window).
function M.close()
  local wins = M.win
  M.win = {}
  for _, w in pairs(wins) do
    -- diff mode off first (it would stay on in a window that's kept)
    if api.nvim_win_is_valid(w) and vim.wo[w].diff then
      api.nvim_win_call(w, function() vim.cmd("diffoff") end)
    end
  end
  for _, w in pairs(wins) do
    if api.nvim_win_is_valid(w) then
      local tab = api.nvim_win_get_tabpage(w)
      if #api.nvim_tabpage_list_wins(tab) > 1 then
        pcall(api.nvim_win_close, w, true)
      else
        vim.wo[w].winfixbuf = false
        api.nvim_win_set_buf(w, api.nvim_create_buf(true, false))
        vim.wo[w].winbar = ""
        vim.wo[w].winfixwidth, vim.wo[w].winfixheight = false, false
        vim.wo[w].number, vim.wo[w].relativenumber, vim.wo[w].signcolumn = true, true, "yes"
      end
    end
  end
end

-- Take the test files out of the panel (before they're renamed or reloaded)
function M.detach()
  if not M.is_open() then return end
  set_buf(M.win.inp, scratch("blank"))
  set_buf(M.win.ans, scratch("blank"))
end

local function esc(s) return (tostring(s):gsub("%%", "%%%%")) end

local function lines_of(text)
  if text == nil or text == "" then return {} end
  return vim.split((text:gsub("\r?\n$", "")), "\r?\n")
end

-- Redraw everything from the problem state P (see cp/init.lua); `status` is
-- shown at the right of the Messages title (file · time limit · checker).
function M.render(P, status)
  if not M.is_open() or not P or #P.tests == 0 then return end
  local w = M.win

  -- the test case strip
  local line, marks, hits = "", {}, {}
  local function add(text, hl)
    if hl then marks[#marks + 1] = { #line, #line + #text, hl } end
    line = line .. text
  end
  add(" ")
  for i, t in ipairs(P.tests) do
    local s = #line
    local v = t.res and t.res.verdict or "**"
    add((" #%d "):format(i), i == P.sel and "CpSel" or "CpTest")
    add((" %s "):format(v), M.VERDICT_HL[v] or "CpNone")
    if t.res and t.res.ms then add((" %dms"):format(t.res.ms), "CpTime") end
    hits[#hits + 1] = { s, #line, i }
    add("   ")
  end
  local s = #line
  add(" + ", "CpAdd")
  hits[#hits + 1] = { s, #line, "add" }
  M.hits = hits
  local sb = scratch("tests", "cpstrip")
  vim.bo[sb].modifiable = true
  api.nvim_buf_set_lines(sb, 0, -1, false, { line })
  vim.bo[sb].modifiable = false
  api.nvim_buf_clear_namespace(sb, ns, 0, -1)
  for _, m in ipairs(marks) do
    api.nvim_buf_set_extmark(sb, ns, 0, m[1], { end_col = m[2], hl_group = m[3] })
  end
  -- keep the selected test in view when there are more than fit
  pcall(api.nvim_win_set_cursor, w.strip, { 1, hits[P.sel][1] })

  -- the selected test
  local t = P.tests[P.sel]
  set_buf(w.inp, t.inbuf)
  set_buf(w.ans, t.ansbuf)
  local ob = scratch("output")
  vim.bo[ob].modifiable = true
  api.nvim_buf_set_lines(ob, 0, -1, false, lines_of(t.res and t.res.out))
  vim.bo[ob].modifiable = false

  local v = t.res and t.res.verdict
  local verdict = ""
  if v then
    verdict = ("  %%#%s# %s %%*"):format(M.VERDICT_HL[v] or "CpNone", v)
    if t.res.ms then verdict = verdict .. ("%%#CpTime# %dms%%*"):format(t.res.ms) end
  end
  vim.wo[w.inp].winbar = (" Input #%d"):format(P.sel)
  vim.wo[w.out].winbar = (" Output #%d"):format(P.sel) .. verdict
  vim.wo[w.ans].winbar = (" Expected #%d"):format(P.sel)
  -- (%< : on a narrow screen the status is cut, not the buttons)
  vim.wo[w.msg].winbar = " Messages  " .. BUTTONS .. "%<%=" .. esc(status or "") .. " "
  if vim.wo[w.out].diff then api.nvim_win_call(w.out, function() vim.cmd("diffupdate") end) end
end

-- The panel before any C++ file is open (CP mode started from an empty Neovim)
function M.render_empty(note)
  if not M.is_open() then return end
  local w = M.win
  local text = "  no problem yet: click + in Competitive Companion, Space p n, or open a .cpp file"
  local sb = scratch("tests", "cpstrip")
  vim.bo[sb].modifiable = true
  api.nvim_buf_set_lines(sb, 0, -1, false, { text })
  vim.bo[sb].modifiable = false
  api.nvim_buf_clear_namespace(sb, ns, 0, -1)
  api.nvim_buf_set_extmark(sb, ns, 0, 0, { end_col = #text, hl_group = "CpTime" })
  M.hits = {}
  set_buf(w.inp, scratch("blank"))
  set_buf(w.ans, scratch("blank"))
  local ob = scratch("output")
  vim.bo[ob].modifiable = true
  api.nvim_buf_set_lines(ob, 0, -1, false, {})
  vim.bo[ob].modifiable = false
  vim.wo[w.inp].winbar, vim.wo[w.out].winbar, vim.wo[w.ans].winbar = " Input", " Output", " Expected"
  vim.wo[w.msg].winbar = " Messages  " .. BUTTONS .. "%<%=" .. esc(note or "") .. " "
end

-- CP Editor's Diff Viewer: Neovim's diff mode on Output and Expected
function M.toggle_diff()
  if not (M.is_open() and api.nvim_win_is_valid(M.win.out) and api.nvim_win_is_valid(M.win.ans)) then return false end
  local on = vim.wo[M.win.out].diff
  for _, w in ipairs({ M.win.out, M.win.ans }) do
    api.nvim_win_call(w, function() vim.cmd(on and "diffoff" or "diffthis") end)
  end
  return not on
end

-- Messages: "12:04:31 [Compiler] Compilation has started" (CP Editor's wording)
function M.log(level, head, text)
  local b = scratch("messages", "cpmessages")
  text = (tostring(text or ""):gsub("%s+$", ""))
  if #text > 20000 then text = text:sub(1, 20000) .. "\n… (cut: longer than 20000 characters)" end
  local stamp = os.date("%H:%M:%S")
  local prefix = ("%s [%s]"):format(stamp, head)
  local body = vim.split(text, "\n", { plain = true })
  local new = #body == 1 and { prefix .. " " .. body[1] } or vim.list_extend({ prefix }, body)
  local n = api.nvim_buf_line_count(b)
  local first = (n == 1 and api.nvim_buf_get_lines(b, 0, 1, false)[1] == "") and 0 or n
  vim.bo[b].modifiable = true
  api.nvim_buf_set_lines(b, first, first == 0 and 1 or n, false, new)
  vim.bo[b].modifiable = false
  api.nvim_buf_set_extmark(b, ns, first, 0, { end_col = #stamp, hl_group = "CpStamp" })
  api.nvim_buf_set_extmark(b, ns, first, #stamp + 1, { end_col = #prefix, hl_group = LEVEL_HL[level] or "CpInfo" })
  local mw = M.win.msg
  if mw and api.nvim_win_is_valid(mw) and api.nvim_get_current_win() ~= mw then
    api.nvim_win_set_cursor(mw, { api.nvim_buf_line_count(b), 0 })
  end
end

function M.clear_log()
  local b = scratch("messages", "cpmessages")
  vim.bo[b].modifiable = true
  api.nvim_buf_set_lines(b, 0, -1, false, {})
  vim.bo[b].modifiable = false
  api.nvim_buf_clear_namespace(b, ns, 0, -1)
end

return M
