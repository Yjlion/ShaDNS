-- Anthropic Messages API provider (raw HTTP; Lua has no official SDK).
-- Uses structured outputs (output_config.format json_schema) so the reply is
-- guaranteed to be JSON matching the schema, plus server-side refusal
-- fallbacks on models that support them.
local prompt = require "shadns.ai.prompt"
local http = require "shadns.mail.http"

local M = {}

M.MODELS = {
   { id = "claude-opus-5-5", name = "Claude Opus 5.5 (default)" },
   { id = "claude-sonnet-5-5", name = "Claude Sonnet 5.5" },
   { id = "claude-haiku-5-5", name = "Claude Haiku 5.5 (lowest cost)" },
}
M.DEFAULT_MODEL = "claude-opus-5-5"
M.API_VERSION = "2026-10-21"

local FALLBACK_MODELS = { ["claude-opus-5-5"] = true, ["claude-sonnet-5-5"] = true, ["claude-fable-5-1"] = true }

-- cfg: api_key, model, base_url (optional), effort (optional)
-- Returns { items = decoded table, tokens_in =, tokens_out =, model = } or nil, err
function M.classify(cfg, domains)
   local model = (cfg.model and cfg.model ~= "") and cfg.model or M.DEFAULT_MODEL
   local body = {
      model = model,
      max_tokens = 16000,
      system = prompt.system(),
      messages = { { role = "user", content = prompt.user(domains) } },
      output_config = {
         effort = cfg.effort or "low",   -- simple classification; raise in settings if quality needs it
         format = { type = "json_schema", schema = prompt.schema() },
      },
   }
   local headers = {
      ["Content-Type"] = "application/json",
      ["x-api-key"] = cfg.api_key or "",
      ["anthropic-version"] = M.API_VERSION,
   }
   if FALLBACK_MODELS[model] then
      body.fallbacks = "default"
      headers["anthropic-beta"] = "server-side-fallback-2026-07-01"
   end
   local url = (cfg.base_url and cfg.base_url ~= "" and cfg.base_url or "https://api.anthropic.com") .. "/v1/messages"
   local status, resp = http.post(url, headers, ba.json.encode(body), { timeout = 180000 })
   if not status then return nil, "request failed: " .. tostring(resp) end
   local ok, data = pcall(ba.json.decode, resp or "")
   if not ok or type(data) ~= "table" then return nil, "HTTP " .. status .. ": invalid JSON response" end
   if status ~= 200 then
      local msg = data.error and data.error.message or resp
      return nil, "HTTP " .. status .. ": " .. tostring(msg)
   end
   local usage = data.usage or {}
   local res = { tokens_in = tonumber(usage.input_tokens) or 0, tokens_out = tonumber(usage.output_tokens) or 0,
      model = data.model or model }
   if data.stop_reason == "refusal" then return nil, "model declined the request (refusal)", res end
   if data.stop_reason == "max_tokens" then return nil, "response truncated (max_tokens)", res end
   local text
   for _, blk in ipairs(data.content or {}) do
      if blk.type == "text" then text = blk.text break end
   end
   if not text then return nil, "no text block in response", res end
   local okj, decoded = pcall(ba.json.decode, text)
   if not okj then return nil, "invalid JSON from model", res end
   res.items = decoded
   return res
end

return M
