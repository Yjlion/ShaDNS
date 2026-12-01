-- Allowlist-only profiles, categories on every query log row, and stored
-- branding assets (logo, favicon).
return {
[[ALTER TABLE profiles ADD COLUMN filter_mode {{STR}} NOT NULL DEFAULT 'block']],
[[ALTER TABLE profiles ADD COLUMN essentials {{BOOL}} NOT NULL DEFAULT 1]],

[[CREATE TABLE profile_allow_categories (
  profile_id {{BIGINT}} NOT NULL,
  slug {{KEYSTR}} NOT NULL,
  PRIMARY KEY (profile_id, slug)
){{ENGINE}}]],

[[ALTER TABLE query_logs ADD COLUMN category {{STR}}]],

[[CREATE TABLE site_assets (
  name {{KEYSTR}} PRIMARY KEY,
  content_type {{STR}} NOT NULL,
  body {{TEXT}} NOT NULL,
  etag {{STR}} NOT NULL,
  updated_at {{BIGINT}} NOT NULL
){{ENGINE}}]],
}
