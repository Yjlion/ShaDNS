-- Amazon SES v2 SendEmail via HTTPS + SigV4.
-- cfg: region, access_key, secret_key
local http = require "shadns.mail.http"
local sigv4 = require "shadns.mail.sigv4"
local M = {}

local prim = {
   sha256 = function(s) return ba.crypto.hash("sha256")(s)(true, "binary") end,
   hmac = function(k, s) return ba.crypto.hash("hmac", "sha256", k)(s)(true, "binary") end,
}

function M.send(cfg, msg)
   local region = cfg.region ~= "" and cfg.region or "us-east-1"
   local host = "email." .. region .. ".amazonaws.com"
   local body = { Simple = { Subject = { Data = msg.subject, Charset = "UTF-8" },
      Body = { Text = { Data = msg.text or "", Charset = "UTF-8" } } } }
   if msg.html then body.Simple.Body.Html = { Data = msg.html, Charset = "UTF-8" } end
   local payload = ba.json.encode { FromEmailAddress = msg.from, Destination = { ToAddresses = { msg.to } }, Content = body }
   local req = { method = "POST", host = host, path = "/v2/email/outbound-emails",
      headers = { ["content-type"] = "application/json" }, body = payload }
   local headers = sigv4.sign(req, { access_key = cfg.access_key, secret_key = cfg.secret_key,
      region = region, service = "ses" }, prim, os.date("!%Y%m%dT%H%M%SZ"))
   headers.host = nil -- httpc sets Host
   local status, resp = http.post("https://" .. host .. req.path, headers, payload)
   if status ~= 200 then error("SES HTTP " .. tostring(status) .. ": " .. tostring(resp)) end
   return true
end

return M
