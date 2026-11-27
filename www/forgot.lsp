<?lsp
local W = require "shadns.web"
local auth = require "shadns.auth"
local config = require "shadns.config"
local c = W.page(_ENV, { title = "Reset password", no_csrf = true })
if not c then return end
local sent
if c.method == "POST" then
   local email = (request:data("email") or ""):lower()
   if auth.rate_ok("reset:" .. (require("shadns.net").client_ip(request) or "?"), 10, 3600) and auth.rate_ok("reset:" .. email, 3, 3600) then
      local u = auth.find_user_by_email(email)
      if u and tonumber(u.disabled) ~= 1 then
         local token = auth.issue_token("reset", { user_id = u.id }, 3600)
         require("shadns.mail").send(u.email, "reset", { url = (config.base_url or "") .. "/reset.lsp?t=" .. token })
      end
   end
   sent = true -- same response whether or not the account exists
end
W.header(c)
?>
<div class="narrow card">
  <h1>Reset password</h1>
  <?lsp if sent then ?>
    <div class="flash ok">If an account exists for that address, we've sent a reset link. It is valid for 1 hour.</div>
    <a href="/login.lsp">Back to sign in</a>
  <?lsp else ?>
    <p class="sub">Enter your email and we'll send you a reset link.</p>
    <form method="post">
      <label for="email">Email</label>
      <input id="email" type="email" name="email" required autocomplete="username">
      <div class="row" style="margin-top:18px"><button type="submit">Send reset link</button><a href="/login.lsp">Cancel</a></div>
    </form>
  <?lsp end ?>
</div>
<?lsp W.footer(c) ?>
