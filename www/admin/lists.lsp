<?lsp
local W = require "shadns.web"
local db = require "shadns.db"
local util = require "shadns.util"
local settings = require "shadns.settings"
local categories = require "shadns.filter.categories"
local c = W.page(_ENV, { admin = true, title = "Blocklists", nav = "admin" })
if not c then return end
local back = "/admin/lists.lsp"
if c.method == "POST" then
   local a = request:data("action")
   if a == "refresh" then
      require("shadns.jobs").defer(function()
         require("shadns.filter.lists").refresh(true)
         require("shadns.filter.lists").rebuild()
      end, true)
      W.redirect(c, back, "Refresh started. Lists fetched less than 5 minutes ago are skipped.")
   elseif a == "load_all" then
      settings.set("blocklists_load_all", request:data("load_all") ~= nil)
      W.redirect(c, back, "Saved.")
   elseif a == "add_custom" then
      local slug = request:data("slug")
      if not categories.valid(slug) then W.redirect(c, back, nil, "Choose a category.") return end
      local n = 0
      for item in (request:data("domains") or ""):gmatch("[^%s,;]+") do
         local d = util.normalize_domain(item)
         if d and d:find(".", 1, true) then
            db.upsert("custom_categories", { "domain", "slug", "source", "created_at" }, { "domain", "slug" }, {}, { d, slug, "admin", os.time() })
            n = n + 1
         end
      end
      settings.set("custom_categories_version", os.time())
      W.redirect(c, back, n .. " domain(s) categorized.")
   elseif a == "del_custom" then
      db.exec("DELETE FROM custom_categories WHERE domain=? AND slug=?", request:data("domain"), request:data("slug"))
      settings.set("custom_categories_version", os.time())
      W.redirect(c, back, "Removed.")
   elseif a == "lookup" then
      -- handled below (GET-like)
   end
   if a ~= "lookup" then return end
end
local rows = {}
for _, r in ipairs(db.query("SELECT * FROM blocklists") or {}) do rows[r.slug] = r end
local used = require("shadns.profiles").used_mask()
local q = request:data("lookup")
local lookup
if q and q ~= "" then
   local d = util.normalize_domain(q)
   if d then
      local mask, matched = require("shadns.filter.engine").lookup(d)
      lookup = { d = d, cats = categories.slugs_of(mask), matched = matched }
   end
end
local customs = db.query("SELECT * FROM custom_categories ORDER BY created_at DESC LIMIT 200") or {}
W.header(c)
?>
<h1>Blocklists</h1><p class="sub">Category lists from the <a href="https://www.ipfire.org/dbl">IPFire DBL</a> (CC BY-SA 4.0). Only categories used by at least one profile are downloaded and loaded into memory.</p>
<?lsp W.admin_tabs(c, "lists") ?>
<div class="card"><form method="get" class="row"><input type="text" name="lookup" value="<?lsp=W.e(q or "")?>" placeholder="Check a domain, e.g. casino.example" aria-label="Domain to check" style="max-width:340px"><button type="submit">Check</button></form>
<?lsp if lookup then ?><p style="margin-top:10px"><span class="mono"><?lsp=W.e(lookup.d)?></span>: <?lsp if #lookup.cats == 0 then ?><span class="badge">not categorized (in loaded lists)</span><?lsp else for _, s in ipairs(lookup.cats) do ?><span class="badge err"><?lsp=W.e(s)?></span> <?lsp end ?> via <span class="mono"><?lsp=W.e(lookup.matched)?></span><?lsp end ?></p><?lsp end ?></div>
<div class="card"><div class="row"><h2 style="margin:0">Categories</h2><span class="spacer"></span>
<form method="post" class="inline"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="refresh"><button class="secondary">Refresh now</button></form></div>
<div class="tablewrap"><table><thead><tr><th>Category</th><th>In use</th><th>Domains</th><th>Last fetched</th><th>Status</th></tr></thead><tbody>
<?lsp for _, cat in ipairs(categories.list) do local r = rows[cat.slug] or {} ?>
<tr><td><strong><?lsp=W.e(cat.name)?></strong> <span class="hint mono"><?lsp=cat.slug?></span></td><td><?lsp=(used & cat.bit) ~= 0 and '<span class="badge ok">yes</span>' or '<span class="badge">no</span>'?></td>
<td><?lsp=W.fmt_num(r.entry_count)?></td><td><?lsp=W.fmt_time(r.fetched_at)?></td><td><?lsp if r.error then ?><span class="badge err" title="<?lsp=W.e(r.error)?>">error</span><?lsp elseif r.fetched_at then ?><span class="badge ok">ok</span><?lsp end ?></td></tr>
<?lsp end ?></tbody></table></div>
<form method="post" style="margin-top:12px"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="load_all">
<label class="cat" style="max-width:560px"><input type="checkbox" name="load_all" data-autosubmit<?lsp=settings.get("blocklists_load_all", false) and " checked" or ""?>><span><strong>Load all categories</strong><br><span class="d">Uses more memory (about 1.2M domains) It also means domains already in any list are never sent for AI categorization, and the query log shows categories for every query.</span></span></label></form>
</div>
<div class="card"><h2>Custom categorizations</h2><p class="sub">Server-wide additions on top of the IPFire lists, from administrators or approved AI results.</p>
<form method="post" class="grid g2" style="align-items:end"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="add_custom">
<div><label>Domains</label><textarea name="domains" placeholder="one per line"></textarea></div>
<div><label>Category</label><select name="slug"><?lsp for _, cat in ipairs(categories.list) do ?><option value="<?lsp=cat.slug?>"><?lsp=W.e(cat.name)?></option><?lsp end ?></select><div class="row" style="margin-top:12px"><button type="submit">Add</button></div></div></form>
<?lsp if #customs > 0 then ?><div class="tablewrap" style="margin-top:14px"><table><thead><tr><th>Domain</th><th>Category</th><th>Source</th><th>Added</th><th></th></tr></thead><tbody>
<?lsp for _, r in ipairs(customs) do ?><tr><td class="mono"><?lsp=W.e(r.domain)?></td><td><?lsp=W.e(r.slug)?></td><td><span class="badge"><?lsp=W.e(r.source)?></span></td><td><?lsp=W.fmt_time(r.created_at)?></td>
<td style="text-align:right"><form method="post" class="inline"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="del_custom"><input type="hidden" name="domain" value="<?lsp=W.e(r.domain)?>"><input type="hidden" name="slug" value="<?lsp=W.e(r.slug)?>"><button class="danger sm">Remove</button></form></td></tr><?lsp end ?>
</tbody></table></div><?lsp end ?></div>
<?lsp W.footer(c) ?>
