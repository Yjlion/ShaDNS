-- OpenAI-compatible chat completions provider, intended for self-hosted /
-- local LLMs (Ollama, vLLM, llama.cpp server, LM Studio) so domain names
-- never leave your network.  cfg: base_url (e.g. http://127.0.0.1:11434/v1),
-- api_key (optional), model
local prompt = require "shadns.ai.prompt"
local http = require "shadns.mail.http"

local M = {}

function M.classify(cfg, domains)
   if not cfg.base_url or cfg.base_url == "" then return nil, "base_url required" end
   if not cfg.model or cfg.model == "" then return nil, "model required" end
   local body = {
      model = cfg.model,
      messages = {
         { role = "system", content = prompt.system() ..
            '\n\nRespond with only a JSON object: {"results":[{"domain":"...","category":"...","confidence":0.0,"rationale":"..."}]}' },
         { role = "user", content = prompt.user(domains) },
      },
      response_format = { type = "json_object" },
   }
   local headers = { ["Content-Type"] = "application/json" }
   if cfg.api_key and cfg.api_key ~= "" then headers.Authorization = "Bearer " .. cfg.api_key end
   local status, resp = http.post(cfg.base_url:gsub("/$", "") .. "/chat/completions", headers, ba.json.encode(body),
      { timeout = 300000 })
   if not status then return nil, "request failed: " .. tostring(resp) end
   if status ~= 200 then return nil, "HTTP " .. status .. ": " .. tostring(resp):sub(1, 300) end
   local ok, data = pcall(ba.json.decode, resp)
   if not ok or type(data) ~= "table" then return nil, "invalid JSON response" end
   local choice = data.choices and data.choices[1]
   local text = choice and choice.message and choice.message.content
   local js = prompt.extract_json(text)
   if not js then return nil, "no JSON in model output" end
   local okj, decoded = pcall(ba.json.decode, js)
   if not okj then return nil, "invalid JSON from model" end
   local usage = data.usage or {}
   return { items = decoded, tokens_in = tonumber(usage.prompt_tokens) or 0,
      tokens_out = tonumber(usage.completion_tokens) or 0, model = cfg.model }
end

return M
