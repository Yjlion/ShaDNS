-- Blocklist manager: downloads IPFire DBL category lists (domains.txt) with
-- conditional GET into <datadir>/lists/, then rebuilds the in-memory index
-- from cached files plus custom/AI categorizations stored in the DB.
--
-- IPFire DBL is licensed CC BY-SA 4.0 — https://www.ipfire.org/dbl
local db = require "shadns.db"
local config = require "shadns.config"
local categories = require "shadns.filter.categories"
local engine = require "shadns.filter.engine"
local profiles = require "shadns.profiles"
local util = require "shadns.util"

local M = {}

local function listdir()
   return config.datadir .. "/lists"
end

local function path_of(slug) return listdir() .. "/" .. slug .. ".txt" end

local function readfile(p)
   local f = io.open(p, "rb")
   if not f then return nil end
   local s = f:read("a")
   f:close()
   return s
end

local function writefile(p, s)
   local tmp = p .. ".tmp"
   local f, err = io.open(tmp, "wb")
   if not f then return nil, err end
   f:write(s)
   f:close()
   return os.rename(tmp, p)
end

-- Which slugs should be loaded: any enabled in a profile, plus "always load"
-- admin option (useful for AI categorization of what's already known).
function M.wanted()
   local mask = profiles.used_mask()
   local want = {}
   local load_all = require("shadns.settings").get("blocklists_load_all", false)
   for _, c in ipairs(categories.list) do
      if load_all or (mask & c.bit) ~= 0 then want[#want + 1] = c.slug end
   end
   return want
end

-- Download one list if changed. Returns "updated" | "unchanged" | nil, err
function M.fetch(slug)
   if not categories.valid(slug) then return nil, "unknown list" end
   local row = db.one("SELECT etag, last_modified FROM blocklists WHERE slug=?", slug) or {}
   local url = (config.blocklists.base_url or "https://dbl.ipfire.org/lists/") .. slug .. "/domains.txt"
   local h = require("httpc").create { timeout = 60000 }
   local hdr = { ["User-Agent"] = "ShaDNS/" .. (require("shadns.version")) }
   local cached = io.open(path_of(slug), "rb")
   if cached then
      cached:close()
      if row.etag then hdr["If-None-Match"] = row.etag end
      if row.last_modified then hdr["If-Modified-Since"] = row.last_modified end
   end
   local ok, err = h:request { url = url, method = "GET", header = hdr }
   if not ok then h:close() return nil, err end
   local status = h:status()
   if status == 304 then
      h:close()
      db.exec("UPDATE blocklists SET fetched_at=?, error=NULL WHERE slug=?", os.time(), slug)
      return "unchanged"
   end
   if status ~= 200 then h:close() return nil, "HTTP " .. tostring(status) end
   local body = h:read("a")
   local etag, lm = h:header("ETag"), h:header("Last-Modified")
   h:close()
   if not body or #body == 0 then return nil, "empty body" end
   local wok, werr = writefile(path_of(slug), body)
   if not wok then return nil, werr end
   local count = 0
   for line in body:gmatch("[^\n]+") do if line:sub(1, 1) ~= "#" then count = count + 1 end end
   db.upsert("blocklists", { "slug", "etag", "last_modified", "entry_count", "fetched_at", "error" }, { "slug" },
      { "etag", "last_modified", "entry_count", "fetched_at", "error" },
      { slug, etag or db.NULL, lm or db.NULL, count, os.time(), db.NULL })
   return "updated"
end

-- Rebuild the in-memory index from local files + DB custom categories.
function M.rebuild()
   local b = engine.builder()
   local loaded = {}
   for _, slug in ipairs(M.wanted()) do
      local body = readfile(path_of(slug))
      if body then
         local n = b.add_text(body, categories.bit[slug])
         loaded[#loaded + 1] = slug .. "=" .. n
      end
   end
   for _, r in ipairs(db.query("SELECT domain, slug FROM custom_categories") or {}) do
      local d = util.normalize_domain(r.domain)
      if d and categories.bit[r.slug] then b.add(d, categories.bit[r.slug]) end
   end
   local st = b.commit()
   tracep(false, 5, string.format("ShaDNS filter index: %d domains (%s)", st.entries, table.concat(loaded, ", ")))
   return st
end

-- Refresh all wanted lists (respecting minimum interval) and rebuild.
function M.refresh(force)
   local min_age = (config.blocklists.refresh_minutes or 360) * 60
   if min_age < 3600 then min_age = 3600 end   -- IPFire guidance: <= 1 fetch/hour
   local changed = false
   for _, slug in ipairs(M.wanted()) do
      local row = db.one("SELECT fetched_at, enabled FROM blocklists WHERE slug=?", slug)
      local age = row and row.fetched_at and (os.time() - tonumber(row.fetched_at)) or math.huge
      local exists = readfile(path_of(slug)) ~= nil
      if (force and age > 300) or age >= min_age or not exists then
         local res, err = M.fetch(slug)
         if res == "updated" then changed = true end
         if not res then
            tracep(false, 1, "blocklist " .. slug .. ": " .. tostring(err))
            db.upsert("blocklists", { "slug", "error" }, { "slug" }, { "error" }, { slug, tostring(err) })
         end
      end
   end
   return changed
end

function M.init()
   local dio = ba.openio("disk")
   dio:mkdir(listdir())
end

return M
