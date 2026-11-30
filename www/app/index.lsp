<?lsp
local W = require "shadns.web"
local db = require "shadns.db"
local service = require "shadns.service"
local c = W.page(_ENV, { org_role = "viewer", title = "Profiles", nav = "profiles" })
if not c then return end
if c.method == "POST" and request:data("action") == "create" then
   if not W.can(c, "admin") then W.redirect(c, "/app/", nil, "You need admin rights to create profiles.") return end
   local id, err = service.create_profile(c.org.id, request:data("name"))
   if id then W.redirect(c, "/app/profile.lsp?id=" .. id, "Profile created.") else W.redirect(c, "/app/", nil, err) end
   return
end
local profs = db.query("SELECT p.*, (SELECT COUNT(*) FROM profile_categories pc WHERE pc.profile_id=p.id) AS ncat, (SELECT COUNT(*) FROM profile_rules pr WHERE pr.profile_id=p.id) AS nrules FROM profiles p WHERE org_id=? ORDER BY name", c.org.id) or {}
local ids = {}
for i, p in ipairs(profs) do ids[i] = p.id end
local series = service.series(ids, 24)
local total, blocked = 0, 0
for _, b in ipairs(series) do total = total + b.total blocked = blocked + b.blocked end
local per = {}
if #ids > 0 then
   local ph = {} for i = 1, #ids do ph[i] = "?" end
   local args = { table.unpack(ids) } args[#args + 1] = os.time() - 86400
   for _, r in ipairs(db.query("SELECT profile_id, SUM(total) AS t, SUM(blocked) AS b FROM stats_hourly WHERE profile_id IN (" .. table.concat(ph, ",") .. ") AND hour>=? GROUP BY profile_id", table.unpack(args)) or {}) do
      per[tonumber(r.profile_id)] = r
   end
end
W.header(c)
local max = 1
for _, b in ipairs(series) do if b.total > max then max = b.total end end
?>
<div class="row"><div><h1>Profiles</h1><p class="sub"><?lsp=W.e(c.org.name)?> · <?lsp=#profs?> profile<?lsp=#profs == 1 and "" or "s"?></p></div></div>
<div class="grid g4">
  <div class="card stat"><div class="v"><?lsp=W.fmt_num(total)?></div><div class="l">Queries (24h)</div></div>
  <div class="card stat"><div class="v"><?lsp=W.fmt_num(blocked)?></div><div class="l">Blocked (24h)</div></div>
  <div class="card stat"><div class="v"><?lsp=total > 0 and string.format("%.1f%%", blocked * 100 / total) or "—"?></div><div class="l">Block rate</div></div>
  <div class="card stat"><div class="v"><?lsp=#profs?></div><div class="l">Profiles</div></div>
</div>
<div class="card">
  <h2>Last 24 hours</h2>
  <div class="bars" role="img" aria-label="Queries per hour, blocked in red">
  <?lsp for _, b in ipairs(series) do ?><div style="height:<?lsp=math.floor(b.total * 100 / max)?>%" title="<?lsp=os.date("!%H:00", b.hour)?> UTC: <?lsp=b.total?> queries, <?lsp=b.blocked?> blocked"><span style="height:<?lsp=b.total > 0 and math.floor(b.blocked * 100 / b.total) or 0?>%"></span></div><?lsp end ?>
  </div>
  <div class="legend"><span><i style="background:var(--accent)"></i>Allowed</span><span><i style="background:var(--err)"></i>Blocked</span></div>
</div>
<div class="card">
  <div class="row"><h2 style="margin:0">Your profiles</h2><span class="spacer"></span>
  <?lsp if W.can(c, "admin") then ?>
  <form method="post" class="row"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="create"><input type="text" name="name" placeholder="New profile name" required aria-label="New profile name" style="width:220px"><button type="submit">Create profile</button></form>
  <?lsp end ?></div>
  <?lsp if #profs == 0 then ?><p class="empty">No profiles yet.</p><?lsp else ?>
  <div class="tablewrap"><table><thead><tr><th>Name</th><th>ID</th><th>Categories</th><th>Rules</th><th>Logging</th><th>24h queries</th><th>Blocked</th></tr></thead><tbody>
  <?lsp for _, p in ipairs(profs) do local s = per[tonumber(p.id)] or {} ?>
    <tr><td><a href="/app/profile.lsp?id=<?lsp=p.id?>"><strong><?lsp=W.e(p.name)?></strong></a><?lsp if p.filter_mode == "allowlist_only" then ?> <span class="badge warn">Allowlist only</span><?lsp end ?></td><td class="mono"><?lsp=W.e(p.pid)?></td>
    <td><?lsp=p.ncat?></td><td><?lsp=p.nrules?></td><td><span class="badge"><?lsp=W.e(p.logging)?></span></td>
    <td><?lsp=W.fmt_num(s.t)?></td><td><?lsp=W.fmt_num(s.b)?></td></tr>
  <?lsp end ?></tbody></table></div><?lsp end ?>
</div>
<?lsp W.footer(c) ?>
