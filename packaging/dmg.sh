#!/bin/bash
# Build from a clean checkout. All payload files are explicitly selected.
set -euo pipefail
cd "$(dirname "$0")/.."
bash build.sh
name=VoxLink-macOS-arm64.dmg
app=build/VoxLink.app
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
out="$PWD/build/release/$version"
mkdir -p "$out"
stage=$(mktemp -d "$PWD/build/image.XXXXXXXX")
mkdir "$stage/root" "$stage/mount"
ditto --noextattr --norsrc "$app" "$stage/root/VoxLink.app"
cp packaging/Start-Here.txt "$stage/root/"
ln -s /Applications "$stage/root/Applications"
hdiutil create -quiet -volname "VoxLink $version" -fs HFS+ -srcfolder "$stage/root" -format UDZO "$stage/$name"
hdiutil verify "$stage/$name"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$stage/mount" "$stage/$name"
trap 'hdiutil detach -quiet "$stage/mount"' EXIT
mounted="$stage/mount/VoxLink.app"
codesign --verify --strict --deep "$mounted"
test "$(readlink "$stage/mount/Applications")" = /Applications
test "$(plutil -extract CFBundleShortVersionString raw "$mounted/Contents/Info.plist")" = "$version"
for bin in VoxLink receive; do
    cmp "$app/Contents/MacOS/$bin" "$mounted/Contents/MacOS/$bin"
    test "$(lipo -archs "$mounted/Contents/MacOS/$bin")" = arm64
done
hdiutil detach -quiet "$stage/mount"
trap - EXIT
mv "$stage/$name" "$out/$name"
(cd "$out"; shasum -a 256 "$name" > SHA256SUMS.txt; shasum -a 256 -c SHA256SUMS.txt)
echo "$out/$name"
