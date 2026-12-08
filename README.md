# ShaDNS

A self-hosted **DNS-over-HTTPS** server with content filtering and a
multi-tenant management portal, similar to NextDNS or CleanBrowsing.
It is built on [Mako Server](https://makoserver.net) (Lua).

* **RFC 8484 DoH** (GET/POST `application/dns-message`) and a JSON DNS API, with caching, EDNS, Extended DNS Errors and CNAME-cloaking protection
* **17 filter categories** from the [IPFire DBL](https://www.ipfire.org/dbl), plus per-profile allow/deny lists, safe search and block modes. Profiles can also run **allowlist-only**, with allowed categories
* **Portal:** organizations, users, roles, invitations, profiles, analytics, query logs with categories, weekly reports, API tokens
* **Branding:** name, logo, favicon, accent color, and a custom or static front page
* **Domains:** several hostnames, each **open** (default policy) or **restricted** (profile ID required, in the path or a subdomain)
* **TLS:** Let's Encrypt (ACME HTTP-01) for multiple domains, uploaded wildcard certificates, SNI
* **Storage:** SQLite on a single server, MySQL/MariaDB for HA clusters
* **Email:** SMTP, Amazon SES, SendGrid, Mailgun, Postmark
* **AI categorization** (optional, superadmin): Claude or a local LLM suggests categories for uncategorized domains, which an admin reviews

## Screenshots

| Profiles dashboard | Analytics |
| --- | --- |
| [![Profiles dashboard](screenshots/dashboard.png)](screenshots/dashboard.png) | [![Analytics](screenshots/analytics.png)](screenshots/analytics.png) |
| **Profile filtering** | **Query log** |
| [![Profile filtering](screenshots/profile-filtering.png)](screenshots/profile-filtering.png) | [![Query log](screenshots/logs.png)](screenshots/logs.png) |
| **Allowlist-only profile** | **Branding** |
| [![Allowlist-only profile](screenshots/profile-allowlist-only.png)](screenshots/profile-allowlist-only.png) | [![Branding](screenshots/admin-branding.png)](screenshots/admin-branding.png) |

More in [screenshots/](screenshots/).

## Quick start

```sh
scripts/dev.sh                    # http://localhost:9357, first sign-up = administrator
curl -s -H 'accept: application/dns-json' 'http://localhost:9357/dns-query?name=example.com'
lua tests/run.lua                 # unit tests
```

Production install (Debian/Ubuntu APT repository, .deb, tarball): see
[docs/](docs/) or the project website.

## Documentation

* [Configuration](docs/configuration.md): mako.conf, domains and policy modes, blocklists
* [Client setup](docs/clients.md): browsers, Apple profiles, Windows, testing
* [High availability](docs/ha.md): MySQL cluster, leases, TLS in a cluster
* [Email](docs/email.md) · [REST API](docs/api.md) · [AI categorization](docs/ai-categorization.md)
* [Development & releases](docs/development.md) · [Licensing](docs/licensing.md)
