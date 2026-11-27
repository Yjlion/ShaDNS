-- Records allowed-but-uncategorized domains (registrable part only) for the
-- AI categorization queue. Buffered in memory, flushed with the query log.
local db = require "shadns.db"
local psl = require "shadns.psl"
local settings = require "shadns.settings"

local M = {}

local pending, npending = {}, 0
local enabled = false
local never = {}
local DEFAULT_NEVER = { "local", "lan", "internal", "home", "arpa", "localhost", "test", "invalid", "example", "corp", "home.arpa" }

function M.reload_settings()
   local cfg = settings.get("ai", false) or {}
   enabled = cfg.enabled == true
   never = {}
   for _, s in ipairs(DEFAULT_NEVER) do never[s] = true end
   for s in tostring(cfg.never_send or ""):gmatch("[^%s,]+") do never[s:lower()] = true end
end

local function excluded(name)
   local pos = 1
   while true do
      if never[name:sub(pos)] then return true end
      local dot = name:find(".", pos, true)
      if not dot then return false end
      pos = dot + 1
   end
end
M.excluded = excluded

-- Hot path: called by resolver for allowed uncategorized names.
function M.record(name, profile)
   if not enabled or (profile and profile.logging == "off") then return end
   if npending > 20000 then return end
   if excluded(name) then return end
   local reg = psl.registrable(name)
   if not reg then return end
   local c = pending[reg]
   if not c then npending = npending + 1 end
   pending[reg] = (c or 0) + 1
end

function M.flush()
   if npending == 0 then return end
   local batch = pending
   pending, npending = {}, 0
   local now = os.time()
   db.tx(function()
      for d, hits in pairs(batch) do
         local n = db.exec("UPDATE domain_observations SET hits=hits+?, last_seen=? WHERE domain=?", hits, now, d)
         if (n or 0) == 0 then
            db.exec("INSERT INTO domain_observations(domain, hits, first_seen, last_seen, state) VALUES(?,?,?,?,'new')",
               d, hits, now, now)
         end
      end
   end)
end

return M
