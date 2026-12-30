-- CP mode, the judge: compile, run a test, compare answers. Rules follow CP
-- Editor (cpeditor.org; read from its source, commit 2a89e75):
--   * the code is saved before compiling; the program goes to a cache folder,
--     not next to the code (CP Editor: ${tmpdir}/${basename})
--   * every non-empty test runs at the same time; empty inputs are skipped
--   * a program still running at the time limit: TLE
--   * a non-zero exit code (crash, failed assert, `return 1`): RE
--   * more than 500000 characters of output: killed (output limit)
--   * exit code 0: the output is checked against Expected (only if both
--     are non-empty, otherwise the verdict stays **): AC or WA
--   * default checker: "ignore trailing spaces"; testlib-style ones below
-- Three things differ on purpose: after a TLE the program may go on until 10 s
-- (M.tle_run) so its output can be seen, programs get an unlimited stack (deep
-- recursion that passes on Codeforces doesn't crash here), and the time limit
-- from Competitive Companion is used (CP Editor keeps 5000 ms unless told).
local M = {}

-- Compiler. CP Editor's default is `c++ -Wall`; this adds what judges use
-- (Codeforces/AtCoder: GNU C++20, -O2) and defines LOCAL, so code inside
-- `#ifdef LOCAL ... #endif` (debug prints) runs here but not on the judge.
-- _GLIBCXX_ASSERTIONS: a[i] past the end of a vector, string, array or deque
-- (also back() / pop_back() on an empty one) stops the program (RE) instead of
-- passing unnoticed. Not for plain arrays (int a[5]).
-- The file, `-o <program>` and `-I <its folder>` are added like CP Editor does.
M.compiler = { "g++", "-std=gnu++20", "-O2", "-Wall", "-DLOCAL", "-D_GLIBCXX_ASSERTIONS" }
M.default_tl = 5000      -- ms, CP Editor's default time limit
M.tle_run = 10000        -- ms, after a TLE the program is stopped at this time
M.output_limit = 500000  -- characters, CP Editor's "Output Length Limit"
M.checker_tl = 30000     -- ms, a custom checker still running then is stopped

-- Compiled into each program: prints what is still in the output buffers when
-- the program is stopped (SIGTERM)
local flush = vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)) .. "/flush.cpp"

-- Compilers run as their own process group: g++ starts cc1plus, as, ld, and
-- stopping only g++ would leave those running. SIGTERM lets g++ remove its
-- temporary files.
local function stop_compiler(obj) pcall(vim.uv.kill, -obj.pid, 15) end

-- Is exe the program compiled from src as it is on disk now? A small file next
-- to the program says which version of src (time, size) it was made from, and
-- with which compiler flags.
local function version(src)
  local s = vim.uv.fs_stat(src)
  return s and ("%d.%09d %d %s"):format(s.mtime.sec, s.mtime.nsec, s.size, table.concat(M.compiler, " ") .. " " .. flush)
end
local function set_version(exe, v)
  if not v then return os.remove(exe .. ".src") end
  local f = io.open(exe .. ".src", "w")
  if f then
    f:write(v)
    f:close()
  end
end
function M.up_to_date(exe, src)
  if not vim.uv.fs_stat(exe) then return false end
  local f = io.open(exe .. ".src", "r")
  if not f then return false end
  local v = f:read("*a")
  f:close()
  return v == version(src)
end

-- Where the compiled program goes: ~/.cache/nvim/cp/<hash of the path>/A
function M.exe_path(src)
  return ("%s/cp/%s/%s"):format(vim.fn.stdpath("cache"), vim.fn.sha256(src):sub(1, 12), vim.fn.fnamemodify(src, ":t:r"))
end

local compiling -- the running compiler, if any

function M.kill_compile(log)
  if not compiling then return end
  local obj = compiling
  compiling = nil
  stop_compiler(obj)
  if log then log("error", "Compiler", "Compilation is killed") end
end

-- Compile src into exe; done(ok, compiler_messages)
function M.compile(src, exe, log, done)
  M.kill_compile()
  local dir = vim.fs.dirname(src)
  vim.fn.mkdir(vim.fs.dirname(exe), "p")
  local cmd = vim.list_extend(vim.deepcopy(M.compiler), { "-fdiagnostics-color=never", src, flush, "-o", exe, "-I", dir })
  log("info", "Compiler", "Compilation has started")
  local compiled = version(src) -- (src may be saved again while this runs)
  set_version(exe, nil)
  local obj
  local ok, err = pcall(function()
    obj = vim.system(cmd, { text = true, cwd = dir, detach = true }, vim.schedule_wrap(function(r)
      if compiling ~= obj then return end -- killed or replaced
      compiling = nil
      local msgs = r.stderr or ""
      if r.code == 0 and r.signal == 0 then
        set_version(exe, compiled)
        log("info", "Compiler", "Compilation has finished")
        if msgs ~= "" then log("warn", "Compile Warnings", msgs) end
        done(true, msgs)
      else
        log("error", "Compiler", "Error occurred while compiling")
        log("error", "Compile Errors", msgs)
        done(false, msgs)
      end
    end))
  end)
  if not ok then
    log("error", "Compiler", "Failed to start compilation: " .. tostring(err))
    return done(false, "")
  end
  compiling = obj
end

-- Limits set before a program starts (shell code). Memory: the problem's own
-- limit (mem, in MB; 1 GB if unknown) plus 256 MB. The stack may use all of
-- that, up to 1 GB: deep recursion works, endless recursion crashes at once
-- instead of filling the laptop's RAM.
M.default_mem = 1024
function M.limits(mem)
  local mb = (mem or M.default_mem) + 256
  local stack = ('ulimit -s %d 2>/dev/null || ulimit -s "$(ulimit -Hs)" 2>/dev/null; '):format(math.min(mb, 1024) * 1024)
  -- the sanitizers reserve terabytes of address space, so no memory limit then
  if table.concat(M.compiler, " "):find("-fsanitize", 1, true) then return stack end
  return stack .. ("ulimit -v %d; "):format(mb * 1024)
end

-- Run exe on one input. on_done({ code, signal, ms, out, err, tle, ole }) runs
-- in the main loop. Still running at the time limit: on_tle(output so far, ms),
-- then it may go on until M.tle_run (on_done has tle = true, and stopped = true
-- if it didn't end by itself). Returns the process (for killing) or nil, error.
function M.run(exe, dir, input, tl, mem, on_done, on_tle)
  local out, outlen, err, errlen = {}, 0, {}, 0
  local tle, ole, stopped = false, false, false
  local stop_at = math.max(tl, M.tle_run)
  local obj
  local timer = vim.uv.new_timer()
  local t0 = vim.uv.hrtime()
  -- exec: the program replaces the shell, so killing obj kills the program.
  -- ulimit -t (seconds of CPU) stops it even if Neovim itself is gone.
  local sh = M.limits(mem) .. ('ulimit -t %d; exec "$0"'):format(math.ceil(stop_at / 1000) + 2)
  local ok, e = pcall(function()
    obj = vim.system({ "sh", "-c", sh, exe }, {
      cwd = dir,
      stdin = input,
      stdout = function(_, data)
        if not data or ole then return end
        outlen = outlen + #data
        if outlen > M.output_limit then
          ole = true
          pcall(obj.kill, obj, 9)
          return
        end
        out[#out + 1] = data
      end,
      stderr = function(_, data)
        if data and errlen < 20000 then
          err[#err + 1] = data
          errlen = errlen + #data
        end
      end,
    }, function(r)
      local ms = math.floor((vim.uv.hrtime() - t0) / 1e6)
      timer:stop()
      if not timer:is_closing() then timer:close() end
      vim.schedule(function()
        on_done({
          code = r.code, signal = r.signal, ms = ms, tle = tle, ole = ole, stopped = stopped,
          out = table.concat(out), err = table.concat(err),
        })
      end)
    end)
  end)
  if not ok then
    timer:close()
    return nil, e
  end
  -- SIGTERM first, so the program prints its buffers (flush.cpp); SIGKILL if
  -- it is still there half a second later
  local function stop()
    stopped = true
    pcall(obj.kill, obj, 15)
    timer:start(500, 0, function() pcall(obj.kill, obj, 9) end)
  end
  timer:start(tl, 0, function()
    tle = true
    if stop_at <= tl then return stop() end
    timer:start(stop_at - tl, 0, stop)
    if on_tle then
      local sofar = table.concat(out)
      vim.schedule(function() on_tle(sofar, tl) end)
    end
  end)
  return obj
end

-- Checkers: how the output is compared with Expected.
M.checkers = {
  { "trailing", "Ignore trailing spaces (CP Editor's default)" },
  { "strict", "Strict: exactly the same text (a newline at the very end is optional)" },
  { "wcmp", "Words: same words, spacing ignored (testlib wcmp)" },
  { "ncmp", "Integers: same numbers, spacing ignored (testlib ncmp)" },
  { "rcmp4", "Real numbers, error up to 1e-4 (testlib rcmp4)" },
  { "rcmp6", "Real numbers, error up to 1e-6 (testlib rcmp6)" },
  { "rcmp9", "Real numbers, error up to 1e-9 (testlib rcmp9)" },
  { "nyesno", "YES / NO answers, any case (testlib nyesno)" },
  { "custom", "Your own testlib checker (a .cpp file or a program)" },
}

function M.checker_name(id)
  for _, c in ipairs(M.checkers) do
    if c[1] == id then return c[2] end
  end
  return id
end

local function norm(s) return (s:gsub("\r\n", "\n"):gsub("\r", "\n")) end

local function words(s)
  local t = {}
  for w in s:gmatch("%S+") do t[#t + 1] = w end
  return t
end

-- CP Editor's default: lines compared one by one with trailing spaces
-- removed; blank lines at the end don't count.
local function trailing(out, ans)
  local function prep(s)
    local l = vim.split(norm(s), "\n", { plain = true })
    while #l > 0 and l[#l]:match("^%s*$") do l[#l] = nil end
    for i = 1, #l do l[i] = (l[i]:gsub("%s+$", "")) end
    return l
  end
  return vim.deep_equal(prep(out), prep(ans))
end

-- An integer in canonical form (nil if the word isn't one)
local function int(s)
  local sign, digits = s:match("^([+-]?)(%d+)$")
  if not digits then return nil end
  digits = digits:gsub("^0+", "")
  if digits == "" then return "0" end
  return (sign == "-" and "-" or "") .. digits
end

-- testlib's doubleCompare: absolute OR relative error within eps
local function close(e, r, eps)
  if e ~= e then return r ~= r end
  if e == math.huge or e == -math.huge then return e == r end
  if r ~= r or r == math.huge or r == -math.huge then return false end
  if math.abs(r - e) <= eps + 1e-15 then return true end
  local lo, hi = math.min(e * (1 - eps), e * (1 + eps)), math.max(e * (1 - eps), e * (1 + eps))
  return r + 1e-15 >= lo and r <= hi + 1e-15
end

local function pairwise(test)
  return function(out, ans)
    local x, y = words(out), words(ans)
    if #x ~= #y then return false end
    for i = 1, #x do
      if not test(x[i], y[i]) then return false end
    end
    return true
  end
end

local function real(eps)
  return pairwise(function(a, b)
    local p, q = tonumber(a), tonumber(b)
    return p ~= nil and q ~= nil and close(q, p, eps)
  end)
end

local builtin = {
  trailing = trailing,
  strict = function(out, ans) return (norm(out):gsub("\n$", "")) == (norm(ans):gsub("\n$", "")) end,
  wcmp = pairwise(function(a, b) return a == b end),
  ncmp = pairwise(function(a, b)
    local p = int(a)
    return p ~= nil and p == int(b)
  end),
  rcmp4 = real(1e-4),
  rcmp6 = real(1e-6),
  rcmp9 = real(1e-9),
  nyesno = pairwise(function(a, b)
    a, b = a:lower(), b:lower()
    return (a == "yes" or a == "no") and a == b
  end),
}

local function write_file(path, text)
  local f = assert(io.open(path, "w"))
  f:write(text)
  f:close()
end

local checking = {} -- custom checkers running now
local building = {} -- checker program -> its compile, and who waits for it

-- Stop custom checkers and their compiles; their callbacks are never called
function M.kill_checkers(log)
  local any = next(checking) ~= nil or next(building) ~= nil
  for obj in pairs(checking) do pcall(obj.kill, obj, 9) end
  for _, job in pairs(building) do
    stop_compiler(job.obj)
    os.remove(job.tmp)
  end
  checking, building = {}, {}
  if any and log then log("warn", "Checker", "The checker has been killed") end
end

-- Compile the checker once, however many tests are waiting for it. It is
-- written under another name first, so a half-written program is never run.
local function build(path, exe, log, done)
  if building[exe] then
    table.insert(building[exe].waiting, done)
    return
  end
  local job = { waiting = { done }, tmp = ("%s.tmp%d"):format(exe, vim.uv.os_getpid()) }
  local compiled = version(path)
  local function finish(ok, msg)
    building[exe] = nil
    if ok then ok, msg = vim.uv.fs_rename(job.tmp, exe) end
    if ok then set_version(exe, compiled) end
    if not ok then
      os.remove(job.tmp)
      log("error", "Checker", "The checker didn't compile:\n" .. tostring(msg))
    end
    for _, f in ipairs(job.waiting) do f(ok) end
  end
  vim.fn.mkdir(vim.fs.dirname(exe), "p")
  log("info", "Checker", "Compiling the checker")
  local cmd = vim.list_extend(vim.deepcopy(M.compiler), { "-fdiagnostics-color=never", path, "-o", job.tmp, "-I", vim.fs.dirname(path) })
  building[exe] = job
  local ok, obj = pcall(vim.system, cmd, { text = true, detach = true }, vim.schedule_wrap(function(r)
    if building[exe] ~= job then return end -- killed
    finish(r.code == 0 and r.signal == 0, r.stderr or "")
  end))
  if not ok then return finish(false, obj) end
  job.obj = obj
end

-- A custom testlib checker: `checker <input> <output> <answer>`, exit code 0 = AC.
-- A .cpp file is compiled once (again when it changes); it needs testlib.h
-- next to it (github.com/MikeMirzayanov/testlib).
local function custom(path, input, out, ans, log, cb)
  if not path or not vim.uv.fs_stat(path) then
    log("error", "Checker", "No checker file (Space p j to pick one)")
    return cb(nil)
  end
  local function run(exe)
    local tmp = vim.fn.tempname()
    write_file(tmp .. ".in", input)
    write_file(tmp .. ".out", out)
    write_file(tmp .. ".ans", ans)
    local obj
    local ok, err = pcall(function()
      obj = vim.system({ exe, tmp .. ".in", tmp .. ".out", tmp .. ".ans" }, { text = true, timeout = M.checker_tl },
        vim.schedule_wrap(function(r)
          for _, ext in ipairs({ ".in", ".out", ".ans" }) do os.remove(tmp .. ext) end
          if not checking[obj] then return end -- killed
          checking[obj] = nil
          local msg = vim.trim(r.stderr or "")
          if r.code == 124 then -- vim.system's exit code for a timeout
            log("error", "Checker", ("The checker ran longer than %d ms and was stopped"):format(M.checker_tl))
            return cb(nil)
          end
          if r.signal ~= 0 then -- a crash leaves the exit code at 0
            log("error", "Checker", ("The checker crashed (signal %d) %s"):format(r.signal, msg))
            return cb(nil)
          end
          if r.code == 0 then return cb("AC") end
          if r.code == 3 then -- testlib: the checker itself failed
            log("error", "Checker", "The checker failed: " .. msg)
            return cb(nil)
          end
          if msg ~= "" then log("warn", "Checker", msg) end
          cb("WA")
        end))
    end)
    if not ok then
      log("error", "Checker", "Failed to start the checker: " .. tostring(err))
      return cb(nil)
    end
    checking[obj] = true
  end
  if not path:match("%.cpp$") and not path:match("%.cc$") then return run(path) end
  local exe = M.exe_path(path) .. "-checker"
  if M.up_to_date(exe, path) then return run(exe) end
  build(path, exe, log, function(ok)
    if ok then run(exe) else cb(nil) end
  end)
end

-- cb(verdict): "AC", "WA", or nil if it couldn't be checked
function M.check(kind, custom_path, input, out, ans, log, cb)
  if kind == "custom" then return custom(custom_path, input, out, ans, log, cb) end
  local f = builtin[kind] or builtin.trailing
  cb(f(out, ans) and "AC" or "WA")
end

return M
