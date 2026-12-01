-- Query pipeline independent of transport:
--   parse -> policy -> cache -> upstream -> CNAME-cloak check -> response
local wire = require "shadns.dns.wire"
local Cache = require "shadns.dns.cache"
local policy = require "shadns.filter.policy"

local M = {}

local T, R = wire.TYPE, wire.RCODE
local cache = Cache.new(20000)
local upstream_impl = require "shadns.dns.upstream"
local default_upstream = upstream_impl.DEFAULT
local observer          -- function(name) for uncategorized domain tracking

function M.configure(opts)
   if opts.cache_size then cache = Cache.new(opts.cache_size, opts.clock) end
   if opts.upstream then default_upstream = opts.upstream end
   if opts.upstream_impl then upstream_impl = opts.upstream_impl end
   if opts.observer ~= nil then observer = opts.observer or nil end
end

function M.cache() return cache end

local function block_response(q, profile, decision)
   local qq = q.question[1]
   local text = decision.category or decision.reason or "blocked"
   if text == "not_allowed" then text = "not allowed" end
   local ede = { code = wire.EDE.BLOCKED, text = text }
   local mode = profile.block_mode
   if (mode == "zero_ip" or mode == "custom_ip") and (qq.type == T.A or qq.type == T.AAAA) then
      local ip
      if qq.type == T.A then
         ip = (mode == "custom_ip" and profile.block_ip4) or "0.0.0.0"
      else
         ip = (mode == "custom_ip" and profile.block_ip6) or "::"
      end
      return wire.respond(q, { answers = { { type = qq.type, ip = ip, ttl = profile.block_ttl } }, ede = ede })
   elseif mode == "zero_ip" or mode == "custom_ip" then
      return wire.respond(q, { ede = ede })  -- NODATA for other types
   end
   return wire.respond(q, { rcode = R.NXDOMAIN, ede = ede })
end

local function servfail(q, text)
   return wire.respond(q, { rcode = R.SERVFAIL, ede = text and { code = 0, text = text } or nil })
end

-- Forward through cache. Returns raw response with id = q.id and its parse.
local function forward(q, spec, cache_scope)
   local qq = q.question[1]
   local do_bit = q.opt and q.opt.do_bit or false
   local key = table.concat({ cache_scope or "d", qq.name:lower(), qq.type, qq.class, do_bit and 1 or 0, q.cd and 1 or 0 }, "|")
   local hit, age = cache:get(key)
   if hit then
      local raw = wire.age_ttls(hit.msg, hit.parsed, age)
      return wire.set_id(raw, q.id), hit.parsed, true
   end
   local upq = wire.query(qq.name, qq.type, { class = qq.class, do_bit = do_bit, cd = q.cd,
      id = math.random(0, 0xFFFF) })
   local resp, err = upstream_impl.resolve(spec, upq)
   if not resp then return nil, err end
   local parsed, perr = wire.parse(resp)
   if not parsed then return nil, "bad upstream response: " .. tostring(perr) end
   local ttl
   if parsed.rcode == R.NOERROR or parsed.rcode == R.NXDOMAIN then
      ttl = wire.min_ttl(parsed) or 0
      if #parsed.answer == 0 and ttl == 0 then ttl = 30 end   -- negative w/o SOA
      if ttl > 86400 then ttl = 86400 end
   else
      ttl = 0
   end
   if ttl > 0 then cache:put(key, { msg = resp, parsed = parsed }, ttl) end
   return wire.set_id(resp, q.id), parsed, false
end

-- Handle a raw query.  ctx = { profile = compiled|nil, upstream = spec|nil, upstream_key = }
-- Returns raw response, info table { qname=, qtype=, action=, reason=, category=,
--   categories=<mask>, rcode=, cached= , min_ttl= }
function M.handle(raw, ctx)
   local q, err = wire.parse(raw)
   if not q or q.qr or #q.question ~= 1 then
      return nil, { error = err or "bad query", status = 400 }
   end
   local qq = q.question[1]
   local name = qq.name:lower()
   local info = { qname = name, qtype = qq.type, action = "allow" }
   if q.opcode ~= 0 then
      info.action, info.rcode = "refused", R.NOTIMP
      return wire.respond(q, { rcode = R.NOTIMP }), info
   end
   if qq.type == T.ANY then
      -- RFC 8482 minimal answer
      info.action, info.rcode = "refused", R.NOERROR
      return wire.respond(q, { answers = { { type = 13, rdata = "\7RFC8482\0", ttl = 3600 } } }), info
   end

   local profile = ctx.profile
   if profile then
      local d = policy.decide(profile, name)
      info.categories = d.mask
      if d.action == "block" then
         info.action, info.reason, info.category = "block", d.reason, d.category
         info.rcode = profile.block_mode == "nxdomain" and R.NXDOMAIN or R.NOERROR
         info.min_ttl = profile.block_ttl
         return block_response(q, profile, d), info
      elseif d.action == "rewrite" then
         info.action, info.reason = "rewrite", d.reason
         -- Resolve the rewrite target and answer with CNAME + target records
         local tq = { id = q.id, opcode = 0, rd = true, cd = q.cd, opt = q.opt,
            question = { { name = d.target, type = qq.type, class = qq.class } } }
         local _, tparsed = forward(tq, ctx.upstream or default_upstream, ctx.upstream_key)
         local answers = { { type = T.CNAME, target = d.target, ttl = 300 } }
         if tparsed then
            for _, rr in ipairs(tparsed.answer) do
               answers[#answers + 1] = { name = rr.name, type = rr.type, rdata = rr.rdata, ttl = rr.ttl }
            end
         end
         info.rcode = R.NOERROR
         info.min_ttl = 300
         return wire.respond(q, { answers = answers }), info
      elseif d.reason then
         info.reason = d.reason
      end
   end

   local resp, parsed, cached = forward(q, ctx.upstream or default_upstream, ctx.upstream_key)
   if not resp then
      info.action, info.reason, info.rcode = "error", parsed, R.SERVFAIL
      return servfail(q, "upstream failure"), info
   end
   info.cached = cached
   info.rcode = parsed.rcode
   info.min_ttl = wire.min_ttl(parsed)

   -- CNAME cloaking: check every CNAME target in the answer chain
   if profile and info.reason ~= "allowlist" then
      for _, target in ipairs(wire.cname_targets(parsed)) do
         local d = policy.decide(profile, target, { cname = true })
         if d.action == "block" then
            info.action, info.reason, info.category = "block", "cname:" .. (d.reason or ""), d.category
            info.rcode = profile.block_mode == "nxdomain" and R.NXDOMAIN or R.NOERROR
            return block_response(q, profile, d), info
         end
      end
   end
   if observer and profile and info.action == "allow" and info.reason ~= "allowlist"
      and parsed.rcode == R.NOERROR and #parsed.answer > 0 and not policy.categorized(name) then
      pcall(observer, name, profile)
   end
   return resp, info
end

return M
