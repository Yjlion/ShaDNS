-- Background job scheduler.
--  * Timers fire on the Mako dispatcher; job bodies run on a ba.thread worker
--    so blocking DB/network I/O never stalls the server.
--  * `singleton` jobs take a DB lease lock so only one cluster node runs them.
local db = require "shadns.db"
local config = require "shadns.config"

local M = {}

local jobs = {}
local worker, slow_worker   -- slow worker: downloads / AI calls; fast: logs, mail, polls
local running = {}

local function now() return os.time() end

-- Acquire/renew a named lease. Returns true if this node holds it.
function M.lease(name, ttl)
   local me = config.node
   local t = now()
   local row = db.one("SELECT holder, expires_at FROM locks WHERE name=?", name)
   if not row then
      local ok = db.exec("INSERT INTO locks(name, holder, expires_at) VALUES(?,?,?)", name, me, t + ttl)
      if ok then return true end
      row = db.one("SELECT holder, expires_at FROM locks WHERE name=?", name)
      if not row then return false end
   end
   if row.holder == me or tonumber(row.expires_at) < t then
      local n = db.exec("UPDATE locks SET holder=?, expires_at=? WHERE name=? AND (holder=? OR expires_at<?)",
         me, t + ttl, name, me, t)
      return (n or 0) > 0
   end
   return false
end

function M.release(name)
   db.exec("DELETE FROM locks WHERE name=? AND holder=?", name, config.node)
end

-- Register a job: { name=, every=<seconds>, singleton=bool, slow=bool, delay=, run=function() }
function M.add(job)
   jobs[#jobs + 1] = job
   job.next_at = now() + (job.delay or job.every)
end

local function exec(job)
   if running[job.name] then job.pending = true return end   -- re-run once when done
   running[job.name] = true
   job.pending = false
   local w = job.slow and slow_worker or worker
   w:run(function()
      local ok, err = pcall(function()
         if job.singleton and not M.lease("job:" .. job.name, math.max(job.every * 2, 120)) then return end
         job.run()
      end)
      running[job.name] = nil
      job.last_run, job.last_ok, job.last_err = now(), ok, (not ok) and tostring(err) or nil
      if not ok then tracep(false, 1, "job " .. job.name .. " failed: " .. tostring(err)) end
      if job.pending then exec(job) end
   end)
end

function M.run_now(name)
   for _, j in ipairs(jobs) do if j.name == name then exec(j) return true end end
   return false
end

function M.list() return jobs end

local timer
function M.start()
   worker = ba.thread.create()
   slow_worker = ba.thread.create()
   timer = ba.timer(function()
      local t = now()
      for _, j in ipairs(jobs) do
         if t >= j.next_at then
            j.next_at = t + j.every
            exec(j)
         end
      end
      return true
   end)
   timer:set(1000)
end

function M.stop()
   if timer then timer:cancel() timer = nil end
end

-- Run arbitrary blocking work on the shared worker thread.
function M.defer(fn, slow)
   local w = slow and slow_worker or worker
   if w then w:run(function()
      local ok, err = pcall(fn)
      if not ok then tracep(false, 1, "deferred task failed: " .. tostring(err)) end
   end) else fn() end
end

return M
