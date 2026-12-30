#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
# Local image only. No upload or publication.
sh package.sh
app=dist/MicDeck.app
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
case "$version" in *[!0-9.]*|'') echo 'Invalid version' >&2; exit 1;; esac
[ "$(lipo -archs "$app/Contents/MacOS/MicDeck")" = arm64 ]
codesign --verify --deep --strict "$app"
stage=$(mktemp -d "${TMPDIR:-/tmp}/micdeck-dmg.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT HUP INT TERM
ditto "$app" "$stage/MicDeck.app"
ln -s /Applications "$stage/Applications"
image="dist/MicDeck-v${version}-arm64.dmg"
hdiutil create -ov -format UDZO -fs HFS+ -volname MicDeck -srcfolder "$stage" "$image"
hdiutil verify "$image"
(cd dist && shasum -a 256 "$(basename "$image")" > "$(basename "$image").sha256")
