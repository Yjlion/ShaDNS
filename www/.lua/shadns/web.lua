-- Portal page helpers for LSP pages.
--
-- Usage at the top of an LSP page:
--   <?lsp local W = require "shadns.web"
--         local c = W.page(_ENV, { auth = true, title = "Dashboard" })
--         if not c then return end ?>
local util = require "shadns.util"
local auth = require "shadns.auth"
local db = require "shadns.db"
local settings = require "shadns.settings"
local config = require "shadns.config"

local M = {}
M.e = util.esc

local function qs_escape(s)
   return (tostring(s):gsub("[^%w%-%._~]", function(ch) return string.format("%%%02X", ch:byte()) end))
end
M.qs = qs_escape

-- Prepare a page context. opts: auth (login required), admin (superadmin),
-- org_role (minimum role in current org), title, nav
function M.page(env, opts)
   opts = opts or {}
   local request, response = env.request, env.response
   response:setheader("X-Frame-Options", "DENY")
   response:setheader("Cache-Control", "no-store")
   response:setheader("Content-Security-Policy",
      "default-src 'self'; img-src 'self' data:; style-src 'self' 'unsafe-inline'; script-src 'self'; frame-ancestors 'none'; form-action 'self'")
   local c = {
      env = env, request = request, response = response, title = opts.title or "",
      nav = opts.nav, method = request:method(), brand = settings.get("brand_name", "ShaDNS"),
      msg = request:data("msg"), err = request:data("err"),
   }
   local site = require "shadns.site"
   c.logo = site.url("logo")
   c.favicon = site.url("favicon") or (c.logo == nil and "/assets/favicon.svg") or nil
   c.accent = site.valid_color(settings.get("brand_accent"))
   c.show_name = c.logo == nil or not settings.get("brand_hide_name")
   c.footer_text = settings.get("brand_footer")
   c.session = auth.current(env)
   c.user = c.session and c.session.user
   if (opts.auth or opts.admin or opts.org_role) and not c.user then
      local target = request:uri()
      if request:method() == "GET" then
         local q = {}
         for k, v in pairs(request:data()) do
            if type(v) == "string" then q[#q + 1] = qs_escape(k) .. "=" .. qs_escape(v) end
         end
         if #q > 0 then target = target .. "?" .. table.concat(q, "&") end
      end
      response:sendredirect("/login.lsp?next=" .. qs_escape(target))
      return nil
   end
   if opts.admin and not auth.is_superadmin(c.session) then
      response:setstatus(403)
      response:write("Forbidden")
      return nil
   end
   if c.user then
      c.is_admin = auth.is_superadmin(c.session)
      c.orgs = auth.orgs_of(c.user.id)
      local want = tonumber(request:data("org"))
      if want and auth.can(c.session, want, "viewer") and want ~= tonumber(c.session.current_org) then
         auth.set_current_org(c.session, want)
      end
      local cur = tonumber(c.session.current_org)
      if cur then c.org = db.one("SELECT * FROM orgs WHERE id=?", cur) end
      if (not c.org or not auth.can(c.session, c.org.id, "viewer")) and c.orgs[1] then
         c.org = c.orgs[1]
         auth.set_current_org(c.session, c.org.id)
      end
      if c.org then c.role = c.is_admin and "owner" or auth.role(c.user.id, c.org.id) end
      c.csrf = c.session.csrf
   end
   if opts.org_role then
      if not c.org then response:sendredirect("/app/org-new.lsp") return nil end
      if not auth.can(c.session, c.org.id, opts.org_role) then
         response:setstatus(403) response:write("Forbidden") return nil
      end
   end
   -- CSRF protection for state-changing requests by logged-in users
   if c.method == "POST" and c.user and not opts.no_csrf then
      if not auth.check_csrf(env) then
         response:setstatus(400)
         response:write("Invalid or missing CSRF token. Reload the page and try again.")
         return nil
      end
   end
   return c
end

function M.can(c, minrole)
   return c.org and auth.can(c.session, c.org.id, minrole)
end

function M.redirect(c, url, msg, err)
   local frag = url:match("#.*$") or ""
   url = url:sub(1, #url - #frag)
   local sep = url:find("?", 1, true) and "&" or "?"
   if msg then url = url .. sep .. "msg=" .. qs_escape(msg) sep = "&" end
   if err then url = url .. sep .. "err=" .. qs_escape(err) end
   c.response:sendredirect(url .. frag)
end

function M.csrf(c)
   return '<input type="hidden" name="csrf" value="' .. util.esc(c.csrf or "") .. '">'
end

function M.field(c, name) return c.request:data(name) end

-- Safe "next" redirect (same-site paths only)
function M.safe_next(n)
   if type(n) == "string" and n:match("^/[^/\\]") then return n end
   return "/app/"
end

local function nav_link(c, href, label, key)
   local cls = (c.nav == key) and ' class="active"' or ""
   return '<a href="' .. href .. '"' .. cls .. '>' .. label .. '</a>'
end

function M.header(c, title)
   local e = util.esc
   local out = {}
   out[#out + 1] = '<!doctype html><html lang="en"><head><meta charset="utf-8">'
   out[#out + 1] = '<meta name="viewport" content="width=device-width, initial-scale=1">'
   out[#out + 1] = '<title>' .. e(title or c.title) .. ' · ' .. e(c.brand) .. '</title>'
   out[#out + 1] = '<link rel="stylesheet" href="/assets/app.css"><link rel="icon" href="' .. e(c.favicon or "/assets/favicon.svg") .. '">'
   if c.accent then
      local ink = require("shadns.site").ink_for(c.accent)
      -- comes after app.css, so it overrides both the light and dark defaults
      out[#out + 1] = '<style>:root{--accent:' .. c.accent .. ';--accent-ink:' .. ink .. '}</style>'
   end
   out[#out + 1] = '<script src="/assets/vendor/htmx.min.js" defer></script><script src="/assets/app.js" defer></script>'
   out[#out + 1] = '<meta name="htmx-config" content=\'{"includeIndicatorStyles":false}\'>'
   out[#out + 1] = '</head><body' .. (c.csrf and (' hx-headers=\'{"X-CSRF-Token":"' .. e(c.csrf) .. '"}\'') or "") .. '>'
   if c.logo then
      out[#out + 1] = '<header class="topbar"><a class="brand" href="/"><img class="logo" src="' .. e(c.logo) .. '" alt="' ..
         (c.show_name and "" or e(c.brand)) .. '">' .. (c.show_name and (" " .. e(c.brand)) or "") .. '</a>'
   else
      out[#out + 1] = '<header class="topbar"><a class="brand" href="/">' .. '<img src="/assets/favicon.svg" alt="" width="22" height="22"> ' .. e(c.brand) .. '</a>'
   end
   if c.user then
      out[#out + 1] = '<nav>'
      out[#out + 1] = nav_link(c, "/app/", "Profiles", "profiles")
      out[#out + 1] = nav_link(c, "/app/analytics.lsp", "Analytics", "analytics")
      out[#out + 1] = nav_link(c, "/app/logs.lsp", "Logs", "logs")
      out[#out + 1] = nav_link(c, "/app/org.lsp", "Organization", "org")
      if c.is_admin then out[#out + 1] = nav_link(c, "/admin/", "Admin", "admin") end
      out[#out + 1] = '</nav><div class="userbox">'
      if c.orgs and #c.orgs > 1 then
         out[#out + 1] = '<form method="get" action="/app/" class="orgsel"><select name="org" data-autosubmit aria-label="Organization">'
         for _, o in ipairs(c.orgs) do
            out[#out + 1] = '<option value="' .. o.id .. '"' .. ((c.org and c.org.id == o.id) and " selected" or "") .. '>' .. e(o.name) .. '</option>'
         end
         out[#out + 1] = '</select></form>'
      elseif c.org then
         out[#out + 1] = '<span class="orgname">' .. e(c.org.name) .. '</span>'
      end
      out[#out + 1] = '<a href="/app/account.lsp" title="Account">' .. e(c.user.email) .. '</a>'
      out[#out + 1] = '<form method="post" action="/logout.lsp" class="inline">' .. M.csrf(c) .. '<button class="link">Sign out</button></form></div>'
   else
      out[#out + 1] = '<nav></nav><div class="userbox"><a href="/login.lsp">Sign in</a></div>'
   end
   out[#out + 1] = '</header><main class="container">'
   if c.msg then out[#out + 1] = '<div class="flash ok" role="status">' .. e(c.msg) .. '</div>' end
   if c.err then out[#out + 1] = '<div class="flash err" role="alert">' .. e(c.err) .. '</div>' end
   c.response:write(table.concat(out))
end

function M.footer(c)
   local extra = (type(c.footer_text) == "string" and c.footer_text ~= "") and ('<span>' .. util.esc(c.footer_text) .. '</span>') or ""
   c.response:write('</main><footer class="foot"><span>' .. util.esc(c.brand) .. ' ' .. require("shadns.version") ..
      '</span>' .. extra .. '<span>Category data: <a href="https://www.ipfire.org/dbl" rel="noopener">IPFire DBL</a> (CC BY-SA 4.0)</span></footer></body></html>')
end

-- Public endpoints for a profile on every applicable domain.
function M.endpoints(profile)
   local list = {}
   for host, d in pairs(require("shadns.profiles").domains()) do
      if host ~= "*" then
         local base = config.dev and host == "localhost" and "http://localhost:9357" or ("https://" .. host)
         list[#list + 1] = { host = host, url = base .. "/dns-query/" .. profile.pid,
            sub = d.subdomain_profiles and ("https://" .. profile.pid .. "." .. host .. "/dns-query") or nil,
            dot_host = d.subdomain_profiles and (profile.pid .. "." .. host) or nil }
      end
   end
   table.sort(list, function(a, b) return a.host < b.host end)
   return list
end

function M.fmt_time(t)
   t = tonumber(t)
   if not t then return "—" end
   return os.date("!%Y-%m-%d %H:%M", t) .. " UTC"
end

function M.fmt_num(n)
   n = tonumber(n) or 0
   local s = tostring(math.floor(n))
   return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

function M.admin_tabs(c, active)
   local tabs = { { "/admin/", "Status", "status" }, { "/admin/domains.lsp", "Domains & TLS", "domains" },
      { "/admin/lists.lsp", "Blocklists", "lists" }, { "/admin/ai.lsp", "AI categorization", "ai" },
      { "/admin/upstreams.lsp", "Upstreams", "upstreams" }, { "/admin/mail.lsp", "Email", "mail" },
      { "/admin/branding.lsp", "Branding", "branding" },
      { "/admin/users.lsp", "Users & orgs", "users" } }
   local out = { '<nav class="tabs">' }
   for _, t in ipairs(tabs) do
      out[#out + 1] = '<a href="' .. t[1] .. '"' .. (t[3] == active and ' class="active"' or '') .. '>' .. t[2] .. '</a>'
   end
   out[#out + 1] = '</nav>'
   c.response:write(table.concat(out))
end

function M.selected(a, b) return tostring(a) == tostring(b) and " selected" or "" end
function M.checked(v) return (v == true or tonumber(v) == 1) and " checked" or "" end

return M
