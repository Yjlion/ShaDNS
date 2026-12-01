<?lsp
local W = require "shadns.web"
local db = require "shadns.db"
local service = require "shadns.service"
local categories = require "shadns.filter.categories"
local c = W.page(_ENV, { org_role = "viewer", title = "Profile", nav = "profiles" })
if not c then return end
local id = tonumber(request:data("id"))
local p = id and service.profile(id, (not c.is_admin) and c.org.id or nil)
if not p then response:setstatus(404) W.header(c) ?><div class="card empty">Profile not found.</div><?lsp W.footer(c) return end
local tab = request:data("tab") or "setup"
local base = "/app/profile.lsp?id=" .. p.id
local can_edit = c.is_admin or require("shadns.auth").can(c.session, p.org_id, "member")
local can_admin = c.is_admin or require("shadns.auth").can(c.session, p.org_id, "admin")

if c.method == "POST" then
   local action = request:data("action")
   if not can_edit then W.redirect(c, base, nil, "You have read-only access.") return end
   if action == "categories" then
      local slugs = {}
      for _, cat in ipairs(categories.list) do if request:data("cat_" .. cat.slug) then slugs[#slugs + 1] = cat.slug end end
      local allow_slugs = {}
      for _, cat in ipairs(categories.list) do if request:data("allowcat_" .. cat.slug) then allow_slugs[#allow_slugs + 1] = cat.slug end end
      local mode = request:data("filter_mode") == "allowlist_only" and "allowlist_only" or "block"
      service.set_categories(p.id, slugs)
      service.set_allow_categories(p.id, allow_slugs)
      service.set_filter_mode(p.id, mode, request:data("essentials") and true or false)
      db.exec("UPDATE profiles SET safesearch=? WHERE id=?", request:data("safesearch") and 1 or 0, p.id)
      require("shadns.settings").bump()
      W.redirect(c, base .. "&tab=filtering", "Filtering updated.")
   elseif action == "add_rules" then
      local kind = request:data("kind")
      local added, invalid = service.add_rules(p.id, kind, request:data("domains"))
      if not added then W.redirect(c, base .. "&tab=" .. kind, nil, invalid) return end
      local msg = added .. " domain(s) added."
      W.redirect(c, base .. "&tab=" .. kind, msg, (#invalid > 0) and ("Ignored invalid: " .. table.concat(invalid, ", "):sub(1, 200)) or nil)
   elseif action == "del_rule" then
      service.delete_rule(p.id, tonumber(request:data("rule")))
      W.redirect(c, base .. "&tab=" .. (request:data("kind") or "allow"), "Rule removed.")
   elseif action == "settings" then
      if not can_admin then W.redirect(c, base, nil, "Admin rights required.") return end
      local ok, err = service.update_profile(p.id, {
         name = request:data("name"), block_mode = request:data("block_mode"), block_ip4 = request:data("block_ip4") or "",
         block_ip6 = request:data("block_ip6") or "", logging = request:data("logging"),
         log_retention_days = request:data("log_retention_days"), safesearch = tonumber(p.safesearch) == 1,
         upstream_id = request:data("upstream_id"),
      })
      W.redirect(c, base .. "&tab=settings", ok and "Settings saved." or nil, err)
   elseif action == "delete" then
      if not can_admin then W.redirect(c, base, nil, "Admin rights required.") return end
      if request:data("confirm") ~= p.pid then W.redirect(c, base .. "&tab=settings", nil, "Type the profile ID to confirm deletion.") return end
      service.delete_profile(p.id)
      W.redirect(c, "/app/", "Profile deleted.")
   end
   return
end

local cats = service.categories_of(p.id)
local allow_cats = service.allow_categories_of(p.id)
local allow_only = p.filter_mode == "allowlist_only"
local endpoints = W.endpoints(p)
local engine_stats = require("shadns.filter.engine").stats()
c.title = p.name
W.header(c)
local function tablink(key, label) return '<a href="' .. base .. '&tab=' .. key .. '"' .. (tab == key and ' class="active"' or '') .. '>' .. label .. '</a>' end
?>
<div class="row"><div><h1><?lsp=W.e(p.name)?></h1><p class="sub">Profile ID <span class="mono"><?lsp=W.e(p.pid)?></span></p></div><span class="spacer"></span><a class="btn secondary" href="/app/logs.lsp?profile=<?lsp=p.id?>">View logs</a></div>
<nav class="tabs"><?lsp=tablink("setup","Setup")?><?lsp=tablink("filtering","Filtering")?><?lsp=tablink("allow","Allowlist")?><?lsp=tablink("deny","Denylist")?><?lsp=tablink("settings","Settings")?></nav>

<?lsp if tab == "setup" then ?>
  <div class="card">
    <h2>DNS-over-HTTPS endpoints</h2>
    <?lsp if #endpoints == 0 then ?><p class="flash warn">No domains are configured yet. A platform administrator must add one under Admin → Domains.</p><?lsp end ?>
    <?lsp for _, ep in ipairs(endpoints) do ?>
      <label><?lsp=W.e(ep.host)?></label>
      <div class="copy"><code><?lsp=W.e(ep.url)?></code><button class="secondary sm" data-copy="<?lsp=W.e(ep.url)?>">Copy</button></div>
      <?lsp if ep.sub then ?><div class="copy" style="margin-top:6px"><code><?lsp=W.e(ep.sub)?></code><button class="secondary sm" data-copy="<?lsp=W.e(ep.sub)?>">Copy</button></div><?lsp end ?>
    <?lsp end ?>
  </div>
  <div class="grid g2">
    <div class="card"><h3>Browsers</h3><p class="sub">Firefox: Settings → Privacy &amp; Security → DNS over HTTPS → Max Protection → Custom, then paste the URL.<br>Chrome / Edge / Brave: Settings → Privacy and security → Security → Use secure DNS → Custom.</p></div>
    <div class="card"><h3>Apple devices</h3><p class="sub">Install a configuration profile on iOS, iPadOS or macOS.</p>
      <?lsp if endpoints[1] then ?><a class="btn secondary" href="/app/mobileconfig.lsp?id=<?lsp=p.id?>">Download .mobileconfig</a><?lsp end ?></div>
    <div class="card"><h3>Windows 11</h3><p class="sub">Settings → Network &amp; Internet → your adapter → DNS server assignment → Edit. Add a DoH template for your server's IP. Use <code>netsh dns add encryption</code> with the URL above.</p></div>
    <div class="card"><h3>Android</h3><p class="sub">Use a DoH-capable app or browser with the URL above. Android's built-in Private DNS uses DNS-over-TLS, which this server does not provide.</p></div>
  </div>
<?lsp elseif tab == "filtering" then ?>
  <form method="post" class="card">
    <?lsp=W.csrf(c)?><input type="hidden" name="action" value="categories">
    <h2>Filter mode</h2>
    <div class="modes">
      <label class="cat"><input type="radio" name="filter_mode" value="block"<?lsp=allow_only and "" or " checked"?><?lsp=can_edit and "" or " disabled"?>><span><strong>Block selected categories</strong><br><span class="d">Everything resolves except the denylist and the categories blocked below.</span></span></label>
      <label class="cat"><input type="radio" name="filter_mode" value="allowlist_only"<?lsp=allow_only and " checked" or ""?><?lsp=can_edit and "" or " disabled"?>><span><strong>Allowlist only</strong><br><span class="d">Only the allowlist and the allowed categories resolve. Everything else is blocked.</span></span></label>
    </div>
    <div class="allowonly">
      <h3 style="margin-top:20px">Allowed categories</h3>
      <p class="sub">In allowlist-only mode, domains in these categories resolve in addition to the <a href="<?lsp=base?>&amp;tab=allow">allowlist</a>.</p>
      <div class="cats">
      <?lsp for _, cat in ipairs(categories.list) do ?>
        <label class="cat"><input type="checkbox" name="allowcat_<?lsp=cat.slug?>"<?lsp=allow_cats[cat.slug] and " checked" or ""?><?lsp=can_edit and "" or " disabled"?>><span><strong><?lsp=W.e(cat.name)?></strong><br><span class="d"><?lsp=W.e(cat.desc)?></span></span></label>
      <?lsp end ?>
      </div>
      <label class="cat" style="max-width:520px;margin-top:12px"><input type="checkbox" name="essentials"<?lsp=W.checked(p.essentials)?><?lsp=can_edit and "" or " disabled"?>><span><strong>Allow essentials</strong><br><span class="d">Connectivity and captive-portal checks, time servers, certificate status (OCSP/CRL) and OS updates, so devices don't report "no internet".</span></span></label>
    </div>
    <div class="row" style="margin-top:20px"><h2 style="margin:0">Block categories</h2><span class="spacer"></span><span class="hint"><?lsp=W.fmt_num(engine_stats.entries)?> domains loaded on this server</span></div>
    <p class="sub">Matching domains and all of their subdomains are blocked. In allowlist-only mode these still apply, even to allowed categories.</p>
    <div class="cats">
    <?lsp for _, cat in ipairs(categories.list) do ?>
      <label class="cat"><input type="checkbox" name="cat_<?lsp=cat.slug?>"<?lsp=cats[cat.slug] and " checked" or ""?><?lsp=can_edit and "" or " disabled"?>><span><strong><?lsp=W.e(cat.name)?></strong><br><span class="d"><?lsp=W.e(cat.desc)?></span></span></label>
    <?lsp end ?>
    </div>
    <h3 style="margin-top:20px">Safe search</h3>
    <label class="cat" style="max-width:520px"><input type="checkbox" name="safesearch"<?lsp=W.checked(p.safesearch)?><?lsp=can_edit and "" or " disabled"?>><span><strong>Enforce safe search</strong><br><span class="d">Google, Bing, DuckDuckGo and YouTube Restricted Mode</span></span></label>
    <?lsp if can_edit then ?><div class="row" style="margin-top:16px"><button type="submit">Save filtering</button></div><?lsp end ?>
  </form>
<?lsp elseif tab == "allow" or tab == "deny" then local rules = service.rules(p.id, tab) ?>
  <div class="card">
    <h2><?lsp=tab == "allow" and "Allowlist" or "Denylist"?></h2>
    <p class="sub"><?lsp=tab == "allow" and "Always resolve these domains and their subdomains, even when a category would block them." or "Always block these domains and their subdomains."?></p>
    <?lsp if tab == "allow" and allow_only then ?><p class="flash warn">This profile is in allowlist-only mode: only these domains, the allowed categories<?lsp=tonumber(p.essentials) ~= 0 and " and the essentials" or ""?> resolve. Sites often load from extra domains (CDNs, APIs, fonts). Find them in the <a href="/app/logs.lsp?profile=<?lsp=p.id?>&amp;action=not_allowed">query log, filtered to "Not on allowlist"</a>.</p><?lsp end ?>
    <?lsp if can_edit then ?>
    <form method="post"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="add_rules"><input type="hidden" name="kind" value="<?lsp=tab?>">
      <label for="domains">Add domains (one per line)</label><textarea id="domains" name="domains" placeholder="example.com"></textarea>
      <div class="row" style="margin-top:10px"><button type="submit">Add</button></div></form>
    <?lsp end ?>
    <?lsp if #rules == 0 then ?><p class="empty">No entries.</p><?lsp else ?>
    <div class="tablewrap"><table><thead><tr><th>Domain</th><th>Added</th><th></th></tr></thead><tbody>
    <?lsp for _, r in ipairs(rules) do ?><tr><td class="mono"><?lsp=W.e(r.domain)?></td><td><?lsp=W.fmt_time(r.created_at)?></td><td style="text-align:right">
      <?lsp if can_edit then ?><form method="post" class="inline"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="del_rule"><input type="hidden" name="kind" value="<?lsp=tab?>"><input type="hidden" name="rule" value="<?lsp=r.id?>"><button class="danger sm">Remove</button></form><?lsp end ?></td></tr><?lsp end ?>
    </tbody></table></div><?lsp end ?>
  </div>
<?lsp elseif tab == "settings" then local ups = db.query("SELECT id, name FROM upstreams ORDER BY name") or {} ?>
  <form method="post" class="card"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="settings">
    <h2>Settings</h2>
    <fieldset <?lsp=can_admin and "" or "disabled"?> style="border:0;padding:0;margin:0">
    <label for="name">Name</label><input id="name" type="text" name="name" value="<?lsp=W.e(p.name)?>" required>
    <div class="grid g2">
      <div><label for="block_mode">Blocked response</label><select id="block_mode" name="block_mode">
        <option value="nxdomain"<?lsp=W.selected(p.block_mode,"nxdomain")?>>NXDOMAIN (domain does not exist)</option>
        <option value="zero_ip"<?lsp=W.selected(p.block_mode,"zero_ip")?>>0.0.0.0 / ::</option>
        <option value="custom_ip"<?lsp=W.selected(p.block_mode,"custom_ip")?>>Custom IP (block page)</option></select></div>
      <div><label for="upstream_id">Upstream resolver</label><select id="upstream_id" name="upstream_id"><option value="">Domain / server default</option>
        <?lsp for _, u in ipairs(ups) do ?><option value="<?lsp=u.id?>"<?lsp=W.selected(p.upstream_id, u.id)?>><?lsp=W.e(u.name)?></option><?lsp end ?></select></div>
      <div><label for="block_ip4">Custom block IPv4</label><input id="block_ip4" type="text" name="block_ip4" value="<?lsp=W.e(p.block_ip4 or "")?>" placeholder="e.g. 192.0.2.10"></div>
      <div><label for="block_ip6">Custom block IPv6</label><input id="block_ip6" type="text" name="block_ip6" value="<?lsp=W.e(p.block_ip6 or "")?>" placeholder="e.g. 2001:db8::10"></div>
      <div><label for="logging">Query logging</label><select id="logging" name="logging">
        <option value="full"<?lsp=W.selected(p.logging,"full")?>>Full (client IP and domains)</option>
        <option value="anon"<?lsp=W.selected(p.logging,"anon")?>>Anonymized client IP</option>
        <option value="off"<?lsp=W.selected(p.logging,"off")?>>Off (statistics only)</option></select>
        <p class="hint">With logging off, queries are counted but nothing is stored per query.</p></div>
      <div><label for="log_retention_days">Log retention (days)</label><input id="log_retention_days" type="number" min="1" max="365" name="log_retention_days" value="<?lsp=W.e(p.log_retention_days)?>"></div>
    </div>
    <?lsp if can_admin then ?><div class="row" style="margin-top:16px"><button type="submit">Save settings</button></div><?lsp end ?>
    </fieldset>
  </form>
  <?lsp if can_admin then ?>
  <form method="post" class="card"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="delete">
    <h2>Delete profile</h2><p class="sub">Devices using this profile stop resolving. Logs and statistics are deleted. Type <span class="mono"><?lsp=W.e(p.pid)?></span> to confirm.</p>
    <div class="row"><input type="text" name="confirm" style="width:220px" aria-label="Profile ID"><button class="danger" type="submit">Delete profile</button></div></form>
  <?lsp end ?>
<?lsp end ?>
<?lsp W.footer(c) ?>
