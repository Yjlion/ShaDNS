local W = require "shadns.dns.wire"
local U = require "shadns.util"

-- Hand-built response for www.example.com A with compression:
-- answer: www.example.com CNAME example.com (ptr), example.com A 93.184.215.14
local function sample_response()
   local hdr = string.pack(">I2I2I2I2I2I2", 0x1234, 0x8180, 1, 2, 0, 0)
   local q = W.encode_name("www.example.com") .. string.pack(">I2I2", 1, 1)
   -- name offsets: question name starts at byte 12 (0-based); "example.com" at 16
   local cname = string.pack(">I2", 0xC00C) .. string.pack(">I2I2I4I2", 5, 1, 300, 2) .. string.pack(">I2", 0xC010)
   local a = string.pack(">I2", 0xC010) .. string.pack(">I2I2I4I2", 1, 1, 120, 4) .. string.char(93, 184, 215, 14)
   return hdr .. q .. cname .. a
end

return {
   { "parse rfc8484 query", function()
      local q = U.b64url_decode("AAABAAABAAAAAAAAA3d3dwdleGFtcGxlA2NvbQAAAQAB")
      local m = assert(W.parse(q))
      T.eq(m.id, 0)
      T.ok(m.rd)
      T.eq(#m.question, 1)
      T.eq(m.question[1].name, "www.example.com")
      T.eq(m.question[1].type, W.TYPE.A)
   end },
   { "parse compressed response", function()
      local m = assert(W.parse(sample_response()))
      T.ok(m.qr)
      T.eq(#m.answer, 2)
      T.eq(m.answer[1].type, W.TYPE.CNAME)
      T.eq(m.answer[1].data, "example.com")
      T.eq(m.answer[2].name, "example.com")
      T.eq(m.answer[2].data, "93.184.215.14")
      T.eq(W.min_ttl(m), 120)
      local t = W.cname_targets(m)
      T.eq(t[1], "example.com")
   end },
   { "age ttls", function()
      local raw = sample_response()
      local m = W.parse(raw)
      local aged = W.age_ttls(raw, m, 100)
      local m2 = W.parse(aged)
      T.eq(m2.answer[1].ttl, 200)
      T.eq(m2.answer[2].ttl, 20)
      local m3 = W.parse(W.age_ttls(raw, m, 1000))
      T.eq(m3.answer[2].ttl, 0)
   end },
   { "set id", function()
      local raw = W.set_id(sample_response(), 0xBEEF)
      T.eq(W.get_id(raw), 0xBEEF)
      T.eq(W.parse(raw).answer[2].data, "93.184.215.14")
   end },
   { "query build with edns", function()
      local raw = W.query("Example.org", W.TYPE.AAAA, { id = 7, do_bit = true })
      local m = assert(W.parse(raw))
      T.eq(m.id, 7)
      T.eq(m.question[1].name, "Example.org")
      T.eq(m.question[1].type, W.TYPE.AAAA)
      T.ok(m.opt)
      T.ok(m.opt.do_bit)
      T.eq(m.opt.udpsize, 1232)
   end },
   { "respond nxdomain with EDE", function()
      local q = W.parse(W.query("bad.example", W.TYPE.A, { id = 99 }))
      local r = assert(W.parse(W.respond(q, { rcode = W.RCODE.NXDOMAIN, ede = { code = W.EDE.BLOCKED, text = "malware" } })))
      T.eq(r.id, 99)
      T.ok(r.qr and r.ra)
      T.eq(r.rcode, W.RCODE.NXDOMAIN)
      T.eq(r.opt.options[1].code, 15)
      T.eq(r.opt.options[1].data:sub(3), "malware")
      T.eq(string.unpack(">I2", r.opt.options[1].data), W.EDE.BLOCKED)
   end },
   { "respond zero ip v4/v6", function()
      local q = W.parse(W.query("x.test", W.TYPE.AAAA, { edns = false }))
      local r = W.parse(W.respond(q, { answers = { { type = W.TYPE.AAAA, ip = "::" } } }))
      T.eq(r.answer[1].data, "0:0:0:0:0:0:0:0")
      T.is_nil(r.opt)
      T.eq(W.ipv6_rdata("2001:db8::1"), "\32\1\13\184" .. string.rep("\0", 10) .. "\0\1")
      T.is_nil(W.ipv6_rdata("1:2:3"))
      T.eq(W.ipv4_rdata("10.0.0.1"), "\10\0\0\1")
      T.is_nil(W.ipv4_rdata("256.0.0.1"))
   end },
   { "respond cname rewrite", function()
      local q = W.parse(W.query("www.google.com", W.TYPE.A))
      local r = W.parse(W.respond(q, { answers = { { type = W.TYPE.CNAME, target = "forcesafesearch.google.com" } } }))
      T.eq(r.answer[1].data, "forcesafesearch.google.com")
   end },
   { "reject malformed", function()
      T.is_nil(W.parse("abc"))
      -- pointer loop
      local hdr = string.pack(">I2I2I2I2I2I2", 1, 0, 1, 0, 0, 0)
      T.is_nil(W.parse(hdr .. string.pack(">I2", 0xC00C) .. "\0\1\0\1"))
      -- truncated
      T.is_nil(W.parse(hdr .. "\3ww"))
   end },
}
