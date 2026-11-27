-- DNS wire format (RFC 1035 / 6891 / 8914) parser and builder.
-- Pure Lua 5.4+, no Mako dependencies.
local M = {}

local byte, char, sub, spack, sunpack, concat, fmt =
   string.byte, string.char, string.sub, string.pack, string.unpack, table.concat, string.format

M.TYPE = {
   A = 1, NS = 2, CNAME = 5, SOA = 6, PTR = 12, MX = 15, TXT = 16, AAAA = 28,
   SRV = 33, NAPTR = 35, DNAME = 39, OPT = 41, DS = 43, RRSIG = 46, NSEC = 47,
   DNSKEY = 48, SVCB = 64, HTTPS = 65, ANY = 255,
}
M.TYPENAME = {}
for k, v in pairs(M.TYPE) do M.TYPENAME[v] = k end

M.RCODE = { NOERROR = 0, FORMERR = 1, SERVFAIL = 2, NXDOMAIN = 3, NOTIMP = 4, REFUSED = 5 }
M.RCODENAME = {}
for k, v in pairs(M.RCODE) do M.RCODENAME[v] = k end

M.EDE = { OTHER = 0, BLOCKED = 15, CENSORED = 16, FILTERED = 17, PROHIBITED = 18 }

local MAX_POINTERS = 64

-- Read a (possibly compressed) domain name at offset `off` (1-based).
-- Returns name (lowercased? no: preserved), next offset.
local function read_name(msg, off)
   local labels, jumped, next_off, hops = {}, false, nil, 0
   local n = #msg
   while true do
      if off > n then return nil, "truncated name" end
      local len = byte(msg, off)
      if len == 0 then
         off = off + 1
         break
      elseif len >= 0xC0 then
         if off + 1 > n then return nil, "truncated pointer" end
         local ptr = ((len & 0x3F) << 8) | byte(msg, off + 1)
         if not jumped then next_off = off + 2 end
         jumped = true
         hops = hops + 1
         if hops > MAX_POINTERS then return nil, "pointer loop" end
         off = ptr + 1
      elseif len >= 0x40 then
         return nil, "bad label type"
      else
         if off + len > n then return nil, "truncated label" end
         labels[#labels + 1] = sub(msg, off + 1, off + len)
         off = off + 1 + len
      end
   end
   local name = concat(labels, ".")
   if #name > 253 then return nil, "name too long" end
   return name, jumped and next_off or off
end
M.read_name = read_name

local function encode_name(name)
   if name == "" or name == "." then return "\0" end
   local out = {}
   for label in name:gsub("%.$", ""):gmatch("[^.]+") do
      if #label > 63 then error("label too long: " .. label) end
      out[#out + 1] = char(#label) .. label
   end
   out[#out + 1] = "\0"
   return concat(out)
end
M.encode_name = encode_name

-- Types whose RDATA contains domain names that may be compressed.
-- We expand them so rdata can be re-emitted standalone.
local function expand_rdata(msg, rtype, rdoff, rdlen)
   local T = M.TYPE
   if rtype == T.CNAME or rtype == T.NS or rtype == T.PTR or rtype == T.DNAME then
      local name, e = read_name(msg, rdoff)
      if not name then return nil, e end
      return encode_name(name), name
   elseif rtype == T.MX then
      local pref = sub(msg, rdoff, rdoff + 1)
      local name, e = read_name(msg, rdoff + 2)
      if not name then return nil, e end
      return pref .. encode_name(name), name
   elseif rtype == T.SOA then
      local mname, o = read_name(msg, rdoff)
      if not mname then return nil, o end
      local rname, o2 = read_name(msg, o)
      if not rname then return nil, o2 end
      return encode_name(mname) .. encode_name(rname) .. sub(msg, o2, o2 + 19), mname
   end
   return sub(msg, rdoff, rdoff + rdlen - 1)
end

local function parse_rr(msg, off)
   local name, o = read_name(msg, off)
   if not name then return nil, o end
   if o + 9 > #msg then return nil, "truncated rr" end
   local rtype, rclass, ttl, rdlen = sunpack(">I2I2I4I2", msg, o)
   local ttl_off = o + 4
   local rdoff = o + 10
   if rdoff + rdlen - 1 > #msg then return nil, "truncated rdata" end
   local rr = { name = name, type = rtype, class = rclass, ttl = ttl, ttl_off = ttl_off }
   local rdata, extra = expand_rdata(msg, rtype, rdoff, rdlen)
   if not rdata then return nil, extra end
   rr.rdata = rdata
   if rtype == M.TYPE.A and rdlen == 4 then
      rr.data = fmt("%d.%d.%d.%d", byte(rdata, 1, 4))
   elseif rtype == M.TYPE.AAAA and rdlen == 16 then
      local p = {}
      for i = 1, 16, 2 do p[#p + 1] = fmt("%x", (byte(rdata, i) << 8) | byte(rdata, i + 1)) end
      rr.data = concat(p, ":")
   elseif extra then
      rr.data = extra
   end
   if rtype == M.TYPE.OPT then
      rr.udpsize = rclass
      rr.ext_rcode = (ttl >> 24) & 0xFF
      rr.version = (ttl >> 16) & 0xFF
      rr.do_bit = (ttl & 0x8000) ~= 0
      local opts, p = {}, 1
      while p + 3 <= #rdata do
         local code, len = sunpack(">I2I2", rdata, p)
         opts[#opts + 1] = { code = code, data = sub(rdata, p + 4, p + 3 + len) }
         p = p + 4 + len
      end
      rr.options = opts
   end
   return rr, rdoff + rdlen
end

-- Parse a full DNS message. Returns table or nil, err.
function M.parse(msg)
   if type(msg) ~= "string" or #msg < 12 then return nil, "short message" end
   local id, flags, qd, an, ns, ar = sunpack(">I2I2I2I2I2I2", msg)
   local m = {
      id = id, flags = flags,
      qr = (flags & 0x8000) ~= 0,
      opcode = (flags >> 11) & 0xF,
      aa = (flags & 0x0400) ~= 0,
      tc = (flags & 0x0200) ~= 0,
      rd = (flags & 0x0100) ~= 0,
      ra = (flags & 0x0080) ~= 0,
      ad = (flags & 0x0020) ~= 0,
      cd = (flags & 0x0010) ~= 0,
      rcode = flags & 0xF,
      question = {}, answer = {}, authority = {}, additional = {},
   }
   local off = 13
   if qd > 16 then return nil, "too many questions" end
   for _ = 1, qd do
      local name, o = read_name(msg, off)
      if not name then return nil, o end
      if o + 3 > #msg then return nil, "truncated question" end
      local qtype, qclass = sunpack(">I2I2", msg, o)
      m.question[#m.question + 1] = { name = name, type = qtype, class = qclass }
      off = o + 4
   end
   local sections = { { an, m.answer }, { ns, m.authority }, { ar, m.additional } }
   for _, s in ipairs(sections) do
      for _ = 1, s[1] do
         local rr, o = parse_rr(msg, off)
         if not rr then return nil, o end
         s[2][#s[2] + 1] = rr
         off = o
         if rr.type == M.TYPE.OPT then m.opt = rr end
      end
   end
   if m.opt then m.rcode = m.rcode | (m.opt.ext_rcode << 4) end
   return m
end

local function encode_rr(rr)
   local rdata = rr.rdata or ""
   return encode_name(rr.name) .. spack(">I2I2I4I2", rr.type, rr.class or 1, rr.ttl or 0, #rdata) .. rdata
end

local function encode_opt(opt)
   local parts = {}
   for _, o in ipairs(opt.options or {}) do
      parts[#parts + 1] = spack(">I2I2", o.code, #o.data) .. o.data
   end
   local rdata = concat(parts)
   local ttl = ((opt.ext_rcode or 0) << 24) | ((opt.version or 0) << 16) | (opt.do_bit and 0x8000 or 0)
   return "\0" .. spack(">I2I2I4I2", M.TYPE.OPT, opt.udpsize or 1232, ttl, #rdata) .. rdata
end

-- Build a message from a table (same shape as parse output).
function M.build(m)
   local rcode = m.rcode or 0
   local flags = (m.qr and 0x8000 or 0) | ((m.opcode or 0) << 11) | (m.aa and 0x0400 or 0)
      | (m.tc and 0x0200 or 0) | (m.rd and 0x0100 or 0) | (m.ra and 0x0080 or 0)
      | (m.ad and 0x0020 or 0) | (m.cd and 0x0010 or 0) | (rcode & 0xF)
   local additional = {}
   for _, rr in ipairs(m.additional or {}) do
      if rr.type ~= M.TYPE.OPT then additional[#additional + 1] = rr end
   end
   local opt = m.opt
   if opt then opt.ext_rcode = (rcode >> 4) & 0xFF end
   local parts = { spack(">I2I2I2I2I2I2", m.id or 0, flags, #(m.question or {}), #(m.answer or {}),
      #(m.authority or {}), #additional + (opt and 1 or 0)) }
   for _, q in ipairs(m.question or {}) do
      parts[#parts + 1] = encode_name(q.name) .. spack(">I2I2", q.type, q.class or 1)
   end
   for _, sec in ipairs { m.answer or {}, m.authority or {}, additional } do
      for _, rr in ipairs(sec) do parts[#parts + 1] = encode_rr(rr) end
   end
   if opt then parts[#parts + 1] = encode_opt(opt) end
   return concat(parts)
end

-- Build a recursive query (fresh id) for forwarding upstream.
function M.query(name, qtype, opts)
   opts = opts or {}
   local m = {
      id = opts.id or math.random(0, 0xFFFF), rd = true, cd = opts.cd,
      question = { { name = name, type = qtype, class = opts.class or 1 } },
   }
   if opts.edns ~= false then
      m.opt = { udpsize = opts.udpsize or 1232, do_bit = opts.do_bit, options = {} }
   end
   return M.build(m)
end

function M.set_id(msg, id)
   return spack(">I2", id) .. sub(msg, 3)
end

function M.get_id(msg)
   return (sunpack(">I2", msg))
end

-- Minimum TTL over answer + authority (excluding OPT). nil if no records.
function M.min_ttl(m)
   local min
   for _, sec in ipairs { m.answer, m.authority } do
      for _, rr in ipairs(sec) do
         if rr.type ~= M.TYPE.OPT and (not min or rr.ttl < min) then min = rr.ttl end
      end
   end
   return min
end

-- Return a copy of raw message with all non-OPT TTLs reduced by `elapsed` seconds
-- (floored at 0). `m` must be the parse of `msg`.
function M.age_ttls(msg, m, elapsed)
   if elapsed <= 0 then return msg end
   local parts, last = {}, 1
   for _, sec in ipairs { m.answer, m.authority, m.additional } do
      for _, rr in ipairs(sec) do
         if rr.type ~= M.TYPE.OPT then
            local nt = rr.ttl - elapsed
            if nt < 0 then nt = 0 end
            parts[#parts + 1] = sub(msg, last, rr.ttl_off - 1)
            parts[#parts + 1] = spack(">I4", nt)
            last = rr.ttl_off + 4
         end
      end
   end
   parts[#parts + 1] = sub(msg, last)
   return concat(parts)
end

local function ipv4_rdata(ip)
   local a, b, c, d = ip:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
   if not a then return nil end
   a, b, c, d = tonumber(a), tonumber(b), tonumber(c), tonumber(d)
   if a > 255 or b > 255 or c > 255 or d > 255 then return nil end
   return char(a, b, c, d)
end
M.ipv4_rdata = ipv4_rdata

local function ipv6_rdata(ip)
   if not ip:find(":") then return nil end
   local head, tail = ip:match("^(.-)::(.*)$")
   local groups = {}
   local function push(s, into)
      if s == "" then return true end
      for g in s:gmatch("[^:]+") do
         if not g:match("^%x%x?%x?%x?$") then return false end
         into[#into + 1] = tonumber(g, 16)
      end
      return true
   end
   if head then
      local h, t = {}, {}
      if not push(head, h) or not push(tail, t) then return nil end
      if #h + #t > 7 then return nil end
      for _, v in ipairs(h) do groups[#groups + 1] = v end
      for _ = 1, 8 - #h - #t do groups[#groups + 1] = 0 end
      for _, v in ipairs(t) do groups[#groups + 1] = v end
   else
      if not push(ip, groups) or #groups ~= 8 then return nil end
   end
   local out = {}
   for i = 1, 8 do out[i] = spack(">I2", groups[i]) end
   return concat(out)
end
M.ipv6_rdata = ipv6_rdata

-- Synthesize a response to `q` (parsed query).
-- opts: rcode, answers = { {type=, rdata= or ip=, ttl=, name=} }, ede = {code=, text=}
function M.respond(q, opts)
   opts = opts or {}
   local qq = q.question[1]
   local r = {
      id = q.id, qr = true, opcode = q.opcode, rd = q.rd, ra = true, cd = q.cd,
      rcode = opts.rcode or 0, question = q.question, answer = {}, authority = {}, additional = {},
   }
   for _, a in ipairs(opts.answers or {}) do
      local rdata = a.rdata
      if not rdata and a.ip then
         rdata = (a.type == M.TYPE.AAAA) and ipv6_rdata(a.ip) or ipv4_rdata(a.ip)
      end
      if not rdata and a.target then rdata = encode_name(a.target) end
      r.answer[#r.answer + 1] = { name = a.name or (qq and qq.name) or "", type = a.type,
         class = 1, ttl = a.ttl or 60, rdata = rdata }
   end
   if opts.soa then r.authority[1] = opts.soa end
   if q.opt then
      r.opt = { udpsize = 1232, do_bit = q.opt.do_bit, options = {} }
      if opts.ede then
         r.opt.options[1] = { code = 15, data = spack(">I2", opts.ede.code) .. (opts.ede.text or "") }
      end
   end
   return M.build(r)
end

-- Collect lowercase names appearing as CNAME/DNAME targets in answer section.
function M.cname_targets(m)
   local t = {}
   for _, rr in ipairs(m.answer) do
      if (rr.type == M.TYPE.CNAME or rr.type == M.TYPE.DNAME) and rr.data then
         t[#t + 1] = rr.data:lower()
      end
   end
   return t
end

return M
