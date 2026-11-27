local sigv4 = require "shadns.mail.sigv4"
local sha = require "sha256"
local U = require "shadns.util"
return {
   { "sha256 vector", function()
      T.eq(U.hex(sha.sha256("abc")), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
      T.eq(U.hex(sha.hmac("key", "The quick brown fox jumps over the lazy dog")),
         "f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8")
   end },
   { "aws get-vanilla", function()
      local _, sig = sigv4.sign({ method = "GET", host = "example.amazonaws.com", path = "/" },
         { access_key = "AKIDEXAMPLE", secret_key = "wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY",
           region = "us-east-1", service = "service" }, sha, "20150830T123600Z")
      T.eq(sig, "5fa00fa31553b73ebf1942676e86291e8372ff2a2260956d9b8aae1d763fbf31")
   end },
   { "aws get-vanilla-query-order", function()
      local _, sig = sigv4.sign({ method = "GET", host = "example.amazonaws.com", path = "/",
         query = { { "Param2", "value2" }, { "Param1", "value1" } } },
         { access_key = "AKIDEXAMPLE", secret_key = "wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY",
           region = "us-east-1", service = "service" }, sha, "20150830T123600Z")
      T.eq(sig, "b97d918cfa904a5beff61c982a1b6f458b799221646efd99d3219ec94cdf2500")
   end },
}
