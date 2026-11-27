<?lsp
local W = require "shadns.web"
local auth = require "shadns.auth"
local db = require "shadns.db"
local c = W.page(_ENV, { title = "Sign in", no_csrf = true })
if not c then return end
if c.user then response:sendredirect(W.safe_next(request:data("next"))) return end
-- First run: no users yet -> setup
if (tonumber(db.scalar("SELECT COUNT(*) AS n FROM users")) or 0) == 0 then response:sendredirect("/signup.lsp") return end
local err
if c.method == "POST" then
   local u, msg = auth.authenticate(request, request:data("email"), request:data("password"))
   if u then
      auth.start_session(request, response, u.id)
      auth.audit({ user_id = u.id }, nil, "login", nil, require("shadns.net").client_ip(request))
      response:sendredirect(W.safe_next(request:data("next")))
      return
   end
   err = msg
end
local signup = require("shadns.settings").get("signup", require("shadns.config").signup)
W.header(c)
?>
<div class="narrow">
  <div class="card">
    <h1>Sign in</h1>
    <p class="sub">to manage your DNS filtering profiles</p>
    <?lsp if err then ?><div class="flash err" role="alert"><?lsp=W.e(err)?></div><?lsp end ?>
    <form method="post">
      <input type="hidden" name="next" value="<?lsp=W.e(request:data("next") or "")?>">
      <label for="email">Email</label>
      <input id="email" type="email" name="email" autocomplete="username" required value="<?lsp=W.e(request:data("email") or "")?>">
      <label for="password">Password</label>
      <input id="password" type="password" name="password" autocomplete="current-password" required>
      <div class="row" style="margin-top:18px"><button type="submit">Sign in</button><span class="spacer"></span><a href="/forgot.lsp">Forgot password?</a></div>
    </form>
  </div>
  <?lsp if signup == "open" then ?><p class="sub" style="text-align:center">No account? <a href="/signup.lsp">Create one</a></p><?lsp end ?>
</div>
<?lsp W.footer(c) ?>
