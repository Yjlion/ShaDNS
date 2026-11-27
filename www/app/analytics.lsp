<?lsp
local W = require "shadns.web"
local db = require "shadns.db"
local service = require "shadns.service"
local categories = require "shadns.filter.categories"
local c = W.page(_ENV, { org_role = "viewer", title = "Analytics", nav = "analytics" })
if not c then return end
local profs = db.query("SELECT id, name FROM profiles WHERE org_id=? ORDER BY name", c.org.id) or {}
local pf = tonumber(request:data("profile"))
local ids = {}
for _, p in ipairs(profs) do if not pf or p.id == pf then ids[#ids + 1] = p.id end end
local range = request:data("range") == "7d" and 7 or 1
local hours = range * 24
local series = service.series(ids, hours)
local since = os.time() - hours * 3600
local total, blocked, max = 0, 0, 1
for _, b in ipairs(series) do total = total + b.total blocked = blocked + b.blocked if b.total > max then max = b.total end end
local cat_counts = {}
if #ids > 0 then
   local ph = {} for i = 1, #ids do ph[i] = "?" end
   local args = { table.unpack(ids) } args[#args + 1] = since
   for _, r in ipairs(db.query("SELECT detail FROM stats_hourly WHERE profile_id IN (" .. table.concat(ph, ",") .. ") AND hour>=?", table.unpack(args)) or {}) do
      local ok, d = pcall(ba.json.decode, r.detail or "{}")
      if ok and type(d) == "table" then for k, v in pairs(d) do cat_counts[k] = (cat_counts[k] or 0) + v end end
   end
end
local cats = {}
for k, v in pairs(cat_counts) do cats[#cats + 1] = { k = k, v = v } end
table.sort(cats, function(a, b) return a.v > b.v end)
local top_blocked = service.top(ids, since, "block", 10)
local top_all = service.top(ids, since, nil, 10)
W.header(c)
?>
<div class="row"><h1>Analytics</h1><span class="spacer"></span>
<form method="get" class="row"><select name="profile" data-autosubmit aria-label="Profile" style="width:auto"><option value="">All profiles</option>
<?lsp for _, p in ipairs(profs) do ?><option value="<?lsp=p.id?>"<?lsp=W.selected(pf, p.id)?>><?lsp=W.e(p.name)?></option><?lsp end ?></select>
<select name="range" data-autosubmit aria-label="Range" style="width:auto"><option value="24h">Last 24 hours</option><option value="7d"<?lsp=W.selected(range, 7)?>>Last 7 days</option></select></form></div>
<div class="grid g3" style="margin-top:12px">
  <div class="card stat"><div class="v"><?lsp=W.fmt_num(total)?></div><div class="l">Queries</div></div>
  <div class="card stat"><div class="v"><?lsp=W.fmt_num(blocked)?></div><div class="l">Blocked</div></div>
  <div class="card stat"><div class="v"><?lsp=total > 0 and string.format("%.1f%%", blocked * 100 / total) or "—"?></div><div class="l">Block rate</div></div>
</div>
<div class="card"><h2>Queries per hour</h2>
  <div class="bars" role="img" aria-label="Queries per hour">
  <?lsp for _, b in ipairs(series) do ?><div style="height:<?lsp=math.floor(b.total * 100 / max)?>%" title="<?lsp=os.date("!%m-%d %H:00", b.hour)?>: <?lsp=b.total?> / <?lsp=b.blocked?> blocked"><span style="height:<?lsp=b.total > 0 and math.floor(b.blocked * 100 / b.total) or 0?>%"></span></div><?lsp end ?>
  </div><div class="legend"><span><i style="background:var(--accent)"></i>Allowed</span><span><i style="background:var(--err)"></i>Blocked</span></div>
</div>
<div class="grid g3">
  <div class="card"><h2>Blocked by category</h2>
  <?lsp if #cats == 0 then ?><p class="empty">Nothing blocked yet.</p><?lsp end ?>
  <?lsp for _, x in ipairs(cats) do local cat = categories.by_slug[x.k] ?>
    <div style="margin-bottom:10px"><div class="row"><span><?lsp=W.e(cat and cat.name or x.k)?></span><span class="spacer"></span><span class="hint"><?lsp=W.fmt_num(x.v)?></span></div>
    <div class="meter"><span style="width:<?lsp=math.floor(x.v * 100 / cats[1].v)?>%"></span></div></div>
  <?lsp end ?></div>
  <div class="card"><h2>Top blocked domains</h2><table><tbody>
  <?lsp for _, r in ipairs(top_blocked) do ?><tr><td class="mono"><?lsp=W.e(r.qname)?></td><td style="text-align:right"><?lsp=W.fmt_num(r.n)?></td></tr><?lsp end ?>
  </tbody></table><?lsp if #top_blocked == 0 then ?><p class="empty">No data.</p><?lsp end ?></div>
  <div class="card"><h2>Top domains</h2><table><tbody>
  <?lsp for _, r in ipairs(top_all) do ?><tr><td class="mono"><?lsp=W.e(r.qname)?></td><td style="text-align:right"><?lsp=W.fmt_num(r.n)?></td></tr><?lsp end ?>
  </tbody></table><?lsp if #top_all == 0 then ?><p class="empty">No data. Top domains come from query logs.</p><?lsp end ?></div>
</div>
<?lsp W.footer(c) ?>
