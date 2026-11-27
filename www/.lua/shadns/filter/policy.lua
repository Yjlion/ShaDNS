-- Policy decision for a single query against a compiled profile.
--
-- Compiled profile shape (see profiles.compile):
--   { id=, block_mask=<int>, allow={domain=true}, deny={domain=true},
--     block_mode="nxdomain"|"zero_ip"|"custom_ip", block_ip4=, block_ip6=,
--     safesearch=bool }
local engine = require "shadns.filter.engine"
local categories = require "shadns.filter.categories"

local M = {}

-- Safe-search CNAME rewrites (domains operated by the vendors for this purpose).
M.SAFESEARCH = {
   ["www.google.com"] = "forcesafesearch.google.com",
   ["google.com"] = "forcesafesearch.google.com",
   ["www.bing.com"] = "strict.bing.com",
   ["duckduckgo.com"] = "safe.duckduckgo.com",
   ["www.duckduckgo.com"] = "safe.duckduckgo.com",
   ["www.youtube.com"] = "restrict.youtube.com",
   ["m.youtube.com"] = "restrict.youtube.com",
   ["youtubei.googleapis.com"] = "restrict.youtube.com",
   ["youtube.googleapis.com"] = "restrict.youtube.com",
   ["www.youtube-nocookie.com"] = "restrict.youtube.com",
}

-- Returns decision table:
--   { action="allow" } | { action="block", reason=, category=, matched= }
--   | { action="rewrite", target= }
function M.decide(profile, name)
   name = name:lower()
   local a = engine.match_set(name, profile.allow)
   if a then return { action = "allow", reason = "allowlist", matched = a } end
   local d = engine.match_set(name, profile.deny)
   if d then return { action = "block", reason = "denylist", matched = d } end
   if profile.block_mask and profile.block_mask ~= 0 then
      local mask, matched = engine.lookup(name)
      local hit = mask & profile.block_mask
      if hit ~= 0 then
         local slugs = categories.slugs_of(hit)
         return { action = "block", reason = "category", category = slugs[1], matched = matched }
      end
   end
   if profile.safesearch then
      local t = M.SAFESEARCH[name]
      if t then return { action = "rewrite", target = t, reason = "safesearch" } end
   end
   return { action = "allow" }
end

-- Returns mask of categories matching `name` regardless of profile
-- (used to detect "uncategorized" domains).
function M.categorized(name)
   local mask = engine.lookup(name)
   return mask ~= 0
end

return M
