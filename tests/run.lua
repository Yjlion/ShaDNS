-- Minimal test runner (no external deps).  Usage: lua tests/run.lua [pattern]
local root = arg[0]:match("^(.*)/tests/run%.lua$") or "."
package.path = root .. "/www/.lua/?.lua;" .. root .. "/www/.lua/?/init.lua;" .. root .. "/tests/?.lua;" .. package.path

local pattern = arg[1]
local passed, failed, failures = 0, 0, {}

local T = {}
function T.eq(a, b, msg)
   if a ~= b then
      error(string.format("%sexpected %s, got %s", msg and (msg .. ": ") or "", tostring(b), tostring(a)), 2)
   end
end
function T.ok(v, msg) if not v then error(msg or "expected truthy value", 2) end end
function T.is_nil(v, msg) if v ~= nil then error((msg or "expected nil") .. ", got " .. tostring(v), 2) end end
_G.T = T

local suites = {
   "test_util", "test_wire", "test_engine", "test_policy", "test_cache", "test_router",
   "test_sql", "test_net", "test_sigv4", "test_ai", "test_template", "test_psl", "test_site",
}

for _, name in ipairs(suites) do
   if not pattern or name:find(pattern, 1, true) then
      local ok, suite = pcall(require, name)
      if not ok then
         failed = failed + 1
         failures[#failures + 1] = name .. ": load error: " .. tostring(suite)
      else
         for _, case in ipairs(suite) do
            local ok2, err = pcall(case[2])
            if ok2 then passed = passed + 1
            else
               failed = failed + 1
               failures[#failures + 1] = name .. " / " .. case[1] .. ": " .. tostring(err)
            end
         end
      end
   end
end

for _, f in ipairs(failures) do print("FAIL " .. f) end
print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
