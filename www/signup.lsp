<?lsp
local W = require "shadns.web"
local auth = require "shadns.auth"
local db = require "shadns.db"
local util = require "shadns.util"
local service = require "shadns.service"
local config = require "shadns.config"
local c = W.page(_ENV, { title = "Create account", no_csrf = true })
if not c then return end
if c.user then response:sendredirect("/app/") return end
local first = (tonumber(db.scalar("SELECT COUNT(*) AS n FROM users")) or 0) == 0
if not first and require("shadns.settings").get("signup", config.signup) ~= "open" then
   W.header(c) ?><div class="narrow card"><h1>Sign-up is closed</h1><p class="sub">Ask an administrator for an invitation.</p></div><?lsp W.footer(c) return
end
local err
if c.method == "POST" then
   local email = (request:data("email") or ""):lower()
   local pw = request:data("password") or ""
   local orgname = util.trim(request:data("org") or "")
   if not util.valid_email(email) then err = "Enter a valid email address."
   elseif auth.find_user_by_email(email) then err = "An account with that email already exists."
   elseif auth.password_problem(pw) then err = auth.password_problem(pw)
   elseif pw ~= request:data("password2") then err = "Passwords do not match."
   elseif #orgname < 2 then err = "Enter an organization name."
   elseif not auth.rate_ok("signup:" .. (require("shadns.net").client_ip(request) or "?"), 5, 3600) then err = "Too many sign-ups from your address."
   else
      local uid = auth.create_user(email, pw, { superadmin = first, verified = first, name = util.trim(request:data("name") or "") })
      local org_id = service.create_org(orgname, uid)
      if org_id then service.create_profile(org_id, "Default") end
      if not first then
         local token = auth.issue_token("verify", { user_id = uid }, 3 * 86400)
         require("shadns.mail").send(email, "verify", { url = (config.base_url or "") .. "/verify.lsp?t=" .. token })
      end
      auth.start_session(request, response, uid)
      response:sendredirect("/app/?msg=" .. W.qs(first and "Welcome! You are the platform administrator." or "Welcome! Check your inbox to confirm your email."))
      return
   end
end
W.header(c)
?>
<div class="narrow">
  <div class="card">
    <h1><?lsp=first and "Set up ShaDNS" or "Create your account"?></h1>
    <p class="sub"><?lsp=first and "This first account becomes the platform administrator." or "Start filtering DNS for your devices and network."?></p>
    <?lsp if err then ?><div class="flash err" role="alert"><?lsp=W.e(err)?></div><?lsp end ?>
    <form method="post">
      <label for="name">Your name</label>
      <input id="name" type="text" name="name" autocomplete="name" value="<?lsp=W.e(request:data("name") or "")?>">
      <label for="email">Email</label>
      <input id="email" type="email" name="email" autocomplete="username" required value="<?lsp=W.e(request:data("email") or "")?>">
      <label for="org">Organization</label>
      <input id="org" type="text" name="org" required placeholder="e.g. Smith Family, Acme Inc." value="<?lsp=W.e(request:data("org") or "")?>">
      <label for="password">Password</label>
      <input id="password" type="password" name="password" autocomplete="new-password" minlength="10" required>
      <p class="hint">At least 10 characters.</p>
      <label for="password2">Confirm password</label>
      <input id="password2" type="password" name="password2" autocomplete="new-password" required>
      <div class="row" style="margin-top:18px"><button type="submit">Create account</button></div>
    </form>
  </div>
  <?lsp if not first then ?><p class="sub" style="text-align:center">Already have an account? <a href="/login.lsp">Sign in</a></p><?lsp end ?>
</div>
<?lsp W.footer(c) ?>
