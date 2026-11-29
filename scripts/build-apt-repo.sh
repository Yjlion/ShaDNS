#!/usr/bin/env bash
# Build a signed APT repository from a directory of .deb files.
#   scripts/build-apt-repo.sh <debs-dir> <out-dir>
# env GPG_PRIVATE_KEY: ASCII-armored private key used to sign (recommended).
# env GPG_PASSPHRASE: passphrase of that key, if it has one.
# Layout: <out>/pool/main/*.deb, <out>/dists/stable/{Release,InRelease,Release.gpg},
#         <out>/dists/stable/main/binary-<arch>/Packages(.gz), <out>/shadns.gpg
set -euo pipefail
SRC="${1:?debs dir}"; OUT="${2:?out dir}"
SUITE=stable; COMP=main; ARCHES="amd64 arm64 armhf"
mkdir -p "$OUT/pool/$COMP"
shopt -s nullglob
debs=("$SRC"/*.deb)
if [ ${#debs[@]} -eq 0 ]; then
   echo "no .deb files yet; writing placeholder"
   echo "No packages have been published yet." > "$OUT/README.txt"
   exit 0
fi
cp -f "${debs[@]}" "$OUT/pool/$COMP/"
cd "$OUT"
for a in $ARCHES; do
   d="dists/$SUITE/$COMP/binary-$a"
   mkdir -p "$d"
   apt-ftparchive --arch "$a" packages "pool/$COMP" > "$d/Packages"
   gzip -9kf "$d/Packages"
done
cat > ../apt-release.conf <<CONF
APT::FTPArchive::Release::Origin "ShaDNS";
APT::FTPArchive::Release::Label "ShaDNS";
APT::FTPArchive::Release::Suite "$SUITE";
APT::FTPArchive::Release::Codename "$SUITE";
APT::FTPArchive::Release::Architectures "$ARCHES";
APT::FTPArchive::Release::Components "$COMP";
APT::FTPArchive::Release::Description "ShaDNS packages";
CONF
apt-ftparchive -c ../apt-release.conf release "dists/$SUITE" > "dists/$SUITE/Release"
rm -f ../apt-release.conf
if [ -n "${GPG_PRIVATE_KEY:-}" ]; then
   export GNUPGHOME="$(mktemp -d)"
   echo "$GPG_PRIVATE_KEY" | gpg --batch --import 2>/dev/null
   KEYID="$(gpg --batch --list-secret-keys --with-colons | awk -F: '/^sec/{print $5; exit}')"
   # Non-interactive signing; GPG_PASSPHRASE is only needed for a passphrase-protected key.
   sign() {
      printf '%s' "${GPG_PASSPHRASE:-}" | gpg --batch --yes --pinentry-mode loopback --passphrase-fd 0 \
         --default-key "$KEYID" "$@" || {
         echo "ERROR: signing with $KEYID failed. If the key has a passphrase, set the APT_GPG_PASSPHRASE secret." >&2
         exit 1; }
   }
   sign --clearsign -o "dists/$SUITE/InRelease" "dists/$SUITE/Release"
   sign -abs -o "dists/$SUITE/Release.gpg" "dists/$SUITE/Release"
   # export-minimal: only the newest self-signature, so a re-signed key replaces old ones.
   gpg --batch --export --export-options export-minimal "$KEYID" > shadns.gpg
   gpg --batch --armor --export --export-options export-minimal "$KEYID" > shadns.asc
   # apt on Debian 13+/Ubuntu 25.04+ verifies with Sequoia (sqv), which is stricter
   # than gpg about malformed key packets. Check the result the same way.
   if command -v sqv >/dev/null; then
      sqv --keyring shadns.gpg "dists/$SUITE/Release.gpg" "dists/$SUITE/Release" >/dev/null || {
         echo "ERROR: sqv (apt's verifier) rejects the signature or key $KEYID; see docs/development.md (APT signing key)." >&2
         exit 1; }
      echo "verified with sqv"
   fi
   rm -rf "$GNUPGHOME"
   echo "signed with $KEYID"
else
   echo "WARNING: APT_GPG_PRIVATE_KEY not set; repository is UNSIGNED" >&2
   echo "unsigned" > UNSIGNED
fi
echo "APT repo: $(find pool -name '*.deb' | wc -l) packages"
