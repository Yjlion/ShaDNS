<?lsp
local W = require "shadns.web"
local db = require "shadns.db"
local ai = require "shadns.ai"
local categories = require "shadns.filter.categories"
local settings = require "shadns.settings"
local c = W.page(_ENV, { admin = true, title = "AI categorization", nav = "admin" })
if not c then return end
local back = "/admin/ai.lsp"
local status_f = request:data("status") or "pending"
if c.method == "POST" then
   local a = request:data("action")
   if a == "settings" then
      local num = function(k, d, lo, hi) local v = tonumber(request:data(k)) or d return math.max(lo, math.min(hi, v)) end
      local provider = request:data("provider") == "openai_compat" and "openai_compat" or "anthropic"
      local effort = request:data("effort")
      if effort ~= "low" and effort ~= "medium" and effort ~= "high" then effort = "low" end
      ai.save_config {
         enabled = request:data("enabled") ~= nil, provider = provider, model = (request:data("model") or ""):sub(1, 100),
         api_key = request:data("api_key"), clear_key = request:data("clear_key") ~= nil,
         base_url = (request:data("base_url") or ""):sub(1, 300), effort = effort,
         batch_size = num("batch_size", 50, 1, 200), daily_request_cap = num("daily_request_cap", 24, 0, 10000),
         daily_token_cap = num("daily_token_cap", 500000, 0, 100000000), min_hits = num("min_hits", 3, 1, 1000000),
         auto_apply = request:data("auto_apply") ~= nil, auto_threshold = num("auto_threshold", 0.9, 0.5, 1),
         never_send = (request:data("never_send") or ""):sub(1, 2000),
      }
      W.redirect(c, back, "AI settings saved.")
   elseif a == "run" then
      require("shadns.jobs").defer(function()
         local res, err = ai.run_batch()
         settings.set("ai_last_manual", { at = os.time(), ok = res ~= nil, err = err, res = res })
      end, true)
      W.redirect(c, back, "Batch started. Reload in a few seconds.")
   elseif a == "review" then
      local decision = request:data("decision")
      local n = 0
      local ids = {}
      local idlist = request:data("ids") or ""
      for id in idlist:gmatch("%d+") do if request:data("sel_" .. id) then ids[#ids + 1] = tonumber(id) end end
      for _, id in ipairs(ids) do
         if decision == "approve" then ai.apply(id, c.user.id, "approved")
         elseif decision == "reject" then ai.reject(id, c.user.id)
         elseif decision == "requeue" then
            local r = db.one("SELECT domain FROM ai_classifications WHERE id=?", id)
            if r then ai.reject(id, c.user.id) ai.requeue(r.domain) end
         end
         n = n + 1
      end
      if n > 0 then settings.set("custom_categories_version", os.time()) end
      W.redirect(c, back .. "?status=" .. W.qs(status_f), n .. " item(s) updated.")
   elseif a == "recat" then
      local slug = request:data("slug")
      if categories.valid(slug) then
         ai.recategorize(tonumber(request:data("id")), slug, c.user.id)
         settings.set("custom_categories_version", os.time())
      end
      W.redirect(c, back .. "?status=" .. W.qs(status_f), "Recategorized and approved.")
   end
   return
end
local cfg = ai.get_config(false)
local usage = ai.usage_today(cfg.provider)
local q = db.one("SELECT SUM(CASE WHEN state='new' THEN 1 ELSE 0 END) AS new, SUM(CASE WHEN state='done' THEN 1 ELSE 0 END) AS done, COUNT(*) AS total FROM domain_observations") or {}
local eligible = tonumber(db.scalar("SELECT COUNT(*) AS n FROM domain_observations WHERE state='new' AND hits>=?", tonumber(cfg.min_hits) or 3)) or 0
local items = db.query("SELECT a.*, o.hits FROM ai_classifications a LEFT JOIN domain_observations o ON o.domain=a.domain WHERE a.status=? ORDER BY a.confidence DESC, a.id DESC LIMIT 200", status_f) or {}
local last = settings.get("ai_last_manual", false)
local models = require("shadns.ai.anthropic").MODELS
W.header(c)
?>
<h1>AI categorization</h1><p class="sub">Classify frequently queried domains that are in no blocklist, then review the suggestions before they take effect for every profile.</p>
<?lsp W.admin_tabs(c, "ai") ?>
<div class="flash warn">Privacy: when enabled, the registrable domain names (for example <span class="mono">example.com</span>, never client IPs or full hostnames) of uncategorized queries are sent to the selected provider. Profiles with logging off are never included. Use an OpenAI-compatible local model to keep the data on your network.</div>
<?lsp if last then ?><div class="flash <?lsp=last.ok and "ok" or "err"?>">Last manual run <?lsp=W.fmt_time(last.at)?>: <?lsp=last.ok and (W.e(last.res and last.res.classified or 0) .. " classified, " .. W.e(last.res and last.res.rejected or 0) .. " rejected, " .. W.e(last.res and last.res.auto_applied or 0) .. " auto-applied") or W.e(last.err)?></div><?lsp end ?>
<div class="grid g4">
  <div class="card stat"><div class="v"><?lsp=W.fmt_num(q.total)?></div><div class="l">Uncategorized domains observed</div></div>
  <div class="card stat"><div class="v"><?lsp=W.fmt_num(eligible)?></div><div class="l">Waiting (≥ <?lsp=cfg.min_hits?> hits)</div></div>
  <div class="card stat"><div class="v"><?lsp=W.fmt_num(usage.requests)?> / <?lsp=W.fmt_num(cfg.daily_request_cap)?></div><div class="l">Requests today</div></div>
  <div class="card stat"><div class="v"><?lsp=W.fmt_num((tonumber(usage.tokens_in) or 0) + (tonumber(usage.tokens_out) or 0))?></div><div class="l">Tokens today (cap <?lsp=W.fmt_num(cfg.daily_token_cap)?>)</div></div>
</div>
<form method="post" class="card"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="settings">
<div class="row"><h2 style="margin:0">Settings</h2><span class="spacer"></span><label class="row" style="margin:0"><input type="checkbox" name="enabled"<?lsp=cfg.enabled and " checked" or ""?>> Enabled (runs hourly)</label></div>
<div class="grid g3">
<div><label>Provider</label><select name="provider"><option value="anthropic"<?lsp=W.selected(cfg.provider,"anthropic")?>>Anthropic (Claude)</option><option value="openai_compat"<?lsp=W.selected(cfg.provider,"openai_compat")?>>OpenAI-compatible / local LLM</option></select></div>
<div><label>Model</label><input type="text" name="model" list="models" value="<?lsp=W.e(cfg.model)?>" placeholder="claude-opus-5-5"><datalist id="models"><?lsp for _, m in ipairs(models) do ?><option value="<?lsp=m.id?>"><?lsp=W.e(m.name)?></option><?lsp end ?></datalist>
<p class="hint">Blank uses Claude Opus 5.5. <span class="mono">claude-haiku-5-5</span> is the lowest-cost option.</p></div>
<div><label>Effort (Claude)</label><select name="effort"><option value="low"<?lsp=W.selected(cfg.effort,"low")?>>low</option><option value="medium"<?lsp=W.selected(cfg.effort,"medium")?>>medium</option><option value="high"<?lsp=W.selected(cfg.effort,"high")?>>high</option></select></div>
<div><label>API key</label><input type="password" name="api_key" placeholder="<?lsp=cfg.has_key and "•••••• stored (blank keeps it)" or "sk-ant-..."?>" autocomplete="new-password">
<?lsp if cfg.has_key then ?><label class="row" style="font-weight:400"><input type="checkbox" name="clear_key"> remove stored key</label><?lsp end ?></div>
<div><label>Base URL (local LLM, or API proxy)</label><input type="url" name="base_url" value="<?lsp=W.e(cfg.base_url or "")?>" placeholder="http://127.0.0.1:11434/v1"></div>
<div><label>Domains per batch</label><input type="number" name="batch_size" min="1" max="200" value="<?lsp=W.e(cfg.batch_size)?>"></div>
<div><label>Minimum hits before classifying</label><input type="number" name="min_hits" min="1" value="<?lsp=W.e(cfg.min_hits)?>"></div>
<div><label>Daily request cap</label><input type="number" name="daily_request_cap" min="0" value="<?lsp=W.e(cfg.daily_request_cap)?>"></div>
<div><label>Daily token cap</label><input type="number" name="daily_token_cap" min="0" value="<?lsp=W.e(cfg.daily_token_cap)?>"></div>
<div><label class="row" style="margin-top:28px"><input type="checkbox" name="auto_apply"<?lsp=cfg.auto_apply and " checked" or ""?>> Auto-apply high-confidence results</label></div>
<div><label>Auto-apply threshold (0.5–1)</label><input type="number" name="auto_threshold" step="0.01" min="0.5" max="1" value="<?lsp=W.e(cfg.auto_threshold)?>"></div>
<div><label>Never send (suffixes)</label><input type="text" name="never_send" value="<?lsp=W.e(cfg.never_send)?>" placeholder="corp.example, internal"></div>
</div>
<div class="row" style="margin-top:14px"><button type="submit">Save settings</button></div></form>
<form method="post" class="card row"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="run"><span>Classify the next batch of <?lsp=W.e(cfg.batch_size)?> domains now (counts toward the daily caps).</span><span class="spacer"></span><button type="submit"<?lsp=eligible == 0 and " disabled" or ""?>>Run now</button></form>
<div class="card">
<div class="row"><h2 style="margin:0">Review queue</h2><span class="spacer"></span>
<form method="get" class="row"><select name="status" data-autosubmit aria-label="Status" style="width:auto">
<?lsp for _, s in ipairs({ "pending", "auto", "approved", "rejected", "none" }) do ?><option value="<?lsp=s?>"<?lsp=W.selected(status_f, s)?>><?lsp=s == "none" and "No category" or s?></option><?lsp end ?></select></form></div>
<?lsp if #items == 0 then ?><p class="empty">Nothing here.</p><?lsp else local idl = {} for i, it in ipairs(items) do idl[i] = it.id end ?>
<form method="post" id="review"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="review"><input type="hidden" name="ids" value="<?lsp=table.concat(idl, ",")?>">
<div class="tablewrap"><table><thead><tr><th><input type="checkbox" data-check-all="#review tbody" aria-label="Select all"></th><th>Domain</th><th>Suggested</th><th>Confidence</th><th>Rationale</th><th>Hits</th><th>Model</th></tr></thead><tbody>
<?lsp for _, it in ipairs(items) do local cat = categories.by_slug[it.category] ?><tr>
<td><input type="checkbox" name="sel_<?lsp=it.id?>" aria-label="Select <?lsp=W.e(it.domain)?>"></td><td class="mono"><?lsp=W.e(it.domain)?></td>
<td><span class="badge <?lsp=it.category == "none" and "" or "warn"?>"><?lsp=W.e(cat and cat.name or it.category)?></span></td>
<td><?lsp=string.format("%.0f%%", (tonumber(it.confidence) or 0) * 100)?></td><td class="hint"><?lsp=W.e(it.rationale or "")?></td><td><?lsp=W.fmt_num(it.hits)?></td><td class="hint mono"><?lsp=W.e(it.model or "")?></td></tr><?lsp end ?>
</tbody></table></div>
<div class="row" style="margin-top:12px"><select name="decision" aria-label="Action" style="width:auto"><option value="approve">Approve selected</option><option value="reject">Reject selected</option><option value="requeue">Reject and re-classify later</option></select><button type="submit">Apply</button></div>
</form>
<h3 style="margin-top:18px">Recategorize one</h3>
<form method="post" class="row"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="recat"><select name="id" aria-label="Domain" style="width:auto"><?lsp for _, it in ipairs(items) do ?><option value="<?lsp=it.id?>"><?lsp=W.e(it.domain)?></option><?lsp end ?></select>
<select name="slug" aria-label="Category" style="width:auto"><?lsp for _, cat in ipairs(categories.list) do ?><option value="<?lsp=cat.slug?>"><?lsp=W.e(cat.name)?></option><?lsp end ?></select><button type="submit" class="secondary">Set and approve</button></form>
<?lsp end ?>
</div>
<?lsp W.footer(c) ?>
