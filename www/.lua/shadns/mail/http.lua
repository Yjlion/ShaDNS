-- Shared helper for HTTP-API mail providers.
local M = {}

-- Returns status, body
function M.post(url, headers, body, opts)
   opts = opts or {}
   local h = require("httpc").create { timeout = opts.timeout or 20000 }
   local ok, err = h:request { url = url, method = opts.method or "POST", header = headers, size = #body,
      user = opts.user, password = opts.password }
   if not ok then h:close() return nil, err end
   h:write(body)
   local status = h:status()
   local resp = h:read("a")
   h:close()
   return status, resp
end

function M.urlencode(t)
   local parts = {}
   for _, kv in ipairs(t) do
      parts[#parts + 1] = kv[1] .. "=" .. tostring(kv[2]):gsub("[^%w%-%._~]", function(c)
         return string.format("%%%02X", c:byte())
      end)
   end
   return table.concat(parts, "&")
end

return M
