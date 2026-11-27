#!/usr/bin/env bash
# Download Mako Server (if needed) and run ShaDNS with the dev config.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MAKO_DIR="${MAKO_DIR:-$ROOT/.mako}"
VERSION_FILE="$ROOT/packaging/mako.version"
if [ ! -x "$MAKO_DIR/mako" ]; then
   mkdir -p "$MAKO_DIR"
   arch="$(uname -m)"
   case "$arch" in
      x86_64) pkg=linux-x64 ;;
      aarch64) pkg=linux-aarch64 ;;
      armv7l) pkg=linux-armv7 ;;
      *) echo "unsupported arch $arch" >&2; exit 1 ;;
   esac
   echo "Downloading Mako Server ($pkg)..."
   curl -fsSL -A "ShaDNS-build" "https://makoserver.net/download/mako.$pkg.tar.gz" | tar -xz -C "$MAKO_DIR"
fi
cd "$ROOT/dev"
exec "$MAKO_DIR/mako" -c mako.conf "$@"
