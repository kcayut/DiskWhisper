#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=14.0
export CARGO_TARGET_DIR="$PWD/.build/cargo"
manifest=RustCore/Cargo.toml
case "$1" in
    test)
        cargo fmt --manifest-path "$manifest" --check
        cargo clippy --manifest-path "$manifest" --offline --locked --all-targets -- -D warnings
        cargo test --manifest-path "$manifest" --offline --locked
        exit 0 ;;
    universal)
        for arch in aarch64 x86_64; do
            cargo build --manifest-path "$manifest" --offline --locked --release --target "$arch-apple-darwin"
        done
        library="$CARGO_TARGET_DIR/libdiskwhisper-universal.a"
        xcrun lipo -create "$CARGO_TARGET_DIR/"{aarch64,x86_64}-apple-darwin/release/libdiskwhisper_core.a -output "$library" ;;
    host)
        cargo build --manifest-path "$manifest" --offline --locked --release
        library="$CARGO_TARGET_DIR/release/libdiskwhisper_core.a" ;;
    *) echo '請選擇 test、host 或 universal。' >&2; exit 2 ;;
esac
# Use a content-specific linker input so SwiftPM relinks after a Rust-only edit.
hash="$(shasum -a 256 "$library" | cut -d' ' -f1)"
target="$CARGO_TARGET_DIR/core-$hash.a"
if [[ ! -f "$target" ]]; then cp "$library" "$target"; fi
printf '%s\n' "$target"
