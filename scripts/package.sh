#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
mode="${1:-}"
version="$(plutil -extract CFBundleShortVersionString raw Info.plist)"
name="DiskWhisper-$version"
case "$mode" in
    candidate)
        channel="$(plutil -extract DWChannel raw Info.plist)"
        [[ "$channel" =~ ^RC[[:space:]]([0-9]+)$ ]] || exit 2
        candidate="$version-rc.${BASH_REMATCH[1]}"
        grep -Fxq "version = \"$candidate\"" RustCore/Cargo.toml || {
            echo "Rust 核心版本必須與 App 候選版 $candidate 相符。" >&2
            exit 1
        }
        name="DiskWhisper-$candidate-universal-adhoc"
        ;;
    distribution)
        if [[ -z "${SIGNING_IDENTITY:-}" || -z "${NOTARY_PROFILE:-}" ]]; then
            echo "正式發行需要 SIGNING_IDENTITY 和 NOTARY_PROFILE。" >&2
            exit 2
        fi
        security find-identity -v -p codesigning | grep -F "\"$SIGNING_IDENTITY\"" >/dev/null || {
            echo "鑰匙圈中找不到指定的有效簽署身分。" >&2
            exit 2
        }
        [[ -z "$(git status --porcelain)" ]] || { echo "正式建置需要乾淨的工作目錄。" >&2; exit 2; }
        name="$name-universal"
        ;;
    *) echo "請選擇 candidate 或 distribution。" >&2; exit 2 ;;
esac
./scripts/test.sh
./scripts/build.sh "$mode"
app="$PWD/dist/DiskWhisper.app"
work="$(mktemp -d "$PWD/.build/verify.XXXXXXXX")"
verify() {
    local path="$1"
    local executable="$path/Contents/MacOS/DiskMonitor"
    codesign --verify --strict --all-architectures --verbose=2 "$path"
    local architectures
    architectures="$(lipo -archs "$executable")"
    [[ "$(plutil -extract CFBundleShortVersionString raw "$path/Contents/Info.plist")" == "$version" ]]
    for arch in arm64 x86_64; do
        [[ " $architectures " == *" $arch "* ]] || { echo "缺少 $arch 架構。" >&2; exit 1; }
        local symbols
        symbols="$(nm -arch "$arch" -gj "$executable")"
        for fn in dw_watch_step dw_difference dw_history_add dw_report_append dw_lzfse; do
            grep -Fx "_$fn" <<< "$symbols" >/dev/null || { echo "缺少 $arch Rust 符號 $fn。" >&2; exit 1; }
        done
        otool -arch "$arch" -l "$executable" | awk '$1=="minos" && $2=="14.0" {ok=1} END {exit !ok}'
        codesign -d --arch "$arch" --verbose=4 "$path" 2>&1 | grep 'flags=.*runtime' >/dev/null
    done
}
verify "$app"
if [[ "$mode" == distribution ]]; then
    codesign -dv --verbose=4 "$app" 2>&1 | grep '^Authority=Developer ID Application:' >/dev/null
    ditto -c -k --keepParent "$app" "$work/submit.zip"
    xcrun notarytool submit "$work/submit.zip" --keychain-profile "$NOTARY_PROFILE" \
        --wait --output-format plist > "$work/notary.plist"
    echo "公證結果保存在 $work/notary.plist"
    [[ "$(plutil -extract status raw "$work/notary.plist")" == Accepted ]]
    xcrun stapler staple "$app"
fi
ditto -c -k --keepParent "$app" "$work/$name.zip"
ditto -x -k "$work/$name.zip" "$work/unpacked"
unpacked="$work/unpacked/DiskWhisper.app"
verify "$unpacked"
if [[ "$mode" == distribution ]]; then
    xcrun stapler validate "$unpacked"
    spctl --assess --type execute --verbose=4 "$unpacked"
else
    codesign -dv --verbose=4 "$unpacked" 2>&1 | grep '^Signature=adhoc' >/dev/null
fi
mv "$work/$name.zip" dist/
cd dist
shasum -a 256 "$name.zip" > "$name.zip.sha256"
shasum -a 256 -c "$name.zip.sha256"
