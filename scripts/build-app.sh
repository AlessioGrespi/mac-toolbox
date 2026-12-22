#!/bin/bash
# build-app.sh <Toolbox.app> [arch...]: build the app for macOS 13+ (default: this Mac's
# architecture), with the scripts it sets up ~/.toolbox from in Contents/Resources, ad-hoc signed.
# Used by install.sh (from a checkout) and build-release.sh. Needs the Command Line Tools.
set -euo pipefail
case "$1" in /*) app=$1 ;; *) app="$PWD/$1" ;; esac
shift
[ $# -gt 0 ] || set -- "$(uname -m)"
cd "$(dirname "$0")/.."

tmp=$(mktemp -d "${TMPDIR:-/tmp}/toolbox-build.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
res="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$res"

pids=""
for arch in "$@"; do
  swiftc -swift-version 5 -O -target "$arch-apple-macos13.0" -framework Cocoa app/Toolbox.swift -o "$tmp/$arch" &
  pids="$pids $!"
done
for p in $pids; do wait "$p"; done
if [ $# = 1 ]; then cp "$tmp/$1" "$app/Contents/MacOS/Toolbox"
else lipo -create "${@/#/$tmp/}" -output "$app/Contents/MacOS/Toolbox"; fi
cp app/Info.plist "$app/Contents/Info.plist"

rsync -rp --exclude .DS_Store bin actions status.d ssd-sync hotspot netgate config.example uninstall.sh "$res/"
hash=$(cd "$res" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 shasum -a 256 | shasum -a 256 | cut -c1-12)
echo "$(plutil -extract CFBundleShortVersionString raw app/Info.plist)-$hash" > "$res/build"

codesign --force -s - "$app"
codesign --verify --deep --strict "$app"
