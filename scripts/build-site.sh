#!/usr/bin/env bash
# Assemble the GitHub Pages site: static pages from site/ plus docs/*.md
# rendered to HTML with pandoc (falls back to <pre> if pandoc is missing).
#   scripts/build-site.sh <out-dir>
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-public}"
mkdir -p "$OUT/docs"
cp -a "$ROOT/site/." "$OUT/"
cp "$ROOT/www/assets/favicon.svg" "$OUT/favicon.svg"
[ -d "$ROOT/screenshots" ] && cp -a "$ROOT/screenshots" "$OUT/screenshots"
VERSION="$(sed -n 's/^return "\(.*\)"$/\1/p' "$ROOT/www/.lua/shadns/version.lua")"
REPO_URL="${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY:-Yjlion/ShaDNS}"
GH_REPO="${GITHUB_REPOSITORY:-Yjlion/ShaDNS}"
OWNER="$(echo "${GH_REPO%%/*}" | tr 'A-Z' 'a-z')"
PAGES_URL="${PAGES_URL:-https://$OWNER.github.io/${GH_REPO#*/}}"
render() { # md title out
   local body
   if command -v pandoc >/dev/null; then body="$(pandoc -f gfm -t html "$1")"
   else body="<pre>$(sed 's/&/\&amp;/g; s/</\&lt;/g' "$1")</pre>"; fi
   sed -e "s|{{TITLE}}|$2|g" "$ROOT/site/_doc.html" | BODY="$body" awk '{ if ($0 ~ /{{BODY}}/) print ENVIRON["BODY"]; else print }' > "$3"
}
index="<ul class=\"doclist\">"
for md in "$ROOT"/docs/*.md; do
   name="$(basename "$md" .md)"
   title="$(sed -n 's/^# //p' "$md" | head -n1)"
   render "$md" "$title" "$OUT/docs/$name.html"
   index="$index<li><a href=\"$name.html\">$title</a></li>"
done
index="$index</ul>"
sed -e "s|{{TITLE}}|Documentation|g" "$ROOT/site/_doc.html" | BODY="<h1>Documentation</h1>$index" awk '{ if ($0 ~ /{{BODY}}/) print ENVIRON["BODY"]; else print }' > "$OUT/docs/index.html"
rm -f "$OUT/_doc.html"
# substitute placeholders in all pages
find "$OUT" -name '*.html' -print0 | xargs -0 sed -i -e "s|{{VERSION}}|$VERSION|g" -e "s|{{REPO_URL}}|$REPO_URL|g" -e "s|{{PAGES_URL}}|$PAGES_URL|g"
touch "$OUT/.nojekyll"
echo "site built in $OUT"
