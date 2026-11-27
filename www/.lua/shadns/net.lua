-- Client address resolution behind reverse proxies / load balancers.
--
-- X-Forwarded-For is only honoured when the direct peer is a trusted proxy.
-- The chain "client, proxy1, proxy2" + peer is then walked from the right,
-- skipping trusted proxies; the first untrusted address is the client.
-- (Taking the left-most entry would let clients spoof their address.)
--
-- Config (mako.conf):
--   shadns.trusted_proxies = { "127.0.0.1", "::1", "10.0.0.0/8", "fd00::/8" }
--   shadns.trust_proxy = true   -- shorthand: loopback + private ranges
local wire = require "shadns.dns.wire"

local M = {}

M.PRIVATE = { "127.0.0.0/8", "::1/128", "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "fc00::/7" }

-- Parse an IPv4/IPv6 literal into 16 bytes (IPv4 as ::ffff:a.b.c.d).
function M.parse_ip(s)
   if type(s) ~= "string" then return nil end
   s = s:gsub("%%.*$", "")   -- drop IPv6 zone id
   local v4 = wire.ipv4_rdata(s)
   if v4 then
      for o in s:gmatch("%d+") do if tonumber(o) > 255 then return nil end end
      return string.rep("\0", 10) .. "\255\255" .. v4
   end
   -- IPv6 with embedded IPv4 tail (e.g. ::ffff:1.2.3.4)
   local head, tail4 = s:match("^(.*:)(%d+%.%d+%.%d+%.%d+)$")
   if head then
      local t = M.parse_ip(tail4)
      if not t then return nil end
      local a, b = t:byte(13, 14)
      local c, d = t:byte(15, 16)
      s = head .. string.format("%x:%x", a * 256 + b, c * 256 + d)
   end
   return wire.ipv6_rdata(s)
end

-- Compile a list of "addr" or "addr/prefix" strings into matchers.
function M.compile(list)
   local out = {}
   for _, item in ipairs(list or {}) do
      local addr, bits = tostring(item):match("^%s*([^/%s]+)/?(%d*)%s*$")
      local raw = addr and M.parse_ip(addr)
      if raw then
         local is4 = addr:find(":", 1, true) == nil
         local prefix = tonumber(bits)
         if not prefix then prefix = 128 elseif is4 then prefix = prefix + 96 end
         if prefix >= 0 and prefix <= 128 then out[#out + 1] = { raw = raw, prefix = prefix } end
      else
         tracep(false, 1, "ShaDNS: ignoring invalid trusted proxy entry " .. tostring(item))
      end
   end
   return out
end

local function in_net(raw, net)
   local full, rem = net.prefix // 8, net.prefix % 8
   if full > 0 and raw:sub(1, full) ~= net.raw:sub(1, full) then return false end
   if rem > 0 then
      local mask = (0xFF << (8 - rem)) & 0xFF
      if (raw:byte(full + 1) & mask) ~= (net.raw:byte(full + 1) & mask) then return false end
   end
   return true
end

function M.matches(ip, nets)
   local raw = M.parse_ip(ip)
   if not raw then return false end
   for _, n in ipairs(nets) do if in_net(raw, n) then return true end end
   return false
end

-- Strip port / brackets / quotes from one X-Forwarded-For element.
function M.clean(entry)
   entry = entry:gsub("^%s+", ""):gsub("%s+$", ""):gsub('^"(.*)"$', "%1")
   local v6 = entry:match("^%[(.-)%]")                  -- [2001:db8::1]:443
   if v6 then return v6 end
   local v4 = entry:match("^(%d+%.%d+%.%d+%.%d+):%d+$") -- 1.2.3.4:5678
   return v4 or entry
end

-- Pure resolution: peer address, raw X-Forwarded-For header value(s), nets.
function M.resolve(peer, xff, nets)
   if not xff or xff == "" or not nets or #nets == 0 or not M.matches(peer, nets) then return peer end
   local chain = {}
   for part in xff:gmatch("[^,]+") do
      local ip = M.clean(part)
      if ip ~= "" then chain[#chain + 1] = ip end
   end
   for i = #chain, 1, -1 do
      local ip = chain[i]
      if not M.parse_ip(ip) then return peer end          -- garbage: don't trust the chain
      if i == 1 or not M.matches(ip, nets) then return ip end
   end
   return peer
end

---------------------------------------------------------------- request helpers
local nets

function M.configure(config)
   local list = config.trusted_proxies
   if not list and config.trust_proxy == true then list = M.PRIVATE end
   if type(list) == "string" then
      local t = {}
      for s in list:gmatch("[^%s,]+") do t[#t + 1] = s end
      list = t
   end
   nets = M.compile(list or {})
end

function M.behind_proxy(request)
   return nets and #nets > 0 and M.matches(request:peername(), nets)
end

-- Client IP for a Mako request object.
function M.client_ip(request)
   if not nets then M.configure(require "shadns.config") end
   local peer = request:peername()
   if #nets == 0 then return peer end
   return M.resolve(peer, request:header("X-Forwarded-For"), nets) or peer
end

-- True if the original client connection used HTTPS.
function M.is_secure(request)
   if request:issecure() then return true end
   if not nets then M.configure(require "shadns.config") end
   if M.behind_proxy(request) then
      local proto = (request:header("X-Forwarded-Proto") or ""):match("^%s*([^,%s]+)")
      return proto ~= nil and proto:lower() == "https"
   end
   return false
end

return M
