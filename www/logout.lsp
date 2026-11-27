<?lsp
local W = require "shadns.web"
local c = W.page(_ENV, {})
if not c then return end
if c.method == "POST" then require("shadns.auth").logout(_ENV) end
response:sendredirect("/login.lsp")
?>
