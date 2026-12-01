local S = require "shadns.site"
return {
   { "sniff and validate uploads", function()
      T.eq(S.sniff("\137PNG\r\n\26\n...."), "image/png")
      T.eq(S.sniff("\255\216\255\224...."), "image/jpeg")
      T.eq(S.sniff("RIFF\0\0\0\0WEBPVP8 "), "image/webp")
      T.eq(S.sniff("\0\0\1\0\1\0"), "image/x-icon")
      T.eq(S.sniff('<?xml version="1.0"?>\n<svg xmlns="http://www.w3.org/2000/svg"></svg>'), "image/svg+xml")
      T.eq(S.sniff("\239\187\191 <svg></svg>"), "image/svg+xml")
      T.is_nil(S.sniff("<html><script>alert(1)</script>"))
      T.is_nil(S.sniff("GIF89a...."))
      T.eq(S.validate("logo", "\137PNG\r\n\26\nxxxx"), "image/png")
      T.is_nil(S.validate("favicon", "\255\216\255\224xxxx"))          -- JPEG not allowed as favicon
      T.is_nil(S.validate("logo", "\137PNG\r\n\26\n" .. string.rep("x", 600 * 1024)))
      T.is_nil(S.validate("logo", "<svg><script>alert(1)</script></svg>"))
      T.is_nil(S.validate("logo", '<svg><rect onload="x()"/></svg>'))
      T.eq(S.validate("logo", '<svg viewBox="0 0 1 1"><rect width="1" height="1"/></svg>'), "image/svg+xml")
      T.is_nil(S.validate("other", "\137PNG\r\n\26\nxxxx"))
   end },
   { "colors", function()
      T.eq(S.valid_color("#A1b2C3"), "#a1b2c3")
      T.is_nil(S.valid_color("red"))
      T.is_nil(S.valid_color("#fff"))
      T.is_nil(S.valid_color("#123456;}body{x:y"))
      T.eq(S.ink_for("#2563eb"), "#fff")
      T.eq(S.ink_for("#ffd400"), "#000")
      T.eq(S.ink_for("#000000"), "#fff")
      T.eq(S.ink_for("#ffffff"), "#000")
   end },
}
