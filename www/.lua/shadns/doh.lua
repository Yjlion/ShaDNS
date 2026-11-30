-- RFC 8484 DNS-over-HTTPS endpoint (plus JSON API, application/dns-json).
-- Installed as a Mako directory function at /dns-query (see bootstrap).
local util = require "shadns.util"
local wire = require "shadns.dns.wire"
local router = require "shadns.router"
local resolver = require "shadns.resolver"
local profiles = require "shadns.profiles"
local querylog = require "shadns.querylog"
local config = require "shadns.config"

local M = {}

local MAX_MSG = 65535
local categories = require "shadns.filter.categories"

local function log_categories(info)
   return categories.text(info.categories, info.category)
end

local function read_body(request, limit)
   local len = tonumber(request:header("Content-Length"))
   if len and len > limit then return nil, 413 end
   local rdr = request:rawrdr()
   if not rdr then return nil, 400 end
   local parts, total = {}, 0
   for data in rdr do
      total = total + #data
      if total > limit then return nil, 413 end
      parts[#parts + 1] = data
   end
   return table.concat(parts)
end

local client_ip = require("shadns.net").client_ip

local function anon_ip(ip)
   if not ip then return nil end
   if ip:find(":") then return (ip:match("^([%x]*:[%x]*:[%x]*)") or ip) .. "::" end
   return (ip:gsub("%.%d+$", ".0"))
end

local function fail(response, status, msg)
   response:setstatus(status)
   response:setcontenttype("text/plain")
   response:setheader("Cache-Control", "no-store")
   response:write(msg or "")
   return true
end

-- application/dns-json (Google/Cloudflare style), GET ?name=&type=
local function json_query(request)
   local name = request:data("name")
   local t = request:data("type") or "A"
   if not name then return nil end
   local qtype = tonumber(t) or wire.TYPE[t:upper()]
   if not qtype then return nil end
   return wire.query(name, qtype, { id = 0, do_bit = request:data("do") == "1", cd = request:data("cd") == "1" })
end

local function json_answer(raw)
   local m = wire.parse(raw)
   local function rr(r)
      return { name = r.name, type = r.type, TTL = r.ttl, data = r.data or util.b64url_encode(r.rdata or "") }
   end
   local out = {
      Status = m.rcode, TC = m.tc, RD = m.rd, RA = m.ra, AD = m.ad, CD = m.cd,
      Question = { { name = m.question[1].name, type = m.question[1].type } },
   }
   if #m.answer > 0 then
      out.Answer = {}
      for _, r in ipairs(m.answer) do out.Answer[#out.Answer + 1] = rr(r) end
   end
   if #m.authority > 0 then
      out.Authority = {}
      for _, r in ipairs(m.authority) do out.Authority[#out.Authority + 1] = rr(r) end
   end
   return ba.json.encode(out)
end

-- Directory function: (_ENV, relpath)
function M.handler(_ENV, relpath)
   local t0 = ba.clock()
   local method = request:method()
   response:setheader("Access-Control-Allow-Origin", "*")
   if method == "OPTIONS" then
      response:setheader("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
      response:setheader("Access-Control-Allow-Headers", "Content-Type, Accept")
      response:setstatus(204)
      return true
   end

   local route, status, msg = router.resolve(request:header("Host"), relpath)
   if not route then return fail(response, status, msg) end

   local accept = request:header("Accept") or ""
   local ctype = request:header("Content-Type") or ""
   local raw, json_mode
   if method == "GET" then
      local dns = request:data("dns")
      if dns then
         raw = util.b64url_decode(dns)
         if not raw then return fail(response, 400, "invalid dns parameter") end
      elseif accept:find("application/dns-json", 1, true) or request:data("name") then
         raw = json_query(request)
         json_mode = true
         if not raw then return fail(response, 400, "invalid name/type") end
      else
         return fail(response, 400, "missing dns parameter")
      end
   elseif method == "POST" then
      if not ctype:find("application/dns-message", 1, true) then
         return fail(response, 415, "expected application/dns-message")
      end
      local body, err = read_body(request, MAX_MSG)
      if not body then return fail(response, err, "bad body") end
      raw = body
   else
      response:setheader("Allow", "GET, POST, OPTIONS")
      return fail(response, 405, "method not allowed")
   end
   if #raw < 12 or #raw > MAX_MSG then return fail(response, 400, "bad message size") end

   local profile = route.profile
   local up_id = (profile and profile.upstream_id) or route.domain.upstream_id
   local ctx = { profile = profile, upstream = profiles.upstream(up_id), upstream_key = up_id and ("u" .. up_id) or "d" }
   local resp, info = resolver.handle(raw, ctx)
   if not resp then return fail(response, info.status or 400, info.error) end

   local ttl = info.min_ttl or 0
   response:setheader("Cache-Control", "max-age=" .. math.max(0, math.floor(ttl)))
   if json_mode then
      response:setcontenttype("application/dns-json")
      response:write(json_answer(resp))
   else
      response:setcontenttype("application/dns-message")
      response:setheader("Content-Length", tostring(#resp))
      response:write(resp)
   end

   if profile and profile.logging ~= "off" then
      local ip = client_ip(request)
      querylog.push {
         ts = os.time(), profile_id = profile.id,
         client_ip = profile.logging == "anon" and anon_ip(ip) or ip,
         qname = info.qname, qtype = info.qtype, rcode = info.rcode, action = info.action,
         reason = info.reason, category = log_categories(info), latency_ms = ba.clock() - t0,
      }
   end
   querylog.count(info.action)
   return true
end

M.anon_ip = anon_ip

return M
