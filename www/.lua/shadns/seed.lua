-- First-run data: default upstreams, blocklist rows, bootstrap domains.
local db = require "shadns.db"
local config = require "shadns.config"
local categories = require "shadns.filter.categories"

local M = {}

local UPSTREAMS = {
   { "Cloudflare (UDP)", "udp", '["1.1.1.1","1.0.0.1"]' },
   { "Quad9 (UDP, malware filtering)", "udp", '["9.9.9.9","149.112.112.112"]' },
   { "Quad9 (DoH)", "doh", '["https://dns.quad9.net/dns-query"]' },
   { "Cloudflare (DoH)", "doh", '["https://cloudflare-dns.com/dns-query"]' },
   { "Local resolver (127.0.0.1)", "udp", '["127.0.0.1:53"]' },
}

function M.run()
   local now = os.time()
   if (tonumber(db.scalar("SELECT COUNT(*) AS n FROM upstreams")) or 0) == 0 then
      for _, u in ipairs(UPSTREAMS) do
         db.must("INSERT INTO upstreams(name, kind, servers, timeout_ms, created_at) VALUES(?,?,?,?,?)",
            u[1], u[2], u[3], 2000, now)
      end
   end
   for _, c in ipairs(categories.list) do
      db.upsert("blocklists", { "slug" }, { "slug" }, {}, { c.slug })
   end
   -- Domains declared in mako.conf (shadns.domains = { {hostname=, mode=} })
   for _, d in ipairs(config.domains or {}) do
      if d.hostname and not db.one("SELECT id FROM domains WHERE hostname=?", d.hostname:lower()) then
         db.must("INSERT INTO domains(hostname, mode, subdomain_profiles, cert_source, wildcard, created_at) VALUES(?,?,?,?,?,?)",
            d.hostname:lower(), d.mode or "restricted", d.subdomain_profiles and 1 or 0, d.cert_source or "acme",
            d.wildcard and 1 or 0, now)
      end
   end
   if config.dev and not db.one("SELECT id FROM domains WHERE hostname='localhost'") then
      db.must("INSERT INTO domains(hostname, mode, subdomain_profiles, cert_source, wildcard, created_at) VALUES('localhost','open',1,'none',0,?)", now)
   end
end

return M
