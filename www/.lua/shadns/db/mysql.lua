-- MySQL / MariaDB adapter (HA deployments, e.g. Galera or primary/replica
-- behind a proxy). Uses RealTimeLogic's port of lua-resty-mysql:
--   https://github.com/RealTimeLogic/LSP-Examples/tree/master/MysqlAndRedis
-- Install its MySQL/.lua files next to ShaDNS's .lua dir (see docs/ha.md).
--
-- The driver blocks on its socket, so calls must come from LSP pages,
-- directory functions or ba.thread workers (all ShaDNS DB use does).
-- Each concurrent caller checks out its own connection from a small pool.
local sql = require "shadns.db.sql"

local M = {}

function M.open(cfg)
   local ok, mysql = pcall(require, "resty.mysql")
   if not ok then return nil, "resty.mysql driver not installed: " .. tostring(mysql) end

   local opts = {
      host = cfg.host or "127.0.0.1", port = cfg.port or 3306, path = cfg.socket,
      database = cfg.database or "shadns", user = cfg.user, password = cfg.password,
      charset = "utf8mb4", max_packet_size = cfg.max_packet_size or 16 * 1024 * 1024,
      ssl = cfg.ssl, ssl_verify = cfg.ssl_verify,
   }
   local pool, max_idle = {}, cfg.pool_size or 8

   local function connect()
      local c, err = mysql:new()
      if not c then return nil, err end
      c:set_timeout(cfg.timeout_ms or 5000)
      local okc, cerr = c:connect(opts)
      if not okc then return nil, cerr end
      return c
   end

   local function checkout()
      local c = table.remove(pool)
      if c then return c end
      return connect()
   end

   local function checkin(c, broken)
      if broken or #pool >= max_idle then pcall(c.close, c) return end
      pool[#pool + 1] = c
   end

   -- Transaction support: a coroutine-local pinned connection.
   local pinned = setmetatable({}, { __mode = "k" })

   local function run(q, params)
      local text = (params and (params.n or #params) > 0) and sql.interpolate(q, params, "mysql") or q
      local co = coroutine.running()
      local c = pinned[co]
      local own = not c
      if own then
         local err
         c, err = checkout()
         if not c then return nil, err end
      end
      local res, err, errno = c:query(text)
      if not res and own and (not errno) then
         -- network failure: retry once on a fresh connection
         checkin(c, true)
         c, err = connect()
         if not c then return nil, err end
         res, err, errno = c:query(text)
      end
      if own then checkin(c, not res and not errno) end
      return res, err
   end

   local a = { dialect = "mysql" }

   function a.query(q, params)
      local res, err = run(q, params)
      if not res then return nil, err end
      if res.affected_rows then return {} end
      return res
   end

   function a.exec(q, params)
      local res, err = run(q, params)
      if not res then return nil, err end
      return res.affected_rows or 0, res.insert_id
   end

   function a.tx(fn)
      local co = coroutine.running()
      if pinned[co] then return fn() end
      local c, err = checkout()
      if not c then error(err) end
      pinned[co] = c
      local okb, berr = c:query("START TRANSACTION")
      if not okb then pinned[co] = nil checkin(c, true) error(berr) end
      local ok2, r1, r2 = pcall(fn)
      if ok2 then
         c:query("COMMIT")
      else
         c:query("ROLLBACK")
      end
      pinned[co] = nil
      checkin(c)
      if not ok2 then error(r1, 0) end
      return r1, r2
   end

   function a.close()
      for _, c in ipairs(pool) do pcall(c.close, c) end
      pool = {}
   end

   return a
end

return M
