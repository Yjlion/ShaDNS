local U = require "shadns.util"
return {
   { "b64url roundtrip", function()
      for _, s in ipairs { "", "a", "ab", "abc", "abcd", "\0\255\254\1", string.rep("x", 100) } do
         T.eq(U.b64url_decode(U.b64url_encode(s)), s)
      end
   end },
   { "b64url rfc8484 example", function()
      -- RFC 8484 sec 4.1.1 example query for www.example.com A
      local q = U.b64url_decode("AAABAAABAAAAAAAAA3d3dwdleGFtcGxlA2NvbQAAAQAB")
      T.eq(#q, 33)
      T.eq(U.b64url_encode(q), "AAABAAABAAAAAAAAA3d3dwdleGFtcGxlA2NvbQAAAQAB")
   end },
   { "b64url rejects junk", function()
      T.is_nil(U.b64url_decode("ab$c"))
      T.is_nil(U.b64url_decode("a"))
   end },
   { "normalize domain", function()
      T.eq(U.normalize_domain(" WWW.Example.COM. "), "www.example.com")
      T.eq(U.normalize_domain("*.ads.net"), "ads.net")
      T.is_nil(U.normalize_domain("bad domain"))
      T.is_nil(U.normalize_domain("a..b"))
      T.is_nil(U.normalize_domain(string.rep("a", 64) .. ".com"))
   end },
   { "random id is base32", function()
      local id = U.random_id(12)
      T.eq(#id, 12)
      T.ok(id:match("^[a-z2-7]+$"))
   end },
   { "ct_equal", function()
      T.ok(U.ct_equal("abc", "abc"))
      T.ok(not U.ct_equal("abc", "abd"))
      T.ok(not U.ct_equal("abc", "ab"))
   end },
   { "esc", function() T.eq(U.esc("<a href=\"x\">&'"), "&lt;a href=&quot;x&quot;&gt;&amp;&#39;") end },
}
