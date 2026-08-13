#!/usr/bin/env bash
#
# Build the Buzz Rust core (`buzz-ffi`) into an XCFramework + Swift bindings
# that the native iOS app (ios/) links against.
#
# Outputs (under ios/Generated/):
#   ios/Frameworks/BuzzCoreFFI.xcframework        — static libs (device + sim)
#   ios/Sources/BuzzCore/Generated/buzz_ffi.swift — generated Swift bindings
#
# Requires: Rust (via hermit), rustup iOS targets, Xcode.
# Usage: scripts/ios-build-core.sh [--release]
set -euo pipefail

cd "$(dirname "$0")/.."

PROFILE="debug"
CARGO_FLAGS=()
if [[ "${1:-}" == "--release" ]]; then
  PROFILE="release"
  CARGO_FLAGS+=("--release")
fi

CRATE="buzz-ffi"
LIB_NAME="libbuzz_ffi.a"
GEN_DIR="ios/.build-gen"
SWIFT_OUT="ios/Sources/BuzzCore/Generated"
FRAMEWORKS_DIR="ios/Frameworks"
XC_NAME="BuzzCoreFFI.xcframework"

DEVICE_TARGET="aarch64-apple-ios"
SIM_ARM_TARGET="aarch64-apple-ios-sim"
SIM_X86_TARGET="x86_64-apple-ios"

echo "==> Ensuring iOS Rust targets are installed"
rustup target add "$DEVICE_TARGET" "$SIM_ARM_TARGET" "$SIM_X86_TARGET"

echo "==> Building $CRATE static lib for device + simulator ($PROFILE)"
for t in "$DEVICE_TARGET" "$SIM_ARM_TARGET" "$SIM_X86_TARGET"; do
  cargo build -p "$CRATE" --target "$t" "${CARGO_FLAGS[@]}"
done

echo "==> Generating Swift bindings"
rm -rf "$GEN_DIR"
mkdir -p "$GEN_DIR/tmp-bindings" "$SWIFT_OUT"
# Any built lib carries the same metadata; use the device build.
cargo run -q -p "$CRATE" --bin uniffi-bindgen -- \
  generate \
  --library "target/$DEVICE_TARGET/$PROFILE/$LIB_NAME" \
  --language swift \
  --out-dir "$GEN_DIR/tmp-bindings"

# uniffi emits <name>.swift, <name>FFI.h, <name>FFI.modulemap.
# The .swift file is the Swift API (into the SwiftPM target); the header +
# modulemap go into the xcframework so the C symbols are importable.
cp "$GEN_DIR/tmp-bindings/buzz_ffi.swift" "$SWIFT_OUT/buzz_ffi.swift"

echo "==> Assembling module headers"
HEADERS_DIR="$GEN_DIR/tmp-headers"
mkdir -p "$HEADERS_DIR"
cp "$GEN_DIR/tmp-bindings/buzz_ffiFFI.h" "$HEADERS_DIR/"
# xcframework expects the modulemap named module.modulemap.
cp "$GEN_DIR/tmp-bindings/buzz_ffiFFI.modulemap" "$HEADERS_DIR/module.modulemap"

echo "==> Creating a fat simulator static lib (arm64 + x86_64)"
SIM_FAT="target/ios-sim-fat-$PROFILE.a"
lipo -create \
  "target/$SIM_ARM_TARGET/$PROFILE/$LIB_NAME" \
  "target/$SIM_X86_TARGET/$PROFILE/$LIB_NAME" \
  -output "$SIM_FAT"

echo "==> Building $XC_NAME"
mkdir -p "$FRAMEWORKS_DIR"
rm -rf "${FRAMEWORKS_DIR:?}/$XC_NAME"
xcodebuild -create-xcframework \
  -library "target/$DEVICE_TARGET/$PROFILE/$LIB_NAME" -headers "$HEADERS_DIR" \
  -library "$SIM_FAT" -headers "$HEADERS_DIR" \
  -output "$FRAMEWORKS_DIR/$XC_NAME"

rm -rf "$GEN_DIR"

echo "==> Done."
echo "    XCFramework: $FRAMEWORKS_DIR/$XC_NAME"
echo "    Swift API:   $SWIFT_OUT/buzz_ffi.swift"
