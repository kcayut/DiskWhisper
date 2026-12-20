#!/bin/bash
# Wrap the already validated candidate in a read-only drag-to-install image.
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/dist/DiskWhisper.app"
info="$app/Contents/Info.plist"
version="$(plutil -extract CFBundleShortVersionString raw "$info")"
channel="$(plutil -extract DWChannel raw "$info")"
[[ "$channel" =~ ^RC[[:space:]]([0-9]+)$ ]]
name="DiskWhisper-$version-rc.${BASH_REMATCH[1]}-universal-adhoc.dmg"
codesign --verify --strict --all-architectures "$app"
work="$(mktemp -d "$PWD/.build/image.XXXXXXXX")"
mkdir "$work/source" "$work/mount"
ditto "$app" "$work/source/DiskWhisper.app"
ln -s /Applications "$work/source/Applications"
hdiutil create -volname DiskWhisper -fs HFS+ -format UDZO -srcfolder "$work/source" "$work/$name"
hdiutil verify "$work/$name"
hdiutil attach -nobrowse -readonly -mountpoint "$work/mount" "$work/$name"
trap 'hdiutil detach "$work/mount" >/dev/null' EXIT
test "$(readlink "$work/mount/Applications")" = /Applications
mounted="$work/mount/DiskWhisper.app"
codesign --verify --strict --all-architectures "$mounted"
cmp "$mounted/Contents/MacOS/DiskMonitor" "$app/Contents/MacOS/DiskMonitor"
archs="$(lipo -archs "$mounted/Contents/MacOS/DiskMonitor")"
echo "DiskWhisper.app  $archs"
[[ " $archs " == *" arm64 "* && " $archs " == *" x86_64 "* ]]
hdiutil detach "$work/mount"
trap - EXIT
mv "$work/$name" dist/
cd dist
shasum -a 256 "$name" > "$name.sha256"
shasum -a 256 -c "$name.sha256"
