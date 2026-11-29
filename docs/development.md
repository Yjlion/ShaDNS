# Development

```sh
scripts/dev.sh          # downloads Mako Server into .mako/ and serves http://localhost:9357
lua tests/run.lua       # unit tests (pure Lua 5.4+, no Mako needed)
```

The dev config (`dev/mako.conf`) creates an open `localhost` domain, uses the
`log` mail provider, and stores data in `dev/data/`.

## Layout

```
www/                  the Mako application (zipped into shadns.zip for packages)
  .preload            bootstrap: config, DB, migrations, jobs, DoH/API mounts
  .lua/shadns/        Lua modules
    dns/              wire codec, cache, upstream forwarder
    filter/           categories, in-memory index, policy, IPFire list fetcher
    db/               SQLite + MySQL adapters, migrations
    mail/             outbox + SMTP/SES/SendGrid/Mailgun/Postmark
    ai/               uncategorized-domain observer, prompt, providers
    doh.lua router.lua resolver.lua auth.lua web.lua service.lua api.lua ...
  *.lsp app/ admin/   portal pages (server-rendered LSP + htmx)
  assets/             CSS, JS, vendored htmx
packaging/            nfpm config, systemd unit, maintainer scripts, distro stubs
scripts/              dev, build-dist, fetch-mako, build-apt-repo, build-site
site/                 GitHub Pages website
```

## Release

Push a tag `vX.Y.Z`. `.github/workflows/release.yml` builds Mako from source
(amd64 and arm64) or downloads it (armhf), then builds tarballs and `.deb`
packages and publishes a GitHub Release. `pages.yml` then rebuilds the website
and the APT repository from all releases.

Required repository settings:
* **Pages:** Settings → Pages → Source: *GitHub Actions*.
* **Secret `APT_GPG_PRIVATE_KEY`:** an ASCII-armored signing key for the APT
  repository and `SHA256SUMS.asc`. Create it with
  `gpg --quick-gen-key "ShaDNS Releases" ed25519 sign never`, then run
  `gpg --armor --export-secret-keys "ShaDNS Releases" | gh secret set APT_GPG_PRIVATE_KEY`.
  Keep a backup of the key: if it changes, existing installs must re-import it.
* **Secret `APT_GPG_PASSPHRASE`** (only if the key has a passphrase): the key's
  passphrase. CI signs non-interactively and fails without it.

The Pages build checks the repository with `sqv`, the verifier apt uses on
Debian 13 and Ubuntu 25.04+. It is stricter than gpg: a key whose
self-signature gpg wrote in a non-canonical form (rare) is accepted by gpg
but rejected by apt with "Signing key ... is not bound". To fix such a key
without changing its fingerprint, re-create the self-signature and update
the secret:

```sh
FPR=<key fingerprint>
gpg --quick-set-expire $FPR 10y && gpg --quick-set-expire $FPR 0
gpg --armor --export-secret-keys $FPR | gh secret set APT_GPG_PRIVATE_KEY
```
