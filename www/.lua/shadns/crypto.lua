-- Crypto helpers on top of Mako's ba.crypto.
local util = require "shadns.util"
local config = require "shadns.config"

local M = {}

M.PBKDF2_ITER = 210000   -- OWASP 2023 recommendation for PBKDF2-HMAC-SHA256

function M.sha256_hex(s)
   return ba.crypto.hash("sha256")(s)(true, "hex")
end

function M.sha256(s)
   return ba.crypto.hash("sha256")(s)(true, "binary")
end

function M.hmac_sha256(key, s)
   return ba.crypto.hash("hmac", "sha256", key)(s)(true, "binary")
end

-- Password hashing: PBKDF2-HMAC-SHA256, 32-byte output (single block).
function M.hash_password(pw, salt, iter)
   salt = salt or util.hex(util.random_bytes(16))
   iter = iter or M.PBKDF2_ITER
   local dk = ba.crypto.PBKDF2("sha256", pw, salt, iter, 32)
   return util.hex(dk), salt, iter
end

function M.verify_password(pw, hash, salt, iter)
   if not (hash and salt and iter) then return false end
   local h = M.hash_password(pw, salt, iter)
   return util.ct_equal(h, hash)
end

-- Random URL-safe token and its storage hash.
function M.new_token(nbytes)
   local t = util.b64url_encode(util.random_bytes(nbytes or 32))
   return t, M.sha256_hex(t)
end

function M.token_hash(t) return M.sha256_hex(t) end

-- Symmetric encryption for secrets at rest (API keys, private keys).
-- AES-256-GCM with key derived from config.secret_key.
local master
local function key()
   if master then return master end
   local sk = config.secret_key
   if not sk or #sk < 32 then
      if not config.dev then
         tracep(false, 1, "ShaDNS: secret_key not set in mako.conf; using an insecure dev key")
      end
      sk = "shadns-insecure-development-key-change-me"
   end
   master = M.sha256("shadns-secretbox:" .. sk)
   return master
end

function M.seal(plain)
   if plain == nil or plain == "" then return plain end
   local iv = util.random_bytes(12)
   local gcm = ba.crypto.symmetric("GCM", key(), iv)
   local ct, tag = gcm:encrypt(plain, "binary")
   return "v1:" .. util.b64url_encode(iv) .. ":" .. util.b64url_encode(ct) .. ":" .. util.b64url_encode(tag)
end

function M.open(sealed)
   if sealed == nil or sealed == "" then return sealed end
   local iv, ct, tag = sealed:match("^v1:([^:]+):([^:]*):([^:]+)$")
   if not iv then return nil, "bad sealed value" end
   local gcm = ba.crypto.symmetric("GCM", key(), util.b64url_decode(iv))
   local ok, plain = pcall(gcm.decrypt, gcm, util.b64url_decode(ct), util.b64url_decode(tag), "binary")
   if not ok or not plain then return nil, "decrypt failed" end
   return plain
end

return M
