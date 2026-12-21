set -eu
cd "$(dirname "$0")"
cargo build --release --locked
bundle=target/LoomGPUI.bundle/Contents
mkdir -p "$bundle/MacOS"
swiftc -O -emit-library -import-objc-header Bridge.h Bridge.swift target/release/libloom_gpui.a \
    -framework Metal -framework CoreVideo -framework CoreGraphics -framework QuartzCore -framework AppKit \
    -o "$bundle/MacOS/LoomGPUI"
cp Info.plist "$bundle/"
codesign --force --sign - "$bundle/.."
