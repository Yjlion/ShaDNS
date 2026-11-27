<?lsp
local W = require "shadns.web"
local db = require "shadns.db"
local util = require "shadns.util"
local settings = require "shadns.settings"
local certs = require "shadns.certs"
local config = require "shadns.config"
local c = W.page(_ENV, { admin = true, title = "Domains", nav = "admin" })
if not c then return end
local back = "/admin/domains.lsp"
if c.method == "POST" then
   local a = request:data("action")
   if a == "add" or a == "update" then
      local host = request:data("hostname") == "*" and "*" or util.normalize_domain(request:data("hostname"))
      if not host then W.redirect(c, back, nil, "Invalid hostname.") return end
      local mode = request:data("mode") == "open" and "open" or "restricted"
      local dp = tonumber(request:data("default_profile_id"))
      if dp and not db.one("SELECT id FROM profiles WHERE id=?", dp) then dp = nil end
      local src = request:data("cert_source")
      if src ~= "acme" and src ~= "upload" and src ~= "none" then src = "acme" end
      local up = tonumber(request:data("upstream_id"))
      local sub = request:data("subdomain_profiles") and 1 or 0
      if a == "add" then
         if db.one("SELECT id FROM domains WHERE hostname=?", host) then W.redirect(c, back, nil, "Domain already exists.") return end
         db.must("INSERT INTO domains(hostname, mode, default_profile_id, subdomain_profiles, cert_source, wildcard, upstream_id, created_at) VALUES(?,?,?,?,?,?,?,?)",
            host, mode, dp or db.NULL, sub, src, sub, up or db.NULL, os.time())
      else
         db.must("UPDATE domains SET mode=?, default_profile_id=?, subdomain_profiles=?, cert_source=?, wildcard=?, upstream_id=? WHERE id=?",
            mode, dp or db.NULL, sub, src, sub, up or db.NULL, tonumber(request:data("id")))
      end
      settings.bump()
      W.redirect(c, back, "Domain saved.")
   elseif a == "delete" then
      db.exec("DELETE FROM domains WHERE id=?", tonumber(request:data("id")))
      settings.bump()
      W.redirect(c, back, "Domain removed.")
   elseif a == "upload" then
      local name = request:data("name") or ""
      local ok, err = certs.upload(name, request:data("cert") or "", request:data("key") or "")
      W.redirect(c, back, ok and ("Certificate stored for " .. name .. ".") or nil, err)
   elseif a == "del_cert" then
      certs.delete(request:data("name"))
      W.redirect(c, back, "Certificate removed.")
   elseif a == "renew" then
      local ok, err = certs.renew(request:data("name"))
      W.redirect(c, back, ok and "Renewal requested." or nil, ok and nil or tostring(err))
   end
   return
end
local domains = db.query("SELECT * FROM domains ORDER BY hostname") or {}
local profs = db.query("SELECT p.id, p.name, o.name AS org FROM profiles p JOIN orgs o ON o.id=p.org_id ORDER BY o.name, p.name") or {}
local ups = db.query("SELECT id, name FROM upstreams ORDER BY name") or {}
local cl = certs.list()
local st = certs.status()
W.header(c)
local function domain_form(d)
   d = d or {}
   ?>
   <form method="post" class="grid g3" style="align-items:end"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="<?lsp=d.id and "update" or "add"?>"><?lsp if d.id then ?><input type="hidden" name="id" value="<?lsp=d.id?>"><?lsp end ?>
   <div><label>Hostname</label><input type="text" name="hostname" value="<?lsp=W.e(d.hostname or "")?>" <?lsp=d.id and "readonly" or ""?> placeholder="dns.example.com" required></div>
   <div><label>Policy mode</label><select name="mode"><option value="restricted"<?lsp=W.selected(d.mode,"restricted")?>>Restricted: profile ID required</option><option value="open"<?lsp=W.selected(d.mode,"open")?>>Open: anyone, default policy</option></select></div>
   <div><label>Default profile (open mode)</label><select name="default_profile_id"><option value="">None (unfiltered)</option>
   <?lsp for _, p in ipairs(profs) do ?><option value="<?lsp=p.id?>"<?lsp=W.selected(d.default_profile_id, p.id)?>><?lsp=W.e(p.org .. " / " .. p.name)?></option><?lsp end ?></select></div>
   <div><label>Certificate</label><select name="cert_source"><option value="acme"<?lsp=W.selected(d.cert_source,"acme")?>>Let's Encrypt (ACME HTTP-01)</option><option value="upload"<?lsp=W.selected(d.cert_source,"upload")?>>Uploaded certificate</option><option value="none"<?lsp=W.selected(d.cert_source,"none")?>>None (TLS terminated by proxy)</option></select></div>
   <div><label>Upstream</label><select name="upstream_id"><option value="">Server default</option><?lsp for _, u in ipairs(ups) do ?><option value="<?lsp=u.id?>"<?lsp=W.selected(d.upstream_id, u.id)?>><?lsp=W.e(u.name)?></option><?lsp end ?></select></div>
   <div><label class="cat" style="margin:0"><input type="checkbox" name="subdomain_profiles"<?lsp=W.checked(d.subdomain_profiles)?>><span><strong>Subdomain profiles</strong><br><span class="d">&lt;id&gt;.<?lsp=W.e(d.hostname or "host")?>. Needs a wildcard certificate.</span></span></label></div>
   <div class="row"><button type="submit"><?lsp=d.id and "Save" or "Add domain"?></button></div>
   </form>
   <?lsp
end
?>
<h1>Domains &amp; TLS</h1><p class="sub">Each hostname that serves DoH. The hostname <span class="mono">*</span> is a catch-all for unknown hosts.</p>
<?lsp W.admin_tabs(c, "domains") ?>
<?lsp if not config.acme then ?><div class="flash warn">ACME is not configured. Add <code>shadns.acme = { email = "you@example.com", acceptTerms = true, production = true }</code> to mako.conf to issue Let's Encrypt certificates. Port 80 must be reachable.</div><?lsp end ?>
<?lsp if st.last_error then ?><div class="flash err">ACME: <?lsp=W.e(st.last_error)?></div><?lsp end ?>
<?lsp for _, d in ipairs(domains) do ?>
<div class="card"><div class="row"><h2 style="margin:0" class="mono"><?lsp=W.e(d.hostname)?></h2><span class="badge <?lsp=d.mode == "open" and "warn" or "ok"?>"><?lsp=W.e(d.mode)?></span><span class="spacer"></span>
<form method="post" class="inline"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="delete"><input type="hidden" name="id" value="<?lsp=d.id?>"><button class="danger sm" data-confirm="Remove this domain? Clients using it will fail.">Remove</button></form></div>
<?lsp domain_form(d) ?></div>
<?lsp end ?>
<div class="card"><h2>Add domain</h2><p class="sub">Point the hostname's A/AAAA records at this server first. For ACME, port 80 must be reachable.</p><?lsp domain_form(nil) ?></div>
<div class="card"><h2>Certificates</h2>
<?lsp if #cl == 0 then ?><p class="empty">No stored certificates.</p><?lsp else ?><table><thead><tr><th>Name</th><th>Source</th><th>Expires</th><th>Updated</th><th></th></tr></thead><tbody>
<?lsp for _, x in ipairs(cl) do local exp = tonumber(x.not_after) or 0 ?><tr><td class="mono"><?lsp=W.e(x.name)?></td><td><?lsp=W.e(x.source)?></td>
<td><?lsp if exp > 0 then ?><span class="badge <?lsp=exp - os.time() < 14 * 86400 and "err" or "ok"?>"><?lsp=os.date("!%Y-%m-%d", exp)?></span><?lsp else ?>—<?lsp end ?></td><td><?lsp=W.fmt_time(x.updated_at)?></td>
<td style="text-align:right"><?lsp if x.source == "acme" then ?><form method="post" class="inline"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="renew"><input type="hidden" name="name" value="<?lsp=W.e(x.name)?>"><button class="secondary sm">Renew</button></form><?lsp end ?>
<form method="post" class="inline"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="del_cert"><input type="hidden" name="name" value="<?lsp=W.e(x.name)?>"><button class="danger sm" data-confirm="Delete certificate?">Delete</button></form></td></tr><?lsp end ?>
</tbody></table><?lsp end ?>
<h3 style="margin-top:18px">Upload certificate</h3><p class="sub">Use this for wildcard certificates (<span class="mono">*.dns.example.com</span>) for subdomain profiles, or certificates from your own CA. PEM format; include the full chain.</p>
<form method="post"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="upload">
<label>Name</label><input type="text" name="name" placeholder="*.dns.example.com" required>
<div class="grid g2"><div><label>Certificate chain (PEM)</label><textarea name="cert" required></textarea></div><div><label>Private key (PEM)</label><textarea name="key" required></textarea></div></div>
<div class="row" style="margin-top:12px"><button type="submit">Upload</button></div></form></div>
<?lsp W.footer(c) ?>
