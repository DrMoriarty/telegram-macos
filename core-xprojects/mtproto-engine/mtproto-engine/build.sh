#!/bin/sh

set -e
set -x

SOURCE_DIR="$1"
BUILD_DIR="$2"
PACKAGE_DIR="$3"

if [ -z "$SOURCE_DIR" ] || [ -z "$BUILD_DIR" ] || [ -z "$PACKAGE_DIR" ]; then
    echo "Usage: $0 SOURCE_DIR BUILD_DIR PACKAGE_DIR"
    echo "Example: $0 /path/to/third-party/mtproto-engine /path/to/build /path/to/submodules/MTProtoRustEngine"
    exit 1
fi

DEPLOYMENT_TARGET="10.13"

if [ ! -f "$SOURCE_DIR/Cargo.toml" ]; then
    echo "mtproto-engine sources are missing at $SOURCE_DIR"
    echo "Check out the telegram-ios submodule first:"
    echo "  git submodule update --init submodules/telegram-ios"
    exit 1
fi

mkdir -p "$BUILD_DIR" "$PACKAGE_DIR"
SOURCE_DIR="$(cd "$SOURCE_DIR" && pwd)"
BUILD_DIR="$(cd "$BUILD_DIR" && pwd)"
PACKAGE_DIR="$(cd "$PACKAGE_DIR" && pwd)"

TOOLCHAIN_FILE="$SOURCE_DIR/rust-toolchain.toml"

if [ ! -f "$TOOLCHAIN_FILE" ]; then
    echo "$TOOLCHAIN_FILE is missing."
    exit 1
fi

TOOLCHAIN="$(sed -n 's/^channel *= *"\(.*\)"/\1/p' "$TOOLCHAIN_FILE")"

if [ -z "$TOOLCHAIN" ]; then
    echo "$TOOLCHAIN_FILE does not pin a toolchain channel."
    exit 1
fi

if command -v rustup >/dev/null 2>&1; then
    RUSTUP_BIN="$(command -v rustup)"
elif [ -x "$HOME/.cargo/bin/rustup" ]; then
    RUSTUP_BIN="$HOME/.cargo/bin/rustup"
else
    echo "rustup was not found. mtproto-engine must be built for both aarch64 and x86_64 with the Rust"
    echo "toolchain pinned in $TOOLCHAIN_FILE ($TOOLCHAIN); a rustup-managed toolchain is required."
    echo "Install rustup and prepare the pinned toolchain with:"
    echo "  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --no-modify-path --profile minimal"
    echo "  \"\$HOME/.cargo/bin/rustup\" toolchain install $TOOLCHAIN --profile minimal"
    echo "  \"\$HOME/.cargo/bin/rustup\" target add --toolchain $TOOLCHAIN aarch64-apple-darwin x86_64-apple-darwin"
    echo "then re-run this script."
    exit 1
fi

if ! "$RUSTUP_BIN" which --toolchain "$TOOLCHAIN" rustc >/dev/null 2>&1 ||
    ! "$RUSTUP_BIN" target list --installed --toolchain "$TOOLCHAIN" >/dev/null 2>&1; then
    echo "installing the Rust toolchain pinned in $TOOLCHAIN_FILE ($TOOLCHAIN)"
    if ! "$RUSTUP_BIN" toolchain install "$TOOLCHAIN" --profile minimal; then
        echo "failed to install the Rust toolchain $TOOLCHAIN."
        echo "Repeat manually:"
        echo "  \"$RUSTUP_BIN\" toolchain install $TOOLCHAIN --profile minimal"
        exit 1
    fi
fi

for RUST_TARGET in aarch64-apple-darwin x86_64-apple-darwin; do
    if ! "$RUSTUP_BIN" target list --installed --toolchain "$TOOLCHAIN" | grep -qx "$RUST_TARGET"; then
        echo "installing Rust std for $RUST_TARGET into the toolchain $TOOLCHAIN"
        if ! "$RUSTUP_BIN" target add --toolchain "$TOOLCHAIN" "$RUST_TARGET"; then
            echo "failed to install Rust std for $RUST_TARGET into the toolchain $TOOLCHAIN."
            echo "Repeat manually:"
            echo "  \"$RUSTUP_BIN\" target add --toolchain $TOOLCHAIN $RUST_TARGET"
            exit 1
        fi
    fi
    if ! "$RUSTUP_BIN" target list --installed --toolchain "$TOOLCHAIN" | grep -qx "$RUST_TARGET"; then
        echo "the toolchain $TOOLCHAIN has no Rust std for $RUST_TARGET."
        echo "mtproto-engine is built as a universal library and needs both aarch64-apple-darwin and x86_64-apple-darwin."
        exit 1
    fi
done

TOOLCHAIN_BIN_DIR="$(dirname "$("$RUSTUP_BIN" which --toolchain "$TOOLCHAIN" rustc)")"

PATH="$TOOLCHAIN_BIN_DIR:$PATH"
RUSTUP_TOOLCHAIN="$TOOLCHAIN"
export PATH RUSTUP_TOOLCHAIN

if [ -n "${CARGO:-}" ]; then
    CARGO_BIN="$CARGO"
else
    CARGO_BIN=""
fi

cargo_run() {
    if [ -n "$CARGO_BIN" ]; then
        "$CARGO_BIN" "$@"
    else
        "$RUSTUP_BIN" run "$TOOLCHAIN" cargo "$@"
    fi
}

mkdir -p "$BUILD_DIR"

cd "$SOURCE_DIR"

for RUST_TARGET in aarch64-apple-darwin x86_64-apple-darwin; do
    MACOSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET" CARGO_TARGET_DIR="$BUILD_DIR/lib" cargo_run build \
        --package mtproto-ffi \
        --release \
        --locked \
        --target "$RUST_TARGET"
done

lipo -create \
    "$BUILD_DIR/lib/aarch64-apple-darwin/release/libmtproto_engine_ffi.a" \
    "$BUILD_DIR/lib/x86_64-apple-darwin/release/libmtproto_engine_ffi.a" \
    -output "$BUILD_DIR/libmtproto_engine_ffi.a"

HEADERS_DIR="$BUILD_DIR/headers"
rm -rf "$HEADERS_DIR"
mkdir -p "$HEADERS_DIR/MTProtoEngineFFI"
cp "$SOURCE_DIR/crates/mtproto-ffi/include/mtproto_engine.h" "$HEADERS_DIR/MTProtoEngineFFI/"
cat > "$HEADERS_DIR/MTProtoEngineFFI/module.modulemap" <<EOF
module MTProtoEngineFFI {
    header "mtproto_engine.h"
    export *
}
EOF

rm -rf "$PACKAGE_DIR/MTProtoEngineFFI.xcframework"
xcodebuild -create-xcframework \
    -library "$BUILD_DIR/libmtproto_engine_ffi.a" \
    -headers "$HEADERS_DIR" \
    -output "$PACKAGE_DIR/MTProtoEngineFFI.xcframework"

lipo -info "$BUILD_DIR/libmtproto_engine_ffi.a"
echo "mtproto-engine artifacts updated in $PACKAGE_DIR"
