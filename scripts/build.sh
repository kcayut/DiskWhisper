#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
swift build -c release
bin="$(swift build -c release --show-bin-path)"
app="$PWD/dist/DiskWhisper.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/DiskMonitor.iconset
swift scripts/icon.swift .build/DiskMonitor.iconset
iconutil -c icns .build/DiskMonitor.iconset -o "$app/Contents/Resources/DiskMonitor.icns"
cp Info.plist "$app/Contents/"
install -m 755 "$bin/DiskMonitor" "$app/Contents/MacOS/DiskMonitor"
codesign --force --options runtime --sign - "$app"
codesign --verify --strict "$app"
printf '%s\n' "$app"
