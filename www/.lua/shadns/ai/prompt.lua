-- Prompt construction and response validation for domain categorization.
-- Pure Lua (unit-tested); providers do only transport.
local categories = require "shadns.filter.categories"

local M = {}

function M.slugs()
   local t = {}
   for _, c in ipairs(categories.list) do t[#t + 1] = c.slug end
   t[#t + 1] = "none"
   return t
end

function M.system()
   local lines = {
      "You classify internet domain names for a DNS content filter.",
      "For each domain, choose the single best category from the list below, or \"none\" if the domain is a general-purpose, infrastructure, business or otherwise uncategorizable site.",
      "Only assign a category when the domain's primary purpose clearly fits it; when unsure use \"none\" with low confidence. Never guess from a single ambiguous word.",
      "confidence is your probability (0 to 1) that the category is correct. rationale is one short sentence.",
      "",
      "Categories:",
   }
   for _, c in ipairs(categories.list) do lines[#lines + 1] = "- " .. c.slug .. ": " .. c.desc end
   lines[#lines + 1] = "- none: does not belong to any category above"
   return table.concat(lines, "\n")
end

function M.user(domains)
   return "Classify these domains:\n" .. table.concat(domains, "\n")
end

-- JSON schema for structured output.
function M.schema()
   return {
      type = "object",
      properties = {
         results = {
            type = "array",
            items = {
               type = "object",
               properties = {
                  domain = { type = "string" },
                  category = { type = "string", enum = M.slugs() },
                  confidence = { type = "number" },
                  rationale = { type = "string" },
               },
               required = { "domain", "category", "confidence", "rationale" },
               additionalProperties = false,
            },
         },
      },
      required = { "results" },
      additionalProperties = false,
   }
end

-- Validate decoded model output against the requested domain set.
-- Returns array of { domain, category, confidence, rationale } (only for
-- requested domains, valid categories), plus count of rejected items.
function M.validate(decoded, requested)
   local want = {}
   for _, d in ipairs(requested) do want[d:lower()] = true end
   local out, rejected, seen = {}, 0, {}
   local items = type(decoded) == "table" and (decoded.results or decoded) or {}
   if type(items) ~= "table" then return out, 1 end
   for _, it in ipairs(items) do
      local d = type(it) == "table" and type(it.domain) == "string" and it.domain:lower()
      local cat = type(it) == "table" and it.category
      local conf = type(it) == "table" and tonumber(it.confidence)
      if d and want[d] and not seen[d] and (cat == "none" or categories.valid(cat)) and conf then
         seen[d] = true
         if conf < 0 then conf = 0 elseif conf > 1 then conf = 1 end
         out[#out + 1] = { domain = d, category = cat, confidence = conf,
            rationale = type(it.rationale) == "string" and it.rationale:sub(1, 300) or "" }
      else
         rejected = rejected + 1
      end
   end
   return out, rejected
end

-- Extract the first JSON object/array from free text (for providers without
-- structured outputs).
function M.extract_json(text)
   if type(text) ~= "string" then return nil end
   local s = text:find("[%[{]")
   if not s then return nil end
   local open = text:sub(s, s)
   local close = open == "{" and "}" or "]"
   local depth, in_str, esc = 0, false, false
   for i = s, #text do
      local c = text:sub(i, i)
      if in_str then
         if esc then esc = false elseif c == "\\" then esc = true elseif c == '"' then in_str = false end
      elseif c == '"' then in_str = true
      elseif c == open then depth = depth + 1
      elseif c == close then
         depth = depth - 1
         if depth == 0 then return text:sub(s, i) end
      end
   end
   return nil
end

return M
