# Profiles and filtering

Each profile has its own filter mode, category selections, allowlist and
denylist, safe search, block response and logging policy (portal: **Profiles →
profile → Filtering**).

## Filter modes

**Block selected categories** (default). Everything resolves except:

1. domains on the **denylist**, and
2. domains in a **blocked category**.

**Allowlist only.** Nothing resolves except:

1. domains on the **allowlist**,
2. domains in an **allowed category**, and
3. the built-in **essentials**, when that option is on (it is by default).

Everything else gets the profile's blocked response, with the Extended DNS
Error text `not allowed`. In this mode the denylist and the blocked categories
still apply, so allowing *Streaming* while blocking *Pornography* blocks a
domain that is in both lists.

Allow and deny entries match their subdomains. The order of evaluation is
allowlist, then denylist, then blocked categories, then (allowlist-only mode)
allowed categories and essentials, then safe search.

### Essentials

These domains are allowed by the *Allow essentials* option, so devices don't
report "no internet", keep the right time and can check certificates:

* connectivity and captive-portal checks (Android, Apple, Windows, Firefox, GNOME)
* time servers (`time.apple.com`, `time.windows.com`, `time.google.com`, `pool.ntp.org`)
* certificate status (OCSP and CRL for Let's Encrypt, DigiCert, Google, Sectigo, GlobalSign, Apple)
* OS updates (Windows Update, Apple software update)

The list is in `www/.lua/shadns/filter/essentials.lua`.

### Building an allowlist

Websites usually load from more domains than their own: CDNs, APIs, fonts and
analytics. To find what a site needs:

1. Open the site on a device that uses the profile.
2. Open **Logs**, choose the profile and **Not on allowlist**.
3. Add the domains the site needs to the allowlist.

CNAME targets of an allowed name are not refused for being unlisted, so
`www.example.com CNAME example.cdn.net` resolves when `example.com` is
allowed. They are still checked against the denylist and blocked categories.

Allowed categories are downloaded and loaded the same way blocked categories
are. The IPFire DBL lists describe unwanted content, so the categories that
make sense to allow are mostly *Streaming*, *Social Networks*, *Games* and
*Shopping*.

## Categories in the query log

Every logged query records the categories its domain belongs to, for allowed
queries too. In the **Logs** page they appear as chips. A blocking category is
highlighted. The category filter shows queries in one category.

Only lists that some profile uses are loaded, so allowed queries are labelled
with those categories only. To label every query, turn on **Load all
categories** under **Admin → Blocklists** (about 1.2 million domains in
memory).
