-- Mailgun Messages API. cfg: api_key, domain, region = "us"|"eu"
local http = require "shadns.mail.http"
local M = {}
function M.send(cfg, msg)
   local base = cfg.region == "eu" and "https://api.eu.mailgun.net" or "https://api.mailgun.net"
   local fields = { { "from", msg.from }, { "to", msg.to }, { "subject", msg.subject }, { "text", msg.text or "" } }
   if msg.html then fields[#fields + 1] = { "html", msg.html } end
   local status, resp = http.post(base .. "/v3/" .. (cfg.domain or "") .. "/messages",
      { ["Content-Type"] = "application/x-www-form-urlencoded" }, http.urlencode(fields),
      { user = "api", password = cfg.api_key })
   if status ~= 200 then error("Mailgun HTTP " .. tostring(status) .. ": " .. tostring(resp)) end
   return true
end
return M
