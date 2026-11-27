local Cache = require "shadns.dns.cache"
return {
   { "ttl expiry and lru eviction", function()
      local now = 1000
      local c = Cache.new(2, function() return now end)
      c:put("a", { msg = "A" }, 10)
      c:put("b", { msg = "B" }, 10)
      T.eq(c:get("a").msg, "A")          -- a now most recent
      c:put("c", { msg = "C" }, 10)      -- evicts b
      T.is_nil(c:get("b"))
      now = now + 5
      local v, age = c:get("a")
      T.eq(v.msg, "A")
      T.eq(age, 5)
      now = now + 10
      T.is_nil(c:get("a"))
      T.eq(c:stats().size, 1)
   end },
}
