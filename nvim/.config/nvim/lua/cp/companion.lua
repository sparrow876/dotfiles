-- CP mode: receive problems from Competitive Companion, a browser extension
-- (Firefox/Zen: addons.mozilla.org → "Competitive Companion"). Its green "+"
-- button on a problem page (Codeforces, AtCoder, CodeChef, CSES, ...) sends the
-- problem with its sample tests to a few local ports; 10045 is CP Editor's,
-- so the extension works without any setup.
--
-- Listens only on 127.0.0.1 (this laptop, nothing from the network, no
-- firewall rule needed) and only while CP mode is on.
local M = {}
M.port = 10045

local server

local function respond(client)
  client:write("HTTP/1.1 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", function()
    if not client:is_closing() then client:close() end
  end)
end

-- on_problem(table) runs in the main loop with the decoded JSON:
-- { name, group, url, timeLimit, memoryLimit, interactive, tests = { { input, output }, ... } }
function M.start(on_problem, log)
  if server then return end
  local tcp = vim.uv.new_tcp()
  local ok = tcp:bind("127.0.0.1", M.port)
  local listening = ok and tcp:listen(16, function(err)
    if err then return end
    local client = vim.uv.new_tcp()
    tcp:accept(client)
    local chunks, size = {}, 0
    client:read_start(function(rerr, data)
      if rerr or not data then
        if not client:is_closing() then client:close() end
        return
      end
      chunks[#chunks + 1] = data
      size = size + #data
      if size > 16 * 1024 * 1024 then -- far more than any problem; drop it
        client:read_stop()
        client:close()
        return
      end
      local raw = table.concat(chunks)
      local head_end = raw:find("\r\n\r\n", 1, true)
      if not head_end then return end
      local len = tonumber(raw:sub(1, head_end):lower():match("content%-length:%s*(%d+)")) or 0
      if #raw - (head_end + 3) < len then return end
      client:read_stop()
      local body = raw:sub(head_end + 4, head_end + 3 + len)
      respond(client)
      vim.schedule(function()
        local okj, problem = pcall(vim.json.decode, body, { luanil = { object = true, array = true } })
        if okj and type(problem) == "table" then on_problem(problem) end
      end)
    end)
  end)
  if not listening then
    -- (libuv reports "port in use" at listen, not at bind)
    if not tcp:is_closing() then tcp:close() end
    log("warn", "Competitive Companion",
      ("Port %d is busy (is CP Editor or another CP tool open?): problems from the browser won't arrive"):format(M.port))
    return
  end
  server = tcp
end

function M.stop()
  if server and not server:is_closing() then server:close() end
  server = nil
end

return M
