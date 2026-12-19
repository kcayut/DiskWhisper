#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
args=(-c release)
platform=host
sign=(--sign -)
case "${1:-local}" in
    local) ;;
    candidate|distribution)
        platform=universal
        args+=(--scratch-path .build/universal --arch arm64 --arch x86_64)
        if [[ "$1" == distribution ]]; then
            [[ "${SIGNING_IDENTITY:-}" == "Developer ID Application: "* ]] || {
                echo "缺少 Developer ID Application 簽署身分。" >&2
                exit 2
            }
            sign=(--timestamp --sign "$SIGNING_IDENTITY")
        fi
        ;;
    *) echo "請選擇 local、candidate 或 distribution。" >&2; exit 2 ;;
esac
library="$(./scripts/rust.sh "$platform")"
args+=(-Xlinker "$library")
swift build "${args[@]}"
bin="$(swift build "${args[@]}" --show-bin-path)"
app="$PWD/dist/DiskWhisper.app"
stage="$(mktemp -d "$PWD/.build/bundle.XXXXXXXX")"
bundle="$stage/DiskWhisper.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$stage/DiskMonitor.iconset" dist
swift scripts/icon.swift "$stage/DiskMonitor.iconset"
iconutil -c icns "$stage/DiskMonitor.iconset" -o "$bundle/Contents/Resources/DiskMonitor.icns"
cp -R docs/images/support "$bundle/Contents/Resources/Support"
cp Info.plist "$bundle/Contents/"
if [[ "${1:-local}" == distribution ]]; then
    plutil -remove DWChannel "$bundle/Contents/Info.plist"
fi
plutil -lint "$bundle/Contents/Info.plist"
install -m 755 "$bin/DiskMonitor" "$bundle/Contents/MacOS/DiskMonitor"
codesign --force --options runtime "${sign[@]}" "$bundle"
codesign --verify --strict --all-architectures "$bundle"
if [[ -e "$app" ]]; then
    if ps -ax -o comm= | grep -Fx "$app/Contents/MacOS/DiskMonitor" >/dev/null; then
        echo "請先正常結束 dist 內的 DiskWhisper。" >&2
        exit 1
    fi
    mv "$app" "$stage/previous.app"
fi
mv "$bundle" "$app"
printf '%s\n' "$app"
