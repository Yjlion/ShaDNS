<?lsp
local W = require "shadns.web"
local settings = require "shadns.settings"
local site = require "shadns.site"
local util = require "shadns.util"
local c = W.page(_ENV, { admin = true, title = "Branding", nav = "admin" })
if not c then return end
local base = "/admin/branding.lsp"
if c.method == "POST" then
   local a = request:data("action")
   if a == "identity" then
      local name = util.trim(request:data("brand") or "")
      settings.set("brand_name", name ~= "" and name:sub(1, 40) or "ShaDNS")
      settings.set("brand_hide_name", not request:data("show_name"))
      local accent = request:data("use_accent") and site.valid_color(request:data("accent"))
      settings.set("brand_accent", accent or false)
      local foot = util.trim(request:data("footer") or ""):gsub("[\r\n]+", " ")
      settings.set("brand_footer", foot ~= "" and foot:sub(1, 200) or false)
      W.redirect(c, base, "Branding saved.")
   elseif a == "upload" then
      local kind = request:data("kind")
      if not site.KINDS[kind] then W.redirect(c, base, nil, "Unknown asset.") return end
      local b64 = request:data("file_b64") or ""
      local bytes = b64 ~= "" and ba.b64decode(b64) or nil
      local ok, err = site.put(kind, bytes)
      if ok then W.redirect(c, base, (kind == "logo" and "Logo" or "Favicon") .. " uploaded.") else W.redirect(c, base, nil, err) end
   elseif a == "remove" then
      local kind = request:data("kind")
      site.delete(kind)
      W.redirect(c, base, "Removed.")
   elseif a == "frontpage" then
      local mode = request:data("mode")
      if not site.FRONTPAGE_MODES[mode] then mode = "builtin" end
      settings.set("frontpage_mode", mode)
      local html = request:data("html") or ""
      if #html > 200000 then W.redirect(c, base .. "#frontpage", nil, "Front page HTML is limited to 200 KB.") return end
      settings.set("frontpage_html", html ~= "" and html or false)
      W.redirect(c, base .. "#frontpage", "Front page saved.")
   end
   return
end
local accent = site.valid_color(settings.get("brand_accent"))
local mode = site.frontpage_mode()
local html = settings.get("frontpage_html") or ""
local static_ok = site.static_index() ~= nil
W.header(c)
?>
<h1>Administration</h1><p class="sub">Brand name, logo, colors and the public front page. Changes apply to every node.</p>
<?lsp W.admin_tabs(c, "branding") ?>
<div class="grid g2">
<form method="post" class="card"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="identity"><h2>Identity</h2>
  <label for="brand">Brand name</label><input id="brand" type="text" name="brand" maxlength="40" value="<?lsp=W.e(c.brand)?>">
  <p class="hint">Shown in the top bar, page titles and emails.</p>
  <label class="cat" style="margin-top:12px"><input type="checkbox" name="show_name"<?lsp=settings.get("brand_hide_name") and "" or " checked"?>><span><strong>Show the name next to the logo</strong><br><span class="d">Turn off when the logo already contains the name.</span></span></label>
  <label for="accent">Accent color</label>
  <div class="row"><input id="accent" type="color" name="accent" value="<?lsp=accent or "#2563eb"?>" style="width:64px;height:38px;padding:2px">
  <label class="inline" style="margin:0"><input type="checkbox" name="use_accent"<?lsp=accent and " checked" or ""?>> Use this color</label></div>
  <p class="hint">Buttons, links and highlights. Unchecked uses the default blue.</p>
  <label for="footer">Footer text</label><input id="footer" type="text" name="footer" maxlength="200" value="<?lsp=W.e(settings.get("brand_footer") or "")?>" placeholder="e.g. Operated by Example IT · support@example.com">
  <div class="row" style="margin-top:14px"><button type="submit">Save</button></div>
</form>
<div class="card"><h2>Logo and favicon</h2>
<?lsp for _, kind in ipairs { "logo", "favicon" } do local url = site.url(kind) ?>
  <form method="post" class="asset"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="upload"><input type="hidden" name="kind" value="<?lsp=kind?>">
    <input type="hidden" name="file_b64">
    <h3><?lsp=kind == "logo" and "Logo" or "Favicon"?></h3>
    <div class="row">
      <span class="assetprev"><?lsp if url then ?><img src="<?lsp=W.e(url)?>" alt="Current <?lsp=kind?>"><?lsp else ?><span class="hint">Default</span><?lsp end ?></span>
      <input type="file" accept="<?lsp=kind == "logo" and "image/png,image/jpeg,image/webp,image/svg+xml" or "image/png,image/x-icon,image/vnd.microsoft.icon,image/svg+xml,.ico"?>" data-b64="file_b64" data-max="<?lsp=site.KINDS[kind].max?>" aria-label="<?lsp=kind?> file" style="max-width:260px">
      <button type="submit" class="secondary sm">Upload</button>
    </div>
    <p class="hint"><?lsp=W.e(site.KINDS[kind].label)?><?lsp=kind == "logo" and ". Shown 28 px high in the top bar." or ". Without one, the logo is used."?></p>
  </form>
  <?lsp if url then ?><form method="post" class="inline"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="remove"><input type="hidden" name="kind" value="<?lsp=kind?>"><button class="danger sm" data-confirm="Remove the <?lsp=kind?>?">Remove <?lsp=kind?></button></form><?lsp end ?>
<?lsp end ?>
</div>
</div>
<form method="post" class="card" id="frontpage"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="frontpage"><h2>Front page</h2>
  <p class="sub">What visitors see at <span class="mono">/</span>.</p>
  <div class="modes">
    <label class="cat"><input type="radio" name="mode" value="builtin"<?lsp=W.checked(mode == "builtin")?>><span><strong>Built-in</strong><br><span class="d">The default ShaDNS landing page.</span></span></label>
    <label class="cat"><input type="radio" name="mode" value="custom"<?lsp=W.checked(mode == "custom")?>><span><strong>Custom HTML</strong><br><span class="d">The HTML below, inside the portal's top bar and footer.</span></span></label>
    <label class="cat"><input type="radio" name="mode" value="static"<?lsp=W.checked(mode == "static")?>><span><strong>Static site</strong><br><span class="d">A complete page from <span class="mono">index.html</span> in the site directory.</span></span></label>
  </div>
  <label for="html">Custom HTML</label>
  <textarea id="html" name="html" rows="14" class="mono" spellcheck="false" placeholder="<section class=&quot;hero&quot;><h1>Welcome to {{brand}}</h1>...</section>"><?lsp=W.e(html)?></textarea>
  <p class="hint">Placeholders: <code>{{brand}}</code>, <code>{{doh_url}}</code>, <code>{{login_url}}</code>, <code>{{signup_url}}</code>, <code>{{dashboard_url}}</code>. Sections: <code>{{#open}}…{{/open}}</code> shows only on an open domain, <code>{{#signed_in}}…{{/signed_in}}</code> and <code>{{^signed_in}}…{{/signed_in}}</code> by sign-in state. Inline scripts are blocked by the Content Security Policy. Portal classes such as <code>hero</code>, <code>card</code>, <code>grid g3</code> and <code>btn</code> are available.</p>
  <h3 style="margin-top:18px">Static site directory</h3>
  <p class="sub" style="margin-bottom:6px"><span class="mono"><?lsp=W.e(site.site_dir())?></span> is served at <a href="/site/">/site/</a>. Put <span class="mono">index.html</span> there, with CSS, images and scripts referenced as <span class="mono">/site/…</span>. The same placeholders work in <span class="mono">index.html</span>.</p>
  <?lsp if static_ok then ?><p class="flash ok">index.html found on this node.</p>
  <?lsp else ?><p class="flash <?lsp=mode == "static" and "err" or "warn"?>">No index.html on this node<?lsp=mode == "static" and ", so the built-in page is shown" or ""?>.</p><?lsp end ?>
  <p class="hint">The directory is local to each node. In a cluster, copy the same files to every node.</p>
  <div class="row" style="margin-top:14px"><button type="submit">Save front page</button>
    <a class="btn secondary" href="/?preview=custom" target="_blank" rel="noopener">Preview custom</a>
    <a class="btn secondary" href="/?preview=static" target="_blank" rel="noopener">Preview static</a></div>
</form>
<?lsp W.footer(c) ?>
