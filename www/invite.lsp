<?lsp
local W = require "shadns.web"
local auth = require "shadns.auth"
local db = require "shadns.db"
local util = require "shadns.util"
local c = W.page(_ENV, { title = "Accept invitation", no_csrf = true })
if not c then return end
local token = request:data("t")
local t = auth.peek_token("invite", token)
local org = t and db.one("SELECT * FROM orgs WHERE id=?", t.org_id)
local existing = t and auth.find_user_by_email(t.email)
local err
if t and org and c.method == "POST" then
   local uid
   if c.user and c.user.email == t.email then
      uid = c.user.id
   elseif existing then
      local u, msg = auth.authenticate(request, t.email, request:data("password"))
      if u then uid = u.id else err = msg end
   else
      local pw = request:data("password") or ""
      if auth.password_problem(pw) then err = auth.password_problem(pw)
      elseif pw ~= request:data("password2") then err = "Passwords do not match."
      else uid = auth.create_user(t.email, pw, { verified = true, name = util.trim(request:data("name") or "") }) end
   end
   if uid and not err and auth.consume_token("invite", token) then
      if not auth.role(uid, org.id) then
         db.must("INSERT INTO memberships(org_id, user_id, role, created_at) VALUES(?,?,?,?)", org.id, uid, t.role or "member", os.time())
      end
      if not c.user then auth.start_session(request, response, uid) end
      local s = auth.current(_ENV)
      response:sendredirect("/app/?org=" .. org.id .. "&msg=" .. W.qs("You joined " .. org.name .. "."))
      return
   end
end
W.header(c)
?>
<div class="narrow card">
  <h1>Join <?lsp=W.e(org and org.name or "organization")?></h1>
  <?lsp if not (t and org) then ?>
    <div class="flash err">This invitation is invalid, already used or expired.</div>
  <?lsp else ?>
    <p class="sub">You were invited as <strong><?lsp=W.e(t.role)?></strong> using <strong><?lsp=W.e(t.email)?></strong>.</p>
    <?lsp if err then ?><div class="flash err" role="alert"><?lsp=W.e(err)?></div><?lsp end ?>
    <form method="post">
      <input type="hidden" name="t" value="<?lsp=W.e(token)?>">
      <?lsp if c.user and c.user.email == t.email then ?>
      <?lsp elseif existing then ?>
        <label for="password">Password for <?lsp=W.e(t.email)?></label>
        <input id="password" type="password" name="password" autocomplete="current-password" required>
      <?lsp else ?>
        <label for="name">Your name</label><input id="name" type="text" name="name" autocomplete="name">
        <label for="password">Choose a password</label>
        <input id="password" type="password" name="password" autocomplete="new-password" minlength="10" required>
        <label for="password2">Confirm password</label>
        <input id="password2" type="password" name="password2" autocomplete="new-password" required>
      <?lsp end ?>
      <div class="row" style="margin-top:18px"><button type="submit">Accept invitation</button></div>
    </form>
  <?lsp end ?>
</div>
<?lsp W.footer(c) ?>
