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

function M.valid(slug) return M.bit[slug] ~= nil end

return M
