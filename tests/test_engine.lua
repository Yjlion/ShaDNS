local E = require "shadns.filter.engine"
local C = require "shadns.filter.categories"
return {
   { "builder + suffix lookup", function()
      local b = E.builder()
      b.add_text("# comment\nads.example\n0.0.0.0 tracker.net\n\nEVIL.org\n", C.bit.ads)
      b.add("evil.org", C.bit.malware)
      T.eq(b.count(), 3)
      b.commit()
      local mask, m = E.lookup("x.y.ads.example")
      T.eq(mask, C.bit.ads)
      T.eq(m, "ads.example")
      mask = E.lookup("evil.org")
      T.eq(mask, C.bit.ads | C.bit.malware)
      T.eq(E.lookup("notads.example"), 0)
      T.eq(E.lookup("tracker.net"), C.bit.ads)
      T.eq(E.stats().entries, 3)
   end },
   { "match_set", function()
      local s = { ["example.com"] = true }
      T.eq(E.match_set("a.example.com", s), "example.com")
      T.is_nil(E.match_set("example.co", s))
      T.is_nil(E.match_set("x", {}))
   end },
   { "categories mask", function()
      local m = C.mask_of { "porn", "ads", "nope" }
      local s = C.slugs_of(m)
      T.eq(#s, 2)
      T.eq(s[1], "ads")
      T.eq(s[2], "porn")
   end },
}
