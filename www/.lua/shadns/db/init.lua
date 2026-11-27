-- Database facade. Selects an adapter from config:
--   db = { driver = "sqlite", path = "shadns" }                 (default)
--   db = { driver = "mysql", host=, port=, user=, password=, database= }
--
-- API (all adapters):
--   db.query(sql, ...)  -> array of row tables (column-keyed) | nil, err
--   db.one(sql, ...)    -> first row | nil
--   db.exec(sql, ...)   -> affected rows, last insert id | nil, err
--   db.tx(fn)           -> runs fn inside a transaction (rollback on error)
--   db.upsert(tbl, cols, keys, updates, values)
--   db.dialect          -> "sqlite" | "mysql" | "postgres"
local sql = require "shadns.db.sql"

local M = { NULL = sql.NULL }
local adapter

function M.open(cfg)
   cfg = cfg or {}
   local driver = cfg.driver or "sqlite"
   local mod = require("shadns.db." .. driver)
   adapter = assert(mod.open(cfg))
   M.dialect = adapter.dialect
   return M
end

-- Install an already-open adapter (tests).
function M.use(a)
   adapter = a
   M.dialect = a.dialect
end

local function pack(...) return { n = select("#", ...), ... } end

function M.query(q, ...)
   return adapter.query(q, pack(...))
end

function M.one(q, ...)
   local rows, err = adapter.query(q, pack(...))
   if not rows then return nil, err end
   return rows[1]
end

-- Returns a scalar from the first column of the first row
function M.scalar(q, ...)
   local row = M.one(q, ...)
   if not row then return nil end
   local _, v = next(row)
   return v
end

function M.exec(q, ...)
   return adapter.exec(q, pack(...))
end

function M.must(q, ...)
   local n, id = adapter.exec(q, pack(...))
   if not n then error("SQL error: " .. tostring(id) .. " in: " .. q, 2) end
   return n, id
end

function M.tx(fn)
   return adapter.tx(fn)
end

function M.ddl(q) return sql.ddl(q, M.dialect) end

function M.upsert(tbl, cols, keys, updates, values)
   local q = sql.upsert(M.dialect, tbl, cols, keys, updates)
   values.n = #cols
   return adapter.exec(q, values)
end

function M.close()
   if adapter and adapter.close then adapter.close() end
end

function M.adapter() return adapter end

return M
