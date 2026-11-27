-- AI-assisted categorization of uncategorized domains (superadmin feature).
--
-- settings "ai" = { enabled, provider = "anthropic"|"openai_compat", model,
--   api_key (sealed), base_url, effort, batch_size, daily_request_cap,
--   daily_token_cap, min_hits, auto_apply (bool), auto_threshold (0..1),
--   never_send = "corp, example.org" }
local db = require "shadns.db"
local settings = require "shadns.settings"
local crypto = require "shadns.crypto"
local prompt = require "shadns.ai.prompt"

local M = {}

M.PROVIDERS = { anthropic = "Anthropic (Claude)", openai_compat = "OpenAI-compatible / local LLM" }

M.DEFAULTS = {
   enabled = false, provider = "anthropic", model = "", effort = "low",
   batch_size = 50, daily_request_cap = 24, daily_token_cap = 500000,
   min_hits = 3, auto_apply = false, auto_threshold = 0.9, never_send = "",
}

function M.get_config(reveal)
   local c = settings.get("ai", false) or {}
   local out = {}
   for k, v in pairs(M.DEFAULTS) do out[k] = v end
   for k, v in pairs(c) do out[k] = v end
   if reveal and type(out.api_key) == "string" and out.api_key:sub(1, 3) == "v1:" then
      out.api_key = crypto.open(out.api_key)
   elseif not reveal then
      out.has_key = out.api_key ~= nil and out.api_key ~= ""
      out.api_key = nil
   end
   return out
end

function M.save_config(c)
   local old = settings.get("ai", false) or {}
   local store = {}
   for k in pairs(M.DEFAULTS) do store[k] = c[k] end
   store.base_url = c.base_url
   if c.api_key and c.api_key ~= "" then store.api_key = crypto.seal(c.api_key) else store.api_key = old.api_key end
   if c.clear_key then store.api_key = nil end
   settings.set("ai", store)
end

local function today() return os.date("!%Y-%m-%d") end

function M.usage_today(provider)
   return db.one("SELECT requests, tokens_in, tokens_out FROM ai_usage WHERE day=? AND provider=?", today(), provider)
      or { requests = 0, tokens_in = 0, tokens_out = 0 }
end

local function add_usage(provider, tin, tout)
   local n = db.exec("UPDATE ai_usage SET requests=requests+1, tokens_in=tokens_in+?, tokens_out=tokens_out+? WHERE day=? AND provider=?",
      tin, tout, today(), provider)
   if (n or 0) == 0 then
      db.exec("INSERT INTO ai_usage(day, provider, requests, tokens_in, tokens_out) VALUES(?,?,1,?,?)", today(), provider, tin, tout)
   end
end

-- Apply an approved classification to the global custom category table.
function M.apply(id, reviewer, status)
   local r = db.one("SELECT * FROM ai_classifications WHERE id=?", id)
   if not r then return nil, "not found" end
   db.tx(function()
      db.exec("UPDATE ai_classifications SET status=?, reviewed_by=?, reviewed_at=? WHERE id=?",
         status or "approved", reviewer or db.NULL, os.time(), id)
      if r.category ~= "none" then
         db.upsert("custom_categories", { "domain", "slug", "source", "created_at" }, { "domain", "slug" }, {},
            { r.domain, r.category, "ai", os.time() })
      end
   end)
   return true
end

function M.reject(id, reviewer)
   db.exec("UPDATE ai_classifications SET status='rejected', reviewed_by=?, reviewed_at=? WHERE id=?",
      reviewer or db.NULL, os.time(), id)
   -- if it had been applied, remove the AI-sourced entry
   local r = db.one("SELECT domain, category FROM ai_classifications WHERE id=?", id)
   if r then db.exec("DELETE FROM custom_categories WHERE domain=? AND slug=? AND source='ai'", r.domain, r.category) end
end

-- Change the category of a classification (admin override) and approve it.
function M.recategorize(id, slug, reviewer)
   local r = db.one("SELECT * FROM ai_classifications WHERE id=?", id)
   if not r then return nil end
   db.exec("DELETE FROM custom_categories WHERE domain=? AND source='ai'", r.domain)
   db.exec("UPDATE ai_classifications SET category=? WHERE id=?", slug, id)
   return M.apply(id, reviewer, "approved")
end

-- Requeue a domain for classification (e.g. "re-run with another model").
function M.requeue(domain)
   db.exec("UPDATE domain_observations SET state='new' WHERE domain=?", domain)
end

-- Classify one batch now. Returns summary table or nil, err.
function M.run_batch(cfg, limit)
   cfg = cfg or M.get_config(true)
   local provider = require("shadns.ai." .. (cfg.provider or "anthropic"))
   local usage = M.usage_today(cfg.provider)
   if tonumber(usage.requests) >= (tonumber(cfg.daily_request_cap) or 24) then return nil, "daily request cap reached" end
   if tonumber(usage.tokens_in) + tonumber(usage.tokens_out) >= (tonumber(cfg.daily_token_cap) or 500000) then
      return nil, "daily token cap reached"
   end
   local rows = db.query("SELECT domain FROM domain_observations WHERE state='new' AND hits>=? ORDER BY hits DESC LIMIT ?",
      tonumber(cfg.min_hits) or 3, limit or tonumber(cfg.batch_size) or 50) or {}
   if #rows == 0 then return { classified = 0 } end
   local domains = {}
   for i, r in ipairs(rows) do domains[i] = r.domain end
   -- mark in-flight so a crash doesn't loop forever on the same batch
   for _, d in ipairs(domains) do db.exec("UPDATE domain_observations SET state='sent' WHERE domain=?", d) end

   local res, err, partial = provider.classify(cfg, domains)
   local r = res or partial
   if r then add_usage(cfg.provider, r.tokens_in or 0, r.tokens_out or 0) end
   if not res then
      for _, d in ipairs(domains) do db.exec("UPDATE domain_observations SET state='new' WHERE domain=?", d) end
      return nil, err
   end
   local items, rejected = prompt.validate(res.items, domains)
   local auto = cfg.auto_apply and tonumber(cfg.auto_threshold) or nil
   local applied, now = 0, os.time()
   local got = {}
   for _, it in ipairs(items) do
      got[it.domain] = true
      local status = "pending"
      if it.category == "none" then status = "none" end
      local _, id = db.must("INSERT INTO ai_classifications(domain, category, confidence, rationale, model, status, created_at) VALUES(?,?,?,?,?,?,?)",
         it.domain, it.category, it.confidence, it.rationale, res.model or "", status, now)
      if status == "pending" and auto and it.confidence >= auto then
         M.apply(id, nil, "auto")
         applied = applied + 1
      end
      db.exec("UPDATE domain_observations SET state='done' WHERE domain=?", it.domain)
   end
   for _, d in ipairs(domains) do
      if not got[d] then db.exec("UPDATE domain_observations SET state='new' WHERE domain=?", d) end
   end
   if applied > 0 then settings.set("custom_categories_version", os.time()) end
   return { classified = #items, rejected = rejected, auto_applied = applied, tokens_in = res.tokens_in, tokens_out = res.tokens_out }
end

-- Hourly job.
function M.run_job()
   local cfg = M.get_config(true)
   if not cfg.enabled then return end
   if cfg.provider == "anthropic" and (not cfg.api_key or cfg.api_key == "") then return end
   local res, err = M.run_batch(cfg)
   if not res then tracep(false, 3, "AI categorize: " .. tostring(err)) end
   -- also refresh the public suffix list weekly
   M.refresh_psl()
end

function M.refresh_psl()
   local config = require "shadns.config"
   local path = config.datadir .. "/psl.dat"
   local f = io.open(path, "rb")
   local age = math.huge
   if f then
      f:close()
      local st = ba.openio("disk"):stat(path)
      if st then age = os.time() - (st.mtime or 0) end
   end
   if age > 7 * 86400 then
      local status, body = require("shadns.mail.http").post("https://publicsuffix.org/list/public_suffix_list.dat", {}, "", { method = "GET" })
      if status == 200 and body and #body > 10000 then
         local w = io.open(path, "wb")
         if w then w:write(body) w:close() end
      end
   end
   M.load_psl()
end

local psl_loaded
function M.load_psl()
   if psl_loaded then return end
   local config = require "shadns.config"
   local f = io.open(config.datadir .. "/psl.dat", "rb")
   if f then
      require("shadns.psl").load(f:read("a"))
      f:close()
      psl_loaded = true
   end
end

return M
