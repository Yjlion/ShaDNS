-- Users, sessions, CSRF, rate limiting, RBAC and single-use tokens.
local db = require "shadns.db"
local crypto = require "shadns.crypto"
local util = require "shadns.util"
local config = require "shadns.config"

local M = {}

M.COOKIE = "shadns_sid"
M.SESSION_TTL = 14 * 86400
M.ROLES = { viewer = 1, member = 2, admin = 3, owner = 4 }

---------------------------------------------------------------- users
function M.find_user_by_email(email)
   return db.one("SELECT * FROM users WHERE email=?", (email or ""):lower())
end

function M.user(id) return db.one("SELECT * FROM users WHERE id=?", id) end

function M.create_user(email, password, opts)
   opts = opts or {}
   email = email:lower()
   local hash, salt, iter
   if password then hash, salt, iter = crypto.hash_password(password) end
   local _, id = db.must("INSERT INTO users(email, name, pw_hash, pw_salt, pw_iter, email_verified, is_superadmin, created_at) VALUES(?,?,?,?,?,?,?,?)",
      email, opts.name or db.NULL, hash or db.NULL, salt or db.NULL, iter or db.NULL,
      opts.verified and 1 or 0, opts.superadmin and 1 or 0, os.time())
   return id
end

function M.set_password(user_id, password)
   local hash, salt, iter = crypto.hash_password(password)
   db.must("UPDATE users SET pw_hash=?, pw_salt=?, pw_iter=? WHERE id=?", hash, salt, iter, user_id)
   -- invalidate all other sessions
   db.exec("DELETE FROM sessions WHERE user_id=?", user_id)
end

function M.password_problem(pw)
   if type(pw) ~= "string" or #pw < 10 then return "Password must be at least 10 characters." end
   if #pw > 256 then return "Password is too long." end
   return nil
end

---------------------------------------------------------------- rate limiting
-- Fixed-window counter. Returns true if allowed.
function M.rate_ok(key, limit, window)
   local now = os.time()
   local row = db.one("SELECT count, window_start FROM login_attempts WHERE k=?", key)
   if not row or now - tonumber(row.window_start) >= window then
      db.upsert("login_attempts", { "k", "count", "window_start" }, { "k" }, { "count", "window_start" }, { key, 1, now })
      return true
   end
   if tonumber(row.count) >= limit then return false end
   db.exec("UPDATE login_attempts SET count=count+1 WHERE k=?", key)
   return true
end

---------------------------------------------------------------- sessions
local function set_cookie(response, request, value, maxage)
   local c = response:createcookie(M.COOKIE)
   c:value(value)
   c:path("/")
   c:httponly(true)
   c:secure(require("shadns.net").is_secure(request))
   if maxage then c:maxage(maxage) end
   c:activate()
end

function M.start_session(request, response, user_id)
   local token, hash = crypto.new_token(32)
   local csrf = util.b64url_encode(util.random_bytes(24))
   local org = db.scalar("SELECT org_id FROM memberships WHERE user_id=? ORDER BY created_at LIMIT 1", user_id)
   db.must("INSERT INTO sessions(id_hash, user_id, csrf, ip, ua, current_org, created_at, expires_at) VALUES(?,?,?,?,?,?,?,?)",
      hash, user_id, csrf, require("shadns.net").client_ip(request) or "", (request:header("User-Agent") or ""):sub(1, 200),
      org or db.NULL, os.time(), os.time() + M.SESSION_TTL)
   db.exec("UPDATE users SET last_login_at=? WHERE id=?", os.time(), user_id)
   set_cookie(response, request, token, M.SESSION_TTL)
   return token
end

-- Returns session (with .user) or nil. Cached on the request env.
function M.current(env)
   if env.__session ~= nil then return env.__session or nil end
   local c = env.request:cookie(M.COOKIE)
   local s
   if c then
      local v = c:value()
      if v and #v > 20 then
         s = db.one("SELECT * FROM sessions WHERE id_hash=? AND expires_at>?", crypto.token_hash(v), os.time())
         if s then
            s.user = M.user(s.user_id)
            if not s.user or tonumber(s.user.disabled) == 1 then s = nil end
         end
      end
   end
   env.__session = s or false
   return s
end

function M.logout(env)
   local s = M.current(env)
   if s then db.exec("DELETE FROM sessions WHERE id_hash=?", s.id_hash) end
   set_cookie(env.response, env.request, "", 0)
   env.__session = false
end

function M.set_current_org(s, org_id)
   db.exec("UPDATE sessions SET current_org=? WHERE id_hash=?", org_id, s.id_hash)
   s.current_org = org_id
end

function M.check_csrf(env)
   local s = M.current(env)
   if not s then return false end
   local t = env.request:data("csrf") or env.request:header("X-CSRF-Token")
   return util.ct_equal(t or "", s.csrf)
end

---------------------------------------------------------------- RBAC
function M.is_superadmin(s) return s and s.user and tonumber(s.user.is_superadmin) == 1 end

function M.role(user_id, org_id)
   local r = db.one("SELECT role FROM memberships WHERE user_id=? AND org_id=?", user_id, org_id)
   return r and r.role
end

-- True if session user has at least `minrole` in org (superadmin always).
function M.can(s, org_id, minrole)
   if not s then return false end
   if M.is_superadmin(s) then return true end
   local r = M.role(s.user_id, org_id)
   return r ~= nil and (M.ROLES[r] or 0) >= (M.ROLES[minrole] or 99)
end

function M.orgs_of(user_id)
   return db.query("SELECT o.*, m.role FROM orgs o JOIN memberships m ON m.org_id=o.id WHERE m.user_id=? ORDER BY o.name", user_id) or {}
end

---------------------------------------------------------------- tokens
-- kind: reset | verify | invite
function M.issue_token(kind, fields, ttl)
   local token, hash = crypto.new_token(32)
   db.must("INSERT INTO tokens(token_hash, kind, user_id, org_id, email, role, expires_at, created_at) VALUES(?,?,?,?,?,?,?,?)",
      hash, kind, fields.user_id or db.NULL, fields.org_id or db.NULL, fields.email or db.NULL,
      fields.role or db.NULL, os.time() + (ttl or 3600), os.time())
   return token
end

function M.peek_token(kind, token)
   if type(token) ~= "string" or #token < 20 then return nil end
   return db.one("SELECT * FROM tokens WHERE token_hash=? AND kind=? AND used_at IS NULL AND expires_at>?",
      crypto.token_hash(token), kind, os.time())
end

function M.consume_token(kind, token)
   local t = M.peek_token(kind, token)
   if not t then return nil end
   local n = db.exec("UPDATE tokens SET used_at=? WHERE token_hash=? AND used_at IS NULL", os.time(), t.token_hash)
   if (n or 0) < 1 then return nil end
   return t
end

function M.purge_expired()
   local now = os.time()
   db.exec("DELETE FROM sessions WHERE expires_at<?", now)
   db.exec("DELETE FROM tokens WHERE expires_at<?", now - 86400)
   db.exec("DELETE FROM login_attempts WHERE window_start<?", now - 86400)
end

---------------------------------------------------------------- audit
function M.audit(s, org_id, action, detail, ip)
   db.exec("INSERT INTO audit_log(ts, org_id, user_id, action, detail, ip) VALUES(?,?,?,?,?,?)",
      os.time(), org_id or db.NULL, s and s.user_id or db.NULL, action, detail or db.NULL, ip or db.NULL)
end

---------------------------------------------------------------- login flow
-- Returns user or nil, message
function M.authenticate(request, email, password)
   email = (email or ""):lower()
   local ip = require("shadns.net").client_ip(request) or "?"
   if not M.rate_ok("ip:" .. ip, 20, 900) or not M.rate_ok("email:" .. email, 8, 900) then
      return nil, "Too many attempts. Try again in 15 minutes."
   end
   local u = M.find_user_by_email(email)
   if not u or not u.pw_hash then
      crypto.hash_password(password or "", "dummy-salt-equalize-timing")
      return nil, "Invalid email or password."
   end
   if not crypto.verify_password(password or "", u.pw_hash, u.pw_salt, tonumber(u.pw_iter)) then
      return nil, "Invalid email or password."
   end
   if tonumber(u.disabled) == 1 then return nil, "This account is disabled." end
   return u
end

return M
