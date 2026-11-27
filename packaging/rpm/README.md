# RPM packaging (placeholder)

RPM builds are **disabled** for now. `packaging/nfpm.yaml` already describes the
package; to try it locally:

```sh
FORMATS=rpm scripts/build-dist.sh amd64
```

To enable in CI, uncomment the `rpm` lines in `.github/workflows/release.yml`
and the `/rpm` repository section in `.github/workflows/pages.yml`.
