-- TLS certificates for every configured domain.
--
--  * ACME (Let's Encrypt, HTTP-01) via Mako's acme/runtime for domains with
--    cert_source = 'acme'. Requires mako.conf: shadns.acme = { email=, acceptTerms=true,
--    production=true }. In a cluster only the lease holder runs ACME.
--  * Uploaded PEM certificate + key (e.g. wildcard certs for subdomain profiles)
--    for cert_source = 'upload'. Stored sealed in the `certificates` table.
--
-- All certificates (ACME + uploaded, local + from other nodes) are combined in
-- one SharkSSL object installed on Mako's HTTPS listeners; SharkSSL picks the
-- certificate by SNI.
local db = require "shadns.db"
local config = require "shadns.config"
local crypto = require "shadns.crypto"
local jobs = require "shadns.jobs"

local M = {}

local runtime              -- acme runtime (leader only)
local acme_records = {}    -- latest records handed to us by ACME (local)
local installed_sig        -- signature of the set currently on the listeners
local last_error

local function pem_not_after(pem)
   local ok, cert = pcall(ba.parsecert, ba.b64decode((pem:match("-----BEGIN CERTIFICATE-----(.-)-----END") or ""):gsub("%s", "")))
   if ok and type(cert) == "table" and cert.tod then return tonumber(cert.tod) end
   return nil
end

local function db_certs()
   local out = {}
   for _, r in ipairs(db.query("SELECT name, source, cert_pem, key_enc, not_after FROM certificates") or {}) do
      local key = crypto.open(r.key_enc)
      if key then out[#out + 1] = { name = r.name, source = r.source, certificate = r.cert_pem, privateKey = key } end
   end
   return out
end

-- Build one SharkSSL server object from all certs and install on listeners.
local function install_all(extra)
   local list = {}
   local seen = {}
   for _, r in ipairs(extra or {}) do list[#list + 1] = r seen[r.domain or r.name] = true end
   for _, r in ipairs(db_certs()) do
      if not seen[r.name] then list[#list + 1] = r end
   end
   local sig = {}
   for _, r in ipairs(list) do sig[#sig + 1] = (r.domain or r.name) .. ":" .. #tostring(r.certificate) .. ":" .. tostring(r.certificate):sub(-80) end
   table.sort(sig)
   sig = table.concat(sig, "|")
   if sig == installed_sig then return true end
   if #list == 0 then return true end
   if not (ba.slcon or ba.slcon6) then return nil, "HTTPS listener unavailable" end
   local shark = ba.create.sharkssl(nil, { server = true })
   local tpm = ba.tpm
   for _, r in ipairs(list) do
      local cert, err
      if type(r.privateKey) == "table" and r.privateKey.provider == "tpm" and tpm then
         local has = tpm.hasKey or tpm.haskey
         local create = tpm.createKey or tpm.createkey
         if has and not has(r.privateKey.name) and create then create(r.privateKey.name, r.privateKey.options) end
         cert, err = tpm.sharkcert(r.privateKey.name, r.certificate)
      else
         cert, err = ba.create.sharkcert(r.certificate, r.privateKey)
      end
      if cert then shark:addcert(cert)
      else tracep(false, 1, "ShaDNS cert " .. tostring(r.domain or r.name) .. ": " .. tostring(err)) end
   end
   local op = { shark = shark }
   if ba.slcon then ba.slcon = ba.create.servcon(ba.slcon, op) end
   if ba.slcon6 then ba.slcon6 = ba.create.servcon(ba.slcon6, op) end
   installed_sig = sig
   tracep(false, 5, "ShaDNS: installed " .. #list .. " TLS certificate(s)")
   return true
end

-- ACME installer callback: persist exportable records for other nodes, then install.
local function acme_install(records, done)
   acme_records = records
   jobs.defer(function()
      for _, r in ipairs(records) do
         if type(r.privateKey) == "string" then
            db.upsert("certificates", { "name", "source", "cert_pem", "key_enc", "not_after", "updated_at" }, { "name" },
               { "source", "cert_pem", "key_enc", "not_after", "updated_at" },
               { r.domain, "acme", r.certificate, crypto.seal(r.privateKey), pem_not_after(r.certificate) or r.expiresAt or 0, os.time() })
         end
      end
   end)
   local ok, err = install_all(records)
   done(ok, err)
end

local function acme_domains()
   local list = {}
   for _, r in ipairs(db.query("SELECT hostname FROM domains WHERE cert_source='acme' AND hostname<>'*' AND hostname<>'localhost' ORDER BY hostname") or {}) do
      list[#list + 1] = r.hostname
   end
   return list
end

local current_domains_sig

local function start_acme(domains)
   local a = config.acme
   if type(a) ~= "table" or not a.email then return end
   local sig = table.concat(domains, ",")
   if runtime and sig == current_domains_sig then return end
   if runtime then pcall(runtime.close, runtime) runtime = nil end
   current_domains_sig = sig
   if #domains == 0 then return end
   local cfg = {
      acceptTerms = a.acceptTerms == true, email = a.email, domains = domains,
      production = a.production ~= false, keyType = a.keyType or "ecc",
   }
   local rt, err = require("acme/runtime").create {
      config = cfg, io = ba.openio("home"), install = acme_install,
      notify = function(code, msg)
         if code == 3 then last_error = msg tracep(false, 1, "ACME error: " .. tostring(msg)) end
      end,
   }
   if not rt then last_error = err and (err.message or err.code) tracep(false, 1, "ACME: " .. tostring(last_error)) return end
   runtime = rt
   runtime:start()
end

-- Periodic (every node): load certificates from DB; leader manages ACME.
function M.sync()
   local leader = config.acme and jobs.lease("acme", 900)
   if leader then
      -- ACME runtime uses timers/cosockets: create it on the dispatcher
      local domains = acme_domains()   -- DB read here (worker), not on the dispatcher
      ba.timer(function() start_acme(domains) return false end):set(10)
   elseif runtime then
      pcall(runtime.close, runtime)
      runtime, current_domains_sig = nil, nil
   end
   install_all(acme_records)
end

function M.start()
   jobs.defer(M.sync)
end

function M.stop()
   if runtime then pcall(runtime.close, runtime) runtime = nil end
end

function M.status()
   local s = { last_error = last_error, running = runtime ~= nil }
   if runtime then
      local ok, st = pcall(runtime.status, runtime)
      if ok then s.acme = st end
   end
   return s
end

function M.renew(domain)
   if runtime then return runtime:renew(domain) end
   return nil, "ACME not running on this node"
end

-- Manual DNS-01 is out of scope for automatic runtime; wildcard certs are uploaded.
-- Validate and store an uploaded certificate chain + key.
function M.upload(name, cert_pem, key_pem)
   if not cert_pem:find("BEGIN CERTIFICATE", 1, true) then return nil, "certificate must be PEM" end
   if not key_pem:find("PRIVATE KEY", 1, true) then return nil, "private key must be PEM" end
   local ok, c = pcall(ba.create.sharkcert, cert_pem, key_pem)
   if not ok or not c then return nil, "certificate and key do not match or are invalid" end
   db.upsert("certificates", { "name", "source", "cert_pem", "key_enc", "not_after", "updated_at" }, { "name" },
      { "source", "cert_pem", "key_enc", "not_after", "updated_at" },
      { name, "upload", cert_pem, crypto.seal(key_pem), pem_not_after(cert_pem) or 0, os.time() })
   installed_sig = nil
   require("shadns.settings").bump()
   return true
end

function M.list()
   return db.query("SELECT name, source, not_after, updated_at FROM certificates ORDER BY name") or {}
end

function M.delete(name)
   db.exec("DELETE FROM certificates WHERE name=?", name)
   installed_sig = nil
   require("shadns.settings").bump()
end

return M
