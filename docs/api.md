# REST API

Create a token under **Organization → API tokens** (scope `read` or
`read + write`). Send it as `Authorization: Bearer sdns_...`. Request bodies
are JSON (`Content-Type: application/json`). Each token is limited to 600
requests per minute.

| Method | Path | Description |
|---|---|---|
| GET | `/api/v1/health` | Liveness (no auth) |
| GET | `/api/v1/profiles` | Profiles of the token's organization |
| GET | `/api/v1/profiles/{id}` | One profile |
| PUT | `/api/v1/profiles/{id}/categories` | `{"categories":["malware","porn"]}` *(write)*. Optional: `"filter_mode":"block"\|"allowlist_only"`, `"allow_categories":["streaming"]`, `"essentials":true` |
| GET | `/api/v1/profiles/{id}/rules` | Allow and deny rules |
| POST | `/api/v1/profiles/{id}/rules` | `{"kind":"deny","domains":["example.com"]}` *(write)* |
| DELETE | `/api/v1/profiles/{id}/rules/{rule}` | Remove a rule *(write)* |
| GET | `/api/v1/profiles/{id}/stats?hours=24` | Hourly totals and blocked counts |
| GET | `/api/v1/profiles/{id}/logs?limit=100` | Recent query log. `category` lists the domain's categories, comma-separated, with the blocking one first |

```sh
curl -H "Authorization: Bearer $TOKEN" https://dns.example.com/api/v1/profiles
curl -X POST -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
     -d '{"kind":"deny","domains":["tiktok.com"]}' \
     https://dns.example.com/api/v1/profiles/abc123defg/rules
```

## DNS JSON API

Besides RFC 8484 wire format, `/dns-query` answers Google/Cloudflare-style JSON:
`GET /dns-query/<id>?name=example.com&type=AAAA` with `Accept: application/dns-json`.
