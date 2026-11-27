<?lsp
-- Apple configuration profile (iOS 14+/macOS 11+) for encrypted DNS.
local W = require "shadns.web"
local service = require "shadns.service"
local util = require "shadns.util"
local c = W.page(_ENV, { org_role = "viewer" })
if not c then return end
local p = service.profile(tonumber(request:data("id")) or 0, (not c.is_admin) and c.org.id or nil)
local ep = p and W.endpoints(p)[1]
if not ep then response:setstatus(404) response:write("not found") return end
local function uuid()
   local h = util.hex(util.random_bytes(16))
   return (h:sub(1,8) .. "-" .. h:sub(9,12) .. "-4" .. h:sub(14,16) .. "-a" .. h:sub(18,20) .. "-" .. h:sub(21,32)):upper()
end
local e = util.esc
response:setcontenttype("application/x-apple-aspen-config")
response:setheader("Content-Disposition", 'attachment; filename="' .. p.pid .. '.mobileconfig"')
response:write("<" .. "?xml version=\"1.0\" encoding=\"UTF-8\"?" .. ">\n")
response:write([[<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>PayloadContent</key><array><dict>
<key>DNSSettings</key><dict><key>DNSProtocol</key><string>HTTPS</string><key>ServerURL</key><string>]] .. e(ep.url) .. [[</string></dict>
<key>PayloadDisplayName</key><string>]] .. e(c.brand .. " – " .. p.name) .. [[</string>
<key>PayloadIdentifier</key><string>com.shadns.dns.]] .. e(p.pid) .. [[</string>
<key>PayloadType</key><string>com.apple.dnsSettings.managed</string>
<key>PayloadUUID</key><string>]] .. uuid() .. [[</string><key>PayloadVersion</key><integer>1</integer>
</dict></array>
<key>PayloadDisplayName</key><string>]] .. e(c.brand .. " DNS (" .. p.name .. ")") .. [[</string>
<key>PayloadIdentifier</key><string>com.shadns.profile.]] .. e(p.pid) .. [[</string>
<key>PayloadRemovalDisallowed</key><false/>
<key>PayloadType</key><string>Configuration</string>
<key>PayloadUUID</key><string>]] .. uuid() .. [[</string><key>PayloadVersion</key><integer>1</integer>
</dict></plist>]])
?>
