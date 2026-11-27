-- TTL-aware LRU cache for upstream DNS responses.
-- Values: { msg = raw response, parsed = parse(msg), stored = epoch, ttl = seconds }
local M = {}
M.__index = M

function M.new(capacity, clock)
   local c = setmetatable({}, M)
   c.capacity = capacity or 10000
   c.clock = clock or os.time
   c.map = {}
   c.head = {}              -- sentinel: head.next = most recent
   c.tail = {}
   c.head.next, c.tail.prev = c.tail, c.head
   c.size = 0
   c.hits, c.misses = 0, 0
   return c
end

local function unlink(n) n.prev.next, n.next.prev = n.next, n.prev end
local function push_front(c, n)
   n.next, n.prev = c.head.next, c.head
   c.head.next.prev = n
   c.head.next = n
end

function M:get(key)
   local n = self.map[key]
   if not n then self.misses = self.misses + 1 return nil end
   local age = self.clock() - n.value.stored
   if age >= n.value.ttl then
      unlink(n)
      self.map[key] = nil
      self.size = self.size - 1
      self.misses = self.misses + 1
      return nil
   end
   unlink(n)
   push_front(self, n)
   self.hits = self.hits + 1
   return n.value, age
end

function M:put(key, value, ttl)
   if ttl <= 0 then return end
   value.ttl = ttl
   value.stored = value.stored or self.clock()
   local n = self.map[key]
   if n then
      n.value = value
      unlink(n)
      push_front(self, n)
      return
   end
   n = { key = key, value = value }
   self.map[key] = n
   push_front(self, n)
   self.size = self.size + 1
   while self.size > self.capacity do
      local last = self.tail.prev
      unlink(last)
      self.map[last.key] = nil
      self.size = self.size - 1
   end
end

function M:clear()
   self.map = {}
   self.head.next, self.tail.prev = self.tail, self.head
   self.size = 0
end

function M:stats()
   return { size = self.size, capacity = self.capacity, hits = self.hits, misses = self.misses }
end

return M
