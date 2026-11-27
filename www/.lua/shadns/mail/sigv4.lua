-- AWS Signature Version 4 (pure Lua given sha256/hmac primitives).
local M = {}

local function hex(s) return (s:gsub(".", function(c) return string.format("%02x", c:byte()) end)) end

local function uri_encode(s, keep_slash)
   return (s:gsub("[^%w%-%._~" .. (keep_slash and "/" or "") .. "]", function(c)
      return string.format("%%%02X", c:byte())
   end))
end
M.uri_encode = uri_encode

-- req = { method=, host=, path=, query={ {k,v},... }, headers={name=value}, body= }
-- cred = { access_key=, secret_key=, session_token=?, region=, service= }
-- prim = { sha256 = fn(s)->binary, hmac = fn(key, s)->binary }
-- amzdate = "YYYYMMDDTHHMMSSZ"
function M.sign(req, cred, prim, amzdate)
   local date = amzdate:sub(1, 8)
   local headers = {}
   for k, v in pairs(req.headers or {}) do headers[k:lower()] = tostring(v):gsub("^%s+", ""):gsub("%s+$", "") end
   headers["host"] = req.host
   headers["x-amz-date"] = amzdate
   if cred.session_token then headers["x-amz-security-token"] = cred.session_token end
   local names = {}
   for k in pairs(headers) do names[#names + 1] = k end
   table.sort(names)
   local canon_h = {}
   for _, k in ipairs(names) do canon_h[#canon_h + 1] = k .. ":" .. headers[k] .. "\n" end
   local signed = table.concat(names, ";")
   local q = {}
   for _, kv in ipairs(req.query or {}) do q[#q + 1] = uri_encode(kv[1]) .. "=" .. uri_encode(kv[2]) end
   table.sort(q)
   local payload_hash = hex(prim.sha256(req.body or ""))
   local canonical = table.concat({ req.method, uri_encode(req.path or "/", true), table.concat(q, "&"),
      table.concat(canon_h), signed, payload_hash }, "\n")
   local scope = table.concat({ date, cred.region, cred.service, "aws4_request" }, "/")
   local sts = table.concat({ "AWS4-HMAC-SHA256", amzdate, scope, hex(prim.sha256(canonical)) }, "\n")
   local k = prim.hmac("AWS4" .. cred.secret_key, date)
   k = prim.hmac(k, cred.region)
   k = prim.hmac(k, cred.service)
   k = prim.hmac(k, "aws4_request")
   local sig = hex(prim.hmac(k, sts))
   headers["authorization"] = string.format("AWS4-HMAC-SHA256 Credential=%s/%s, SignedHeaders=%s, Signature=%s",
      cred.access_key, scope, signed, sig)
   return headers, sig, canonical
end

return M
