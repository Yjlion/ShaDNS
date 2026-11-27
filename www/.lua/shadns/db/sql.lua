-- Dialect helpers shared by DB adapters (pure Lua, unit-testable).
local M = {}

local fmt, mtype = string.format, math.type

-- DDL tokens expanded per dialect so migrations can be written once.
M.DDL = {
   sqlite = {
      PK = "INTEGER PRIMARY KEY AUTOINCREMENT",
      TEXT = "TEXT", STR = "TEXT", KEYSTR = "TEXT", BLOB = "BLOB", INT = "INTEGER", BIGINT = "INTEGER",
      BOOL = "INTEGER", REAL = "REAL", ENGINE = "",
   },
   mysql = {
      PK = "BIGINT AUTO_INCREMENT PRIMARY KEY",
      TEXT = "MEDIUMTEXT", STR = "VARCHAR(255)", KEYSTR = "VARCHAR(191)", BLOB = "MEDIUMBLOB", INT = "INT",
      BIGINT = "BIGINT", BOOL = "TINYINT", REAL = "DOUBLE",
      ENGINE = " ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
   },
   postgres = {
      PK = "BIGSERIAL PRIMARY KEY",
      TEXT = "TEXT", STR = "VARCHAR(255)", KEYSTR = "VARCHAR(191)", BLOB = "BYTEA", INT = "INTEGER", BIGINT = "BIGINT",
      BOOL = "SMALLINT", REAL = "DOUBLE PRECISION", ENGINE = "",
   },
}

function M.ddl(sql, dialect)
   local map = M.DDL[dialect] or error("unknown dialect " .. tostring(dialect))
   return (sql:gsub("{{(%u+)}}", function(k)
      local v = map[k]
      if not v then error("unknown DDL token " .. k) end
      return v
   end))
end

-- Upsert syntax per dialect.
-- M.upsert("sqlite", "settings", {"key","value"}, {"key"}, {"value"})
function M.upsert(dialect, tbl, cols, keys, updates)
   local ph = {}
   for i = 1, #cols do ph[i] = "?" end
   local base = fmt("INSERT INTO %s(%s) VALUES(%s)", tbl, table.concat(cols, ","), table.concat(ph, ","))
   local sets = {}
   if dialect == "mysql" then
      for _, c in ipairs(updates) do sets[#sets + 1] = fmt("%s=VALUES(%s)", c, c) end
      if #sets == 0 then return (base:gsub("^INSERT", "INSERT IGNORE")) end
      return base .. " ON DUPLICATE KEY UPDATE " .. table.concat(sets, ",")
   else
      for _, c in ipairs(updates) do sets[#sets + 1] = fmt("%s=excluded.%s", c, c) end
      if #sets == 0 then return base .. fmt(" ON CONFLICT(%s) DO NOTHING", table.concat(keys, ",")) end
      return base .. fmt(" ON CONFLICT(%s) DO UPDATE SET %s", table.concat(keys, ","), table.concat(sets, ","))
   end
end

-- Quote a value as a SQL literal (for drivers without prepared statements).
function M.literal(v, dialect)
   local t = type(v)
   if v == nil or v == M.NULL then return "NULL" end
   if t == "boolean" then return v and "1" or "0" end
   if t == "number" then
      if mtype(v) == "integer" then return tostring(v) end
      if v ~= v or v == math.huge or v == -math.huge then error("non-finite number") end
      return fmt("%.17g", v)
   end
   if t ~= "string" then error("cannot bind " .. t) end
   if dialect == "mysql" then
      -- MySQL: escape backslash and quote plus control bytes
      local s = v:gsub("[\\'\"%z\n\r\026]", {
         ["\\"] = "\\\\", ["'"] = "\\'", ['"'] = '\\"', ["\0"] = "\\0",
         ["\n"] = "\\n", ["\r"] = "\\r", ["\026"] = "\\Z",
      })
      return "'" .. s .. "'"
   end
   return "'" .. v:gsub("'", "''") .. "'"
end

M.NULL = setmetatable({}, { __tostring = function() return "NULL" end })

-- Replace '?' placeholders outside of quoted strings with literal values.
function M.interpolate(sql, params, dialect)
   params = params or {}
   local n = params.n or #params
   local out, i, idx, len = {}, 1, 0, #sql
   local quote
   while i <= len do
      local c = sql:sub(i, i)
      if quote then
         out[#out + 1] = c
         if c == quote then
            if sql:sub(i + 1, i + 1) == quote then out[#out + 1] = quote i = i + 1 else quote = nil end
         end
      elseif c == "'" or c == '"' or c == "`" then
         quote = c
         out[#out + 1] = c
      elseif c == "?" then
         idx = idx + 1
         if idx > n then error("not enough SQL parameters") end
         out[#out + 1] = M.literal(params[idx], dialect)
      else
         out[#out + 1] = c
      end
      i = i + 1
   end
   if idx ~= n then error(fmt("SQL parameter count mismatch: %d placeholders, %d values", idx, n)) end
   return table.concat(out)
end

return M
