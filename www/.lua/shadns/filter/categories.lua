-- Category catalog. Slugs match the IPFire DBL list slugs
-- (https://www.ipfire.org/dbl). Bit positions are stable: never reorder,
-- only append.
local M = {}

M.list = {
   { slug = "ads",            name = "Advertising",       desc = "Advertising, tracking and ad delivery" },
   { slug = "dating",         name = "Dating",            desc = "Dating and matchmaking" },
   { slug = "doh",            name = "DNS-over-HTTPS",    desc = "Public DoH resolvers (prevents filter bypass)" },
   { slug = "dynamic-dns",    name = "Dynamic DNS",       desc = "Dynamic DNS providers and their domains" },
   { slug = "gambling",       name = "Gambling",          desc = "Online gambling and betting" },
   { slug = "games",          name = "Games",             desc = "Online gaming" },
   { slug = "malware",        name = "Malware",           desc = "Malicious software distribution" },
   { slug = "phishing",       name = "Phishing",          desc = "Credential theft and fraud" },
   { slug = "piracy",         name = "Piracy",            desc = "Copyright-infringing downloads" },
   { slug = "porn",           name = "Pornography",       desc = "Adult content" },
   { slug = "shopping",       name = "Shopping",          desc = "E-commerce and retail" },
   { slug = "smart-tv",       name = "Smart TV",          desc = "Smart TV telemetry" },
   { slug = "social",         name = "Social Networks",   desc = "Social media platforms" },
   { slug = "streaming",      name = "Streaming",         desc = "Music, video on demand and live streaming" },
   { slug = "url-shorteners", name = "URL Shorteners",    desc = "URL shorteners and redirectors" },
   { slug = "violence",       name = "Violence",          desc = "Violent or extremist content" },
   { slug = "vpn-proxies",    name = "VPN & Proxies",     desc = "VPN, proxy and tunnelling services" },
}

M.bit = {}
M.by_slug = {}
for i, c in ipairs(M.list) do
   c.bit = 1 << (i - 1)
   M.bit[c.slug] = c.bit
   M.by_slug[c.slug] = c
end

function M.mask_of(slugs)
   local m = 0
   for _, s in ipairs(slugs) do m = m | (M.bit[s] or 0) end
   return m
end

function M.slugs_of(mask)
   local t = {}
   for _, c in ipairs(M.list) do
      if mask & c.bit ~= 0 then t[#t + 1] = c.slug end
   end
   return t
end

-- Comma-separated slugs of `mask` for the query log, with `first` (the
-- blocking category) leading. nil when there are none.
function M.text(mask, first)
   local t = first and M.bit[first] and { first } or {}
   if mask and mask ~= 0 then
      for _, c in ipairs(M.list) do
         if mask & c.bit ~= 0 and c.slug ~= first then t[#t + 1] = c.slug end
      end
   end
   return #t > 0 and table.concat(t, ",") or nil
end

-- Parse a stored log value back into slugs (unknown slugs are kept).
function M.split(text)
   local t = {}
   for s in tostring(text or ""):gmatch("[^,]+") do t[#t + 1] = s end
   return t
end

-- Display labels for query-log reasons.
M.REASONS = {
   allowlist = "allowlist", denylist = "denylist", category = "category", safesearch = "safe search",
   allowed_category = "allowed category", essentials = "essentials", not_allowed = "not on allowlist",
   ["cname:denylist"] = "CNAME denylist", ["cname:category"] = "CNAME category",
}

-- Label for a stats key (category slug or reason).
function M.label(key)
   local c = M.by_slug[key]
   if c then return c.name end
   local r = M.REASONS[key]
   return r and (r:sub(1, 1):upper() .. r:sub(2)) or key
end

function M.valid(slug) return M.bit[slug] ~= nil end

return M
