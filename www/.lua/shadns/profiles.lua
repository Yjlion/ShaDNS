-- Profile + domain registry: loads from DB and compiles into fast lookup
-- structures used by the DoH hot path. Rebuilt whenever settings.bump()
-- signals a change (see settings.subscribe in bootstrap).
local db = require "shadns.db"
local categories = require "shadns.filter.categories"
local util = require "shadns.util"

local M = {}

local by_pid = {}        -- pid -> compiled profile
local by_id = {}         -- id  -> compiled profile
local domains = {}       -- hostname -> domain row
local upstreams = {}     -- id -> spec
local used_mask = 0      -- union of all categories used by any profile (blocked, or allowed in allowlist-only mode)

local function decode_servers(s)
   local ok, t = pcall(ba.json.decode, s or "[]")
   return ok and type(t) == "table" and t or {}
end

function M.compile(row, cats, rules, allow_cats)
   local p = {
      id = row.id, pid = row.pid, org_id = row.org_id, name = row.name,
      block_mode = row.block_mode, block_ip4 = row.block_ip4, block_ip6 = row.block_ip6,
      logging = row.logging, safesearch = (tonumber(row.safesearch) or 0) ~= 0,
      block_ttl = tonumber(row.block_ttl) or 300,
      upstream_id = row.upstream_id,
      block_mask = categories.mask_of(cats or {}),
      filter_mode = row.filter_mode == "allowlist_only" and "allowlist_only" or "block",
      allow_mask = categories.mask_of(allow_cats or {}),
      essentials = row.essentials == nil or (tonumber(row.essentials) or 0) ~= 0,
      allow = {}, deny = {},
   }
   for _, r in ipairs(rules or {}) do
      local d = util.normalize_domain(r.domain)
      if d then
         if r.kind == "allow" then p.allow[d] = true else p.deny[d] = true end
      end
   end
   return p
end

function M.reload()
   local cats_by, allow_by, rules_by = {}, {}, {}
   for _, r in ipairs(db.query("SELECT profile_id, slug FROM profile_categories") or {}) do
      local t = cats_by[r.profile_id] or {}
      t[#t + 1] = r.slug
      cats_by[r.profile_id] = t
   end
   for _, r in ipairs(db.query("SELECT profile_id, slug FROM profile_allow_categories") or {}) do
      local t = allow_by[r.profile_id] or {}
      t[#t + 1] = r.slug
      allow_by[r.profile_id] = t
   end
   for _, r in ipairs(db.query("SELECT profile_id, kind, domain FROM profile_rules") or {}) do
      local t = rules_by[r.profile_id] or {}
      t[#t + 1] = r
      rules_by[r.profile_id] = t
   end
   local np, ni, mask = {}, {}, 0
   for _, row in ipairs(db.query("SELECT * FROM profiles") or {}) do
      local p = M.compile(row, cats_by[row.id], rules_by[row.id], allow_by[row.id])
      np[p.pid] = p
      ni[p.id] = p
      mask = mask | p.block_mask
      if p.filter_mode == "allowlist_only" then mask = mask | p.allow_mask end
   end
   local nd = {}
   for _, row in ipairs(db.query("SELECT * FROM domains") or {}) do
      row.subdomain_profiles = (tonumber(row.subdomain_profiles) or 0) ~= 0
      row.wildcard = (tonumber(row.wildcard) or 0) ~= 0
      nd[row.hostname:lower()] = row
   end
   local nu = {}
   for _, row in ipairs(db.query("SELECT * FROM upstreams") or {}) do
      nu[row.id] = { kind = row.kind, servers = decode_servers(row.servers),
         timeout_ms = tonumber(row.timeout_ms) or 2000, name = row.name }
   end
   by_pid, by_id, domains, upstreams, used_mask = np, ni, nd, nu, mask
   return { profiles = #(db.query("SELECT id FROM profiles") or {}) }
end

function M.by_pid(pid) return by_pid[pid] end
function M.by_id(id) return by_id[tonumber(id) or id] end
function M.domain(host) return domains[host] end
function M.domains() return domains end
function M.upstream(id) return id and upstreams[tonumber(id) or id] end
function M.used_mask() return used_mask end

-- Test hook
function M._set(p, d, u)
   by_pid, domains, upstreams = p or {}, d or {}, u or {}
   by_id = {}
   for _, v in pairs(by_pid) do by_id[v.id] = v end
end

return M
