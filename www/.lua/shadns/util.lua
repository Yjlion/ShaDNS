-- Small, dependency-free helpers. Usable both inside Mako and plain Lua (tests).
local M = {}

local byte, char, fmt, concat = string.byte, string.char, string.format, table.concat

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
local B64DEC = {}
for i = 1, 64 do B64DEC[byte(B64, i)] = i - 1 end
B64DEC[byte"+"] = 62
B64DEC[byte"/"] = 63

-- RFC 4648 base64url, no padding (as required by RFC 8484)
function M.b64url_encode(s)
   if ba and ba.b64urlencode then return (ba.b64urlencode(s):gsub("=+$", "")) end
   local out, n = {}, #s
   for i = 1, n, 3 do
      local a, b, c = byte(s, i, i + 2)
      local v = (a << 16) | ((b or 0) << 8) | (c or 0)
      out[#out + 1] = char(byte(B64, (v >> 18) + 1), byte(B64, ((v >> 12) & 63) + 1))
      if b then out[#out + 1] = char(byte(B64, ((v >> 6) & 63) + 1)) end
      if c then out[#out + 1] = char(byte(B64, (v & 63) + 1)) end
   end
   return concat(out)
end

-- Strict decoder: returns nil on invalid characters.
function M.b64url_decode(s)
   if type(s) ~= "string" then return nil end
   s = s:gsub("=+$", "")
   local out, bits, nbits = {}, 0, 0
   for i = 1, #s do
      local v = B64DEC[byte(s, i)]
      if not v then return nil end
      bits = (bits << 6) | v
      nbits = nbits + 6
      if nbits >= 8 then
         nbits = nbits - 8
         out[#out + 1] = char((bits >> nbits) & 0xFF)
      end
   end
   if nbits >= 6 then return nil end -- impossible length (4n+1)
   return concat(out)
end

local B32 = "abcdefghijklmnopqrstuvwxyz234567"
-- Lowercase base32 identifier from random bytes (DNS-label safe).
function M.random_id(len, rnd)
   len = len or 10
   rnd = rnd or M.random_bytes
   local raw = rnd(len)
   local out = {}
   for i = 1, len do out[i] = B32:sub((byte(raw, i) % 32) + 1, (byte(raw, i) % 32) + 1) end
   return concat(out)
end

function M.random_bytes(n)
   if ba and ba.rndbs then return ba.rndbs(n) end
   local t = {}
   for i = 1, n do t[i] = char(math.random(0, 255)) end
   return concat(t)
end

function M.hex(s)
   return (s:gsub(".", function(c) return fmt("%02x", byte(c)) end))
end

function M.unhex(h)
   return (h:gsub("%x%x", function(p) return char(tonumber(p, 16)) end))
end

local HTML = { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;", ['"'] = "&quot;", ["'"] = "&#39;" }
function M.esc(s)
   if s == nil then return "" end
   return (tostring(s):gsub("[&<>\"']", HTML))
end

function M.trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

function M.split(s, sep)
   local t = {}
   for part in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do t[#t + 1] = part end
   return t
end

-- Normalise a domain name: lowercase, strip trailing dot/whitespace.
-- Returns nil for anything that is not a plausible hostname.
function M.normalize_domain(d)
   if type(d) ~= "string" then return nil end
   d = d:lower():gsub("^%s+", ""):gsub("%s+$", ""):gsub("%.$", "")
   if d:sub(1, 2) == "*." then d = d:sub(3) end
   if #d == 0 or #d > 253 then return nil end
   if d:find("[^%w%-%._]") then return nil end
   for label in d:gmatch("[^.]+") do
      if #label > 63 then return nil end
   end
   if d:find("%.%.") or d:sub(1, 1) == "." then return nil end
   return d
end

function M.valid_email(e)
   return type(e) == "string" and #e <= 254 and e:match("^[^%s@]+@[^%s@]+%.[^%s@]+$") ~= nil
end

-- Constant time string compare
function M.ct_equal(a, b)
   if type(a) ~= "string" or type(b) ~= "string" or #a ~= #b then return false end
   local r = 0
   for i = 1, #a do r = r | (byte(a, i) ~ byte(b, i)) end
   return r == 0
end

function M.now() return os.time() end

function M.shallow_copy(t)
   local r = {}
   for k, v in pairs(t) do r[k] = v end
   return r
end

return M
