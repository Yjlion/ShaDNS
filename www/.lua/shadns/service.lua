-- Domain operations shared by portal pages and the REST API.
-- Every mutation bumps settings.config_version so all nodes recompile.
local db = require "shadns.db"
local util = require "shadns.util"
local settings = require "shadns.settings"
local categories = require "shadns.filter.categories"
local auth = require "shadns.auth"

local M = {}

local function slugify(s)
   s = s:lower():gsub("[^%w]+", "-"):gsub("^-+", ""):gsub("-+$", "")
   if s == "" then s = "org" end
   return s:sub(1, 40)
end

---------------------------------------------------------------- orgs
function M.create_org(name, owner_id)
   name = util.trim(name or "")
   if #name < 2 or #name > 80 then return nil, "Organization name must be 2–80 characters." end
   local base = slugify(name)
   local slug, i = base, 1
   while db.one("SELECT id FROM orgs WHERE slug=?", slug) do
      i = i + 1
      slug = base .. "-" .. i
   end
   local id
   db.tx(function()
      local _, oid = db.must("INSERT INTO orgs(name, slug, max_profiles, created_at) VALUES(?,?,?,?)",
         name, slug, tonumber(settings.get("default_max_profiles", 10)) or 10, os.time())
      id = oid
      if owner_id then
         db.must("INSERT INTO memberships(org_id, user_id, role, created_at) VALUES(?,?,?,?)", id, owner_id, "owner", os.time())
      end
   end)
   return id
end

function M.rename_org(org_id, name)
   name = util.trim(name or "")
   if #name < 2 or #name > 80 then return nil, "Organization name must be 2–80 characters." end
   db.must("UPDATE orgs SET name=? WHERE id=?", name, org_id)
   return true
end

function M.delete_org(org_id)
   db.tx(function()
      for _, p in ipairs(db.query("SELECT id FROM profiles WHERE org_id=?", org_id) or {}) do M._delete_profile_rows(p.id) end
      db.must("DELETE FROM memberships WHERE org_id=?", org_id)
      db.must("DELETE FROM api_tokens WHERE org_id=?", org_id)
      db.must("DELETE FROM tokens WHERE org_id=?", org_id)
      db.must("UPDATE domains SET default_profile_id=NULL WHERE default_profile_id NOT IN (SELECT id FROM profiles)")
      db.must("DELETE FROM orgs WHERE id=?", org_id)
   end)
   settings.bump()
end

function M.members(org_id)
   return db.query("SELECT u.id, u.email, u.name, u.last_login_at, m.role FROM memberships m JOIN users u ON u.id=m.user_id WHERE m.org_id=? ORDER BY u.email", org_id) or {}
end

function M.set_role(org_id, user_id, role)
   if not auth.ROLES[role] then return nil, "Invalid role." end
   if role ~= "owner" then
      local owners = tonumber(db.scalar("SELECT COUNT(*) AS n FROM memberships WHERE org_id=? AND role='owner' AND user_id<>?", org_id, user_id)) or 0
      local cur = auth.role(user_id, org_id)
      if cur == "owner" and owners == 0 then return nil, "An organization needs at least one owner." end
   end
   db.must("UPDATE memberships SET role=? WHERE org_id=? AND user_id=?", role, org_id, user_id)
   return true
end

function M.remove_member(org_id, user_id)
   local cur = auth.role(user_id, org_id)
   if cur == "owner" then
      local owners = tonumber(db.scalar("SELECT COUNT(*) AS n FROM memberships WHERE org_id=? AND role='owner'", org_id)) or 0
      if owners <= 1 then return nil, "Cannot remove the last owner." end
   end
   db.must("DELETE FROM memberships WHERE org_id=? AND user_id=?", org_id, user_id)
   return true
end

-- Create an invitation and email it.
function M.invite(org, email, role, inviter, base_url)
   email = (email or ""):lower()
   if not util.valid_email(email) then return nil, "Enter a valid email address." end
   if not auth.ROLES[role] then return nil, "Invalid role." end
   local u = auth.find_user_by_email(email)
   if u and auth.role(u.id, org.id) then return nil, "That user is already a member." end
   local token = auth.issue_token("invite", { org_id = org.id, email = email, role = role }, 7 * 86400)
   require("shadns.mail").send(email, "invite", {
      inviter = inviter.name or inviter.email, org = org.name, role = role,
      url = (base_url or "") .. "/invite.lsp?t=" .. token,
   })
   return true
end

---------------------------------------------------------------- profiles
M.DEFAULT_CATEGORIES = { "malware", "phishing" }

function M.create_profile(org_id, name)
   name = util.trim(name or "")
   if #name < 1 or #name > 80 then return nil, "Profile name must be 1–80 characters." end
   local org = db.one("SELECT max_profiles FROM orgs WHERE id=?", org_id)
   if not org then return nil, "Unknown organization." end
   local count = tonumber(db.scalar("SELECT COUNT(*) AS n FROM profiles WHERE org_id=?", org_id)) or 0
   if count >= (tonumber(org.max_profiles) or 10) then return nil, "Profile limit reached for this organization." end
   local pid
   repeat pid = util.random_id(10) until not db.one("SELECT id FROM profiles WHERE pid=?", pid)
   local id
   db.tx(function()
      local now = os.time()
      local _, pidrow = db.must("INSERT INTO profiles(pid, org_id, name, block_mode, logging, log_retention_days, safesearch, block_ttl, updated_at, created_at) VALUES(?,?,?,?,?,?,?,?,?,?)",
         pid, org_id, name, "nxdomain", "full", 30, 0, 300, now, now)
      id = pidrow
      for _, s in ipairs(M.DEFAULT_CATEGORIES) do
         db.must("INSERT INTO profile_categories(profile_id, slug) VALUES(?,?)", id, s)
      end
   end)
   settings.bump()
   return id, pid
end

function M.profile(id, org_id)
   if org_id then return db.one("SELECT * FROM profiles WHERE id=? AND org_id=?", id, org_id) end
   return db.one("SELECT * FROM profiles WHERE id=?", id)
end

local BLOCK_MODES = { nxdomain = true, zero_ip = true, custom_ip = true }
local LOGGING = { off = true, anon = true, full = true }

function M.update_profile(id, f)
   local name = util.trim(f.name or "")
   if #name < 1 or #name > 80 then return nil, "Profile name must be 1–80 characters." end
   if not BLOCK_MODES[f.block_mode] then return nil, "Invalid block mode." end
   if not LOGGING[f.logging] then return nil, "Invalid logging mode." end
   local wire = require "shadns.dns.wire"
   local ip4 = f.block_ip4 ~= "" and f.block_ip4 or nil
   local ip6 = f.block_ip6 ~= "" and f.block_ip6 or nil
   if ip4 and not wire.ipv4_rdata(ip4) then return nil, "Invalid IPv4 block address." end
   if ip6 and not wire.ipv6_rdata(ip6) then return nil, "Invalid IPv6 block address." end
   if f.block_mode == "custom_ip" and not ip4 and not ip6 then return nil, "Custom IP mode needs an IPv4 or IPv6 address." end
   local retention = math.floor(tonumber(f.log_retention_days) or 30)
   if retention < 1 or retention > 365 then return nil, "Log retention must be 1–365 days." end
   local up = tonumber(f.upstream_id)
   if up and not db.one("SELECT id FROM upstreams WHERE id=?", up) then up = nil end
   db.must("UPDATE profiles SET name=?, block_mode=?, block_ip4=?, block_ip6=?, logging=?, log_retention_days=?, safesearch=?, upstream_id=?, updated_at=? WHERE id=?",
      name, f.block_mode, ip4 or db.NULL, ip6 or db.NULL, f.logging, retention, f.safesearch and 1 or 0,
      up or db.NULL, os.time(), id)
   settings.bump()
   return true
end

function M.categories_of(profile_id)
   local t = {}
   for _, r in ipairs(db.query("SELECT slug FROM profile_categories WHERE profile_id=?", profile_id) or {}) do t[r.slug] = true end
   return t
end

function M.set_categories(profile_id, slugs)
   db.tx(function()
      db.must("DELETE FROM profile_categories WHERE profile_id=?", profile_id)
      local seen = {}
      for _, s in ipairs(slugs) do
         if categories.valid(s) and not seen[s] then
            seen[s] = true
            db.must("INSERT INTO profile_categories(profile_id, slug) VALUES(?,?)", profile_id, s)
         end
      end
   end)
   settings.bump()
end

function M.allow_categories_of(profile_id)
   local t = {}
   for _, r in ipairs(db.query("SELECT slug FROM profile_allow_categories WHERE profile_id=?", profile_id) or {}) do t[r.slug] = true end
   return t
end

function M.set_allow_categories(profile_id, slugs)
   db.tx(function()
      db.must("DELETE FROM profile_allow_categories WHERE profile_id=?", profile_id)
      local seen = {}
      for _, s in ipairs(slugs) do
         if categories.valid(s) and not seen[s] then
            seen[s] = true
            db.must("INSERT INTO profile_allow_categories(profile_id, slug) VALUES(?,?)", profile_id, s)
         end
      end
   end)
   settings.bump()
end

M.FILTER_MODES = { block = true, allowlist_only = true }

function M.set_filter_mode(profile_id, mode, essentials)
   if not M.FILTER_MODES[mode] then return nil, "Invalid filter mode." end
   db.must("UPDATE profiles SET filter_mode=?, essentials=?, updated_at=? WHERE id=?", mode, essentials and 1 or 0, os.time(), profile_id)
   settings.bump()
   return true
end

function M.rules(profile_id, kind)
   return db.query("SELECT * FROM profile_rules WHERE profile_id=? AND kind=? ORDER BY domain", profile_id, kind) or {}
end

-- Add one or many (newline/space separated) rules. Returns added, invalid list
function M.add_rules(profile_id, kind, text)
   if kind ~= "allow" and kind ~= "deny" then return nil, "Invalid rule type." end
   local existing = {}
   for _, r in ipairs(M.rules(profile_id, kind)) do existing[r.domain] = true end
   if #M.rules(profile_id, "allow") + #M.rules(profile_id, "deny") > 5000 then return nil, "Rule limit reached." end
   local added, invalid = 0, {}
   db.tx(function()
      for line in tostring(text or ""):gmatch("[^\r\n,;]+") do
         local item = util.trim(line)
         local d = item ~= "" and util.normalize_domain(item)
         if item == "" then
            -- skip blank
         elseif not d or not d:find(".", 1, true) then
            invalid[#invalid + 1] = item
         elseif not existing[d] then
            existing[d] = true
            db.must("INSERT INTO profile_rules(profile_id, kind, domain, created_at) VALUES(?,?,?,?)", profile_id, kind, d, os.time())
            added = added + 1
         end
      end
   end)
   if added > 0 then settings.bump() end
   return added, invalid
end

function M.delete_rule(profile_id, rule_id)
   db.must("DELETE FROM profile_rules WHERE id=? AND profile_id=?", rule_id, profile_id)
   settings.bump()
end

function M._delete_profile_rows(id)
   db.must("DELETE FROM profile_categories WHERE profile_id=?", id)
   db.must("DELETE FROM profile_allow_categories WHERE profile_id=?", id)
   db.must("DELETE FROM profile_rules WHERE profile_id=?", id)
   db.must("DELETE FROM query_logs WHERE profile_id=?", id)
   db.must("DELETE FROM stats_hourly WHERE profile_id=?", id)
   db.must("UPDATE domains SET default_profile_id=NULL WHERE default_profile_id=?", id)
   db.must("DELETE FROM profiles WHERE id=?", id)
end

function M.delete_profile(id)
   db.tx(function() M._delete_profile_rows(id) end)
   settings.bump()
end

---------------------------------------------------------------- stats
-- Hourly series for the last `hours` hours (array oldest->newest).
function M.series(profile_ids, hours)
   hours = hours or 24
   local now = os.time()
   local start = (now - now % 3600) - (hours - 1) * 3600
   local buckets = {}
   for i = 1, hours do buckets[i] = { hour = start + (i - 1) * 3600, total = 0, blocked = 0 } end
   if #profile_ids == 0 then return buckets end
   local ph = {}
   for i = 1, #profile_ids do ph[i] = "?" end
   local params = { table.unpack(profile_ids) }
   params[#params + 1] = start
   local rows = db.query("SELECT hour, SUM(total) AS total, SUM(blocked) AS blocked FROM stats_hourly WHERE profile_id IN (" ..
      table.concat(ph, ",") .. ") AND hour>=? GROUP BY hour", table.unpack(params)) or {}
   for _, r in ipairs(rows) do
      local i = math.floor((tonumber(r.hour) - start) / 3600) + 1
      if buckets[i] then buckets[i].total, buckets[i].blocked = tonumber(r.total) or 0, tonumber(r.blocked) or 0 end
   end
   return buckets
end

function M.top(profile_ids, since, action, limit)
   if #profile_ids == 0 then return {} end
   local ph = {}
   for i = 1, #profile_ids do ph[i] = "?" end
   local params = { table.unpack(profile_ids) }
   params[#params + 1] = since
   local where = ""
   if action then params[#params + 1] = action where = " AND action=?" end
   params[#params + 1] = limit or 10
   return db.query("SELECT qname, COUNT(*) AS n FROM query_logs WHERE profile_id IN (" .. table.concat(ph, ",") ..
      ") AND ts>=?" .. where .. " GROUP BY qname ORDER BY n DESC LIMIT ?", table.unpack(params)) or {}
end

return M
