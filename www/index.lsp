<?lsp
local W = require "shadns.web"
local profiles = require "shadns.profiles"
local router = require "shadns.router"
local site = require "shadns.site"
local c = W.page(_ENV, { title = "Private, filtered DNS" })
if not c then return end
local host = router.strip_port(request:header("Host")) or ""
local d = profiles.domain(host)
local open = d and d.mode == "open"
local scheme = require("shadns.net").is_secure(request) and "https://" or "http://"
local doh = scheme .. (request:header("Host") or host) .. "/dns-query"

local mode = site.frontpage_mode()
local preview = request:data("preview")
if preview and c.is_admin and site.FRONTPAGE_MODES[preview] then mode = preview end
local html = mode == "custom" and require("shadns.settings").get("frontpage_html") or nil
local static = mode == "static" and site.static_index() or nil
if (mode == "custom" and not html) or (mode == "static" and not static) then mode = "builtin" end

local function render(tpl)
   return require("shadns.template").render(tpl, {
      brand = c.brand, doh_url = doh, open = open and true or false, signed_in = c.user and true or false,
      login_url = "/login.lsp", signup_url = "/signup.lsp", dashboard_url = "/app/",
   }, true)
end

if mode == "static" then
   -- A complete page supplied by the administrator; its assets live under /site/.
   response:setheader("Content-Security-Policy",
      "default-src 'self'; img-src 'self' data: https:; style-src 'self' 'unsafe-inline'; font-src 'self' data:; script-src 'self'; frame-ancestors 'none'; form-action 'self'")
   response:setcontenttype("text/html; charset=utf-8")
   response:write(render(static))
   return
end
W.header(c)
if mode == "custom" then
   response:write(render(html))
   W.footer(c)
   return
end
?>
<section class="hero">
  <h1>Encrypted DNS with content filtering</h1>
  <p>Block malware, phishing, ads and unwanted content for every device. Policies are managed per profile, for families, schools and businesses.</p>
  <div class="row" style="justify-content:center">
    <?lsp if c.user then ?><a class="btn" href="/app/">Open dashboard</a>
    <?lsp else ?><a class="btn" href="/signup.lsp">Get started</a><a class="btn secondary" href="/login.lsp">Sign in</a><?lsp end ?>
  </div>
</section>
<?lsp if open then ?>
<div class="card">
  <h2>Public resolver on this domain</h2>
  <p class="sub">Use this DNS-over-HTTPS address in your browser or operating system<?lsp=d.default_profile_id and " (the default filtering policy applies)." or "."?></p>
  <div class="copy"><code><?lsp=W.e(doh)?></code><button class="secondary sm" data-copy="<?lsp=W.e(doh)?>">Copy</button></div>
</div>
<?lsp end ?>
<div class="grid g3">
  <div class="card"><h3>Category filtering</h3><p class="sub">17 categories from the IPFire DBL, updated continuously. Includes malware, phishing, adult content, gambling and ads.</p></div>
  <div class="card"><h3>Profiles per device or group</h3><p class="sub">Each profile has its own blocklists, allow and deny rules, safe search and logging policy, or runs allowlist-only.</p></div>
  <div class="card"><h3>Self-hosted</h3><p class="sub">Your queries stay on your server. Logging can be off, anonymized or full.</p></div>
</div>
<?lsp W.footer(c) ?>
