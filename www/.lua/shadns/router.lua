-- Map an incoming DoH request (Host header + path) to a domain and profile.
--
-- Supported forms:
--   https://<host>/dns-query                   -> domain default profile (open mode)
--   https://<host>/dns-query/<pid>             -> profile <pid>
--   https://<pid>.<host>/dns-query             -> profile <pid> (subdomain_profiles)
--
-- Returns: { domain=row, profile=compiled|nil } or nil, http_status, message
local profiles = require "shadns.profiles"

local M = {}

local function strip_port(host)
   if not host then return nil end
   host = host:lower()
   if host:sub(1, 1) == "[" then return host:match("^(%b[])") end
   return (host:gsub(":%d+$", ""))
end
M.strip_port = strip_port

-- `relpath` is the path below /dns-query/ ("" or "<pid>" or "<pid>/<device>")
function M.resolve(host, relpath)
   host = strip_port(host) or ""
   local domain = profiles.domain(host)
   local sub_pid
   if not domain then
      local first, rest = host:match("^([^.]+)%.(.+)$")
      if first then
         local parent = profiles.domain(rest)
         if parent and parent.subdomain_profiles then
            domain, sub_pid = parent, first
         end
      end
   end
   if not domain then
      -- Unknown host: fall back to a catch-all "*" domain entry if configured
      domain = profiles.domain("*")
      if not domain then return nil, 404, "unknown host" end
   end

   local pid = relpath and relpath:match("^([%w]+)") or nil
   if pid == "" then pid = nil end
   pid = pid or sub_pid
   if pid then
      local p = profiles.by_pid(pid:lower())
      if not p then return nil, 404, "unknown profile" end
      return { domain = domain, profile = p, pid = pid }
   end
   if domain.mode == "open" and domain.default_profile_id then
      local p = profiles.by_id(domain.default_profile_id)
      if p then return { domain = domain, profile = p } end
   end
   if domain.mode == "open" then
      return { domain = domain, profile = nil }   -- unfiltered open resolver
   end
   return nil, 403, "profile required"
end

return M
