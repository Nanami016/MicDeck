#!/bin/sh
set -eu
cd "$(dirname "$0")"
# Keep developer-specific source and Cargo dependency paths out of release binaries.
# Cargo's encoded flags preserve spaces in path arguments and existing flags.
separator=$(printf '\037')
if [ "${CARGO_ENCODED_RUSTFLAGS+x}" = x ]; then
  flags=$CARGO_ENCODED_RUSTFLAGS
else
  flags=
  set -f
  for flag in ${RUSTFLAGS-}; do
    flags="${flags:+$flags$separator}$flag"
  done
  set +f
fi
export CARGO_ENCODED_RUSTFLAGS="${flags:+$flags$separator}--remap-path-prefix=$HOME=/build/home${separator}--remap-path-prefix=$PWD=/build/MicDeck"
if [ -n "${CARGO_HOME:-}" ]; then
  export CARGO_ENCODED_RUSTFLAGS="$CARGO_ENCODED_RUSTFLAGS${separator}--remap-path-prefix=$CARGO_HOME=/build/cargo"
fi
cargo build --release --locked
# Start with an empty bundle: local files from earlier builds must not ship.
mkdir -p dist
stage=$(mktemp -d dist/.micdeck-package.XXXXXX)
trap 'if [ ! -e "$stage/previous.app" ]; then rm -rf -- "$stage"; fi' EXIT
trap 'exit 1' HUP INT TERM
app="$stage/MicDeck.app"
version=$(sed -n 's/^version="\([0-9][0-9.]*\)"$/\1/p' Cargo.toml | head -1)
[ -n "$version" ]
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/notices" "$app/Contents/Resources/docs"
cp target/release/micdeck "$app/Contents/MacOS/MicDeck"
iconset=target/MicDeck.iconset
swift scripts/render-icon.swift "$iconset"
iconutil -c icns "$iconset" -o "$app/Contents/Resources/MicDeck.icns"
cat > "$app/Contents/Info.plist" <<EOF
<plist version="1.0"><dict>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleName</key><string>MicDeck</string>
<key>CFBundleDisplayName</key><string>MicDeck</string>
<key>CFBundleIconFile</key><string>MicDeck.icns</string>
<key>CFBundleExecutable</key><string>MicDeck</string>
<key>CFBundleIdentifier</key><string>local.micdeck.app</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>15.0</string>
</dict></plist>
EOF
plutil -lint "$app/Contents/Info.plist"
cp LICENSE README.md CHANGELOG.md "$app/Contents/Resources/"
for name in LICENSE LICENSE-dji-mic-mo.md LICENSE-objc2.md RUST-DEPENDENCIES.md Saira-OFL.txt THIRD_PARTY_NOTICES.md; do
  cp "notices/$name" "$app/Contents/Resources/notices/"
done
cp docs/design.md docs/testing.md docs/releasing.md "$app/Contents/Resources/docs/"
mkdir -p "$app/Contents/Resources/docs/media"
cp docs/media/micdeck-demo.gif "$app/Contents/Resources/docs/media/"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
# Keep the previous app until its replacement has passed verification.
dest=dist/MicDeck.app
if [ -L "$dest" ]; then echo 'Refusing to replace a symbolic link' >&2; exit 1; fi
if [ -e "$dest" ]; then
  [ -f "$dest/Contents/Info.plist" ]
  [ "$(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist")" = local.micdeck.app ]
  mv "$dest" "$stage/previous.app"
fi
if ! mv "$app" "$dest"; then
  if [ -d "$stage/previous.app" ]; then mv "$stage/previous.app" "$dest"; fi
  exit 1
fi
if [ -d "$stage/previous.app" ]; then rm -rf -- "$stage/previous.app"; fi
