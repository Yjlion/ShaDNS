-- SQLite adapter for Mako's built-in luasql.sqlite.
-- One shared connection; Mako's Lua VM is protected by a global mutex so
-- statements from different LSP threads never interleave mid-call.
local M = {}

local mtype = math.type

local function bindvals(params)
   local t = {}
   for i = 1, params.n or #params do
      local v = params[i]
      local ty = type(v)
      if v == nil or (ty == "table" and tostring(v) == "NULL") then
         t[i] = { "NULL" }
      elseif ty == "boolean" then
         t[i] = { "INTEGER", v and 1 or 0 }
      elseif ty == "number" then
         t[i] = mtype(v) == "integer" and { "INTEGER", v } or { "FLOAT", v }
      elseif ty == "string" then
         t[i] = { "TEXT", v }
      else
         error("cannot bind value of type " .. ty)
      end
   end
   return t
end

function M.open(cfg)
   local env = luasql.sqlite()
   local path = cfg.path or "shadns"
   if not path:find("[/\\]") and path ~= ":memory:" then
      -- Relative name: place inside the data dir
      local dir = cfg.datadir or (mako and mako.dos2unix and mako.dos2unix(ba.openio("home"):realpath("")) or ".")
      path = dir:gsub("/$", "") .. "/" .. path .. ".sqlite.db"
   end
   local conn, err = env:connect(path)
   if not conn then return nil, err end
   local function raw(q) local c, e = conn:execute(q) if type(c) == "userdata" then c:close() end return c, e end
   raw("PRAGMA journal_mode=WAL")
   raw("PRAGMA synchronous=NORMAL")
   raw("PRAGMA foreign_keys=ON")
   raw("PRAGMA busy_timeout=5000")

   local a = { dialect = "sqlite", path = path }
   local txdepth = 0

   -- Runs q; `consume(cur)` is called with the cursor (if any) before the
   -- statement is closed (closing a statement closes its cursor).
   local function run(q, params, consume)
      local n = params and (params.n or #params) or 0
      local cur, e, st
      for _ = 1, 5 do
         if n == 0 then
            cur, e = conn:execute(q)
         else
            local perr
            st, perr = conn:prepare(q)
            if not st then return nil, perr end
            local ok, berr = pcall(st.bind, st, bindvals(params))
            if not ok then st:close() return nil, berr end
            cur, e = st:execute()
         end
         if cur or e ~= "BUSY" then break end
         if st then st:close() st = nil end
         if ba and ba.sleep then pcall(ba.sleep, 20) end
      end
      local result = cur
      if cur and consume then result = consume(cur) end
      if type(cur) == "userdata" then pcall(cur.close, cur) end
      if st then st:close() end
      if not cur then return nil, e end
      return result
   end

   local function fetch_all(cur)
      if type(cur) ~= "userdata" then return {} end
      local rows = {}
      local r = cur:fetch({}, "a")
      while r do
         rows[#rows + 1] = r
         r = cur:fetch({}, "a")
      end
      return rows
   end

   function a.query(q, params)
      return run(q, params, fetch_all)
   end

   function a.exec(q, params)
      local res, e = run(q, params, function(c) return type(c) == "number" and c or 0 end)
      if not res then return nil, e end
      return res, conn:getlastautoid()
   end

   function a.tx(fn)
      if txdepth > 0 then return fn() end
      raw("BEGIN IMMEDIATE")
      txdepth = 1
      local ok, r1, r2 = pcall(fn)
      txdepth = 0
      if ok then
         raw("COMMIT")
         return r1, r2
      end
      raw("ROLLBACK")
      error(r1, 0)
   end

   function a.close()
      conn:close()
      env:close()
   end

   return a
end

return M
