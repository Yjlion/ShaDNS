-- In-memory category index: one Lua table mapping domain -> category bitmask.
-- Matching is suffix-based (RPZ semantics): an entry for example.com also
-- matches www.example.com.
local M = {}

local find, sub = string.find, string.sub

local index = {}   -- current active index (domain -> mask)
local stats = { entries = 0, built_at = 0 }

-- Builder: accumulate sources into a fresh table, then swap atomically.
function M.builder()
   local t, n = {}, 0
   local b = {}
   function b.add(domain, mask)
      local cur = t[domain]
      if not cur then n = n + 1 t[domain] = mask else t[domain] = cur | mask end
   end
   -- Parse a domains.txt / hosts style body. Comment lines start with '#'.
   function b.add_text(body, mask, normalize)
      local count = 0
      for line in body:gmatch("[^\r\n]+") do
         local c = sub(line, 1, 1)
         if c ~= "#" and c ~= "!" and c ~= "" then
            -- hosts format "0.0.0.0 name" -> take last field
            local d = line:match("^%s*[%d%.:]+%s+(%S+)") or line:match("^%s*(%S+)")
            if d then
               if normalize then d = normalize(d) else d = d:lower() end
               if d and d ~= "localhost" then b.add(d, mask) count = count + 1 end
            end
         end
      end
      return count
   end
   function b.count() return n end
   function b.commit()
      index = t
      stats = { entries = n, built_at = os.time() }
      t = nil
      return stats
   end
   b.table = function() return t end
   return b
end

-- Look up `name` (lowercase, no trailing dot). Returns combined mask of all
-- matching suffixes and the most specific matching entry.
function M.lookup(name, idx)
   idx = idx or index
   local mask, matched = 0, nil
   local pos = 1
   while true do
      local m = idx[sub(name, pos)]
      if m then
         mask = mask | m
         if not matched then matched = sub(name, pos) end
      end
      local dot = find(name, ".", pos, true)
      if not dot then break end
      pos = dot + 1
   end
   return mask, matched
end

-- Match a name against a set (table domain -> true) with suffix semantics.
function M.match_set(name, set)
   if not set or next(set) == nil then return nil end
   local pos = 1
   while true do
      local s = sub(name, pos)
      if set[s] then return s end
      local dot = find(name, ".", pos, true)
      if not dot then return nil end
      pos = dot + 1
   end
end

function M.stats() return stats end
function M.set_index(t, n) index = t stats = { entries = n or 0, built_at = os.time() } end

return M
