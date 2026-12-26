-- CP mode, test cases on disk + per-problem settings.
--
-- Test cases sit next to the code with CP Editor's file names:
--   A.cpp  →  A_1.in / A_1.ans,  A_2.in / A_2.ans, ...
-- (.in = the input, .ans = the expected output.) They're plain files: edit
-- them in the panel (saved as you type), in any editor, or commit them.
-- The numbering is kept without gaps: deleting #2 renames #3 to #2, and so on.
--
-- Settings per problem (time limit, checker, name/URL from Competitive
-- Companion) are kept out of the folder, in ~/.local/state/nvim/cp-problems.json.
local api = vim.api
local M = {}

function M.path(dir, base, k, ext) return ("%s/%s_%d.%s"):format(dir, base, k, ext) end

-- Test numbers that have an .in or .ans file, sorted
function M.indices(dir, base)
  local found, pat = {}, "^" .. vim.pesc(base) .. "_(%d+)%.(%a+)$"
  for name, kind in vim.fs.dir(dir) do
    local k, ext = name:match(pat)
    if k and (ext == "in" or ext == "ans") and kind ~= "directory" then found[tonumber(k)] = true end
  end
  local list = vim.tbl_keys(found)
  table.sort(list)
  return list
end

local function find_buf(path)
  for _, b in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_get_name(b) == path then return b end
  end
end
M.find_buf = find_buf

local function wipe(buf)
  if buf and api.nvim_buf_is_valid(buf) then pcall(api.nvim_buf_delete, buf, { force = true }) end
end

-- Save a test buffer if it changed. An empty new test isn't written (no empty files).
function M.write(buf)
  if not (buf and api.nvim_buf_is_loaded(buf)) or not vim.bo[buf].modified then return end
  local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
  if #lines == 1 and lines[1] == "" and not vim.uv.fs_stat(api.nvim_buf_get_name(buf)) then
    vim.bo[buf].modified = false
    return
  end
  api.nvim_buf_call(buf, function() vim.cmd("silent! noautocmd keepalt write!") end)
end

function M.write_all(P)
  for _, t in ipairs(P and P.tests or {}) do
    M.write(t.inbuf)
    M.write(t.ansbuf)
  end
end

-- The buffer of one test file, loaded and set up for typing test data
local hooked = {}
function M.buf(path)
  local buf = vim.fn.bufadd(path)
  vim.fn.bufload(buf)
  vim.bo[buf].buflisted = false   -- not in the buffer tabs
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].filetype = "cptest" -- no auto-closing brackets (plugins/autopairs.lua)
  vim.b[buf].completion = false   -- no completion popup: Enter must be a plain new line
  if not hooked[buf] then
    hooked[buf] = true
    api.nvim_create_autocmd({ "InsertLeave", "TextChanged", "BufLeave", "FocusLost" }, {
      buffer = buf,
      callback = function() M.write(buf) end,
    })
  end
  return buf
end

-- A test buffer's text, as given to the program ("" if it's only blank)
function M.text(buf)
  if not (buf and api.nvim_buf_is_valid(buf)) then return "" end
  local s = table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
  if s:match("^%s*$") then return "" end
  return s .. "\n"
end

-- Load the problem's tests (closing numbering gaps first). Always at least one.
function M.load(P)
  local ks = M.indices(P.dir, P.base)
  for i, k in ipairs(ks) do
    if k ~= i then
      for _, ext in ipairs({ "in", "ans" }) do
        local from, to = M.path(P.dir, P.base, k, ext), M.path(P.dir, P.base, i, ext)
        wipe(find_buf(from))
        wipe(find_buf(to))
        if vim.uv.fs_stat(from) then vim.uv.fs_rename(from, to) end
      end
    end
  end
  P.tests = {}
  for i = 1, #ks do
    P.tests[i] = { inbuf = M.buf(M.path(P.dir, P.base, i, "in")), ansbuf = M.buf(M.path(P.dir, P.base, i, "ans")) }
  end
  if #P.tests == 0 then M.add(P) end
end

function M.add(P)
  local i = #P.tests + 1
  P.tests[i] = { inbuf = M.buf(M.path(P.dir, P.base, i, "in")), ansbuf = M.buf(M.path(P.dir, P.base, i, "ans")) }
  return i
end

-- Delete test i (its two files) and renumber the ones after it.
-- The caller has taken the test buffers out of the panel windows first.
function M.delete(P, i)
  M.write_all(P)
  for _, t in ipairs(P.tests) do
    wipe(t.inbuf)
    wipe(t.ansbuf)
  end
  os.remove(M.path(P.dir, P.base, i, "in"))
  os.remove(M.path(P.dir, P.base, i, "ans"))
  M.load(P)
end

-- Test files from Competitive Companion: { { input = "...", output = "..." }, ... }
function M.write_files(dir, base, list)
  for k, t in ipairs(list) do
    for ext, text in pairs({ ["in"] = t.input, ans = t.output }) do
      local f = io.open(M.path(dir, base, k, ext), "w")
      if f then
        f:write(type(text) == "string" and text or "")
        f:close()
        -- the panel may already have this file open, still empty: show what was written
        local buf = find_buf(M.path(dir, base, k, ext))
        if buf and api.nvim_buf_is_loaded(buf) then
          api.nvim_buf_call(buf, function() vim.cmd("silent! noautocmd edit!") end)
        end
      end
    end
  end
end

-- Per-problem settings
local store = vim.fn.stdpath("state") .. "/cp-problems.json"

local function read_store()
  local f = io.open(store, "r")
  if not f then return {} end
  local ok, data = pcall(vim.json.decode, f:read("*a"))
  f:close()
  return (ok and type(data) == "table") and data or {}
end

function M.settings(path) return read_store()[path] or {} end

-- Every file's settings: { [path] = { tl, checker, name, url, ... } }
function M.all_settings() return read_store() end

function M.save_settings(path, s)
  local all = read_store()
  all[path] = s
  vim.fn.mkdir(vim.fs.dirname(store), "p")
  local f = io.open(store, "w")
  if f then
    f:write(vim.json.encode(all))
    f:close()
  end
end

return M
