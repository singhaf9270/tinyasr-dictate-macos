#!/bin/bash
set -euo pipefail

NATIVE_DIR="$(cd "$(dirname "$0")" && pwd)"
UPSTREAM_DIR="$NATIVE_DIR/tinyasr-upstream"
BRIDGE_DIR="$NATIVE_DIR/tinyasr-bridge"
OUT_DIR="$NATIVE_DIR/out"
mkdir -p "$OUT_DIR"

echo "========================================================"
echo "  ساخت کتابخانه نیتیو Rust TinyASR (Apple Silicon SIMD)"
echo "========================================================"

export PATH="$HOME/.cargo/bin:$PATH"

if ! command -v cargo >/dev/null 2>&1; then
    echo "❌ Rust / Cargo پیدا نشد. ابتدا نصب کنید:"
    echo "  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh"
    exit 2
fi

if [ ! -f "$UPSTREAM_DIR/Cargo.toml" ]; then
    echo "1/2) دریافت سریع کدهای Rust از dkaraush/tinyasr (فقط ~150 KB بدون فایل‌های مدل)..."
    rm -rf "$UPSTREAM_DIR"
    git clone --depth 1 --filter=blob:none --no-checkout https://github.com/dkaraush/tinyasr.git "$UPSTREAM_DIR"
    (
        cd "$UPSTREAM_DIR"
        git sparse-checkout init --no-cone
        git ls-tree -r --name-only HEAD \
            | grep -Ei '(Cargo\.toml|Cargo\.lock|LICENSE|README|\.rs$|\.toml$|\.h$|\.c$|\.cpp$|\.cc$|\.s$|\.txt$|\.md$)' \
            | grep -Evi '^(web/|docs/|models/|assets/|demo/)' \
            | awk '{print "/" $0}' \
            | git sparse-checkout set --stdin
        git checkout
    )
else
    echo "1/2) سورس Rust مخزن dkaraush/tinyasr از قبل موجود است."
fi

export RUSTFLAGS="-C target-cpu=native"

echo "2/2) کامپایل کتابخانه C-FFI (libtinyasr_bridge.dylib)..."
(cd "$BRIDGE_DIR" && cargo build --release)

DYLIB="$BRIDGE_DIR/target/release/libtinyasr_bridge.dylib"
if [ ! -f "$DYLIB" ]; then
    echo "❌ فایل libtinyasr_bridge.dylib تولید نشد."
    exit 1
fi

cp "$DYLIB" "$OUT_DIR/libtinyasr_bridge.dylib"
install_name_tool -id "@rpath/libtinyasr_bridge.dylib" "$OUT_DIR/libtinyasr_bridge.dylib" || true
echo "✅ کتابخانه نیتیو Rust با موفقیت ساخته شد: $OUT_DIR/libtinyasr_bridge.dylib"
