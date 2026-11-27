# Alpine packaging (placeholder)

apk builds are **disabled** for now. Alpine uses musl, so the Mako binary must
be built on Alpine (`scripts/fetch-mako.sh <arch> <dir> build` inside an
`alpine` container with `curl unzip make git gcc musl-dev linux-headers`).
`shadns.initd` is the OpenRC service file to install as `/etc/init.d/shadns`.

To enable in CI, uncomment the `apk` lines in `.github/workflows/release.yml`
and the `/alpine` repository section in `.github/workflows/pages.yml`.
