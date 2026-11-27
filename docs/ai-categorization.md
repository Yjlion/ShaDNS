# AI categorization

IPFire's lists cover over a million domains, but new sites appear constantly.
ShaDNS can send frequently queried, **uncategorized** domains to an LLM for a
suggested category. Suggestions go to a review queue before they take effect.

## How it works

1. When a filtering profile allows a query and the domain is in no list, the
   registrable domain (eTLD+1, e.g. `example.co.uk`) is counted. Full
   hostnames and client IPs are never recorded or sent. Profiles with logging
   *off* are excluded, and so are internal suffixes (`.lan`, `.local`,
   `.internal`, …, plus your own *never send* list).
2. Every hour, the leader node sends a batch of the most-queried domains above
   the hit threshold to the provider, within the daily request and token caps.
3. Each result has a category (one of the 17 IPFire slugs, or `none`), a
   confidence and a one-line rationale. Results for unknown categories or
   domains that weren't asked for are discarded.
4. Under **Admin → AI categorization**, approve, reject, re-queue or change
   suggestions. Approved results become server-wide entries that every profile
   blocking that category picks up. Results above the confidence threshold can
   optionally be **auto-applied**.

## Providers

* **Anthropic (Claude):** uses the Messages API with structured outputs (JSON
  schema), so replies are always valid JSON. The default model is
  `claude-opus-5-5` at `low` effort. `claude-haiku-5-5` costs far less and
  usually does well on this task. Refusal fallbacks (`fallbacks: "default"`)
  are enabled on models that support them.
* **OpenAI-compatible:** for self-hosted models (Ollama, vLLM, llama.cpp
  server, LM Studio), so domain names never leave your network. Example base
  URL: `http://127.0.0.1:11434/v1`.

The API key is encrypted with the server's `secret_key`. The feature is **off
by default**.
