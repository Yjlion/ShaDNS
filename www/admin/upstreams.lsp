<?lsp
local W = require "shadns.web"
local db = require "shadns.db"
local settings = require "shadns.settings"
local c = W.page(_ENV, { admin = true, title = "Upstreams", nav = "admin" })
if not c then return end
local back = "/admin/upstreams.lsp"
if c.method == "POST" then
   local a = request:data("action")
   if a == "save" then
      local kind = request:data("kind")
      if kind ~= "udp" and kind ~= "tcp" and kind ~= "doh" then W.redirect(c, back, nil, "Invalid type.") return end
      local servers = {}
      for s in (request:data("servers") or ""):gmatch("[^%s,]+") do
         if kind == "doh" and not s:match("^https://") then W.redirect(c, back, nil, "DoH servers must be https:// URLs.") return end
         if kind ~= "doh" and not s:match("^[%w%.:%[%]%-]+$") then W.redirect(c, back, nil, "Invalid server " .. s) return end
         servers[#servers + 1] = s
      end
      if #servers == 0 then W.redirect(c, back, nil, "Add at least one server.") return end
      local name = (request:data("name") or ""):sub(1, 80)
      local timeout = math.max(200, math.min(10000, tonumber(request:data("timeout_ms")) or 2000))
      local id = tonumber(request:data("id"))
      if id then
         db.must("UPDATE upstreams SET name=?, kind=?, servers=?, timeout_ms=? WHERE id=?", name, kind, ba.json.encode(servers), timeout, id)
      else
         db.must("INSERT INTO upstreams(name, kind, servers, timeout_ms, created_at) VALUES(?,?,?,?,?)", name, kind, ba.json.encode(servers), timeout, os.time())
      end
      settings.bump()
      W.redirect(c, back, "Upstream saved.")
   elseif a == "delete" then
      local id = tonumber(request:data("id"))
      db.exec("UPDATE profiles SET upstream_id=NULL WHERE upstream_id=?", id)
      db.exec("UPDATE domains SET upstream_id=NULL WHERE upstream_id=?", id)
      db.exec("DELETE FROM upstreams WHERE id=?", id)
      settings.bump()
      W.redirect(c, back, "Upstream deleted.")
   elseif a == "test" then
      local spec = require("shadns.profiles").upstream(tonumber(request:data("id")))
      local wire = require "shadns.dns.wire"
      local t0 = ba.clock()
      local resp, err = require("shadns.dns.upstream").resolve(spec, wire.query("example.com", wire.TYPE.A))
      if resp then W.redirect(c, back, string.format("%s answered in %d ms.", tostring(err), ba.clock() - t0))
      else W.redirect(c, back, nil, "Failed: " .. tostring(err)) end
   end
   return
end
local ups = db.query("SELECT * FROM upstreams ORDER BY name") or {}
W.header(c)
local function form(u)
   u = u or {}
   local servers = ""
   if u.servers then local ok, t = pcall(ba.json.decode, u.servers) if ok then servers = table.concat(t, "\n") end end
   ?><form method="post" class="grid g4" style="align-items:end"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="save"><?lsp if u.id then ?><input type="hidden" name="id" value="<?lsp=u.id?>"><?lsp end ?>
   <div><label>Name</label><input type="text" name="name" value="<?lsp=W.e(u.name or "")?>" required></div>
   <div><label>Type</label><select name="kind"><option value="udp"<?lsp=W.selected(u.kind,"udp")?>>UDP (TCP on truncation)</option><option value="tcp"<?lsp=W.selected(u.kind,"tcp")?>>TCP</option><option value="doh"<?lsp=W.selected(u.kind,"doh")?>>DNS-over-HTTPS</option></select></div>
   <div><label>Servers (tried in order)</label><textarea name="servers" style="min-height:60px" placeholder="1.1.1.1&#10;9.9.9.9:53"><?lsp=W.e(servers)?></textarea></div>
   <div><label>Timeout (ms)</label><input type="number" name="timeout_ms" value="<?lsp=W.e(u.timeout_ms or 2000)?>"><div class="row" style="margin-top:10px"><button type="submit"><?lsp=u.id and "Save" or "Add"?></button></div></div>
   </form><?lsp
end
?>
<h1>Upstream resolvers</h1><p class="sub">Allowed queries are forwarded to these resolvers. The server default is set in mako.conf (<code>shadns.upstream</code>); domains and profiles can override it.</p>
<?lsp W.admin_tabs(c, "upstreams") ?>
<?lsp for _, u in ipairs(ups) do ?><div class="card"><div class="row"><h3 style="margin:0"><?lsp=W.e(u.name)?></h3><span class="spacer"></span>
<form method="post" class="inline"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="test"><input type="hidden" name="id" value="<?lsp=u.id?>"><button class="secondary sm">Test</button></form>
<form method="post" class="inline"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="delete"><input type="hidden" name="id" value="<?lsp=u.id?>"><button class="danger sm" data-confirm="Delete upstream?">Delete</button></form></div><?lsp form(u) ?></div><?lsp end ?>
<div class="card"><h2>Add upstream</h2><?lsp form(nil) ?></div>
<?lsp W.footer(c) ?>
