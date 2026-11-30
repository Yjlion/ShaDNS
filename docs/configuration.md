# Configuration

ShaDNS reads `/etc/shadns/mako.conf` (a Lua table). Everything under
`shadns = { ... }` is ShaDNS configuration; the top-level keys belong to Mako
Server. Most day-to-day settings (domains, upstreams, mail, sign-up mode, AI)
live in the database and are edited in the portal.

| Key | Default | Description |
|---|---|---|
| `port` / `sslport` | `80` / `443` | HTTP and HTTPS listeners. Port 80 is needed for ACME HTTP-01. |
| `homeio` | `/var/lib/shadns` | Mako home directory (ACME state). |
| `conncnt` | `500` | Mako HTTP connection objects, one for each open client connection. See [Capacity](#capacity). |
| `commandcnt` | `32` | Mako request worker threads. See [Capacity](#capacity). |
| `shadns.secret_key` | generated | 64 hex characters. Encrypts stored secrets (mail and AI API keys, TLS private keys). **Keep it identical on every cluster node and back it up.** |
| `shadns.base_url` | | Public portal URL, used in email links. |
| `shadns.datadir` | `/var/lib/shadns` | SQLite database, blocklist cache, public suffix list. |
| `shadns.node` | hostname | Node name for cluster leases and logs. |
| `shadns.db` | SQLite | `{ driver = "sqlite", path = "shadns" }` or `{ driver = "mysql", ... }`. See [High availability](ha.html). |
| `shadns.signup` | `open` | `open`, `invite` or `closed`. The portal setting overrides it. |
| `shadns.upstream` | Cloudflare + Quad9 UDP | Default forwarder: `{ kind = "udp"\|"tcp"\|"doh", servers = {...}, timeout_ms = 2000 }`. `timeout_ms` is the total for one query, split evenly across the servers (at least 500 ms each). |
| `shadns.cache_size` | `20000` | DNS response cache entries per node. |
| `shadns.trusted_proxies` | none | Reverse proxies / load balancers whose `X-Forwarded-For` and `X-Forwarded-Proto` headers are trusted, as addresses or CIDRs: `{ "127.0.0.1", "::1", "10.0.0.0/8" }`. See [Reverse proxies](#reverse-proxies). |
| `shadns.trust_proxy` | `false` | Shorthand for trusting loopback and private ranges (`127.0.0.0/8`, `::1`, `10/8`, `172.16/12`, `192.168/16`, `fc00::/7`). Ignored when `trusted_proxies` is set. |
| `shadns.acme` | off | `{ email = "...", acceptTerms = true, production = true }`. Enables Let's Encrypt for domains whose certificate source is ACME. |
| `shadns.domains` | | Domains created on first start, e.g. `{ { hostname = "dns.example.com", mode = "open" } }`. |
| `shadns.blocklists.refresh_minutes` | `360` | How often lists are checked for updates. The minimum is 60, per IPFire's guidance. |

## Domains and policy modes

Each hostname that serves DoH is a *domain* (Admin → Domains):

* **Open:** anyone can use `https://host/dns-query`. If a *default profile* is
  set its filtering applies, otherwise queries are forwarded unfiltered.
* **Restricted:** a profile ID is required, either in the path
  (`https://host/dns-query/<id>`) or, with *subdomain profiles* enabled and a
  wildcard certificate, as `https://<id>.host/dns-query`. Requests without an
  ID get HTTP 403.

The special hostname `*` catches requests for unknown hosts.

## Blocklists

Categories come from the [IPFire DBL](https://www.ipfire.org/dbl). Only the
categories enabled in at least one profile are downloaded (`domains.txt`, with
conditional GET) and loaded into memory. Every node keeps its own cache in
`datadir/lists`. Entries match their subdomains too. Administrators can add
server-wide entries under Admin → Blocklists, and approved AI results are
added in the same place.

## Reverse proxies

When ShaDNS runs behind nginx, HAProxy, Caddy, Traefik or a cloud load
balancer, every request appears to come from the proxy. List the proxies in
`trusted_proxies` so ShaDNS uses the real client address for query logs,
login and sign-up rate limits, sessions and the audit log.

```lua
shadns = {
   trusted_proxies = { "127.0.0.1", "::1" },   -- proxy on the same host
   -- trusted_proxies = { "10.0.0.0/8" },      -- load balancers on a private network
}
```

How it works:

* The headers are **only** read when the direct peer is a trusted proxy.
  Clients that connect directly cannot spoof their address.
* `X-Forwarded-For` is read from right to left. Trusted proxies are skipped,
  and the first address that isn't one is the client. A forged entry that the
  client adds on the left is therefore ignored. Ports (`1.2.3.4:5678`,
  `[2001:db8::1]:443`) are stripped. If an entry is malformed, the proxy's own
  address is used.
* `X-Forwarded-Proto: https` from a trusted proxy marks the request as HTTPS,
  so session cookies get the `Secure` flag when TLS ends at the proxy.

The proxy must **append** to `X-Forwarded-For`, not pass through a value the
client supplied:

```nginx
location / {
    proxy_pass https://127.0.0.1:8443;     # or http://127.0.0.1:8080
    proxy_set_header Host $host;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
}
```

Use `http2` on the proxy's listener: clients get HTTP/2 even though
ShaDNS itself speaks HTTP/1.1.

## Capacity

DoH clients (browsers, operating systems, routers) keep their HTTPS
connections open between queries. Each open connection holds one of Mako's
connection objects, and every request in progress holds one worker thread. When
connections run out, Mako refuses new ones and logs:

```
Server connections exhausted
HttpServCon::webServerAcceptEv failed: server con exhausted 0
```

Raise the two top-level settings in `/etc/shadns/mako.conf`, outside the
`shadns = { ... }` block, and restart:

```lua
conncnt = 2000      -- open client connections (Mako default 50, max 65535)
commandcnt = 64     -- requests handled at the same time (Mako default 3)
```

Each connection uses a small fixed buffer (8 KB request + 8 KB response by
default), so a few thousand connections are cheap. The systemd unit already
sets `LimitNOFILE=65536`.

To see who holds the connections:

```sh
ss -tn state established '( sport = :443 )' | wc -l
ss -tn state established '( sport = :443 )' | awk 'NR>1 {sub(/:[0-9]+$/, "", $4); print $4}' | sort | uniq -c | sort -rn | head
```

If a single address holds hundreds of connections, block it at the firewall
or put a reverse proxy with per-client connection limits in front of ShaDNS
(see [Reverse proxies](#reverse-proxies)).
