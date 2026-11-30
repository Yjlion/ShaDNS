-- DB-backed runtime settings (key -> JSON value) with an in-process cache.
-- `config_version` is bumped on any change so cluster nodes can reload
-- compiled state (profiles, domains, filter selections) by polling.
local db = require "shadns.db"

local M = {}
local cache = {}
local json_encode, json_decode

local function js()
   if not json_encode then
      json_encode = ba.json.encode
      json_decode = ba.json.decode
   end
end

function M.get(name, default)
   local v = cache[name]
   if v == nil then
      js()
      local row = db.one("SELECT value FROM settings WHERE name=?", name)
      if row and row.value then
         -- Values are stored as bare JSON (set() strips the {"v":...} wrapper);
         -- re-wrap so scalars ("text", 10, true) decode too.
         local ok, dec = pcall(json_decode, '{"v":' .. row.value .. '}')
         v = ok and type(dec) == "table" and dec.v
      end
      if v == nil then v = false end
      cache[name] = v
   end
   if v == false and default ~= nil then return default end
   return v
end

function M.set(name, value)
   js()
   local enc = json_encode({ v = value })
   enc = enc:match('^{"v":(.*)}$') or enc
   db.upsert("settings", { "name", "value" }, { "name" }, { "value" }, { name, enc })
   cache[name] = value
   if name ~= "config_version" then M.bump() end
end

function M.bump()
   local v = (tonumber(M.get("config_version", 0)) or 0) + 1
   db.upsert("settings", { "name", "value" }, { "name" }, { "value" }, { "config_version", tostring(v) })
   cache.config_version = v
   M.on_change(v)
end

-- Called when the config version changes (locally or detected via poll)
local listeners = {}
function M.subscribe(fn) listeners[#listeners + 1] = fn end
function M.on_change(v)
   for _, fn in ipairs(listeners) do
      local ok, err = pcall(fn, v)
      if not ok then tracep(false, 1, "settings listener: " .. tostring(err)) end
   end
end

local seen_version
-- Poll DB for changes made by other nodes.
function M.poll()
   local row = db.one("SELECT value FROM settings WHERE name='config_version'")
   local v = row and tonumber(row.value) or 0
   if seen_version == nil then seen_version = v return end
   if v ~= seen_version then
      seen_version = v
      cache = {}
      M.on_change(v)
   end
end

function M.invalidate() cache = {} end

return M
