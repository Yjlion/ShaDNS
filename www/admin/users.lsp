<?lsp
local W = require "shadns.web"
local db = require "shadns.db"
local auth = require "shadns.auth"
local config = require "shadns.config"
local c = W.page(_ENV, { admin = true, title = "Users", nav = "admin" })
if not c then return end
local back = "/admin/users.lsp"
if c.method == "POST" then
   local a = request:data("action")
   local uid = tonumber(request:data("user"))
   if uid == c.user.id and (a == "toggle_admin" or a == "toggle_disabled") then W.redirect(c, back, nil, "You cannot change your own account here.") return end
   if a == "toggle_admin" then
      db.exec("UPDATE users SET is_superadmin=1-is_superadmin WHERE id=?", uid)
      auth.audit(c.session, nil, "toggle_superadmin", tostring(uid), require("shadns.net").client_ip(request))
      W.redirect(c, back, "Updated.")
   elseif a == "toggle_disabled" then
      db.exec("UPDATE users SET disabled=1-disabled WHERE id=?", uid)
      db.exec("DELETE FROM sessions WHERE user_id=?", uid)
      auth.audit(c.session, nil, "toggle_disabled", tostring(uid), require("shadns.net").client_ip(request))
      W.redirect(c, back, "Updated.")
   elseif a == "reset" then
      local u = auth.user(uid)
      if u then
         local token = auth.issue_token("reset", { user_id = u.id }, 3600)
         require("shadns.mail").send(u.email, "reset", { url = (config.base_url or "") .. "/reset.lsp?t=" .. token })
      end
      W.redirect(c, back, "Password reset email queued.")
   elseif a == "org_limit" then
      db.exec("UPDATE orgs SET max_profiles=? WHERE id=?", math.max(1, tonumber(request:data("max")) or 10), tonumber(request:data("org")))
      W.redirect(c, back, "Limit updated.")
   end
   return
end
local q = request:data("q") or ""
local users = db.query("SELECT * FROM users WHERE email LIKE ? ORDER BY created_at DESC LIMIT 200", "%" .. q:gsub("[%%_]", "") .. "%") or {}
local orgs = db.query("SELECT o.*, (SELECT COUNT(*) FROM memberships m WHERE m.org_id=o.id) AS members, (SELECT COUNT(*) FROM profiles p WHERE p.org_id=o.id) AS profiles FROM orgs o ORDER BY o.name LIMIT 500") or {}
local audit = db.query("SELECT a.*, u.email FROM audit_log a LEFT JOIN users u ON u.id=a.user_id ORDER BY a.id DESC LIMIT 30") or {}
W.header(c)
?>
<h1>Users &amp; organizations</h1><p class="sub">Platform-wide account management.</p>
<?lsp W.admin_tabs(c, "users") ?>
<div class="card"><form method="get" class="row"><input type="text" name="q" value="<?lsp=W.e(q)?>" placeholder="Search email" aria-label="Search email" style="max-width:300px"><button type="submit">Search</button></form>
<div class="tablewrap" style="margin-top:10px"><table><thead><tr><th>Email</th><th>Created</th><th>Last sign-in</th><th>Status</th><th></th></tr></thead><tbody>
<?lsp for _, u in ipairs(users) do ?><tr><td><?lsp=W.e(u.email)?> <?lsp if tonumber(u.is_superadmin) == 1 then ?><span class="badge warn">superadmin</span><?lsp end ?></td><td><?lsp=W.fmt_time(u.created_at)?></td><td><?lsp=W.fmt_time(u.last_login_at)?></td>
<td><?lsp=tonumber(u.disabled) == 1 and '<span class="badge err">disabled</span>' or (tonumber(u.email_verified) == 1 and '<span class="badge ok">verified</span>' or '<span class="badge">unverified</span>')?></td>
<td style="text-align:right;white-space:nowrap"><?lsp if u.id ~= c.user.id then ?>
<form method="post" class="inline"><?lsp=W.csrf(c)?><input type="hidden" name="user" value="<?lsp=u.id?>"><input type="hidden" name="action" value="reset"><button class="secondary sm">Send reset</button></form>
<form method="post" class="inline"><?lsp=W.csrf(c)?><input type="hidden" name="user" value="<?lsp=u.id?>"><input type="hidden" name="action" value="toggle_admin"><button class="secondary sm" data-confirm="Change superadmin status?"><?lsp=tonumber(u.is_superadmin) == 1 and "Revoke admin" or "Make admin"?></button></form>
<form method="post" class="inline"><?lsp=W.csrf(c)?><input type="hidden" name="user" value="<?lsp=u.id?>"><input type="hidden" name="action" value="toggle_disabled"><button class="danger sm"><?lsp=tonumber(u.disabled) == 1 and "Enable" or "Disable"?></button></form>
<?lsp end ?></td></tr><?lsp end ?></tbody></table></div></div>
<div class="card"><h2>Organizations</h2><div class="tablewrap"><table><thead><tr><th>Name</th><th>Members</th><th>Profiles</th><th>Profile limit</th></tr></thead><tbody>
<?lsp for _, o in ipairs(orgs) do ?><tr><td><a href="/app/?org=<?lsp=o.id?>"><?lsp=W.e(o.name)?></a> <span class="hint mono"><?lsp=W.e(o.slug)?></span></td><td><?lsp=o.members?></td><td><?lsp=o.profiles?></td>
<td><form method="post" class="row"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="org_limit"><input type="hidden" name="org" value="<?lsp=o.id?>"><input type="number" name="max" value="<?lsp=o.max_profiles?>" min="1" style="width:90px" aria-label="Profile limit"><button class="secondary sm">Set</button></form></td></tr><?lsp end ?>
</tbody></table></div></div>
<div class="card"><h2>Audit log</h2><div class="tablewrap"><table><thead><tr><th>Time</th><th>User</th><th>Action</th><th>Detail</th><th>IP</th></tr></thead><tbody>
<?lsp for _, a in ipairs(audit) do ?><tr><td><?lsp=W.fmt_time(a.ts)?></td><td><?lsp=W.e(a.email or "")?></td><td class="mono"><?lsp=W.e(a.action)?></td><td><?lsp=W.e(a.detail or "")?></td><td class="mono"><?lsp=W.e(a.ip or "")?></td></tr><?lsp end ?>
</tbody></table></div></div>
<?lsp W.footer(c) ?>
