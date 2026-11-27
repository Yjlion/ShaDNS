local psl = require "shadns.psl"
return {
   { "fallback rules", function()
      T.eq(psl.registrable("www.example.com"), "example.com")
      T.eq(psl.registrable("a.b.example.co.uk"), "example.co.uk")
      T.is_nil(psl.registrable("co.uk"))
      T.is_nil(psl.registrable("com"))
      T.eq(psl.registrable("user.github.io"), "user.github.io")
   end },
   { "wildcard and exception", function()
      psl.load("com\n*.ck\n!www.ck\n// comment\n")
      T.eq(psl.registrable("foo.bar.ck"), "foo.bar.ck")
      T.eq(psl.registrable("www.ck"), "www.ck")
      T.eq(psl.registrable("a.www.ck"), "www.ck")
      T.eq(psl.registrable("x.y.example.com"), "example.com")
   end },
}
