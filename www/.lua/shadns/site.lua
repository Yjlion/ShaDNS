-- Branding assets (logo, favicon) and front-page content.
--
-- Assets are stored base64-encoded in the site_assets table so every cluster
-- node serves the same files; each node keeps a decoded copy in memory,
-- dropped whenever the config version changes (see M.reset_cache).
local M = {}

M.KINDS = {
   logo = { max = 512 * 1024, types = { ["image/png"] = true, ["image/jpeg"] = true, ["image/webp"] = true, ["image/svg+xml"] = true },
      label = "PNG, JPEG, WebP or SVG, up to 512 KB" },
   favicon = { max = 128 * 1024, types = { ["image/png"] = true, ["image/x-icon"] = true, ["image/svg+xml"] = true },
      label = "PNG, ICO or SVG, up to 128 KB" },
}

M.FRONTPAGE_MODES = { builtin = true, custom = true, static = true }

---------------------------------------------------------------- pure helpers

-- Content type from magic bytes, or nil.
function M.sniff(b)
   if type(b) ~= "string" or #b < 4 then return nil end
   if b:sub(1, 8) == "\137PNG\r\n\26\n" then return "image/png" end
   if b:sub(1, 3) == "\255\216\255" then return "image/jpeg" end
   if b:sub(1, 4) == "RIFF" and b:sub(9, 12) == "WEBP" then return "image/webp" end
   if b:sub(1, 4) == "\0\0\1\0" then return "image/x-icon" end
   local head = b:sub(1, 1024):gsub("^\239\187\191", ""):lower()
   if head:match("^%s*<%?xml") or head:match("^%s*<svg") or head:match("^%s*<!%-%-") then
      if b:lower():find("<svg", 1, true) then return "image/svg+xml" end
   end
   return nil
end

-- Validate an upload for `kind`. Returns content type or nil, error.
function M.validate(kind, bytes)
   local k = M.KINDS[kind]
   if not k then return nil, "Unknown asset." end
   if not bytes or #bytes == 0 then return nil, "Choose a file to upload." end
   if #bytes > k.max then return nil, "File is too large (" .. k.label .. ")." end
   local ct = M.sniff(bytes)
   if not ct or not k.types[ct] then return nil, "Unsupported file type (" .. k.label .. ")." end
   if ct == "image/svg+xml" then
      local low = bytes:lower()
      if low:find("<script", 1, true) or low:find("<foreignobject", 1, true) or low:find("javascript:", 1, true)
         or low:find("%son%a+%s*=") then
         return nil, "SVG files with scripts or event handlers are not allowed."
      end
   end
   return ct
end

-- "#rrggbb" (lowercased) or nil.
function M.valid_color(s)
   if type(s) ~= "string" then return nil end
   s = s:lower()
   if s:match("^#%x%x%x%x%x%x$") then return s end
   return nil
end

-- Text color (black or white) readable on background `hex` ("#rrggbb").
function M.ink_for(hex)
   hex = M.valid_color(hex)
   if not hex then return "#fff" end
   local function lin(i)
      local c = tonumber(hex:sub(i, i + 1), 16) / 255
      return c <= 0.04045 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4
   end
   local l = 0.2126 * lin(2) + 0.7152 * lin(4) + 0.0722 * lin(6)
   -- contrast against white vs. black; pick the larger
   return (1.05 / (l + 0.05)) >= ((l + 0.05) / 0.05) and "#fff" or "#000"
end

---------------------------------------------------------------- assets (DB)

local cache = {}

function M.reset_cache() cache = {} end

function M.get(kind)
   if not M.KINDS[kind] then return nil end
   local a = cache[kind]
   if a == nil then
      local row = require("shadns.db").one("SELECT content_type, body, etag FROM site_assets WHERE name=?", kind)
      a = row and { content_type = row.content_type, body = ba.b64decode(row.body), etag = row.etag } or false
      cache[kind] = a
   end
   return a or nil
end

function M.put(kind, bytes)
   local ct, err = M.validate(kind, bytes)
   if not ct then return nil, err end
   local db = require "shadns.db"
   local etag = require("shadns.crypto").sha256_hex(bytes):sub(1, 16)
   db.upsert("site_assets", { "name", "content_type", "body", "etag", "updated_at" }, { "name" },
      { "content_type", "body", "etag", "updated_at" }, { kind, ct, ba.b64encode(bytes), etag, os.time() })
   cache[kind] = nil
   require("shadns.settings").set("brand_" .. kind .. "_etag", etag)
   return true
end

function M.delete(kind)
   if not M.KINDS[kind] then return end
   require("shadns.db").exec("DELETE FROM site_assets WHERE name=?", kind)
   cache[kind] = nil
   require("shadns.settings").set("brand_" .. kind .. "_etag", false)
end

-- URL for the current asset, or nil when none is uploaded.
function M.url(kind)
   local etag = require("shadns.settings").get("brand_" .. kind .. "_etag")
   return etag and ("/brand/" .. kind .. "?v=" .. etag) or nil
end

-- Directory-function handler for /brand/<kind>.
function M.serve(_ENV, kind)
   local a = M.get(kind)
   response:setheader("X-Content-Type-Options", "nosniff")
   if not a then
      response:setstatus(404)
      response:write("not found")
      return true
   end
   local etag = '"' .. a.etag .. '"'
   response:setheader("ETag", etag)
   response:setheader("Cache-Control", "public, max-age=86400")
   if a.content_type == "image/svg+xml" then
      response:setheader("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; sandbox")
   end
   if request:header("If-None-Match") == etag then
      response:setstatus(304)
      return true
   end
   response:setcontenttype(a.content_type)
   response:setheader("Content-Length", tostring(#a.body))
   response:write(a.body)
   return true
end

---------------------------------------------------------------- front page

function M.site_dir()
   return require("shadns.config").datadir .. "/site"
end

-- Contents of <datadir>/site/index.html, or nil.
function M.static_index()
   local fp = ba.openio("disk"):open(M.site_dir() .. "/index.html", "r")
   if not fp then return nil end
   local data = fp:read("a")
   fp:close()
   return data
end

function M.frontpage_mode()
   local m = require("shadns.settings").get("frontpage_mode", "builtin")
   return M.FRONTPAGE_MODES[m] and m or "builtin"
end

return M
