-- CP mode, the judge: compile, run a test, compare answers. Rules follow CP
-- Editor (cpeditor.org; read from its source, commit 2a89e75):
--   * the code is saved before compiling; the program goes to a cache folder,
--     not next to the code (CP Editor: ${tmpdir}/${basename})
--   * every non-empty test runs at the same time; empty inputs are skipped
--   * a program still running at the time limit is killed: TLE
--   * a non-zero exit code (crash, failed assert, `return 1`): RE
--   * more than 500000 characters of output: killed (output limit)
--   * exit code 0: the output is checked against Expected (only if both
--     are non-empty, otherwise the verdict stays **): AC or WA
--   * default checker: "ignore trailing spaces"; testlib-style ones below
-- Two things differ on purpose: programs get an unlimited stack (deep
-- recursion that passes on Codeforces doesn't crash here), and the time limit
-- from Competitive Companion is used (CP Editor keeps 5000 ms unless told).
local M = {}

-- Compiler. CP Editor's default is `c++ -Wall`; this adds what judges use
-- (Codeforces/AtCoder: GNU C++20, -O2) and defines LOCAL, so code inside
-- `#ifdef LOCAL ... #endif` (debug prints) runs here but not on the judge.
-- The file, `-o <program>` and `-I <its folder>` are added like CP Editor does.
M.compiler = { "g++", "-std=gnu++20", "-O2", "-Wall", "-DLOCAL" }
M.default_tl = 5000      -- ms, CP Editor's default time limit
M.output_limit = 500000  -- characters, CP Editor's "Output Length Limit"

-- Where the compiled program goes: ~/.cache/nvim/cp/<hash of the path>/A
function M.exe_path(src)
  return ("%s/cp/%s/%s"):format(vim.fn.stdpath("cache"), vim.fn.sha256(src):sub(1, 12), vim.fn.fnamemodify(src, ":t:r"))
end

local compiling -- the running compiler, if any

function M.kill_compile(log)
  if not compiling then return end
  local obj = compiling
  compiling = nil
  pcall(obj.kill, obj, 9)
  if log then log("error", "Compiler", "Compilation is killed") end
end

-- Compile src into exe; done(ok, compiler_messages)
function M.compile(src, exe, log, done)
  M.kill_compile()
  local dir = vim.fs.dirname(src)
  vim.fn.mkdir(vim.fs.dirname(exe), "p")
  local cmd = vim.list_extend(vim.deepcopy(M.compiler), { "-fdiagnostics-color=never", src, "-o", exe, "-I", dir })
  log("info", "Compiler", "Compilation has started")
  local obj
  local ok, err = pcall(function()
    obj = vim.system(cmd, { text = true, cwd = dir }, vim.schedule_wrap(function(r)
      if compiling ~= obj then return end -- killed or replaced
      compiling = nil
      local msgs = r.stderr or ""
      if r.code == 0 then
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

-- Raise the stack limit, then become the program (exec: same process, so
-- killing it kills the program)
M.SH_RUN = 'ulimit -s unlimited 2>/dev/null || ulimit -s "$(ulimit -Hs)" 2>/dev/null; exec "$0"'

-- Run exe on one input. on_done({ code, signal, ms, out, err, tle, ole }) runs
-- in the main loop. Returns the process (for killing) or nil, error.
function M.run(exe, dir, input, tl, on_done)
  local out, outlen, err, errlen = {}, 0, {}, 0
  local tle, ole = false, false
  local obj
  local timer = vim.uv.new_timer()
  local t0 = vim.uv.hrtime()
  local ok, e = pcall(function()
    obj = vim.system({ "sh", "-c", M.SH_RUN, exe }, {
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
          code = r.code, signal = r.signal, ms = ms, tle = tle, ole = ole,
          out = table.concat(out), err = table.concat(err),
        })
      end)
    end)
  end)
  if not ok then
    timer:close()
    return nil, e
  end
  timer:start(tl, 0, function()
    tle = true
    pcall(obj.kill, obj, 9)
  end)
  return obj
end

-- Checkers: how the output is compared with Expected.
M.checkers = {
  { "trailing", "Ignore trailing spaces (CP Editor's default)" },
  { "strict", "Strict: exactly the same text" },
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
  strict = function(out, ans) return norm(out) == norm(ans) end,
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
    local ok, err = pcall(vim.system, { exe, tmp .. ".in", tmp .. ".out", tmp .. ".ans" }, { text = true },
      vim.schedule_wrap(function(r)
        for _, ext in ipairs({ ".in", ".out", ".ans" }) do os.remove(tmp .. ext) end
        local msg = vim.trim(r.stderr or "")
        if r.code == 0 then return cb("AC") end
        if r.code == 3 then -- testlib: the checker itself failed
          log("error", "Checker", "The checker failed: " .. msg)
          return cb(nil)
        end
        if msg ~= "" then log("warn", "Checker", msg) end
        cb("WA")
      end))
    if not ok then
      log("error", "Checker", "Failed to start the checker: " .. tostring(err))
      cb(nil)
    end
  end
  if not path:match("%.cpp$") and not path:match("%.cc$") then return run(path) end
  local exe = M.exe_path(path) .. "-checker"
  local src, bin = vim.uv.fs_stat(path), vim.uv.fs_stat(exe)
  if bin and bin.mtime.sec >= src.mtime.sec then return run(exe) end
  vim.fn.mkdir(vim.fs.dirname(exe), "p")
  log("info", "Checker", "Compiling the checker")
  local cmd = vim.list_extend(vim.deepcopy(M.compiler), { "-fdiagnostics-color=never", path, "-o", exe, "-I", vim.fs.dirname(path) })
  vim.system(cmd, { text = true }, vim.schedule_wrap(function(r)
    if r.code ~= 0 then
      log("error", "Checker", "The checker didn't compile:\n" .. (r.stderr or ""))
      return cb(nil)
    end
    run(exe)
  end))
end

-- cb(verdict): "AC", "WA", or nil if it couldn't be checked
function M.check(kind, custom_path, input, out, ans, log, cb)
  if kind == "custom" then return custom(custom_path, input, out, ans, log, cb) end
  local f = builtin[kind] or builtin.trailing
  cb(f(out, ans) and "AC" or "WA")
end

return M
