# High availability

A single ShaDNS server with SQLite handles a lot of traffic. Deploy a cluster
when you need redundancy:

```
             ┌────────── load balancer (TCP 443 / 80) ──────────┐
             ▼                         ▼                        ▼
        ShaDNS node 1            ShaDNS node 2            ShaDNS node 3
             └───────────── MySQL / MariaDB (Galera or primary + replica) ──┘
```

## Database driver

SQLite is built into Mako. For clusters, ShaDNS uses RealTimeLogic's port of
`lua-resty-mysql` ([MySQL and Redis drivers](https://makoserver.net/documentation/database-drivers/)).
Install the driver's `.lua` files next to Mako on every node:

```sh
git clone https://github.com/RealTimeLogic/LSP-Examples.git
sudo mkdir -p /usr/lib/shadns/mysql
sudo cp -r LSP-Examples/MysqlAndRedis/MySQL/.lua /usr/lib/shadns/mysql/
```

Then add the driver as a second Mako app (it only provides modules) and
configure the DB:

```lua
apps = {
  { name = "mysqldrv", path = "/usr/lib/shadns/mysql" },
  { name = "", path = "/usr/lib/shadns/shadns.zip" },
}
shadns = {
  secret_key = "<same 64-hex key on every node>",
  node = "node1",
  trusted_proxies = { "10.0.0.0/8" },   -- the load balancers (X-Forwarded-For)
  db = { driver = "mysql", host = "db.internal", port = 3306, user = "shadns",
         password = "...", database = "shadns", pool_size = 8 },
}
```

Create the database with `CREATE DATABASE shadns CHARACTER SET utf8mb4;`. The
schema migrations run automatically on first start.

A PostgreSQL C module also exists for Mako (`luapgsql`). The DB layer has a
`postgres` DDL dialect, but no adapter has been written for it yet.

## What is shared and what is per node

| Shared (database) | Per node (memory or disk) |
|---|---|
| Users, orgs, profiles, rules, domains, sessions | DNS cache |
| Query logs, hourly statistics | Filter index (each node downloads lists itself) |
| Settings, mail outbox, AI results | Query-log buffer (flushed every 5 s) |
| Stored certificates (uploaded and ACME) | Static front-page files (`datadir/site`) |
| Branding: logo, favicon, custom front-page HTML | |

Configuration changes reach the other nodes within 30 seconds through a
`config_version` row in the database.

## Leader-only jobs

Mail delivery, retention purge, reports, AI categorization and ACME run on one
node at a time, using lease rows in the `locks` table (visible under
Admin → Status). If the leader dies, another node takes over when the lease
expires.

## TLS in a cluster

* **ACME HTTP-01:** challenge requests can reach any node, but only the ACME
  leader can answer them. Route `/.well-known/acme-challenge/` to the leader,
  or pin port 80 to one node.
* ACME private keys are shared through the database when they are exportable.
  Mako's soft-TPM keys are not exportable. In that case, use **uploaded
  certificates**, or terminate TLS at the load balancer and set the domain's
  certificate source to *None*.
