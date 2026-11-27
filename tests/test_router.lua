local profiles = require "shadns.profiles"
local router = require "shadns.router"
local resolver = require "shadns.resolver"
local wire = require "shadns.dns.wire"
local E = require "shadns.filter.engine"
local C = require "shadns.filter.categories"

local function setup()
   local p1 = profiles.compile({ id = 1, pid = "abc123", org_id = 1, name = "Kids", block_mode = "nxdomain",
      logging = "full", safesearch = 1, block_ttl = 60 }, { "porn", "ads" }, { { kind = "allow", domain = "good.ads.test" } })
   local p2 = profiles.compile({ id = 2, pid = "zero00", org_id = 1, name = "Z", block_mode = "zero_ip",
      logging = "off", safesearch = 0, block_ttl = 60 }, { "ads" }, {})
   profiles._set({ abc123 = p1, zero00 = p2 }, {
      ["dns.example"] = { hostname = "dns.example", mode = "open", default_profile_id = 2, subdomain_profiles = true },
      ["private.example"] = { hostname = "private.example", mode = "restricted", subdomain_profiles = false },
   })
   local b = E.builder()
   b.add("ads.test", C.bit.ads)
   b.add("cloaked-tracker.test", C.bit.ads)
   b.commit()
end

-- Fake upstream: answers A 192.0.2.1, or a CNAME chain for "cname.test"
local calls = 0
local fake = { resolve = function(spec, q)
   calls = calls + 1
   local m = wire.parse(q)
   local qq = m.question[1]
   local answers
   if qq.name == "cname.test" then
      answers = { { type = wire.TYPE.CNAME, target = "x.cloaked-tracker.test", ttl = 100 },
                  { name = "x.cloaked-tracker.test", type = wire.TYPE.A, ip = "192.0.2.9", ttl = 100 } }
   else
      answers = { { type = wire.TYPE.A, ip = "192.0.2.1", ttl = 120 } }
   end
   return wire.respond(m, { answers = answers })
end }

return {
   { "router forms", function()
      setup()
      local r = assert(router.resolve("dns.example", ""))
      T.eq(r.profile.pid, "zero00")
      r = assert(router.resolve("DNS.example:443", "abc123"))
      T.eq(r.profile.pid, "abc123")
      r = assert(router.resolve("abc123.dns.example", ""))
      T.eq(r.profile.pid, "abc123")
      local _, status = router.resolve("private.example", "")
      T.eq(status, 403)
      _, status = router.resolve("abc123.private.example", "")
      T.eq(status, 404)
      r = assert(router.resolve("private.example", "abc123"))
      T.eq(r.profile.name, "Kids")
      _, status = router.resolve("private.example", "nope")
      T.eq(status, 404)
      _, status = router.resolve("other.host", "")
      T.eq(status, 404)
   end },
   { "resolver allow/block/cache/cloak", function()
      setup()
      local now = 0
      resolver.configure { cache_size = 100, upstream_impl = fake, clock = function() return now end }
      calls = 0
      local p = profiles.by_pid("abc123")
      local q = wire.query("www.example.org", wire.TYPE.A, { id = 55 })
      local resp, info = resolver.handle(q, { profile = p })
      T.eq(info.action, "allow")
      local m = wire.parse(resp)
      T.eq(m.id, 55)
      T.eq(m.answer[1].data, "192.0.2.1")
      -- cached
      now = 20
      resp, info = resolver.handle(wire.query("www.example.org", wire.TYPE.A, { id = 56 }), { profile = p })
      T.ok(info.cached)
      T.eq(calls, 1)
      m = wire.parse(resp)
      T.eq(m.id, 56)
      T.eq(m.answer[1].ttl, 100)
      -- category block
      resp, info = resolver.handle(wire.query("x.ads.test", wire.TYPE.A), { profile = p })
      T.eq(info.action, "block")
      T.eq(info.category, "ads")
      T.eq(wire.parse(resp).rcode, wire.RCODE.NXDOMAIN)
      -- allowlist override
      _, info = resolver.handle(wire.query("good.ads.test", wire.TYPE.A), { profile = p })
      T.eq(info.action, "allow")
      -- cname cloaking
      _, info = resolver.handle(wire.query("cname.test", wire.TYPE.A), { profile = p })
      T.eq(info.action, "block")
      T.eq(info.reason, "cname:category")
      -- zero ip mode
      resp = resolver.handle(wire.query("ads.test", wire.TYPE.A), { profile = profiles.by_pid("zero00") })
      T.eq(wire.parse(resp).answer[1].data, "0.0.0.0")
      -- safesearch rewrite
      resp, info = resolver.handle(wire.query("www.google.com", wire.TYPE.A), { profile = p })
      T.eq(info.action, "rewrite")
      m = wire.parse(resp)
      T.eq(m.answer[1].data, "forcesafesearch.google.com")
      T.eq(m.answer[2].data, "192.0.2.1")
      -- no profile: unfiltered
      _, info = resolver.handle(wire.query("ads.test", wire.TYPE.A), {})
      T.eq(info.action, "allow")
      -- malformed
      local r2, i2 = resolver.handle("garbage", {})
      T.is_nil(r2)
      T.eq(i2.status, 400)
   end },
   { "resolver observer for uncategorized", function()
      setup()
      local seen = {}
      resolver.configure { cache_size = 10, upstream_impl = fake, observer = function(n) seen[#seen + 1] = n end }
      resolver.handle(wire.query("new.unknown.test", wire.TYPE.A), { profile = profiles.by_pid("abc123") })
      resolver.handle(wire.query("good.ads.test", wire.TYPE.A), { profile = profiles.by_pid("abc123") })
      T.eq(#seen, 1)
      T.eq(seen[1], "new.unknown.test")
      resolver.configure { observer = false }
   end },
}
