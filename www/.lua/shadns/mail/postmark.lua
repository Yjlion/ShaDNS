-- Postmark Email API. cfg: api_key (server token), stream (optional)
local http = require "shadns.mail.http"
local M = {}
function M.send(cfg, msg)
   local body = ba.json.encode { From = msg.from, To = msg.to, Subject = msg.subject, TextBody = msg.text,
      HtmlBody = msg.html, MessageStream = (cfg.stream ~= "" and cfg.stream) or "outbound" }
   local status, resp = http.post("https://api.postmarkapp.com/email",
      { ["X-Postmark-Server-Token"] = cfg.api_key or "", ["Content-Type"] = "application/json", Accept = "application/json" }, body)
   if status ~= 200 then error("Postmark HTTP " .. tostring(status) .. ": " .. tostring(resp)) end
   return true
end
return M
