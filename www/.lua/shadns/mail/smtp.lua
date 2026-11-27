-- SMTP via Mako's socket.mail (STARTTLS on 587, implicit TLS on 465).
-- cfg: host, port, user, password, security = "starttls"|"tls"|"none"
local M = {}

function M.send(cfg, msg)
   require "socket.mail"
   local security = cfg.security or "starttls"
   local m = socket.mail {
      server = cfg.host, port = tonumber(cfg.port) or (security == "tls" and 465 or 587),
      user = (cfg.user ~= "" and cfg.user) or nil, password = (cfg.password ~= "" and cfg.password) or nil,
      shark = security ~= "none" and ba.sharkclient() or nil,
      starttls = security == "starttls",
   }
   local ok, err = m:send { from = msg.from, to = msg.to, subject = msg.subject,
      txtbody = msg.text, htmlbody = msg.html, charset = "UTF-8" }
   if not ok then error("SMTP: " .. tostring(err)) end
   return true
end

return M
