#!/usr/bin/env bash
# Build release artifacts for one architecture:
#   dist/shadns-<ver>-linux-<arch>.tar.gz   (plain tarball + install.sh)
#   dist/shadns_<ver>_<arch>.deb            (via nfpm)
#
#   scripts/build-dist.sh <arch> [version]
#   env MAKO_DIR=<dir with mako + mako.zip>  (else scripts/fetch-mako.sh runs)
#       MAKO_MODE=build|download             (passed to fetch-mako.sh)
#       FORMATS="tar deb"                    (also: rpm apk archlinux — placeholders)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ARCH="${1:?arch: amd64|arm64|armhf}"
VERSION="${2:-$(lua -e 'print(dofile("'"$ROOT"'/www/.lua/shadns/version.lua"))' 2>/dev/null || cat "$ROOT/VERSION")}"
VERSION="${VERSION#v}"
FORMATS="${FORMATS:-tar deb}"
DIST="$ROOT/dist"
STAGE="$ROOT/build/stage-$ARCH"
rm -rf "$STAGE" && mkdir -p "$STAGE" "$DIST"

# 1. Mako runtime
if [ -z "${MAKO_DIR:-}" ]; then
   MAKO_DIR="$ROOT/build/mako-$ARCH"
   [ -x "$MAKO_DIR/mako" ] || "$ROOT/scripts/fetch-mako.sh" "$ARCH" "$MAKO_DIR" "${MAKO_MODE:-build}"
fi

# 2. Application zip (www/ incl. dot-dirs)
mkdir -p "$STAGE/usr/lib/shadns"
(cd "$ROOT/www" && rm -f "$STAGE/usr/lib/shadns/shadns.zip" && zip -qr -X "$STAGE/usr/lib/shadns/shadns.zip" . -x '*.DS_Store')
install -m 0755 "$MAKO_DIR/mako" "$STAGE/usr/lib/shadns/mako"
install -m 0644 "$MAKO_DIR/mako.zip" "$STAGE/usr/lib/shadns/mako.zip"
for f in MAKO_SOURCE.txt LICENSE.BAS; do [ -f "$MAKO_DIR/$f" ] && install -m 0644 "$MAKO_DIR/$f" "$STAGE/usr/lib/shadns/$f"; done
echo "$VERSION" > "$STAGE/usr/lib/shadns/VERSION"

# 3. Config, unit, docs
install -D -m 0640 "$ROOT/packaging/mako.conf" "$STAGE/etc/shadns/mako.conf"
install -D -m 0644 "$ROOT/packaging/shadns.service" "$STAGE/usr/lib/systemd/system/shadns.service"
install -D -m 0644 "$ROOT/README.md" "$STAGE/usr/share/doc/shadns/README.md"
install -D -m 0644 "$ROOT/docs/licensing.md" "$STAGE/usr/share/doc/shadns/licensing.md"

for fmt in $FORMATS; do
   case "$fmt" in
      tar)
         T="$ROOT/build/shadns-$VERSION-linux-$ARCH"
         rm -rf "$T" && mkdir -p "$T"
         cp -a "$STAGE/." "$T/"
         install -m 0755 "$ROOT/packaging/install.sh" "$T/install.sh"
         install -m 0755 "$ROOT/packaging/postinst" "$T/postinst"
         tar -C "$ROOT/build" -czf "$DIST/shadns-$VERSION-linux-$ARCH.tar.gz" "shadns-$VERSION-linux-$ARCH"
         ;;
      deb|rpm|apk|archlinux)
         command -v nfpm >/dev/null || { echo "nfpm not found (https://nfpm.goreleaser.com)" >&2; exit 1; }
         case "$ARCH" in armhf) NARCH=arm7 ;; *) NARCH="$ARCH" ;; esac
         CFG="$ROOT/build/nfpm-$ARCH.yaml"
         sed -e "s|\${VERSION}|$VERSION|g" -e "s|\${ARCH}|$NARCH|g" -e "s|\${STAGE}|$STAGE|g" \
            "$ROOT/packaging/nfpm.yaml" > "$CFG"
         ( cd "$ROOT" && nfpm package --config "$CFG" --packager "$fmt" --target "$DIST/" )
         ;;
      *) echo "unknown format $fmt" >&2; exit 1 ;;
   esac
done
ls -l "$DIST"
