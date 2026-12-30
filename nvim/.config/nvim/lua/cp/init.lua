-- Competitive programming mode for C++, modelled on CP Editor (cpeditor.org).
-- Space c p turns it on/off, with or without a C++ file open. While it's on:
--   * the panel on the right shows Messages, the test cases with their
--     verdicts, and Input / Output / Expected of the selected test (cp/ui.lua)
--   * Space r compiles and runs every test; Space p ... has the rest
--   * new .cpp files start from templates/cp.cpp
--   * problems sent by Competitive Companion arrive (cp/companion.lua) and
--     are saved under ~/cp/<site>/<contest>/ (M.root)
-- Off = panel closed, keys and the listener gone; nothing else changes.
-- Cheat sheet: nvim/CHEATSHEET.md, "Competitive programming".
local api = vim.api
local ui = require("cp.ui")
local judge = require("cp.judge")
local tests = require("cp.tests")
local companion = require("cp.companion")

local M = { on = false }
-- Problems from the browser go to M.root/<site>/<contest>/ (change it here)
M.root = vim.fn.expand("~/cp")
local P      -- the problem in the panel: { src, path, dir, base, exe, tests, sel, tl, mem, checker, custom, name, url, tick }
local srcwin -- the window with the code
local group = api.nvim_create_augroup("rice-cp", { clear = true })
local running, batch = {}, 0 -- programs running now; batch number (bumped by kill)

local function log(level, head, text) ui.log(level, head, text) end

local function render()
  if not P then return ui.render_empty("no C++ file yet") end
  local status = ("%s · TL %d ms · %s"):format(P.name or vim.fn.fnamemodify(P.path, ":t"), P.tl,
    P.checker == "trailing" and "ignore trailing spaces" or P.checker)
  ui.render(P, status)
end

local SOURCE = { cpp = true, cc = true, cxx = true }
local function is_source(buf)
  local name = api.nvim_buf_get_name(buf)
  return name ~= "" and vim.bo[buf].buftype == "" and SOURCE[vim.fn.fnamemodify(name, ":e")] == true
end

local function save_settings()
  tests.save_settings(P.path, { tl = P.tl, mem = P.mem, checker = P.checker, custom = P.custom, name = P.name, url = P.url })
end

-- templates/cp.cpp: its lines and where /*cursor*/ was (row 1-based, col 0-based;
-- CP Editor uses a search pattern for this, a marker is simpler to edit)
local MARK = "/*cursor*/"
local function template()
  local f = io.open(vim.fn.stdpath("config") .. "/templates/cp.cpp", "r")
  if not f then return nil end
  local text = f:read("*a")
  f:close()
  local lines = vim.split((text:gsub("\n$", "")), "\n", { plain = true })
  local row, col = #lines, #lines[#lines]
  for i, l in ipairs(lines) do
    local s = l:find(MARK, 1, true)
    if s then
      row, col = i, s - 1
      lines[i] = l:sub(1, s - 1) .. l:sub(s + #MARK)
      break
    end
  end
  return lines, row, col
end

-- Show buf's problem in the panel
local function bind(buf, force)
  local path = vim.fs.normalize(api.nvim_buf_get_name(buf))
  if P and P.src == buf and P.path == path and not force then return end
  if P then tests.write_all(P) end
  local s = tests.settings(path)
  P = {
    src = buf, path = path, dir = vim.fs.dirname(path), base = vim.fn.fnamemodify(path, ":t:r"),
    exe = judge.exe_path(path), tests = {}, sel = 1,
    tl = s.tl or judge.default_tl, mem = s.mem, checker = s.checker or "trailing", custom = s.custom, name = s.name, url = s.url,
  }
  -- a program compiled earlier (even in another session) from this saved code counts as up to date
  if judge.up_to_date(P.exe, path) and not vim.bo[buf].modified then
    P.tick = api.nvim_buf_get_changedtick(buf)
  end
  ui.detach()
  tests.load(P)
  -- an empty file starts from the template, cursor where /*cursor*/ was
  local lines, row, col = template()
  if lines then
    local cur = api.nvim_buf_get_lines(buf, 0, -1, false)
    if #cur == 1 and cur[1] == "" then
      api.nvim_buf_set_lines(buf, 0, -1, false, lines)
      cur = lines
    end
    if vim.deep_equal(cur, lines) and srcwin and api.nvim_win_is_valid(srcwin) and api.nvim_win_get_buf(srcwin) == buf then
      api.nvim_win_set_cursor(srcwin, { row, col })
    end
  end
  render()
end

local function need_problem()
  if P then return true end
  vim.notify("CP mode: open a .cpp file first", vim.log.levels.WARN)
  return false
end

-- A normal (non-panel, non-floating) window for showing code
local function code_window()
  if srcwin and api.nvim_win_is_valid(srcwin) then return srcwin end
  for _, w in ipairs(api.nvim_tabpage_list_wins(0)) do
    if not ui.is_panel_win(w) and api.nvim_win_get_config(w).relative == "" then return w end
  end
end

---------------------------------------------------------------------------
-- Compile and run
---------------------------------------------------------------------------

local function kill(quiet)
  batch = batch + 1
  for i, obj in pairs(running) do
    pcall(obj.kill, obj, 9)
    if not quiet then log("warn", ("Runner[%d]"):format(i), ("Runner for testcase #%d has been killed"):format(i)) end
  end
  running = {}
  judge.kill_compile(not quiet and log or nil)
  judge.kill_checkers(not quiet and log or nil)
end

local SIGNALS = {
  [6] = "SIGABRT: abort, failed assert or out of memory",
  [8] = "SIGFPE: division by zero",
  [11] = "SIGSEGV: bad memory access (index out of range, null pointer, ...)",
}

-- One test finished: CP Editor's verdict rules, then done()
local function judge_one(p, i, r, input, ans, done)
  local head = ("Runner[%d]"):format(i)
  local t = p.tests[i]
  t.res = { out = r.out, ms = r.ms, verdict = "**" }
  local function finish(verdict)
    t.res.verdict = verdict or t.res.verdict
    if r.err ~= "" then log("error", head .. "/stderr", r.err) end
    done()
  end
  if r.tle then
    log("warn", head, r.ole and ("Time Limit Exceeded: stopped after %d ms, it printed more than %d characters"):format(r.ms, judge.output_limit)
      or r.stopped and ("Time Limit Exceeded: stopped after %d ms, Output has what it printed until then"):format(r.ms)
      or r.signal ~= 0 and ("Time Limit Exceeded: then crashed after %d ms (signal %d%s)")
        :format(r.ms, r.signal, SIGNALS[r.signal] and ", " .. SIGNALS[r.signal] or "")
      or ("Time Limit Exceeded: finished in %d ms, the limit is %d ms"):format(r.ms, p.tl))
    return finish("TLE")
  elseif r.ole then
    log("error", head, ("The output of test case #%d is longer than %d characters, so the program was killed")
      :format(i, judge.output_limit))
    return finish("RE")
  elseif r.signal ~= 0 then
    log("error", head, ("Execution for test case #%d crashed after %dms (signal %d%s)")
      :format(i, r.ms, r.signal, SIGNALS[r.signal] and ", " .. SIGNALS[r.signal] or ""))
    return finish("RE")
  elseif r.code ~= 0 then
    log("error", head, ("Execution for test case #%d has finished with non-zero exitcode %d in %dms")
      :format(i, r.code, r.ms))
    return finish("RE")
  end
  log("info", head, ("Execution for test case #%d has finished in %dms"):format(i, r.ms))
  if r.out ~= "" and ans ~= "" then
    return judge.check(p.checker, p.custom, input, r.out, ans, log, finish)
  end
  finish()
end

local function summary(p, list)
  local ac, bad, unchecked = 0, {}, {}
  for _, i in ipairs(list) do
    local v = p.tests[i].res and p.tests[i].res.verdict or "**"
    if v == "AC" then
      ac = ac + 1
    elseif v == "**" then
      unchecked[#unchecked + 1] = "#" .. i
    else
      bad[#bad + 1] = ("#%d %s"):format(i, v)
    end
  end
  if #bad == 0 and #unchecked == 0 then
    log("info", "Result", ("All %d test cases accepted"):format(ac))
  else
    local parts = {}
    if #bad > 0 then parts[#parts + 1] = "failed: " .. table.concat(bad, ", ") end
    if #unchecked > 0 then parts[#parts + 1] = "not checked (no output or no expected output): " .. table.concat(unchecked, ", ") end
    log(#bad > 0 and "error" or "warn", "Result", ("%d of %d accepted; %s"):format(ac, #list, table.concat(parts, "; ")))
    -- show the first failed test
    for _, i in ipairs(list) do
      local v = p.tests[i].res and p.tests[i].res.verdict
      if v and v ~= "AC" and v ~= "**" then
        p.sel = i
        break
      end
    end
  end
end

-- Run the tests `which` (default: all) with the program as it was last compiled
local function run_tests(which, keep_log)
  if not need_problem() then return end
  local p = P
  kill(true)
  if not keep_log then ui.clear_log() end
  if not vim.uv.fs_stat(p.exe) then
    return log("error", "Runner", "Failed to start running. Please compile first (Space r compiles and runs).")
  end
  if p.tick ~= api.nvim_buf_get_changedtick(p.src) then
    log("warn", "Runner", "The code has changed since it was compiled (Space r compiles and runs)")
  end
  tests.write_all(p)
  local list = {}
  if not which then
    which = {}
    for i = 1, #p.tests do which[i] = i end
  end
  for _, i in ipairs(which) do
    p.tests[i].res = nil
    if tests.text(p.tests[i].inbuf) ~= "" then list[#list + 1] = i end
  end
  if #list == 0 then
    render()
    return log("warn", "Runner", "All inputs are empty, nothing to run")
  end
  local my, pending = batch, #list
  for _, i in ipairs(list) do
    local input, ans = tests.text(p.tests[i].inbuf), tests.text(p.tests[i].ansbuf)
    local obj, err = judge.run(p.exe, p.dir, input, p.tl, p.mem, function(r)
      if my ~= batch then return end -- killed
      running[i] = nil
      judge_one(p, i, r, input, ans, function()
        pending = pending - 1
        if pending == 0 then summary(p, list) end
        if p == P then render() end
      end)
    end, function(out, ms)
      if my ~= batch or not running[i] then return end
      p.tests[i].res = { out = out, ms = ms, verdict = "TLE" }
      log("warn", ("Runner[%d]"):format(i), ("Time limit reached, running on until %d s for its output"):format(judge.tle_run / 1000))
      if p == P then render() end
    end)
    if obj then
      running[i] = obj
    else
      pending = pending - 1
      log("error", ("Runner[%d]"):format(i), "Failed to start: " .. tostring(err))
    end
  end
  render()
end

-- Save, compile; then after() if it compiled
function M.compile(after)
  if not need_problem() then return end
  local p = P
  kill(true)
  ui.clear_log()
  if api.nvim_buf_is_loaded(p.src) then api.nvim_buf_call(p.src, function() vim.cmd("silent update") end) end
  local tick = api.nvim_buf_get_changedtick(p.src)
  judge.compile(p.path, p.exe, log, function(ok, msgs)
    -- compiler errors/warnings also go to the quickfix list: ]q / [q jump through them
    vim.fn.setqflist({}, "r", { title = "CP: compiler", lines = vim.split(msgs, "\n"), efm = vim.o.errorformat })
    if ok then p.tick = tick end
    if ok and after and p == P then after() end
  end)
end

function M.compile_run() M.compile(function() run_tests(nil, true) end) end
function M.run() run_tests() end
function M.run_this() if need_problem() then run_tests({ P.sel }) end end
function M.kill() kill(false) end

-- CP Editor's "Detached Run": the program in a terminal, you type the input
-- (interactive problems, or just trying things). Compiles first if needed.
function M.terminal()
  if not need_problem() then return end
  local p = P
  local function open()
    local buf = api.nvim_create_buf(false, true)
    local w, h = math.floor(vim.o.columns * 0.6), math.floor(vim.o.lines * 0.6)
    local win = api.nvim_open_win(buf, true, {
      relative = "editor", width = w, height = h,
      row = math.floor((vim.o.lines - h) / 2), col = math.floor((vim.o.columns - w) / 2),
      border = "rounded", title = " " .. vim.fn.fnamemodify(p.path, ":t") .. ": type the input, Ctrl+D ends it ",
      title_pos = "center",
    })
    local sh = "(" .. judge.limits(p.mem) .. 'exec "$0"); code=$?; '
      .. 'printf "\\n[Program finished with exit code %d. Press Enter to close]" "$code"; read -r _'
    local job = vim.fn.jobstart({ "sh", "-c", sh, p.exe }, { term = true, cwd = p.dir })
    -- closing the window (:q) ends the program too, or it would run on unseen
    api.nvim_create_autocmd("WinClosed", {
      pattern = tostring(win),
      once = true,
      callback = function() vim.fn.jobstop(job) end,
    })
    api.nvim_create_autocmd("TermClose", {
      buffer = buf,
      once = true,
      callback = vim.schedule_wrap(function()
        if api.nvim_win_is_valid(win) then api.nvim_win_close(win, true) end
        pcall(api.nvim_buf_delete, buf, { force = true })
      end),
    })
    vim.cmd("startinsert")
  end
  if not vim.uv.fs_stat(p.exe) or p.tick ~= api.nvim_buf_get_changedtick(p.src) or vim.bo[p.src].modified then
    M.compile(open)
  else
    open()
  end
end

---------------------------------------------------------------------------
-- Test cases
---------------------------------------------------------------------------

function M.select(i)
  if not need_problem() then return end
  P.sel = (i - 1) % #P.tests + 1
  render()
end

function M.next() if P then M.select(P.sel + 1) end end
function M.prev() if P then M.select(P.sel - 1) end end

function M.add()
  if not need_problem() then return end
  P.sel = tests.add(P)
  render()
  if ui.is_open() then api.nvim_set_current_win(ui.win.inp) end
end

function M.delete()
  if not need_problem() then return end
  local i = P.sel
  if vim.fn.confirm(("Delete test case #%d?"):format(i), "&Yes\n&No", 2) ~= 1 then return end
  kill(false) -- running tests would report to the old numbers
  local results = {}
  for j, t in ipairs(P.tests) do
    if j ~= i then results[#results + 1] = t.res end
  end
  ui.detach()
  tests.delete(P, i)
  for j, t in ipairs(P.tests) do t.res = results[j] end
  P.sel = math.min(i, #P.tests)
  render()
end

-- Output → Expected (when you trust this output, e.g. from a brute force)
function M.output_to_expected()
  if not need_problem() then return end
  local t = P.tests[P.sel]
  if not (t.res and t.res.out ~= "") then return vim.notify("CP mode: this test has no output yet") end
  api.nvim_buf_set_lines(t.ansbuf, 0, -1, false, vim.split((t.res.out:gsub("\r?\n$", "")), "\r?\n"))
  tests.write(t.ansbuf)
  render()
end

function M.diff() ui.toggle_diff() end
function M.clear() ui.clear_log() end

function M.time_limit(ms)
  if not need_problem() then return end
  if not ms then
    return vim.ui.input({ prompt = "Time limit in ms: ", default = tostring(P.tl) }, function(v)
      if v then M.time_limit(tonumber(v)) end
    end)
  end
  ms = tonumber(ms)
  if not ms or ms < 1 then return vim.notify("CP mode: the time limit is a number of milliseconds", vim.log.levels.WARN) end
  P.tl = math.floor(ms)
  save_settings()
  render()
end

function M.checker(kind, path)
  if not need_problem() then return end
  if not kind then
    return vim.ui.select(judge.checkers, {
      prompt = "How to compare the output with Expected:",
      format_item = function(c) return c[2] end,
    }, function(c) if c then M.checker(c[1]) end end)
  end
  if kind == "custom" and not path then
    return vim.ui.input({
      prompt = "Checker (.cpp with testlib.h next to it, or a program): ",
      default = P.custom or (P.dir .. "/checker.cpp"),
      completion = "file",
    }, function(v) if v and v ~= "" then M.checker("custom", vim.fn.fnamemodify(vim.fn.expand(v), ":p")) end end)
  end
  if judge.checker_name(kind) == kind then return vim.notify("CP mode: unknown checker " .. kind, vim.log.levels.WARN) end
  P.checker = kind
  if path then P.custom = path end
  save_settings()
  render()
end

---------------------------------------------------------------------------
-- Problems from Competitive Companion
---------------------------------------------------------------------------

-- Text → a safe file/folder name: letters, digits, "-", the rest "_"
local function clean(s, max)
  return (tostring(s or ""):gsub("[^%w%-]+", "_"):gsub("^_+", ""):gsub("_+$", ""):sub(1, max or 60))
end

-- Where a problem goes (CP Editor's "default paths for problem URLs", as fixed rules):
--   "B. Two Sums" (codeforces.com/contest/2063/problem/B) from
--   "Codeforces - Codeforces Round 1000 (Div. 2)"
--      → ~/cp/Codeforces/Codeforces_Round_1000_Div_2/2063B.cpp
--   "A - Welcome" from "AtCoder - AtCoder Beginner Contest 390"
--      → ~/cp/AtCoder/AtCoder_Beginner_Contest_390/A.cpp
--   no letter ("Weird Algorithm", CSES) → Weird_Algorithm.cpp
--   Codeforces: contest number + letter, whichever page it came from
--      (codeforces.com/contest/2285/problem/C or /problemset/problem/2285/C) → 2285C.cpp

-- Which problem a URL is: the two Codeforces pages of one problem match
local function problem_key(url)
  url = tostring(url or "")
  for _, pat in ipairs({ "codeforces%.com/contest/(%d+)/problem/(%w+)",
                         "codeforces%.com/problemset/problem/(%d+)/(%w+)",
                         "codeforces%.com/gym/(%d+)/problem/(%w+)" }) do
    local id, letter = url:match(pat)
    if id then return "codeforces:" .. id .. letter:upper() end
  end
  -- keep the query: on some sites it's what names the problem (USACO ?cpid=963,
  -- Timus ?num=1000). Only the page's language and tab don't matter.
  local page, query = url:gsub("#.*$", ""):match("^([^?]*)%??(.*)$")
  local keep = {}
  for part in query:gmatch("[^&]+") do
    if not (part:match("^lang=") or part:match("^locale=") or part:match("^tab=")) then keep[#keep + 1] = part end
  end
  page = page:gsub("/+$", "")
  return #keep > 0 and page .. "?" .. table.concat(keep, "&") or page
end

local function problem_place(p)
  local site, contest = tostring(p.group or ""):match("^(.-)%s+%-%s+(.+)$")
  if not site then site = p.group end
  local dir = M.root .. "/" .. (clean(site) ~= "" and clean(site) or "misc")
  if contest and clean(contest) ~= "" then dir = dir .. "/" .. clean(contest) end
  local key = problem_key(p.url)
  -- this problem already has a file here (also one named the old way, "B.cpp")
  if key ~= "" then
    for file, s in pairs(tests.all_settings()) do
      if vim.fs.dirname(file) == dir and s.url and problem_key(s.url) == key and vim.uv.fs_stat(file) then
        return dir, vim.fn.fnamemodify(file, ":t:r"), file
      end
    end
  end
  local name = tostring(p.name or "")
  local base = name:match("^(%w+)%.%s") or name:match("^(%w+)%s+%-%s")
  if not base or #base > 3 then base = clean(name, 40) end
  if base == "" then base = "problem" end
  -- Codeforces: always contest number + letter (2285C), from the contest
  -- page, the problemset or the gym alike
  local cf = key:match("^codeforces:(.+)$")
  if cf then base = cf end
  -- a different problem already has this name: B-2, B-3, ...
  local path, stem, n = dir .. "/" .. base .. ".cpp", base, 1
  while vim.uv.fs_stat(path) do
    local old = tests.settings(path).url
    if not old or problem_key(old) == key then break end
    n = n + 1
    base = ("%s-%d"):format(stem, n)
    path = dir .. "/" .. base .. ".cpp"
  end
  return dir, base, path
end

local function on_problem(p)
  if type(p.tests) ~= "table" then return end
  local dir, base, path = problem_place(p)
  vim.fn.mkdir(dir, "p")
  -- Already open here (maybe with unsaved code, or never saved): use it as it is
  local open = tests.find_buf(path)
  if open and not api.nvim_buf_is_loaded(open) then open = nil end
  if not open and not vim.uv.fs_stat(path) then
    local f = io.open(path, "w")
    if not f then return log("error", "Competitive Companion", "Can't create " .. path) end
    f:write(table.concat(template() or { "" }, "\n") .. "\n")
    f:close()
  end
  if P then tests.write_all(P) end -- test data typed a moment ago counts as existing tests
  local had = #tests.indices(dir, base) > 0
  if not had then tests.write_files(dir, base, p.tests) end
  local s = tests.settings(path)
  s.tl = tonumber(p.timeLimit) or s.tl
  s.mem = tonumber(p.memoryLimit) or s.mem
  s.name, s.url = p.name, p.url
  tests.save_settings(path, s)
  local win = code_window()
  if win then
    api.nvim_set_current_win(win)
    if open then api.nvim_win_set_buf(win, open) else vim.cmd.edit(vim.fn.fnameescape(path)) end -- BufEnter shows it in the panel
    bind(api.nvim_get_current_buf(), true)
    if open and not vim.uv.fs_stat(path) then vim.cmd("silent write") end
  end
  log("info", "Competitive Companion", ("%s: %d test cases, time limit %s ms → %s%s"):format(
    tostring(p.name), #p.tests, tostring(s.tl or judge.default_tl), vim.fn.fnamemodify(path, ":~"),
    had and " (it already had test files: kept them)" or ""))
  if p.interactive then log("warn", "Competitive Companion", "Interactive problem: test it with Space p e (run in a terminal)") end
end

-- CP Editor's "New File": asks for a name (folder of the current problem, or
-- ~/cp), opens it in the code window; an empty file gets the template.
function M.new_file()
  local start = vim.fn.fnamemodify((P and P.dir or M.root), ":~") .. "/"
  vim.ui.input({ prompt = "New C++ file: ", default = start, completion = "file" }, function(name)
    if not name or name == "" or name:match("/$") then return end
    name = vim.fn.fnamemodify(vim.fn.expand(name), ":p")
    if not SOURCE[vim.fn.fnamemodify(name, ":e")] then name = name .. ".cpp" end
    vim.fn.mkdir(vim.fs.dirname(name), "p")
    local win = code_window()
    if win then api.nvim_set_current_win(win) end
    vim.cmd.edit(vim.fn.fnameescape(name)) -- BufEnter shows it in the panel
  end)
end

---------------------------------------------------------------------------
-- On / off
---------------------------------------------------------------------------

local KEYS = {
  { "<leader>pn", M.new_file, "New C++ file" },
  { "<leader>r", M.compile_run, "CP: compile and run all tests" },
  { "<leader>pb", function() M.compile() end, "Compile only" },
  { "<leader>pr", M.run, "Run all tests (no compile)" },
  { "<leader>pt", M.run_this, "Run this test only" },
  { "<leader>pk", M.kill, "Kill the running program" },
  { "<leader>pa", M.add, "Add a test case" },
  { "<leader>px", M.delete, "Delete this test case" },
  { "<leader>pd", M.diff, "Diff: output vs expected" },
  { "<leader>py", M.output_to_expected, "Copy output to expected" },
  { "<leader>pe", M.terminal, "Run in a terminal (type the input)" },
  { "<leader>pl", function() M.time_limit() end, "Time limit" },
  { "<leader>pj", function() M.checker() end, "Checker (how answers are compared)" },
  { "<leader>pm", M.clear, "Clear messages" },
  { "]t", M.next, "Next test case" },
  { "[t", M.prev, "Previous test case" },
}
local saved = {} -- mappings CP mode replaced (]t / [t: tag jumps), put back when off

function M.enable()
  if M.on then return end
  local buf = api.nvim_get_current_buf()
  M.on = true
  srcwin = api.nvim_get_current_win()
  ui.highlights()
  ui.open(function(what) if what == "add" then M.add() else M.select(what) end end,
    function(id) ({ M.compile_run, M.run, function() M.compile() end })[id]() end)
  for _, k in ipairs(KEYS) do
    local old = vim.fn.maparg(k[1], "n", false, true)
    if next(old) ~= nil then saved[k[1]] = old end
    vim.keymap.set("n", k[1], k[2], { desc = k[3], silent = true })
  end

  local au = function(ev, cb) api.nvim_create_autocmd(ev, { group = group, callback = cb }) end
  -- the panel follows the C++ file you're in
  au("BufEnter", function(ev)
    local win = api.nvim_get_current_win()
    if ui.is_panel_win(win) or api.nvim_win_get_config(win).relative ~= "" or not is_source(ev.buf) then return end
    srcwin = win
    bind(ev.buf)
  end)
  -- :saveas / :file: the same code under a new name is another problem
  au("BufFilePost", function(ev)
    if P and P.src == ev.buf and is_source(ev.buf) then bind(ev.buf) end
  end)
  -- closing a panel window, or the last code window, turns CP mode off
  au("WinClosed", function(ev)
    local w = tonumber(ev.match)
    if ui.is_panel_win(w) then
      vim.schedule(M.off)
    elseif w == srcwin then
      srcwin = nil
      vim.schedule(function()
        srcwin = code_window()
        if M.on and not srcwin then M.off() end
      end)
    end
  end)
  -- :q in the last code window quits Neovim instead of leaving the panel alone
  au("QuitPre", function()
    local cur = api.nvim_get_current_win()
    if ui.is_panel_win(cur) then return end
    for _, w in ipairs(api.nvim_tabpage_list_wins(0)) do
      if w ~= cur and not ui.is_panel_win(w) and api.nvim_win_get_config(w).relative == "" then return end
    end
    M.off()
  end)
  au("VimResized", ui.resize)
  au("ColorScheme", ui.highlights)
  au("VimLeavePre", function()
    if P then tests.write_all(P) end
    kill(true) -- nothing may keep running once Neovim is gone
  end)

  -- the C++ file you're in, or an empty panel that waits for one
  if is_source(buf) then bind(buf, true) else render() end
  companion.start(on_problem, log)
  log("info", "CP mode", "Space r = compile and run · Space p = everything else · Space c p = off")
  if not P then
    log("info", "CP mode", ("No C++ file yet: click + in Competitive Companion on a problem page (saved under %s), "
      .. "Space p n for a new file, or open one"):format(vim.fn.fnamemodify(M.root, ":~")))
  end
end

function M.off()
  if not M.on then return end
  M.on = false
  if P then tests.write_all(P) end
  kill(true)
  companion.stop()
  api.nvim_clear_autocmds({ group = group })
  ui.close()
  for _, k in ipairs(KEYS) do
    pcall(vim.keymap.del, "n", k[1])
    if saved[k[1]] then vim.fn.mapset("n", false, saved[k[1]]) end
  end
  saved = {}
  P, srcwin = nil, nil
end

function M.toggle()
  if M.on then M.off() else M.enable() end
end

---------------------------------------------------------------------------
-- :CP command (the same actions as the keys)
---------------------------------------------------------------------------

local COMMANDS = {
  toggle = M.toggle, on = M.enable, off = M.off, new = M.new_file,
  run = M.compile_run, compile = function() M.compile() end, runonly = M.run, test = M.run_this, kill = M.kill,
  add = M.add, delete = M.delete, diff = M.diff, expected = M.output_to_expected, term = M.terminal,
  next = M.next, prev = M.prev, clear = M.clear,
  tl = function(ms) M.time_limit(ms) end,
  checker = function(kind, path) M.checker(kind, path and vim.fn.fnamemodify(path, ":p")) end,
}

function M.command(args)
  local name = args[1] or "toggle"
  local f = COMMANDS[name]
  if not f then return vim.notify("CP: unknown command " .. name, vim.log.levels.WARN) end
  if not M.on and name ~= "toggle" and name ~= "on" then
    return vim.notify("CP mode is off (Space c p or :CP turns it on)", vim.log.levels.WARN)
  end
  f(unpack(args, 2))
end

function M.complete(arg, line)
  local words = vim.split(line, "%s+", { trimempty = true })
  if #words >= 2 and words[2] == "checker" and (#words > 2 or line:match("%s$")) then
    return vim.tbl_map(function(c) return c[1] end, judge.checkers)
  end
  local names = vim.tbl_keys(COMMANDS)
  table.sort(names)
  return vim.tbl_filter(function(n) return n:find(arg, 1, true) == 1 end, names)
end

return M
