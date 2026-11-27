#!/bin/sh
# Install ShaDNS from the release tarball (run as root from the extracted dir).
#   sudo ./install.sh
set -e
[ "$(id -u)" -eq 0 ] || { echo "run as root" >&2; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
if ! getent passwd shadns >/dev/null 2>&1; then
   groupadd --system shadns 2>/dev/null || addgroup -S shadns 2>/dev/null || true
   useradd --system --gid shadns --home-dir /var/lib/shadns --no-create-home --shell /usr/sbin/nologin shadns 2>/dev/null \
     || adduser -S -G shadns -h /var/lib/shadns -s /sbin/nologin shadns
fi
mkdir -p /usr/lib/shadns /etc/shadns /var/lib/shadns /usr/share/doc/shadns
cp -a "$HERE/usr/lib/shadns/." /usr/lib/shadns/
cp -a "$HERE/usr/share/doc/shadns/." /usr/share/doc/shadns/
[ -f /etc/shadns/mako.conf ] || install -m 0640 "$HERE/etc/shadns/mako.conf" /etc/shadns/mako.conf
if [ -d /run/systemd/system ]; then
   install -m 0644 "$HERE/usr/lib/systemd/system/shadns.service" /etc/systemd/system/shadns.service
fi
sh "$HERE/postinst"
echo "Installed to /usr/lib/shadns. Config: /etc/shadns/mako.conf"
