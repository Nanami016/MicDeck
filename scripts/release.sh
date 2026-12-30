#!/bin/bash
# Assemble a local release from one committed source tree. No USB or network publishing.
set -euo pipefail
cd "$(dirname "$0")/.."
export LC_ALL=C
version=$(sed -n 's/^version="\([0-9][0-9.]*\)"$/\1/p' Cargo.toml | head -1)
tag=${1:-v$version}
[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ && "$tag" == "v$version" ]] || {
  echo "Expected v$version, got $tag" >&2
  exit 1
}
[ "$(uname -m)" = arm64 ]
[ "$(rustc --version | cut -d' ' -f2)" = 1.96.0 ]
[ -z "$(git status --porcelain --untracked-files=normal)" ] || {
  echo "Build from a clean checkout" >&2
  exit 1
}
commit=$(git rev-parse HEAD)
stage=$(mktemp -d "${TMPDIR:-/tmp}/micdeck-release.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
trap 'exit 1' HUP INT TERM
project=$PWD
out=dist/release
[ ! -e "$out" ] || { echo "Move dist/release aside before rebuilding." >&2; exit 1; }
mkdir -p dist
prefix="MicDeck-$version"
dmg="MicDeck-$tag-arm64.dmg"
source="MicDeck-$tag-source.tar.gz"

# Review each new file, including hidden files, before it can be distributed.
git ls-tree -r --name-only "$commit" | sort > "$stage/tracked"
printf '%s\n' .github/workflows/{ci,release}.yml .gitignore CHANGELOG.md Cargo.lock Cargo.toml LICENSE README.md build.rs \
  docs/{design,releasing,testing}.md docs/media/micdeck-demo.gif \
  notices/{LICENSE,LICENSE-dji-mic-mo.md,LICENSE-objc2.md,RUST-DEPENDENCIES.md,Saira-OFL.txt,THIRD_PARTY_NOTICES.md} \
  package.sh scripts/{package-dmg.sh,release.sh,render-icon.swift} \
  src/{Saira.ttf,Tray.m,commands.rs,controller.rs,duml.rs,index.html,main.rs,status.rs,ui.m,usb.rs} | sort > "$stage/approved"
diff -u "$stage/approved" "$stage/tracked"
git archive --format=tar --prefix="$prefix/" "$commit" | gzip -n > "$stage/$source"
tar -xzf "$stage/$source" -C "$stage"
cd "$stage/$prefix"
find . -type f | sed 's|^./||' | sort > "$stage/unpacked"
diff -u "$stage/approved" "$stage/unpacked"
[ -z "$(find . -type l -print)" ]
cargo test --locked
sh scripts/package-dmg.sh
app=dist/MicDeck.app
[ "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = "$version" ]
[ "$(lipo -archs "$app/Contents/MacOS/MicDeck")" = arm64 ]
codesign --verify --deep --strict "$app"
resources="$app/Contents/Resources"
# Compare every resource (including nested media) and reject extra bundle files.
{
  printf '%s\n' Contents/Info.plist Contents/MacOS/MicDeck Contents/_CodeSignature/CodeResources Contents/Resources/MicDeck.icns
  for file in LICENSE README.md CHANGELOG.md docs/*.md docs/media/micdeck-demo.gif notices/*; do
    cmp "$file" "$resources/$file"
    echo "Contents/Resources/$file"
  done
} > "$stage/resources"
sort "$stage/resources" > "$stage/expected"
(cd "$app" && find . ! -type d | sed 's|^./||' | sort) > "$stage/bundle-list"
diff -u "$stage/expected" "$stage/bundle-list"
[ -z "$(find "$app" -type l -print)" ]
cp "dist/$dmg" "$stage/"
cd "$project"
mkdir "$out"
cp "$stage/$dmg" "$stage/$source" "$out/"
cd "$out"
shasum -a 256 "$dmg" "$source" > SHA256SUMS
shasum -a 256 -c SHA256SUMS
