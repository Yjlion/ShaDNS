-- Public Suffix List: registrable domain (eTLD+1) computation.
-- Rules are loaded from the PSL file (downloaded into <datadir>/psl.dat by the
-- AI job) with a small built-in fallback for common multi-label suffixes.
local M = {}

local rules, wild, except = {}, {}, {}

local FALLBACK = [[
co.uk
org.uk
ac.uk
gov.uk
com.au
net.au
org.au
co.nz
co.jp
ne.jp
or.jp
com.br
com.cn
com.mx
co.za
co.in
com.tr
com.sg
com.hk
github.io
blogspot.com
herokuapp.com
cloudfront.net
azurewebsites.net
appspot.com
]]

function M.load(text)
   rules, wild, except = {}, {}, {}
   for line in text:gmatch("[^\r\n]+") do
      local r = line:match("^%s*([^%s/][^%s]*)")
      if r then
         r = r:lower()
         if r:sub(1, 1) == "!" then except[r:sub(2)] = true
         elseif r:sub(1, 2) == "*." then wild[r:sub(3)] = true
         else rules[r] = true end
      end
   end
end

M.load(FALLBACK)

-- Returns the registrable domain for `name`, or nil if `name` is itself a
-- public suffix. Unknown TLDs are treated as single-label suffixes.
function M.registrable(name)
   name = name:lower():gsub("%.$", "")
   local labels = {}
   for l in name:gmatch("[^.]+") do labels[#labels + 1] = l end
   local n = #labels
   if n < 2 then return nil end
   -- find longest matching public suffix (in labels)
   local suffix_len = 1
   for i = 1, n do
      local cand = table.concat(labels, ".", i)
      local len = n - i + 1
      if except[cand] then suffix_len = len - 1 break end
      if rules[cand] then suffix_len = math.max(suffix_len, len) break end
      local parent = i < n and table.concat(labels, ".", i + 1) or nil
      if parent and wild[parent] then suffix_len = math.max(suffix_len, len) break end
   end
   if suffix_len >= n then return nil end
   return table.concat(labels, ".", n - suffix_len)
end

return M
