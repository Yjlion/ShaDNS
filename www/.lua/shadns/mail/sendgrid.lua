-- SendGrid v3 Mail Send API. cfg: api_key
local http = require "shadns.mail.http"
local mail = require "shadns.mail"
local M = {}
function M.send(cfg, msg)
   local fname, faddr = mail.parse_address(msg.from)
   local content = { { type = "text/plain", value = msg.text or "" } }
   if msg.html then content[#content + 1] = { type = "text/html", value = msg.html } end
   local body = ba.json.encode {
      personalizations = { { to = { { email = msg.to } } } },
      from = { email = faddr, name = fname }, subject = msg.subject, content = content,
   }
   local status, resp = http.post("https://api.sendgrid.com/v3/mail/send",
      { ["Authorization"] = "Bearer " .. (cfg.api_key or ""), ["Content-Type"] = "application/json" }, body)
   if status ~= 202 and status ~= 200 then error("SendGrid HTTP " .. tostring(status) .. ": " .. tostring(resp)) end
   return true
end
return M
