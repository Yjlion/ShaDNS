<?lsp
local W = require "shadns.web"
local db = require "shadns.db"
local settings = require "shadns.settings"
local config = require "shadns.config"
local c = W.page(_ENV, { admin = true, title = "Admin", nav = "admin" })
if not c then return end
if c.method == "POST" then
   local a = request:data("action")
   if a == "general" then
      settings.set("brand_name", (request:data("brand") or "ShaDNS"):sub(1, 40))
      local su = request:data("signup")
      if su == "open" or su == "invite" or su == "closed" then settings.set("signup", su) end
      settings.set("default_max_profiles", math.max(1, math.min(1000, tonumber(request:data("max_profiles")) or 10)))
      W.redirect(c, "/admin/", "Settings saved.")
   elseif a == "flush_cache" then
      require("shadns.resolver").cache():clear()
      W.redirect(c, "/admin/", "DNS cache cleared on this node.")
   elseif a == "run_job" then
      require("shadns.jobs").run_now(request:data("job") or "")
      W.redirect(c, "/admin/", "Job started.")
   end
   return
end
local qc = require("shadns.querylog").counters()
local cache = require("shadns.resolver").cache():stats()
local es = require("shadns.filter.engine").stats()
local up = os.time() - qc.started
local count = function(t) return tonumber(db.scalar("SELECT COUNT(*) AS n FROM " .. t)) or 0 end
local outbox = db.one("SELECT SUM(CASE WHEN status='queued' THEN 1 ELSE 0 END) AS q, SUM(CASE WHEN status='failed' THEN 1 ELSE 0 END) AS f FROM mail_outbox") or {}
local locks = db.query("SELECT * FROM locks ORDER BY name") or {}
W.header(c)
?>
<h1>Administration</h1><p class="sub">Node <span class="mono"><?lsp=W.e(config.node)?></span> · database <?lsp=W.e(db.dialect)?> · up <?lsp=string.format("%dd %02dh %02dm", up // 86400, up % 86400 // 3600, up % 3600 // 60)?></p>
<?lsp W.admin_tabs(c, "status") ?>
<?lsp if not config.secret_key or #config.secret_key < 32 then ?><div class="flash err">No <code>secret_key</code> is set in mako.conf, so stored secrets use an insecure development key. Set a 64-hex-character secret before production use.</div><?lsp end ?>
<div class="grid g4">
  <div class="card stat"><div class="v"><?lsp=W.fmt_num(qc.total)?></div><div class="l">Queries since start (this node)</div></div>
  <div class="card stat"><div class="v"><?lsp=W.fmt_num(qc.block)?></div><div class="l">Blocked</div></div>
  <div class="card stat"><div class="v"><?lsp=cache.hits + cache.misses > 0 and string.format("%.0f%%", cache.hits * 100 / (cache.hits + cache.misses)) or "—"?></div><div class="l">Cache hit rate (<?lsp=W.fmt_num(cache.size)?> entries)</div></div>
  <div class="card stat"><div class="v"><?lsp=W.fmt_num(es.entries)?></div><div class="l">Filter domains loaded</div></div>
  <div class="card stat"><div class="v"><?lsp=count("orgs")?></div><div class="l">Organizations</div></div>
  <div class="card stat"><div class="v"><?lsp=count("users")?></div><div class="l">Users</div></div>
  <div class="card stat"><div class="v"><?lsp=count("profiles")?></div><div class="l">Profiles</div></div>
  <div class="card stat"><div class="v"><?lsp=tonumber(outbox.q) or 0?> / <?lsp=tonumber(outbox.f) or 0?></div><div class="l">Mail queued / failed</div></div>
</div>
<div class="grid g2">
<form method="post" class="card"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="general"><h2>General</h2>
<label for="brand">Brand name</label><input id="brand" type="text" name="brand" value="<?lsp=W.e(c.brand)?>">
<label for="signup">Sign-up</label><select id="signup" name="signup"><?lsp local su = settings.get("signup", config.signup) ?>
<option value="open"<?lsp=W.selected(su,"open")?>>Open: anyone can create an account</option><option value="invite"<?lsp=W.selected(su,"invite")?>>Invite only</option><option value="closed"<?lsp=W.selected(su,"closed")?>>Closed</option></select>
<label for="max_profiles">Default profile limit per organization</label><input id="max_profiles" type="number" name="max_profiles" min="1" max="1000" value="<?lsp=W.e(settings.get("default_max_profiles", 10))?>">
<div class="row" style="margin-top:14px"><button type="submit">Save</button></div></form>
<div class="card"><h2>Background jobs (this node)</h2><table><thead><tr><th>Job</th><th>Last run</th><th>Status</th><th></th></tr></thead><tbody>
<?lsp for _, j in ipairs(require("shadns.jobs").list()) do ?><tr><td class="mono"><?lsp=W.e(j.name)?></td><td><?lsp=j.last_run and os.date("!%H:%M:%S", j.last_run) or "—"?></td>
<td><?lsp if j.last_run then ?><span class="badge <?lsp=j.last_ok and "ok" or "err"?>" title="<?lsp=W.e(j.last_err or "")?>"><?lsp=j.last_ok and "ok" or "error"?></span><?lsp end ?></td>
<td style="text-align:right"><form method="post" class="inline"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="run_job"><input type="hidden" name="job" value="<?lsp=W.e(j.name)?>"><button class="secondary sm">Run</button></form></td></tr><?lsp end ?>
</tbody></table>
<h3 style="margin-top:14px">Cluster leases</h3><table><tbody><?lsp for _, l in ipairs(locks) do ?><tr><td class="mono"><?lsp=W.e(l.name)?></td><td><?lsp=W.e(l.holder)?></td><td><?lsp=tonumber(l.expires_at) > os.time() and "active" or "expired"?></td></tr><?lsp end ?></tbody></table>
<form method="post" style="margin-top:12px"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="flush_cache"><button class="secondary">Clear DNS cache</button></form>
</div></div>
<?lsp W.footer(c) ?>
