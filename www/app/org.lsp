<?lsp
local W = require "shadns.web"
local db = require "shadns.db"
local auth = require "shadns.auth"
local crypto = require "shadns.crypto"
local service = require "shadns.service"
local settings = require "shadns.settings"
local config = require "shadns.config"
local c = W.page(_ENV, { org_role = "viewer", title = "Organization", nav = "org" })
if not c then return end
local org = c.org
local is_admin = W.can(c, "admin")
local is_owner = W.can(c, "owner")
local new_token
if c.method == "POST" then
   local a = request:data("action")
   local back = "/app/org.lsp"
   if not is_admin then W.redirect(c, back, nil, "Admin rights required.") return end
   if a == "invite" then
      local role = request:data("role")
      if role == "owner" and not is_owner then W.redirect(c, back, nil, "Only owners can invite owners.") return end
      local ok, err = service.invite(org, request:data("email"), role, c.user, config.base_url)
      auth.audit(c.session, org.id, "invite", request:data("email"), require("shadns.net").client_ip(request))
      W.redirect(c, back, ok and "Invitation sent." or nil, err)
   elseif a == "role" then
      local uid, role = tonumber(request:data("user")), request:data("role")
      if (role == "owner" or auth.role(uid, org.id) == "owner") and not is_owner then W.redirect(c, back, nil, "Only owners can change owners.") return end
      local ok, err = service.set_role(org.id, uid, role)
      W.redirect(c, back, ok and "Role updated." or nil, err)
   elseif a == "remove" then
      local uid = tonumber(request:data("user"))
      if auth.role(uid, org.id) == "owner" and not is_owner then W.redirect(c, back, nil, "Only owners can remove owners.") return end
      local ok, err = service.remove_member(org.id, uid)
      W.redirect(c, back, ok and "Member removed." or nil, err)
   elseif a == "revoke_invite" then
      db.exec("DELETE FROM tokens WHERE token_hash=? AND org_id=? AND kind='invite'", request:data("token"), org.id)
      W.redirect(c, back, "Invitation revoked.")
   elseif a == "rename" then
      local ok, err = service.rename_org(org.id, request:data("name"))
      settings.set("reports_optout_" .. org.id, request:data("reports") == nil)
      W.redirect(c, back, ok and "Saved." or nil, err)
   elseif a == "token" then
      local name = (request:data("name") or ""):sub(1, 60)
      if name == "" then W.redirect(c, back, nil, "Give the token a name.") return end
      local scopes = request:data("scope") == "write" and "write" or "read"
      local tok, hash = crypto.new_token(32)
      tok = "sdns_" .. tok
      hash = crypto.token_hash(tok)
      db.must("INSERT INTO api_tokens(org_id, name, token_hash, scopes, created_at) VALUES(?,?,?,?,?)", org.id, name, hash, scopes, os.time())
      new_token = tok
   elseif a == "del_token" then
      db.exec("DELETE FROM api_tokens WHERE id=? AND org_id=?", tonumber(request:data("id")), org.id)
      W.redirect(c, back, "Token deleted.")
   elseif a == "delete_org" then
      if not is_owner then W.redirect(c, back, nil, "Only owners can delete the organization.") return end
      if request:data("confirm") ~= org.slug then W.redirect(c, back, nil, "Type the organization slug to confirm.") return end
      service.delete_org(org.id)
      auth.audit(c.session, nil, "delete_org", org.slug, require("shadns.net").client_ip(request))
      W.redirect(c, "/app/account.lsp", "Organization deleted.")
   end
   if not new_token then return end
end
local members = service.members(org.id)
local invites = db.query("SELECT token_hash, email, role, expires_at FROM tokens WHERE kind='invite' AND org_id=? AND used_at IS NULL AND expires_at>?", org.id, os.time()) or {}
local tokens = db.query("SELECT * FROM api_tokens WHERE org_id=? ORDER BY name", org.id) or {}
local optout = settings.get("reports_optout_" .. org.id, false)
W.header(c)
local roles = { "viewer", "member", "admin", "owner" }
?>
<h1><?lsp=W.e(org.name)?></h1><p class="sub">Your role: <span class="badge"><?lsp=W.e(c.role or "")?></span></p>
<?lsp if new_token then ?><div class="flash ok">New API token. Copy it now, it will not be shown again:<div class="copy" style="margin-top:8px"><code><?lsp=W.e(new_token)?></code><button class="secondary sm" data-copy="<?lsp=W.e(new_token)?>">Copy</button></div></div><?lsp end ?>
<div class="card"><h2>Members</h2><div class="tablewrap"><table><thead><tr><th>Email</th><th>Name</th><th>Role</th><th>Last sign-in</th><th></th></tr></thead><tbody>
<?lsp for _, m in ipairs(members) do ?><tr><td><?lsp=W.e(m.email)?></td><td><?lsp=W.e(m.name or "")?></td><td>
<?lsp if is_admin and m.id ~= c.user.id then ?><form method="post" class="inline"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="role"><input type="hidden" name="user" value="<?lsp=m.id?>"><select name="role" data-autosubmit aria-label="Role" style="width:auto">
<?lsp for _, r in ipairs(roles) do ?><option<?lsp=W.selected(m.role, r)?>><?lsp=r?></option><?lsp end ?></select></form>
<?lsp else ?><span class="badge"><?lsp=W.e(m.role)?></span><?lsp end ?></td><td><?lsp=W.fmt_time(m.last_login_at)?></td>
<td style="text-align:right"><?lsp if is_admin and m.id ~= c.user.id then ?><form method="post" class="inline"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="remove"><input type="hidden" name="user" value="<?lsp=m.id?>"><button class="danger sm" data-confirm="Remove this member?">Remove</button></form><?lsp end ?></td></tr><?lsp end ?>
</tbody></table></div>
<?lsp if is_admin then ?>
<h3 style="margin-top:18px">Invite someone</h3>
<form method="post" class="row"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="invite"><input type="email" name="email" placeholder="email@example.com" required aria-label="Email" style="max-width:280px">
<select name="role" aria-label="Role" style="width:auto"><?lsp for _, r in ipairs(roles) do ?><option<?lsp=r == "member" and " selected" or ""?>><?lsp=r?></option><?lsp end ?></select><button type="submit">Send invite</button></form>
<?lsp if #invites > 0 then ?><h3 style="margin-top:18px">Pending invitations</h3><table><tbody>
<?lsp for _, i in ipairs(invites) do ?><tr><td><?lsp=W.e(i.email)?></td><td><span class="badge"><?lsp=W.e(i.role)?></span></td><td>expires <?lsp=W.fmt_time(i.expires_at)?></td><td style="text-align:right"><form method="post" class="inline"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="revoke_invite"><input type="hidden" name="token" value="<?lsp=W.e(i.token_hash)?>"><button class="secondary sm">Revoke</button></form></td></tr><?lsp end ?>
</tbody></table><?lsp end ?>
<?lsp end ?>
<p class="hint" style="margin-top:12px">Viewer: read-only · Member: edit filtering and rules · Admin: manage profiles, members and tokens · Owner: everything, including deletion.</p>
</div>
<?lsp if is_admin then ?>
<div class="card"><h2>API tokens</h2><p class="sub">Use with <code>Authorization: Bearer &lt;token&gt;</code> against <code>/api/v1/</code>.</p>
<?lsp if #tokens > 0 then ?><table><thead><tr><th>Name</th><th>Scope</th><th>Last used</th><th></th></tr></thead><tbody>
<?lsp for _, t in ipairs(tokens) do ?><tr><td><?lsp=W.e(t.name)?></td><td><span class="badge"><?lsp=W.e(t.scopes)?></span></td><td><?lsp=W.fmt_time(t.last_used_at)?></td><td style="text-align:right"><form method="post" class="inline"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="del_token"><input type="hidden" name="id" value="<?lsp=t.id?>"><button class="danger sm" data-confirm="Delete this token?">Delete</button></form></td></tr><?lsp end ?>
</tbody></table><?lsp end ?>
<form method="post" class="row" style="margin-top:12px"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="token"><input type="text" name="name" placeholder="Token name" aria-label="Token name" style="max-width:240px" required><select name="scope" aria-label="Scope" style="width:auto"><option value="read">read</option><option value="write">read + write</option></select><button type="submit">Create token</button></form>
</div>
<form method="post" class="card"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="rename"><h2>Settings</h2>
<label for="oname">Organization name</label><input id="oname" type="text" name="name" value="<?lsp=W.e(org.name)?>" required>
<label class="cat" style="max-width:520px;margin-top:14px"><input type="checkbox" name="reports"<?lsp=optout and "" or " checked"?>><span><strong>Weekly email report</strong><br><span class="d">Sent to owners and admins every Monday.</span></span></label>
<div class="row" style="margin-top:14px"><button type="submit">Save</button></div></form>
<?lsp end ?>
<?lsp if is_owner then ?>
<form method="post" class="card"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="delete_org"><h2>Delete organization</h2>
<p class="sub">Deletes every profile, log and membership. Type <span class="mono"><?lsp=W.e(org.slug)?></span> to confirm.</p>
<div class="row"><input type="text" name="confirm" aria-label="Organization slug" style="max-width:240px"><button class="danger" type="submit">Delete organization</button></div></form>
<?lsp end ?>
<?lsp W.footer(c) ?>
