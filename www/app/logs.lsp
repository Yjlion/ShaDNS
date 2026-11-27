<?lsp
local W = require "shadns.web"
local db = require "shadns.db"
local wire = require "shadns.dns.wire"
local c = W.page(_ENV, { org_role = "viewer", title = "Query log", nav = "logs" })
if not c then return end
local profs = db.query("SELECT id, name, logging FROM profiles WHERE org_id=? ORDER BY name", c.org.id) or {}
local allowed = {}
for _, p in ipairs(profs) do allowed[tonumber(p.id)] = p end
local pf = tonumber(request:data("profile"))
if pf and not allowed[pf] then pf = nil end
local q = request:data("q") or ""
local action = request:data("action")
local where, args = {}, {}
if pf then where[#where + 1] = "profile_id=?" args[#args + 1] = pf
else
   if #profs == 0 then where[#where + 1] = "1=0" else
      local ph = {} for i, p in ipairs(profs) do ph[i] = "?" args[#args + 1] = p.id end
      where[#where + 1] = "profile_id IN (" .. table.concat(ph, ",") .. ")"
   end
end
if q ~= "" then where[#where + 1] = "qname LIKE ?" args[#args + 1] = "%" .. q:lower():gsub("[%%_]", "") .. "%" end
if action == "block" or action == "allow" then where[#where + 1] = "action=?" args[#args + 1] = action end
local before = tonumber(request:data("before"))
if before then where[#where + 1] = "id < ?" args[#args + 1] = before end
args[#args + 1] = 100
local rows = db.query("SELECT * FROM query_logs WHERE " .. table.concat(where, " AND ") .. " ORDER BY id DESC LIMIT ?", table.unpack(args)) or {}
local partial = request:header("HX-Request") == "true"
local function rowshtml()
   for _, r in ipairs(rows) do
      local p = allowed[tonumber(r.profile_id)]
      local cls = r.action == "block" and "err" or (r.action == "error" and "warn" or "ok")
      response:write("<tr><td>", os.date("!%m-%d %H:%M:%S", tonumber(r.ts)), "</td><td class=\"mono\">", W.e(r.qname),
         "</td><td>", W.e(wire.TYPENAME[tonumber(r.qtype)] or r.qtype), "</td><td><span class=\"badge ", cls, "\">", W.e(r.action),
         "</span>", r.reason and (" <span class=\"hint\">" .. W.e(r.reason) .. "</span>") or "", "</td><td>", W.e(p and p.name or ""),
         "</td><td class=\"mono\">", W.e(r.client_ip or ""), "</td><td>", W.e(r.latency_ms or ""), " ms</td></tr>")
   end
   if #rows == 100 then
      local qs = "profile=" .. (pf or "") .. "&q=" .. W.qs(q) .. "&action=" .. W.qs(action or "") .. "&before=" .. rows[#rows].id
      response:write('<tr id="more"><td colspan="7" style="text-align:center"><button class="secondary sm" hx-get="/app/logs.lsp?', qs,
         '" hx-target="#more" hx-swap="outerHTML">Load more</button></td></tr>')
   end
end
if partial and before then rowshtml() return end
W.header(c)
?>
<h1>Query log</h1><p class="sub">Most recent queries for profiles that have logging enabled. Times are in UTC.</p>
<form class="card row" method="get">
  <select name="profile" aria-label="Profile" style="width:auto"><option value="">All profiles</option>
  <?lsp for _, p in ipairs(profs) do ?><option value="<?lsp=p.id?>"<?lsp=W.selected(pf, p.id)?>><?lsp=W.e(p.name)?><?lsp=p.logging == "off" and " (logging off)" or ""?></option><?lsp end ?></select>
  <select name="action" aria-label="Result" style="width:auto"><option value="">All results</option><option value="block"<?lsp=W.selected(action,"block")?>>Blocked</option><option value="allow"<?lsp=W.selected(action,"allow")?>>Allowed</option></select>
  <input type="text" name="q" value="<?lsp=W.e(q)?>" placeholder="Search domain" aria-label="Search domain" style="max-width:260px">
  <button type="submit">Filter</button>
</form>
<div class="card tablewrap">
<?lsp if #rows == 0 then ?><p class="empty">No queries found. Logs are written every few seconds.</p><?lsp else ?>
<table><thead><tr><th>Time</th><th>Domain</th><th>Type</th><th>Result</th><th>Profile</th><th>Client</th><th>Latency</th></tr></thead><tbody>
<?lsp rowshtml() ?>
</tbody></table><?lsp end ?>
</div>
<?lsp W.footer(c) ?>
