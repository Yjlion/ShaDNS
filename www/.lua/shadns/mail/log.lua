-- Development provider: writes mail to the server trace log instead of sending.
local M = {}
function M.send(_, msg)
   tracep(false, 5, string.format("[mail:log] To: %s | Subject: %s\n%s", msg.to, msg.subject, msg.text or ""))
   return true
end
return M
