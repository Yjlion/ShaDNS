local P = require "shadns.ai.prompt"
return {
   { "schema enum includes all categories + none", function()
      local s = P.schema()
      local enum = s.properties.results.items.properties.category.enum
      T.eq(#enum, 18)
      T.eq(enum[#enum], "none")
      T.ok(P.system():find("gambling", 1, true))
   end },
   { "validate filters bad items", function()
      local out, rej = P.validate({ results = {
         { domain = "Casino.example", category = "gambling", confidence = 0.97, rationale = "online casino" },
         { domain = "unrequested.example", category = "ads", confidence = 0.9, rationale = "" },
         { domain = "foo.example", category = "made-up", confidence = 0.9, rationale = "" },
         { domain = "bar.example", category = "none", confidence = 3, rationale = "x" },
         { domain = "casino.example", category = "porn", confidence = 0.5, rationale = "dup" },
         "garbage",
      } }, { "casino.example", "foo.example", "bar.example" })
      T.eq(#out, 2)
      T.eq(out[1].domain, "casino.example")
      T.eq(out[1].category, "gambling")
      T.eq(out[2].confidence, 1)
      T.eq(rej, 4)
      local o2 = P.validate("nonsense", { "a.b" })
      T.eq(#o2, 0)
   end },
   { "extract json from chatter", function()
      T.eq(P.extract_json('Sure! {"results":[{"a":"}"}]} trailing'), '{"results":[{"a":"}"}]}')
      T.eq(P.extract_json("[1,[2]] x"), "[1,[2]]")
      T.is_nil(P.extract_json("no json"))
   end },
}
