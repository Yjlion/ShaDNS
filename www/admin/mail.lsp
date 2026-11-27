<?lsp
local W = require "shadns.web"
local db = require "shadns.db"
local mail = require "shadns.mail"
local c = W.page(_ENV, { admin = true, title = "Email", nav = "admin" })
if not c then return end
local back = "/admin/mail.lsp"
local FIELDS = { "provider", "from", "host", "port", "security", "user", "password", "api_key", "domain", "region",
   "access_key", "secret_key", "stream" }
if c.method == "POST" then
   local a = request:data("action")
   if a == "save" then
      local cfg = {}
      for _, f in ipairs(FIELDS) do cfg[f] = request:data(f) or "" end
      local okp = false
      for _, p in ipairs(mail.PROVIDERS) do if p == cfg.provider then okp = true end end
      if not okp then W.redirect(c, back, nil, "Unknown provider.") return end
      mail.save_config(cfg)
      W.redirect(c, back, "Email settings saved.")
   elseif a == "test" then
      local to = request:data("to") or c.user.email
      local ok, err = pcall(mail.deliver, { to_addr = to, subject = "ShaDNS test email",
         body_text = "This is a test email from ShaDNS. Delivery works.", body_html = "<p>This is a test email from ShaDNS. Delivery works.</p>" })
      W.redirect(c, back, ok and ("Test email sent to " .. to .. ".") or nil, (not ok) and ("Send failed: " .. tostring(err)) or nil)
   elseif a == "retry" then
      db.exec("UPDATE mail_outbox SET status='queued', attempts=0, next_try_at=? WHERE status='failed'", os.time())
      require("shadns.jobs").run_now("mail_outbox")
      W.redirect(c, back, "Failed messages queued again.")
   end
   return
end
local cfg = mail.get_config()
local recent = db.query("SELECT id, to_addr, subject, status, attempts, error, created_at FROM mail_outbox ORDER BY id DESC LIMIT 25") or {}
W.header(c)
local function v(k) return W.e(cfg[k] or "") end
local function secret(k) return (cfg[k] and cfg[k] ~= "") and "•••••• (unchanged if blank)" or "" end
?>
<h1>Email</h1><p class="sub">Used for password resets, invitations, email confirmation, reports and certificate warnings.</p>
<?lsp W.admin_tabs(c, "mail") ?>
<form method="post" class="card"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="save">
<div class="grid g2">
<div><label>Provider</label><select name="provider">
<?lsp for _, p in ipairs({ { "log", "Log only (development)" }, { "smtp", "SMTP" }, { "ses", "Amazon SES (API)" }, { "sendgrid", "SendGrid" }, { "mailgun", "Mailgun" }, { "postmark", "Postmark" } }) do ?>
<option value="<?lsp=p[1]?>"<?lsp=W.selected(cfg.provider, p[1])?>><?lsp=p[2]?></option><?lsp end ?></select></div>
<div><label>From address</label><input type="text" name="from" value="<?lsp=v("from")?>" placeholder="ShaDNS &lt;no-reply@example.com&gt;"></div>
</div>
<h3 style="margin-top:18px">SMTP</h3><div class="grid g4">
<div><label>Host</label><input type="text" name="host" value="<?lsp=v("host")?>" placeholder="smtp.example.com"></div>
<div><label>Port</label><input type="number" name="port" value="<?lsp=v("port")?>" placeholder="587"></div>
<div><label>Security</label><select name="security"><option value="starttls"<?lsp=W.selected(cfg.security,"starttls")?>>STARTTLS</option><option value="tls"<?lsp=W.selected(cfg.security,"tls")?>>TLS (465)</option><option value="none"<?lsp=W.selected(cfg.security,"none")?>>None</option></select></div>
<div><label>Username</label><input type="text" name="user" value="<?lsp=v("user")?>" autocomplete="off"></div>
<div><label>Password</label><input type="password" name="password" placeholder="<?lsp=secret("password")?>" autocomplete="new-password"></div></div>
<h3 style="margin-top:18px">API providers</h3><div class="grid g4">
<div><label>API key (SendGrid / Mailgun / Postmark)</label><input type="password" name="api_key" placeholder="<?lsp=secret("api_key")?>" autocomplete="new-password"></div>
<div><label>Mailgun domain</label><input type="text" name="domain" value="<?lsp=v("domain")?>"></div>
<div><label>Region (Mailgun us/eu · SES e.g. us-east-1)</label><input type="text" name="region" value="<?lsp=v("region")?>"></div>
<div><label>Postmark message stream</label><input type="text" name="stream" value="<?lsp=v("stream")?>" placeholder="outbound"></div>
<div><label>SES access key ID</label><input type="text" name="access_key" value="<?lsp=v("access_key")?>" autocomplete="off"></div>
<div><label>SES secret access key</label><input type="password" name="secret_key" placeholder="<?lsp=secret("secret_key")?>" autocomplete="new-password"></div></div>
<p class="hint">Secrets are encrypted at rest with the server's <code>secret_key</code>.</p>
<div class="row" style="margin-top:14px"><button type="submit">Save</button></div></form>
<div class="card"><h2>Send a test</h2><form method="post" class="row"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="test"><input type="email" name="to" value="<?lsp=W.e(c.user.email)?>" aria-label="Recipient" style="max-width:300px"><button type="submit">Send test email</button></form></div>
<div class="card"><div class="row"><h2 style="margin:0">Outbox</h2><span class="spacer"></span><form method="post" class="inline"><?lsp=W.csrf(c)?><input type="hidden" name="action" value="retry"><button class="secondary sm">Retry failed</button></form></div>
<div class="tablewrap"><table><thead><tr><th>Created</th><th>To</th><th>Subject</th><th>Status</th><th>Error</th></tr></thead><tbody>
<?lsp for _, m in ipairs(recent) do ?><tr><td><?lsp=W.fmt_time(m.created_at)?></td><td><?lsp=W.e(m.to_addr)?></td><td><?lsp=W.e(m.subject)?></td>
<td><span class="badge <?lsp=m.status == "sent" and "ok" or (m.status == "failed" and "err" or "warn")?>"><?lsp=W.e(m.status)?><?lsp=tonumber(m.attempts) > 0 and (" ×" .. m.attempts) or ""?></span></td><td class="hint"><?lsp=W.e((m.error or ""):sub(1, 120))?></td></tr><?lsp end ?>
</tbody></table></div></div>
<?lsp W.footer(c) ?>
