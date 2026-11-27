<?lsp
local W = require "shadns.web"
local auth = require "shadns.auth"
local c = W.page(_ENV, { title = "Confirm email", no_csrf = true })
if not c then return end
local t = auth.consume_token("verify", request:data("t"))
if t then require("shadns.db").exec("UPDATE users SET email_verified=1 WHERE id=?", t.user_id) end
W.header(c)
?>
<div class="narrow card">
  <h1>Email confirmation</h1>
  <?lsp if t then ?><div class="flash ok">Your email address is confirmed.</div><?lsp else ?>
  <div class="flash err">This confirmation link is invalid or has expired.</div><?lsp end ?>
  <a class="btn" href="/app/">Continue</a>
</div>
<?lsp W.footer(c) ?>
