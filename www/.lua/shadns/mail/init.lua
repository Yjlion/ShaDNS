-- Outbound email: queue (mail_outbox) + pluggable providers.
--
-- Provider config is stored in settings "mail" (secrets sealed):
--   { provider = "smtp"|"ses"|"sendgrid"|"mailgun"|"postmark"|"log",
--     from = "ShaDNS <no-reply@example.com>", ...provider fields }
local db = require "shadns.db"
local settings = require "shadns.settings"
local crypto = require "shadns.crypto"
local template = require "shadns.template"
local templates = require "shadns.mail.templates"
local config = require "shadns.config"

local M = {}

M.PROVIDERS = { "smtp", "ses", "sendgrid", "mailgun", "postmark", "log" }
M.SECRET_FIELDS = { password = true, api_key = true, secret_key = true }

function M.get_config()
   local c = settings.get("mail", false) or { provider = "log" }
   local out = {}
   for k, v in pairs(c) do
      if M.SECRET_FIELDS[k] and type(v) == "string" and v:sub(1, 3) == "v1:" then
         out[k] = crypto.open(v)
      else
         out[k] = v
      end
   end
   return out
end

function M.save_config(c)
   local store = {}
   local old = settings.get("mail", false) or {}
   for k, v in pairs(c) do
      if M.SECRET_FIELDS[k] then
         if v == "" or v == nil then store[k] = old[k] else store[k] = crypto.seal(v) end
      else
         store[k] = v
      end
   end
   settings.set("mail", store)
end

local function provider(name)
   return require("shadns.mail." .. name)
end

-- Enqueue a message. tpl = template name in mail/templates.lua; vars = table
function M.send(to, tpl, vars)
   local t = templates[tpl] or error("unknown mail template " .. tostring(tpl))
   vars = vars or {}
   vars.product = vars.product or settings.get("brand_name", "ShaDNS")
   vars.base_url = vars.base_url or config.base_url or ""
   local subject = template.render(t.subject, vars)
   local text = template.render(t.text, vars)
   local html = t.html and template.render(templates.layout_html:gsub("{{{body}}}", function() return t.html end), vars, true)
   db.must("INSERT INTO mail_outbox(to_addr, subject, body_text, body_html, status, attempts, next_try_at, created_at) VALUES(?,?,?,?,?,?,?,?)",
      to, subject, text, html or db.NULL, "queued", 0, os.time(), os.time())
   -- Opportunistic immediate send on the job worker
   local jobs = require "shadns.jobs"
   jobs.run_now("mail_outbox")
end

-- Deliver a message right now through the configured provider.
function M.deliver(msg, cfg)
   cfg = cfg or M.get_config()
   local p = provider(cfg.provider or "log")
   return p.send(cfg, {
      from = cfg.from or "ShaDNS <no-reply@localhost>",
      to = msg.to_addr, subject = msg.subject, text = msg.body_text, html = msg.body_html,
   })
end

-- Process queued mail (job). Exponential backoff, gives up after 8 tries.
function M.process_outbox()
   local now = os.time()
   local rows = db.query("SELECT * FROM mail_outbox WHERE status='queued' AND next_try_at<=? ORDER BY id LIMIT 50", now) or {}
   if #rows == 0 then return end
   local cfg = M.get_config()
   for _, m in ipairs(rows) do
      local ok, err = pcall(M.deliver, m, cfg)
      if ok and err ~= nil and err ~= false then ok = true elseif ok then ok, err = false, "provider returned failure" end
      if ok then
         db.exec("UPDATE mail_outbox SET status='sent', sent_at=?, error=NULL WHERE id=?", os.time(), m.id)
      else
         local attempts = (tonumber(m.attempts) or 0) + 1
         local status = attempts >= 8 and "failed" or "queued"
         db.exec("UPDATE mail_outbox SET status=?, attempts=?, next_try_at=?, error=? WHERE id=?",
            status, attempts, now + math.min(3600, 30 * 2 ^ attempts), tostring(err):sub(1, 1000), m.id)
      end
   end
   -- keep the outbox small
   db.exec("DELETE FROM mail_outbox WHERE status='sent' AND sent_at<?", now - 30 * 86400)
end

-- Split "Name <addr>" into name, addr
function M.parse_address(s)
   local name, addr = s:match("^%s*(.-)%s*<([^>]+)>%s*$")
   if addr then return (name ~= "" and name or nil), addr end
   return nil, s:match("^%s*(.-)%s*$")
end

return M
