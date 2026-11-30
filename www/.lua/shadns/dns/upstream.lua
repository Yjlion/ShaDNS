-- Upstream forwarding: UDP (TCP fallback on truncation) or DoH.
-- Blocking calls; must run in an LSP/thread-pool context.
--
-- upstream spec: { kind = "udp"|"tcp"|"doh", servers = { "1.1.1.1", "9.9.9.9:53" }
--                  | { "https://dns.quad9.net/dns-query" }, timeout_ms = 2000 }
local wire = require "shadns.dns.wire"

local M = {}

M.DEFAULT = { kind = "udp", servers = { "1.1.1.1", "9.9.9.9" }, timeout_ms = 2000 }

local function hostport(s, default)
   local h, p = s:match("^%[(.+)%]:(%d+)$")
   if h then return h, tonumber(p) end
   h, p = s:match("^([^:]+):(%d+)$")
   if h then return h, tonumber(p) end
   return s, default
end

local function read_exact(sock, n, timeout)
   local buf = {}
   local got = 0
   while got < n do
      local chunk, err = sock:read(timeout)
      if not chunk then return nil, err or "closed" end
      buf[#buf + 1] = chunk
      got = got + #chunk
   end
   local s = table.concat(buf)
   return s:sub(1, n), s:sub(n + 1)
end

local function via_tcp(server, query, timeout)
   local host, port = hostport(server, 53)
   local sock, err = ba.socket.connect(host, port, { timeout = timeout })
   if not sock then return nil, err end
   sock:write(string.pack(">s2", query))
   local head, rest = read_exact(sock, 2, timeout)
   if not head then sock:close() return nil, rest end
   local len = string.unpack(">I2", head)
   local body = rest or ""
   if #body < len then
      local more, err2 = read_exact(sock, len - #body, timeout)
      if not more then sock:close() return nil, err2 end
      body = body .. more
   end
   sock:close()
   return body:sub(1, len)
end

local function via_udp(server, query, timeout, id)
   local host, port = hostport(server, 53)
   local sock, err = ba.socket.udpcon(host, port)
   if not sock then return nil, err end
   local ok, werr = sock:write(query)
   if not ok then sock:close() return nil, werr end
   local deadline = (ba.clock and ba.clock() or os.time() * 1000) + timeout
   while true do
      local remaining = deadline - (ba.clock and ba.clock() or os.time() * 1000)
      if remaining <= 0 then sock:close() return nil, "timeout" end
      local resp, rerr = sock:read(remaining)
      if not resp then sock:close() return nil, rerr or "timeout" end
      -- Discard spoofed / stale answers with wrong id
      if #resp >= 12 and wire.get_id(resp) == id then
         sock:close()
         if (resp:byte(3) & 0x02) ~= 0 then
            return via_tcp(server, query, timeout)  -- truncated: retry over TCP
         end
         return resp
      end
   end
end

local httpc
local function via_doh(url, query, timeout)
   httpc = httpc or require "httpc"
   local h = httpc.create { timeout = timeout }
   local ok, err = h:request {
      url = url, method = "POST", size = #query,
      header = { ["Content-Type"] = "application/dns-message", Accept = "application/dns-message" },
   }
   if not ok then h:close() return nil, err end
   h:write(query)
   local status = h:status()
   if status ~= 200 then h:close() return nil, "upstream http " .. tostring(status) end
   local body = h:read("a")
   h:close()
   return body
end

-- Resolve `query` (raw wire message whose id we control) via spec.
-- Tries each server in order; returns raw response or nil, err.
function M.resolve(spec, query)
   spec = spec or M.DEFAULT
   local servers = spec.servers or M.DEFAULT.servers
   -- timeout_ms is the budget for the whole query, split across servers, so a
   -- dead upstream never blocks a request thread for timeout_ms * #servers.
   local timeout = math.max(500, (spec.timeout_ms or 2000) // math.max(1, #servers))
   local id = wire.get_id(query)
   local lasterr
   for _, server in ipairs(servers) do
      local resp, err
      if spec.kind == "doh" then
         resp, err = via_doh(server, wire.set_id(query, 0), timeout)
         if resp then resp = wire.set_id(resp, id) end
      elseif spec.kind == "tcp" then
         resp, err = via_tcp(server, query, timeout)
      else
         resp, err = via_udp(server, query, timeout, id)
      end
      if resp and #resp >= 12 then return resp, server end
      lasterr = (server .. ": " .. tostring(err))
   end
   return nil, lasterr
end

M.hostport = hostport

return M
