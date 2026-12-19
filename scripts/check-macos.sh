#!/usr/bin/env bash
# Fast checks that work with Command Line Tools only (no Xcode needed).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PATH="$HOME/.cargo/bin:$PATH"

echo "==> Rust tests"
cargo test --workspace --manifest-path "$ROOT/Cargo.toml"

echo "==> Building the Rust core"
cargo build --release -p di-ffi --manifest-path "$ROOT/Cargo.toml"

echo "==> Swift FFI smoke test"
cd "$ROOT/apps/macos"
swiftc -parse-as-library \
  -import-objc-header Sources/DICore/include/DICore.h \
  Smoke/CoreSmoke.swift \
  "$ROOT/target/release/libdesktop_improvements.a" \
  -o "${TMPDIR:-/tmp}/di-smoke"
"${TMPDIR:-/tmp}/di-smoke"

echo "All checks passed."
