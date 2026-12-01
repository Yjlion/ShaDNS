-- REST API: /api/v1/...  Authorization: Bearer sdns_...
--   GET    /api/v1/health                          (no auth)
--   GET    /api/v1/profiles
--   GET    /api/v1/profiles/{pid}
--   PUT    /api/v1/profiles/{pid}/categories       {"categories":["malware",...]}   (write)
--   GET    /api/v1/profiles/{pid}/rules
--   POST   /api/v1/profiles/{pid}/rules            {"kind":"deny","domains":["x.com"]} (write)
--   DELETE /api/v1/profiles/{pid}/rules/{id}       (write)
--   GET    /api/v1/profiles/{pid}/stats?hours=24
--   GET    /api/v1/profiles/{pid}/logs?limit=100
local db = require "shadns.db"
local crypto = require "shadns.crypto"
local service = require "shadns.service"
local categories = require "shadns.filter.categories"
local auth = require "shadns.auth"

local M = {}

local function send(response, status, obj)
   response:setstatus(status)
   response:setcontenttype("application/json")
   response:setheader("Cache-Control", "no-store")
   response:write(ba.json.encode(obj))
   return true
end

local function body_json(request)
   local ok0, rdr = pcall(request.rawrdr, request)   -- throws for form-encoded bodies
   if not ok0 or not rdr then return nil end
   local parts, n = {}, 0
   for d in rdr do n = n + #d if n > 1048576 then return nil end parts[#parts + 1] = d end
   local ok, t = pcall(ba.json.decode, table.concat(parts))
   return ok and type(t) == "table" and t or nil
end

local function token_auth(request)
   local h = request:header("Authorization") or ""
   local tok = h:match("^Bearer%s+(sdns_[%w%-_]+)$")
   if not tok then return nil end
   if not auth.rate_ok("api:" .. tok:sub(1, 16), 600, 60) then return nil, "rate" end
   local t = db.one("SELECT * FROM api_tokens WHERE token_hash=?", crypto.token_hash(tok))
   if t then db.exec("UPDATE api_tokens SET last_used_at=? WHERE id=?", os.time(), t.id) end
   return t
end

local function profile_out(p)
   local cats = {}
   for s in pairs(service.categories_of(p.id)) do cats[#cats + 1] = s end
   table.sort(cats)
   local allow = {}
   for s in pairs(service.allow_categories_of(p.id)) do allow[#allow + 1] = s end
   table.sort(allow)
   return { id = p.pid, name = p.name, block_mode = p.block_mode, logging = p.logging,
      safesearch = tonumber(p.safesearch) == 1, categories = cats,
      filter_mode = p.filter_mode or "block", essentials = tonumber(p.essentials) ~= 0,
      allow_categories = allow, updated_at = tonumber(p.updated_at) }
end

function M.handler(_ENV, rel)
   local method = request:method()
   if rel == "health" then
      return send(response, 200, { status = "ok", version = require("shadns.version"),
         filter_entries = require("shadns.filter.engine").stats().entries })
   end
   local t, terr = token_auth(request)
   if terr == "rate" then return send(response, 429, { error = "rate limited" }) end
   if not t then return send(response, 401, { error = "missing or invalid token" }) end
   local can_write = t.scopes == "write"
   local function need_write() if not can_write then send(response, 403, { error = "token is read-only" }) return false end return true end

   if rel == "profiles" and method == "GET" then
      local out = {}
      for _, p in ipairs(db.query("SELECT * FROM profiles WHERE org_id=? ORDER BY name", t.org_id) or {}) do out[#out + 1] = profile_out(p) end
      return send(response, 200, { profiles = out })
   end
   local pid, sub = rel:match("^profiles/([%w]+)/?(.*)$")
   if not pid then return send(response, 404, { error = "not found" }) end
   local p = db.one("SELECT * FROM profiles WHERE pid=? AND org_id=?", pid, t.org_id)
   if not p then return send(response, 404, { error = "profile not found" }) end

   if sub == "" and method == "GET" then return send(response, 200, profile_out(p)) end
   if sub == "categories" and (method == "PUT" or method == "POST") then
      if not need_write() then return true end
      local b = body_json(request)
      if not b or type(b.categories) ~= "table" then return send(response, 400, { error = "expected JSON body {\"categories\": [...]} with Content-Type: application/json" }) end
      for _, s in ipairs(b.categories) do
         if not categories.valid(s) then return send(response, 400, { error = "unknown category " .. tostring(s) }) end
      end
      if b.allow_categories ~= nil then
         if type(b.allow_categories) ~= "table" then return send(response, 400, { error = "allow_categories must be an array" }) end
         for _, s in ipairs(b.allow_categories) do
            if not categories.valid(s) then return send(response, 400, { error = "unknown category " .. tostring(s) }) end
         end
      end
      if b.filter_mode ~= nil and not service.FILTER_MODES[b.filter_mode] then
         return send(response, 400, { error = "filter_mode must be \"block\" or \"allowlist_only\"" })
      end
      service.set_categories(p.id, b.categories)
      if b.allow_categories ~= nil then service.set_allow_categories(p.id, b.allow_categories) end
      if b.filter_mode ~= nil or b.essentials ~= nil then
         local ess = b.essentials
         if ess == nil then ess = tonumber(p.essentials) ~= 0 end
         service.set_filter_mode(p.id, b.filter_mode or p.filter_mode or "block", ess and true or false)
      end
      return send(response, 200, profile_out(service.profile(p.id)))
   end
   if sub == "rules" and method == "GET" then
      local out = {}
      for _, kind in ipairs { "allow", "deny" } do
         for _, r in ipairs(service.rules(p.id, kind)) do out[#out + 1] = { id = tonumber(r.id), kind = r.kind, domain = r.domain } end
      end
      return send(response, 200, { rules = out })
   end
   if sub == "rules" and method == "POST" then
      if not need_write() then return true end
      local b = body_json(request)
      if not b or (b.kind ~= "allow" and b.kind ~= "deny") or type(b.domains) ~= "table" then
         return send(response, 400, { error = "expected {\"kind\":\"allow|deny\",\"domains\":[...]}" })
      end
      local added, invalid = service.add_rules(p.id, b.kind, table.concat(b.domains, "\n"))
      if not added then return send(response, 400, { error = invalid }) end
      return send(response, 200, { added = added, invalid = invalid })
   end
   local rid = sub:match("^rules/(%d+)$")
   if rid and method == "DELETE" then
      if not need_write() then return true end
      service.delete_rule(p.id, tonumber(rid))
      return send(response, 200, { deleted = tonumber(rid) })
   end
   if sub == "stats" and method == "GET" then
      local hours = math.max(1, math.min(24 * 31, tonumber(request:data("hours")) or 24))
      return send(response, 200, { series = service.series({ p.id }, hours) })
   end
   if sub == "logs" and method == "GET" then
      local limit = math.max(1, math.min(1000, tonumber(request:data("limit")) or 100))
      local rows = db.query("SELECT ts, qname, qtype, rcode, action, reason, category, client_ip, latency_ms FROM query_logs WHERE profile_id=? ORDER BY id DESC LIMIT ?", p.id, limit) or {}
      for _, r in ipairs(rows) do
         r.ts, r.qtype, r.rcode, r.latency_ms = tonumber(r.ts), tonumber(r.qtype), tonumber(r.rcode), tonumber(r.latency_ms)
      end
      return send(response, 200, { logs = rows })
   end
   return send(response, 404, { error = "not found" })
end

return M
