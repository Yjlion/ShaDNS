-- Static configuration from mako.conf (`shadns = { ... }` table) merged over
-- defaults. Runtime-editable settings live in the DB (see settings.lua).
local M = {}

local defaults = {
   node = nil,                       -- cluster node name (defaults to hostname)
   base_url = nil,                   -- public portal URL, e.g. https://dns.example.com
   portal_host = nil,                -- hostname serving the portal (nil = any)
   datadir = nil,                    -- where SQLite, list cache live (default: mako home)
   secret_key = nil,                 -- 64 hex chars; encrypts stored secrets (REQUIRED in prod)
   db = { driver = "sqlite", path = "shadns" },
   signup = "open",                  -- open | invite | closed
   cache_size = 20000,
   upstream = { kind = "udp", servers = { "1.1.1.1", "9.9.9.9" }, timeout_ms = 2000 },
   blocklists = {
      base_url = "https://dbl.ipfire.org/lists/",
      refresh_minutes = 360,          -- IPFire asks for <= 1 fetch/hour; default every 6h
   },
   acme = nil,                       -- { email=, production=false, acceptTerms=true }
   trust_proxy = false,              -- true: trust X-Forwarded-For/-Proto from loopback + private ranges
   trusted_proxies = nil,            -- or an explicit list: { "127.0.0.1", "10.0.0.0/8", "fd00::/8" }
   log_flush_seconds = 5,
   dev = false,
}

local function merge(dst, src)
   for k, v in pairs(src) do
      if type(v) == "table" and type(dst[k]) == "table" and #v == 0 then
         merge(dst[k], v)
      else
         dst[k] = v
      end
   end
   return dst
end

local function deepcopy(t)
   if type(t) ~= "table" then return t end
   local r = {}
   for k, v in pairs(t) do r[k] = deepcopy(v) end
   return r
end

function M.load(conf)
   if not conf then
      local ok, lc = pcall(require, "loadconf")
      conf = ok and lc or {}
   end
   local c = merge(deepcopy(defaults), conf.shadns or {})
   if not c.node then
      local h = os.getenv("HOSTNAME")
      c.node = h or "node1"
   end
   for k, v in pairs(c) do M[k] = v end
   M.raw = conf
   return M
end

return M
