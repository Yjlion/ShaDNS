-- Initial schema. Tokens {{X}} are expanded per dialect by db/sql.lua.
-- All timestamps are integer epoch seconds (portable across dialects).
return {
[[CREATE TABLE orgs (
  id {{PK}},
  name {{STR}} NOT NULL,
  slug {{KEYSTR}} NOT NULL UNIQUE,
  max_profiles {{INT}} NOT NULL DEFAULT 10,
  created_at {{BIGINT}} NOT NULL
){{ENGINE}}]],

[[CREATE TABLE users (
  id {{PK}},
  email {{KEYSTR}} NOT NULL UNIQUE,
  name {{STR}},
  pw_hash {{STR}},
  pw_salt {{STR}},
  pw_iter {{INT}},
  email_verified {{BOOL}} NOT NULL DEFAULT 0,
  is_superadmin {{BOOL}} NOT NULL DEFAULT 0,
  disabled {{BOOL}} NOT NULL DEFAULT 0,
  totp_secret {{STR}},
  last_login_at {{BIGINT}},
  created_at {{BIGINT}} NOT NULL
){{ENGINE}}]],

[[CREATE TABLE memberships (
  org_id {{BIGINT}} NOT NULL,
  user_id {{BIGINT}} NOT NULL,
  role {{KEYSTR}} NOT NULL,
  created_at {{BIGINT}} NOT NULL,
  PRIMARY KEY (org_id, user_id)
){{ENGINE}}]],

-- tokens for invites / password reset / email verification (hash stored)
[[CREATE TABLE tokens (
  token_hash {{KEYSTR}} PRIMARY KEY,
  kind {{KEYSTR}} NOT NULL,
  user_id {{BIGINT}},
  org_id {{BIGINT}},
  email {{STR}},
  role {{STR}},
  expires_at {{BIGINT}} NOT NULL,
  used_at {{BIGINT}},
  created_at {{BIGINT}} NOT NULL
){{ENGINE}}]],

[[CREATE TABLE sessions (
  id_hash {{KEYSTR}} PRIMARY KEY,
  user_id {{BIGINT}} NOT NULL,
  csrf {{STR}} NOT NULL,
  ip {{STR}},
  ua {{STR}},
  current_org {{BIGINT}},
  created_at {{BIGINT}} NOT NULL,
  expires_at {{BIGINT}} NOT NULL
){{ENGINE}}]],

[[CREATE TABLE api_tokens (
  id {{PK}},
  org_id {{BIGINT}} NOT NULL,
  name {{STR}} NOT NULL,
  token_hash {{KEYSTR}} NOT NULL UNIQUE,
  scopes {{STR}} NOT NULL DEFAULT 'read',
  last_used_at {{BIGINT}},
  created_at {{BIGINT}} NOT NULL
){{ENGINE}}]],

[[CREATE TABLE upstreams (
  id {{PK}},
  name {{STR}} NOT NULL,
  kind {{STR}} NOT NULL,
  servers {{TEXT}} NOT NULL,
  timeout_ms {{INT}} NOT NULL DEFAULT 2000,
  created_at {{BIGINT}} NOT NULL
){{ENGINE}}]],

[[CREATE TABLE profiles (
  id {{PK}},
  pid {{KEYSTR}} NOT NULL UNIQUE,
  org_id {{BIGINT}} NOT NULL,
  name {{STR}} NOT NULL,
  block_mode {{STR}} NOT NULL DEFAULT 'nxdomain',
  block_ip4 {{STR}},
  block_ip6 {{STR}},
  upstream_id {{BIGINT}},
  logging {{STR}} NOT NULL DEFAULT 'full',
  log_retention_days {{INT}} NOT NULL DEFAULT 30,
  safesearch {{BOOL}} NOT NULL DEFAULT 0,
  block_ttl {{INT}} NOT NULL DEFAULT 300,
  updated_at {{BIGINT}} NOT NULL,
  created_at {{BIGINT}} NOT NULL
){{ENGINE}}]],

[[CREATE TABLE profile_categories (
  profile_id {{BIGINT}} NOT NULL,
  slug {{KEYSTR}} NOT NULL,
  PRIMARY KEY (profile_id, slug)
){{ENGINE}}]],

[[CREATE TABLE profile_rules (
  id {{PK}},
  profile_id {{BIGINT}} NOT NULL,
  kind {{STR}} NOT NULL,
  domain {{STR}} NOT NULL,
  note {{STR}},
  created_at {{BIGINT}} NOT NULL
){{ENGINE}}]],
[[CREATE INDEX idx_rules_profile ON profile_rules(profile_id)]],

[[CREATE TABLE domains (
  id {{PK}},
  hostname {{KEYSTR}} NOT NULL UNIQUE,
  mode {{STR}} NOT NULL DEFAULT 'restricted',
  default_profile_id {{BIGINT}},
  subdomain_profiles {{BOOL}} NOT NULL DEFAULT 0,
  cert_source {{STR}} NOT NULL DEFAULT 'acme',
  wildcard {{BOOL}} NOT NULL DEFAULT 0,
  upstream_id {{BIGINT}},
  created_at {{BIGINT}} NOT NULL
){{ENGINE}}]],

[[CREATE TABLE certificates (
  name {{KEYSTR}} PRIMARY KEY,
  source {{STR}} NOT NULL,
  cert_pem {{TEXT}} NOT NULL,
  key_enc {{TEXT}} NOT NULL,
  not_after {{BIGINT}},
  updated_at {{BIGINT}} NOT NULL
){{ENGINE}}]],

[[CREATE TABLE blocklists (
  slug {{KEYSTR}} PRIMARY KEY,
  enabled {{BOOL}} NOT NULL DEFAULT 1,
  etag {{STR}},
  last_modified {{STR}},
  entry_count {{INT}} NOT NULL DEFAULT 0,
  fetched_at {{BIGINT}},
  error {{STR}}
){{ENGINE}}]],

-- Global custom entries maintained by superadmins (and approved AI results)
[[CREATE TABLE custom_categories (
  domain {{KEYSTR}} NOT NULL,
  slug {{KEYSTR}} NOT NULL,
  source {{STR}} NOT NULL DEFAULT 'admin',
  created_at {{BIGINT}} NOT NULL,
  PRIMARY KEY (domain, slug)
){{ENGINE}}]],

[[CREATE TABLE query_logs (
  id {{PK}},
  ts {{BIGINT}} NOT NULL,
  profile_id {{BIGINT}},
  client_ip {{STR}},
  qname {{STR}} NOT NULL,
  qtype {{INT}} NOT NULL,
  rcode {{INT}},
  action {{STR}} NOT NULL,
  reason {{STR}},
  latency_ms {{INT}},
  node {{STR}}
){{ENGINE}}]],
[[CREATE INDEX idx_qlog_profile_ts ON query_logs(profile_id, ts)]],

[[CREATE TABLE stats_hourly (
  profile_id {{BIGINT}} NOT NULL,
  hour {{BIGINT}} NOT NULL,
  total {{BIGINT}} NOT NULL DEFAULT 0,
  blocked {{BIGINT}} NOT NULL DEFAULT 0,
  detail {{TEXT}},
  PRIMARY KEY (profile_id, hour)
){{ENGINE}}]],

[[CREATE TABLE domain_observations (
  domain {{KEYSTR}} PRIMARY KEY,
  hits {{BIGINT}} NOT NULL DEFAULT 0,
  first_seen {{BIGINT}} NOT NULL,
  last_seen {{BIGINT}} NOT NULL,
  state {{STR}} NOT NULL DEFAULT 'new'
){{ENGINE}}]],
[[CREATE INDEX idx_obs_state_hits ON domain_observations(state, hits)]],

[[CREATE TABLE ai_classifications (
  id {{PK}},
  domain {{KEYSTR}} NOT NULL,
  category {{STR}} NOT NULL,
  confidence {{REAL}} NOT NULL DEFAULT 0,
  rationale {{TEXT}},
  model {{STR}},
  status {{STR}} NOT NULL DEFAULT 'pending',
  reviewed_by {{BIGINT}},
  created_at {{BIGINT}} NOT NULL,
  reviewed_at {{BIGINT}}
){{ENGINE}}]],
[[CREATE INDEX idx_aicls_status ON ai_classifications(status)]],

[[CREATE TABLE ai_usage (
  day {{KEYSTR}} NOT NULL,
  provider {{KEYSTR}} NOT NULL,
  requests {{INT}} NOT NULL DEFAULT 0,
  tokens_in {{BIGINT}} NOT NULL DEFAULT 0,
  tokens_out {{BIGINT}} NOT NULL DEFAULT 0,
  PRIMARY KEY (day, provider)
){{ENGINE}}]],

[[CREATE TABLE mail_outbox (
  id {{PK}},
  to_addr {{STR}} NOT NULL,
  subject {{STR}} NOT NULL,
  body_text {{TEXT}},
  body_html {{TEXT}},
  status {{STR}} NOT NULL DEFAULT 'queued',
  attempts {{INT}} NOT NULL DEFAULT 0,
  next_try_at {{BIGINT}} NOT NULL,
  error {{TEXT}},
  created_at {{BIGINT}} NOT NULL,
  sent_at {{BIGINT}}
){{ENGINE}}]],
[[CREATE INDEX idx_outbox_status ON mail_outbox(status, next_try_at)]],

[[CREATE TABLE settings (
  name {{KEYSTR}} PRIMARY KEY,
  value {{TEXT}}
){{ENGINE}}]],

[[CREATE TABLE audit_log (
  id {{PK}},
  ts {{BIGINT}} NOT NULL,
  org_id {{BIGINT}},
  user_id {{BIGINT}},
  action {{STR}} NOT NULL,
  detail {{TEXT}},
  ip {{STR}}
){{ENGINE}}]],

[[CREATE TABLE locks (
  name {{KEYSTR}} PRIMARY KEY,
  holder {{STR}} NOT NULL,
  expires_at {{BIGINT}} NOT NULL
){{ENGINE}}]],

[[CREATE TABLE login_attempts (
  k {{KEYSTR}} PRIMARY KEY,
  count {{INT}} NOT NULL,
  window_start {{BIGINT}} NOT NULL
){{ENGINE}}]],
}
