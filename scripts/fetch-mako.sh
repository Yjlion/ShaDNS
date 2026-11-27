#!/usr/bin/env bash
# Produce the Mako Server runtime (mako + mako.zip) for one architecture.
#
#   scripts/fetch-mako.sh <arch> <outdir> [build|download]
#
#   arch: amd64 | arm64 | armhf
#   build    (default) compile from the Barracuda App Server sources (GPLv2)
#            using RealTimeLogic's LinuxBuild.sh. Records the exact source
#            commits in <outdir>/MAKO_SOURCE.txt (GPL corresponding source).
#            Set CROSS_COMPILE (e.g. arm-linux-gnueabihf-) to cross-compile.
#   download use the prebuilt binaries from makoserver.net (amd64, armhf only).
set -euo pipefail
ARCH="${1:?arch}"; OUT="${2:?outdir}"; MODE="${3:-build}"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

if [ "$MODE" = "download" ]; then
   case "$ARCH" in
      amd64) pkg=linux-x64 ;;
      armhf) pkg=raspberrypi ;;
      *) echo "no prebuilt Mako download for $ARCH; use build mode" >&2; exit 1 ;;
   esac
   curl -fsSL -A "ShaDNS-build" "https://makoserver.net/download/mako.$pkg.tar.gz" | tar -xz -C "$WORK"
   install -m 0755 "$WORK/mako" "$OUT/mako"
   install -m 0644 "$WORK/mako.zip" "$OUT/mako.zip"
   echo "Mako prebuilt download mako.$pkg.tar.gz ($(date -u +%F)); source: https://github.com/RealTimeLogic/BAS" > "$OUT/MAKO_SOURCE.txt"
   exit 0
fi

cd "$WORK"
BAS_REF="${BAS_REF:-main}"
RES_REF="${BAS_RESOURCES_REF:-main}"
git clone -q https://github.com/RealTimeLogic/BAS.git
git clone -q https://github.com/RealTimeLogic/BAS-Resources.git
git -C BAS checkout -q -B main "$BAS_REF"
git -C BAS-Resources checkout -q -B main "$RES_REF"
curl -fsSL "https://raw.githubusercontent.com/RealTimeLogic/BAS/${BAS_REF}/LinuxBuild.sh" -o LinuxBuild.sh
# Non-interactive: dependencies are installed by the caller. LinuxBuild.sh
# finishes by asking (on /dev/tty) whether to download the "Developer
# Edition" mako.zip; without a TTY that prompt aborts *after* mako and
# mako.zip are built, so tolerate its exit status and verify the outputs.
MAKO_ZIP_MODE=build bash LinuxBuild.sh </dev/null || echo "LinuxBuild.sh exited non-zero (expected without a TTY); checking outputs"
BIN="$(find "$WORK" -maxdepth 3 -type f -name mako -perm -u+x -newer LinuxBuild.sh | head -n1)"
ZIP="$(find "$WORK" -maxdepth 3 -type f -name mako.zip -newer LinuxBuild.sh | head -n1)"
[ -n "$BIN" ] && [ -n "$ZIP" ] || { echo "Mako build did not produce mako/mako.zip" >&2; exit 1; }
install -m 0755 "$BIN" "$OUT/mako"
install -m 0644 "$ZIP" "$OUT/mako.zip"
{
   echo "Mako Server built from source for $ARCH on $(date -u +%F)"
   echo "BAS           https://github.com/RealTimeLogic/BAS/tree/$(git -C BAS rev-parse HEAD)"
   echo "BAS-Resources https://github.com/RealTimeLogic/BAS-Resources/tree/$(git -C BAS-Resources rev-parse HEAD)"
   echo "License: GPLv2 (see LICENSE.BAS). Source code is available at the URLs above."
} > "$OUT/MAKO_SOURCE.txt"
curl -fsSL "https://raw.githubusercontent.com/RealTimeLogic/BAS/$(git -C BAS rev-parse HEAD)/LICENSE" -o "$OUT/LICENSE.BAS" || true
