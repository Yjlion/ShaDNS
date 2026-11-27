local E = require "shadns.filter.engine"
local C = require "shadns.filter.categories"
local P = require "shadns.filter.policy"
return {
   { "decision order", function()
      local b = E.builder()
      b.add("casino.example", C.bit.gambling)
      b.add("ads.example", C.bit.ads)
      b.commit()
      local prof = {
         block_mask = C.bit.gambling,
         allow = { ["ok.casino.example"] = true },
         deny = { ["bad.test"] = true },
         safesearch = true,
      }
      T.eq(P.decide(prof, "www.casino.example").action, "block")
      T.eq(P.decide(prof, "www.casino.example").category, "gambling")
      T.eq(P.decide(prof, "ok.casino.example").action, "allow")
      T.eq(P.decide(prof, "ok.casino.example").reason, "allowlist")
      T.eq(P.decide(prof, "x.BAD.test").reason, "denylist")
      T.eq(P.decide(prof, "ads.example").action, "allow")   -- ads not enabled
      local r = P.decide(prof, "www.google.com")
      T.eq(r.action, "rewrite")
      T.eq(r.target, "forcesafesearch.google.com")
      T.ok(P.categorized("ads.example"))
      T.ok(not P.categorized("plain.example"))
   end },
}
