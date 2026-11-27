<?lsp
local W = require "shadns.web"
local auth = require "shadns.auth"
local crypto = require "shadns.crypto"
local db = require "shadns.db"
local c = W.page(_ENV, { auth = true, title = "Account" })
if not c then return end
if c.method == "POST" then
   local a = request:data("action")
   if a == "password" then
      local u = c.user
      if not crypto.verify_password(request:data("current") or "", u.pw_hash, u.pw_salt, tonumber(u.pw_iter)) then
         W.redirect(c, "/app/account.lsp", nil, "Current password is incorrect.") return end
      local pw = request:data("password") or ""
      local prob = auth.password_problem(pw)
      if prob then W.redirect(c, "/app/account.lsp", nil, prob) return end
      if pw ~= request:data("password2") then W.redirect(c, "/app/account.lsp", nil, "Passwords do not match.") return end
      auth.set_password(u.id, pw)
      auth.start_session(request, response, u.id)
      auth.audit(c.session, nil, "password_change", nil, require("shadns.net").client_ip(request))
      W.redirect(c, "/app/account.lsp", "Password changed. Other sessions were signed out.")
   elseif a == "profile" then
      db.exec("UPDATE users SET name=? WHERE id=?", (request:data("name") or ""):sub(1, 100), c.user.id)
      W.redirect(c, "/app/account.lsp", "Saved.")
   end
   return
end
W.header(c)
?>
<h1>Account</h1><p class="sub"><?lsp=W.e(c.user.email)?><?lsp=tonumber(c.user.email_verified) == 1 and "" or " · email not confirmed"?></p>
<div class="grid g2">
<form method="post" class="card"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="profile"><h2>Profile</h2>
<label for="name">Name</label><input id="name" type="text" name="name" value="<?lsp=W.e(c.user.name or "")?>">
<div class="row" style="margin-top:14px"><button type="submit">Save</button></div></form>
<form method="post" class="card"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="password"><h2>Change password</h2>
<label for="current">Current password</label><input id="current" type="password" name="current" autocomplete="current-password" required>
<label for="password">New password</label><input id="password" type="password" name="password" autocomplete="new-password" minlength="10" required>
<label for="password2">Confirm new password</label><input id="password2" type="password" name="password2" autocomplete="new-password" required>
<div class="row" style="margin-top:14px"><button type="submit">Change password</button></div></form>
</div>
<div class="card"><h2>Organizations</h2><table><tbody>
<?lsp for _, o in ipairs(c.orgs) do ?><tr><td><a href="/app/?org=<?lsp=o.id?>"><?lsp=W.e(o.name)?></a></td><td><span class="badge"><?lsp=W.e(o.role)?></span></td></tr><?lsp end ?>
</tbody></table><div class="row" style="margin-top:12px"><a class="btn secondary" href="/app/org-new.lsp">New organization</a></div></div>
<?lsp W.footer(c) ?>
