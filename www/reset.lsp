<?lsp
local W = require "shadns.web"
local auth = require "shadns.auth"
local c = W.page(_ENV, { title = "Choose a new password", no_csrf = true })
if not c then return end
local token = request:data("t")
local t = auth.peek_token("reset", token)
local err
if t and c.method == "POST" then
   local pw = request:data("password") or ""
   if auth.password_problem(pw) then err = auth.password_problem(pw)
   elseif pw ~= request:data("password2") then err = "Passwords do not match."
   else
      t = auth.consume_token("reset", token)
      if t then
         auth.set_password(t.user_id, pw)
         require("shadns.db").exec("UPDATE users SET email_verified=1 WHERE id=?", t.user_id)
         auth.audit({ user_id = t.user_id }, nil, "password_reset", nil, require("shadns.net").client_ip(request))
         response:sendredirect("/login.lsp?msg=" .. W.qs("Password updated. Please sign in."))
         return
      end
   end
end
W.header(c)
?>
<div class="narrow card">
  <h1>Choose a new password</h1>
  <?lsp if not t then ?>
    <div class="flash err">This reset link is invalid or has expired.</div><a href="/forgot.lsp">Request a new link</a>
  <?lsp else ?>
    <?lsp if err then ?><div class="flash err" role="alert"><?lsp=W.e(err)?></div><?lsp end ?>
    <form method="post">
      <input type="hidden" name="t" value="<?lsp=W.e(token)?>">
      <label for="password">New password</label>
      <input id="password" type="password" name="password" autocomplete="new-password" minlength="10" required>
      <label for="password2">Confirm password</label>
      <input id="password2" type="password" name="password2" autocomplete="new-password" required>
      <div class="row" style="margin-top:18px"><button type="submit">Update password</button></div>
    </form>
  <?lsp end ?>
</div>
<?lsp W.footer(c) ?>
