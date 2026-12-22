#!/bin/bash
# build-release.sh [output folder, default dist]: build what goes in a release. Needs the Command
# Line Tools. Toolbox.app is universal (arm64 + x86_64, macOS 13+), ad-hoc signed, self-contained.
#   Toolbox.dmg       the app and a link to Applications
#   mac-toolbox.zip   the app, install.sh and uninstall.sh: what get.sh downloads
#   *.sha256          a checksum for each
# To publish, attach all four files to a GitHub release.
set -euo pipefail
out="${1:-$(dirname "$0")/../dist}"
mkdir -p "$out"; out=$(cd "$out" && pwd)
cd "$(dirname "$0")/.."

tmp=$(mktemp -d "${TMPDIR:-/tmp}/toolbox-release.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
zip="$tmp/mac-toolbox"; dmg="$tmp/dmg"
mkdir "$zip" "$dmg"

scripts/build-app.sh "$zip/Toolbox.app" arm64 x86_64
cp install.sh uninstall.sh README.md "$zip/"
ditto "$zip/Toolbox.app" "$dmg/Toolbox.app"
ln -s /Applications "$dmg/Applications"

rm -f "${out:?}/Toolbox.dmg" "${out:?}/Toolbox.dmg.sha256" "${out:?}/mac-toolbox.zip" "${out:?}/mac-toolbox.zip.sha256"
ditto -c -k --norsrc --noextattr --keepParent "$zip" "$out/mac-toolbox.zip"
hdiutil create -quiet -volname Toolbox -srcfolder "$dmg" -fs HFS+ -format UDZO "$out/Toolbox.dmg"
cd "$out"
for f in Toolbox.dmg mac-toolbox.zip; do shasum -a 256 "$f" > "$f.sha256"; done
echo "Built in $out: $(cat "$zip/Toolbox.app/Contents/Resources/build"), $(lipo -archs "$zip/Toolbox.app/Contents/MacOS/Toolbox")"
cat Toolbox.dmg.sha256 mac-toolbox.zip.sha256
