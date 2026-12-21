set -eu
cd "$(dirname "$0")"
cargo build --release --locked
bundle=target/LoomGPUI.bundle/Contents
mkdir -p "$bundle/MacOS"
clang -O2 -c BridgeV2.c -o target/BridgeV2.o
swiftc -D DEBUG -O -emit-library -import-objc-header Bridge.h Bridge.swift BridgeV2.swift target/BridgeV2.o target/release/libloom_gpui.a \
    -framework Metal -framework CoreVideo -framework CoreGraphics -framework QuartzCore -framework AppKit \
    -o "$bundle/MacOS/LoomGPUI"
cp Info.plist "$bundle/"
codesign --force --sign - "$bundle/.."
