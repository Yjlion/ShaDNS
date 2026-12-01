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
   { "mask returned on every decision", function()
      local b = E.builder()
      b.add("video.example", C.bit.streaming | C.bit.social)
      b.commit()
      local prof = { block_mask = C.bit.gambling, allow = {}, deny = {} }
      local r = P.decide(prof, "www.video.example")
      T.eq(r.action, "allow")
      T.eq(r.mask, C.bit.streaming | C.bit.social)
      T.eq(P.decide(prof, "plain.example").mask, 0)
      T.eq(C.text(r.mask), "social,streaming")
      T.eq(C.text(r.mask, "streaming"), "streaming,social")
      T.is_nil(C.text(0))
   end },
   { "allowlist only", function()
      local b = E.builder()
      b.add("video.example", C.bit.streaming)
      b.add("bad-video.example", C.bit.streaming | C.bit.porn)
      b.commit()
      local prof = {
         filter_mode = "allowlist_only", essentials = true,
         block_mask = C.bit.porn, allow_mask = C.bit.streaming,
         allow = { ["school.example"] = true }, deny = { ["no.school.example"] = true },
      }
      T.eq(P.decide(prof, "www.school.example").reason, "allowlist")
      T.eq(P.decide(prof, "www.school.example").action, "allow")
      T.eq(P.decide(prof, "no.school.example").action, "allow")   -- allowlist wins, as in block mode
      local r = P.decide(prof, "cdn.video.example")
      T.eq(r.action, "allow")
      T.eq(r.reason, "allowed_category")
      T.eq(P.decide(prof, "bad-video.example").reason, "category")   -- block category beats allowed category
      T.eq(P.decide(prof, "captive.apple.com").reason, "essentials")
      T.eq(P.decide(prof, "x.connectivitycheck.gstatic.com").action, "allow")
      local n = P.decide(prof, "random.example")
      T.eq(n.action, "block")
      T.eq(n.reason, "not_allowed")
      -- CNAME targets of allowed names (CDNs) are not refused for being unlisted
      T.eq(P.decide(prof, "random.example", { cname = true }).action, "allow")
      T.eq(P.decide(prof, "bad-video.example", { cname = true }).action, "block")
      prof.essentials = false
      T.eq(P.decide(prof, "captive.apple.com").reason, "not_allowed")
      prof.filter_mode = "block"
      T.eq(P.decide(prof, "random.example").action, "allow")
   end },
}
