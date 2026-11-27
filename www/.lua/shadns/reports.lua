-- Periodic email reports to org owners/admins (weekly, Monday 08:00 UTC).
-- Per-org opt-out via settings "reports_optout_<org_id>" = true.
local db = require "shadns.db"
local settings = require "shadns.settings"
local mail = require "shadns.mail"
local categories = require "shadns.filter.categories"
local config = require "shadns.config"

local M = {}

local function week_key(t) return os.date("!%G-W%V", t) end

function M.build(org, from, to)
   local profiles = db.query("SELECT id, name FROM profiles WHERE org_id=? ORDER BY name", org.id) or {}
   local out, cats_total = {}, {}
   for _, p in ipairs(profiles) do
      local total, blocked = 0, 0
      for _, h in ipairs(db.query("SELECT total, blocked, detail FROM stats_hourly WHERE profile_id=? AND hour>=? AND hour<?", p.id, from, to) or {}) do
         total = total + tonumber(h.total)
         blocked = blocked + tonumber(h.blocked)
         local ok, d = pcall(ba.json.decode, h.detail or "{}")
         if ok and type(d) == "table" then
            for k, v in pairs(d) do cats_total[k] = (cats_total[k] or 0) + v end
         end
      end
      out[#out + 1] = { name = p.name, total = total, blocked = blocked,
         pct = total > 0 and string.format("%.1f", blocked * 100 / total) or "0.0" }
   end
   local cats = {}
   for k, v in pairs(cats_total) do
      local c = categories.by_slug[k]
      cats[#cats + 1] = { name = c and c.name or k, count = v }
   end
   table.sort(cats, function(a, b) return a.count > b.count end)
   while #cats > 8 do table.remove(cats) end
   return { org = org.name, profiles = out, cats = cats, period = "Weekly",
      range = os.date("!%Y-%m-%d", from) .. " – " .. os.date("!%Y-%m-%d", to - 1),
      dashboard = (config.base_url or "") .. "/app/" }
end

function M.send_org(org, from, to)
   local data = M.build(org, from, to)
   local recips = db.query("SELECT u.email FROM users u JOIN memberships m ON m.user_id=u.id WHERE m.org_id=? AND m.role IN ('owner','admin') AND u.disabled=0", org.id) or {}
   for _, r in ipairs(recips) do mail.send(r.email, "report", data) end
   return #recips
end

function M.run_due()
   local now = os.time()
   local wday = tonumber(os.date("!%u", now))
   local hour = tonumber(os.date("!%H", now))
   if wday ~= 1 or hour < 8 then return end
   local wk = week_key(now)
   if settings.get("reports_last_week", "") == wk then return end
   settings.set("reports_last_week", wk)
   local to = now - (now % 86400)          -- today 00:00 UTC
   local from = to - 7 * 86400
   for _, org in ipairs(db.query("SELECT id, name FROM orgs") or {}) do
      if not settings.get("reports_optout_" .. org.id, false) then pcall(M.send_org, org, from, to) end
   end
end

return M
