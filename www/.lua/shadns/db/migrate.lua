-- Versioned schema migrations. Each migration module returns an array of
-- statements (with {{TOKEN}} DDL placeholders) or a function(db).
local db = require "shadns.db"

local M = {}

M.list = {
   "0001_init",
   "0002_features",
}

function M.run(log)
   log = log or function() end
   db.must(db.ddl("CREATE TABLE IF NOT EXISTS schema_migrations (name {{KEYSTR}} PRIMARY KEY, applied_at {{BIGINT}} NOT NULL){{ENGINE}}"))
   local done = {}
   for _, r in ipairs(db.query("SELECT name FROM schema_migrations") or {}) do done[r.name] = true end
   local applied = 0
   for _, name in ipairs(M.list) do
      if not done[name] then
         local mig = require("shadns.migrations." .. name)
         db.tx(function()
            if type(mig) == "function" then
               mig(db)
            else
               for _, stmt in ipairs(mig) do db.must(db.ddl(stmt)) end
            end
            db.must("INSERT INTO schema_migrations(name, applied_at) VALUES(?, ?)", name, os.time())
         end)
         log("applied migration " .. name)
         applied = applied + 1
      end
   end
   return applied
end

return M
