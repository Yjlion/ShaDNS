-- Buffered query logging: the hot path pushes into an in-memory buffer; a
-- timer flushes batches to the DB (and rolls hourly stats).
local db = require "shadns.db"
local config = require "shadns.config"

local M = {}

local buf, nbuf = {}, 0
local MAX_BUF = 50000
local counters = { total = 0, allow = 0, block = 0, rewrite = 0, error = 0, refused = 0, started = os.time() }
local hourly = {}  -- profile_id -> hour -> {total, blocked, cats = {}, top = {}}

function M.push(ev)
   if nbuf >= MAX_BUF then return end   -- shed load rather than grow unbounded
   nbuf = nbuf + 1
   buf[nbuf] = ev
end

function M.count(action)
   counters.total = counters.total + 1
   counters[action] = (counters[action] or 0) + 1
end

function M.counters() return counters end

-- Key for a blocked event in stats_hourly.detail: the blocking category slug
-- for category blocks (logged first in `category`), else the reason.
function M.stat_key(ev)
   local r = ev.reason
   if (r == "category" or r == "cname:category") and ev.category then
      return ev.category:match("^[^,]+")
   end
   return r
end

local function roll(ev)
   local hour = ev.ts - ev.ts % 3600
   local p = hourly[ev.profile_id]
   if not p then p = {} hourly[ev.profile_id] = p end
   local h = p[hour]
   if not h then h = { total = 0, blocked = 0, cats = {} } p[hour] = h end
   h.total = h.total + 1
   if ev.action == "block" then
      h.blocked = h.blocked + 1
      local key = M.stat_key(ev)
      if key then h.cats[key] = (h.cats[key] or 0) + 1 end
   end
end

-- Flush buffered events. Runs in a worker thread (blocking DB I/O).
function M.flush()
   if nbuf == 0 then return 0 end
   local batch, n = buf, nbuf
   buf, nbuf = {}, 0
   local node = config.node
   local ok, err = pcall(db.tx, function()
      for i = 1, n do
         local e = batch[i]
         db.must("INSERT INTO query_logs(ts,profile_id,client_ip,qname,qtype,rcode,action,reason,category,latency_ms,node) VALUES(?,?,?,?,?,?,?,?,?,?,?)",
            e.ts, e.profile_id, e.client_ip, e.qname, e.qtype, e.rcode, e.action, e.reason, e.category, e.latency_ms, node)
         roll(e)
      end
   end)
   if not ok then tracep(false, 1, "querylog flush failed: " .. tostring(err)) return 0 end
   -- persist hourly stats (additive merge)
   for pid, hours in pairs(hourly) do
      for hour, h in pairs(hours) do
         local row = db.one("SELECT total, blocked, detail FROM stats_hourly WHERE profile_id=? AND hour=?", pid, hour)
         local cats = {}
         if row and row.detail then
            local okd, d = pcall(ba.json.decode, row.detail)
            if okd and type(d) == "table" then cats = d end
         end
         for k, v in pairs(h.cats) do cats[k] = (cats[k] or 0) + v end
         local detail = ba.json.encode(cats)
         if row then
            db.exec("UPDATE stats_hourly SET total=total+?, blocked=blocked+?, detail=? WHERE profile_id=? AND hour=?",
               h.total, h.blocked, detail, pid, hour)
         else
            db.exec("INSERT INTO stats_hourly(profile_id,hour,total,blocked,detail) VALUES(?,?,?,?,?)",
               pid, hour, h.total, h.blocked, detail)
         end
      end
   end
   hourly = {}
   return n
end

-- Delete logs past each profile's retention.
function M.purge()
   local rows = db.query("SELECT id, log_retention_days FROM profiles") or {}
   local now = os.time()
   for _, r in ipairs(rows) do
      local days = tonumber(r.log_retention_days) or 30
      db.exec("DELETE FROM query_logs WHERE profile_id=? AND ts<?", r.id, now - days * 86400)
   end
   db.exec("DELETE FROM stats_hourly WHERE hour<?", now - 400 * 86400)
end

return M
