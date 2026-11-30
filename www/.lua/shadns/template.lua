-- Tiny string templating for emails: {{var}} (HTML-escaped when html=true),
-- {{{var}}} raw, {{#list}}...{{/list}} loops over arrays of tables (or renders
-- once when the value is a non-table truthy value), {{^key}}...{{/key}} renders
-- when the value is missing, false or an empty list.
local util = require "shadns.util"

local M = {}

local function lookup(ctx, key)
   local v = ctx
   for part in key:gmatch("[^.]+") do
      if type(v) ~= "table" then return nil end
      v = v[part]
   end
   return v
end

function M.render(tpl, ctx, html)
   tpl = tpl:gsub("{{#([%w_.]+)}}(.-){{/%1}}", function(key, inner)
      local list = lookup(ctx, key)
      if type(list) ~= "table" then return list and M.render(inner, ctx, html) or "" end
      local out = {}
      for _, item in ipairs(list) do
         local sub = setmetatable(type(item) == "table" and item or { value = item }, { __index = ctx })
         out[#out + 1] = M.render(inner, sub, html)
      end
      return table.concat(out)
   end)
   tpl = tpl:gsub("{{^([%w_.]+)}}(.-){{/%1}}", function(key, inner)
      local v = lookup(ctx, key)
      if not v or (type(v) == "table" and #v == 0) then return M.render(inner, ctx, html) end
      return ""
   end)
   tpl = tpl:gsub("{{{%s*([%w_.]+)%s*}}}", function(key)
      local v = lookup(ctx, key)
      return v == nil and "" or tostring(v)
   end)
   tpl = tpl:gsub("{{%s*([%w_.]+)%s*}}", function(key)
      local v = lookup(ctx, key)
      if v == nil then return "" end
      return html and util.esc(v) or tostring(v)
   end)
   return tpl
end

return M
