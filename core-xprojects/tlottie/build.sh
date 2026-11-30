#!/bin/sh

set -e
set -x

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
SOURCE_DIR="$ROOT_DIR/submodules/tlottie"
ENGINE_TOOLCHAIN_FILE="$ROOT_DIR/submodules/telegram-ios/third-party/mtproto-engine/rust-toolchain.toml"
BUILD_DIR="$SCRIPT_DIR/build"
DEPLOYMENT_TARGET="10.13"

if [ ! -f "$SOURCE_DIR/Cargo.toml" ]; then
    echo "tlottie sources are missing at $SOURCE_DIR"
    echo "Check out the submodule first:"
    echo "  git submodule update --init submodules/tlottie"
    exit 1
fi

if [ ! -f "$ENGINE_TOOLCHAIN_FILE" ]; then
    echo "$ENGINE_TOOLCHAIN_FILE is missing."
    echo "tlottie is linked next to mtproto-engine and wallet-engine and must use the same Rust toolchain."
    exit 1
fi

TOOLCHAIN="$(sed -n 's/^channel *= *"\(.*\)"/\1/p' "$ENGINE_TOOLCHAIN_FILE")"

if [ -z "$TOOLCHAIN" ]; then
    echo "$ENGINE_TOOLCHAIN_FILE does not pin a toolchain channel."
    exit 1
fi

if command -v rustup >/dev/null 2>&1; then
    RUSTUP_BIN="$(command -v rustup)"
elif [ -x "$HOME/.cargo/bin/rustup" ]; then
    RUSTUP_BIN="$HOME/.cargo/bin/rustup"
else
    echo "rustup was not found. tlottie must be built for both aarch64 and x86_64 with the Rust"
    echo "toolchain pinned in $ENGINE_TOOLCHAIN_FILE ($TOOLCHAIN); a rustup-managed toolchain is required."
    echo "Install rustup and prepare the pinned toolchain with:"
    echo "  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --no-modify-path --profile minimal"
    echo "  \"\$HOME/.cargo/bin/rustup\" toolchain install $TOOLCHAIN --profile minimal"
    echo "  \"\$HOME/.cargo/bin/rustup\" target add --toolchain $TOOLCHAIN aarch64-apple-darwin x86_64-apple-darwin"
    echo "then re-run this script."
    exit 1
fi

if ! "$RUSTUP_BIN" which --toolchain "$TOOLCHAIN" rustc >/dev/null 2>&1 ||
    ! "$RUSTUP_BIN" target list --installed --toolchain "$TOOLCHAIN" >/dev/null 2>&1; then
    echo "installing the Rust toolchain pinned in $ENGINE_TOOLCHAIN_FILE ($TOOLCHAIN)"
    if ! "$RUSTUP_BIN" toolchain install "$TOOLCHAIN" --profile minimal; then
        echo "failed to install the Rust toolchain $TOOLCHAIN."
        echo "Repeat manually:"
        echo "  \"$RUSTUP_BIN\" toolchain install $TOOLCHAIN --profile minimal"
        exit 1
    fi
fi

mkdir -p "$BUILD_DIR"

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
        echo "tlottie is built as a universal library and needs both aarch64-apple-darwin and x86_64-apple-darwin."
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

for RUST_TARGET in aarch64-apple-darwin x86_64-apple-darwin; do
    MACOSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET" CARGO_TARGET_DIR="$BUILD_DIR/lib" cargo_run rustc \
        --manifest-path "$SOURCE_DIR/Cargo.toml" \
        --lib \
        --release \
        --locked \
        --features c-api \
        --crate-type staticlib \
        --target "$RUST_TARGET" \
        --config 'profile.release.lto=false'
done

MERGED_LIBRARY="$(mktemp "$BUILD_DIR/libtlottie.XXXXXX")"
trap 'rm -f "$MERGED_LIBRARY"' EXIT
lipo -create \
    "$BUILD_DIR/lib/aarch64-apple-darwin/release/libtlottie.a" \
    "$BUILD_DIR/lib/x86_64-apple-darwin/release/libtlottie.a" \
    -output "$MERGED_LIBRARY"

if ! cmp -s "$MERGED_LIBRARY" "$BUILD_DIR/libtlottie.a"; then
    mv "$MERGED_LIBRARY" "$BUILD_DIR/libtlottie.a"
fi

lipo -info "$BUILD_DIR/libtlottie.a"
