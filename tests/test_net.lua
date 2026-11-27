_G.tracep = _G.tracep or function() end
local net = require "shadns.net"
local nets = net.compile { "127.0.0.1", "10.0.0.0/8", "fd00::/8", "::1" }
return {
   { "parse ip", function()
      T.eq(#net.parse_ip("1.2.3.4"), 16)
      T.eq(net.parse_ip("::ffff:1.2.3.4"), net.parse_ip("1.2.3.4"))
      T.ok(net.parse_ip("2001:db8::1"))
      T.ok(net.parse_ip("fe80::1%eth0"))
      T.is_nil(net.parse_ip("999.1.1.1"))
      T.is_nil(net.parse_ip("nope"))
      T.is_nil(net.parse_ip(nil))
   end },
   { "cidr match", function()
      T.ok(net.matches("10.200.3.4", nets))
      T.ok(net.matches("127.0.0.1", nets))
      T.ok(not net.matches("127.0.0.2", nets))
      T.ok(net.matches("fd12:3456::9", nets))
      T.ok(net.matches("::ffff:10.0.0.1", nets))
      T.ok(not net.matches("11.0.0.1", nets))
      T.ok(not net.matches("2001:db8::1", nets))
      local n = net.compile { "172.16.0.0/12" }
      T.ok(net.matches("172.31.255.255", n))
      T.ok(not net.matches("172.32.0.1", n))
   end },
   { "clean entries", function()
      T.eq(net.clean(" 1.2.3.4:5678 "), "1.2.3.4")
      T.eq(net.clean("[2001:db8::1]:443"), "2001:db8::1")
      T.eq(net.clean('"2001:db8::2"'), "2001:db8::2")
      T.eq(net.clean("2001:db8::3"), "2001:db8::3")
   end },
   { "resolve chain", function()
      -- untrusted peer: header ignored (spoofing attempt)
      T.eq(net.resolve("203.0.113.9", "1.1.1.1", nets), "203.0.113.9")
      -- trusted peer, single hop
      T.eq(net.resolve("10.0.0.2", "198.51.100.7", nets), "198.51.100.7")
      -- client spoofs a left entry; right-most untrusted wins
      T.eq(net.resolve("10.0.0.2", "6.6.6.6, 198.51.100.7, 10.0.0.9", nets), "198.51.100.7")
      -- ports and IPv6
      T.eq(net.resolve("::1", "[2001:db8::5]:1234", nets), "2001:db8::5")
      -- all hops trusted -> left-most
      T.eq(net.resolve("10.0.0.2", "10.1.1.1, 10.2.2.2", nets), "10.1.1.1")
      -- garbage in chain -> fall back to peer
      T.eq(net.resolve("10.0.0.2", "unknown, 198.51.100.7", nets), "198.51.100.7")
      T.eq(net.resolve("10.0.0.2", "198.51.100.7, bogus", nets), "10.0.0.2")
      -- no header / no trusted proxies
      T.eq(net.resolve("10.0.0.2", nil, nets), "10.0.0.2")
      T.eq(net.resolve("10.0.0.2", "1.1.1.1", {}), "10.0.0.2")
   end },
}
