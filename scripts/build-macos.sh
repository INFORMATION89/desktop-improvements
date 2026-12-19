#!/usr/bin/env bash
# Build the macOS app bundle (Rust core + SwiftUI shell).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PATH="$HOME/.cargo/bin:$PATH"

echo "==> Building the Rust core (release)"
cargo build --release -p di-ffi --manifest-path "$ROOT/Cargo.toml"

echo "==> Building the SwiftUI shell"
cd "$ROOT/apps/macos"
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"

APP="$ROOT/dist/Desktop Improvements.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/DesktopImprovements" "$APP/Contents/MacOS/DesktopImprovements"
cp "$ROOT/apps/macos/Resources/Info.plist" "$APP/Contents/Info.plist"

echo "==> Ad-hoc signing"
codesign --force --deep --sign - \
  --entitlements "$ROOT/apps/macos/Resources/DesktopImprovements.entitlements" \
  "$APP" 2>/dev/null || codesign --force --deep --sign - "$APP"

echo "Built: $APP"
echo "Open it once, grant Accessibility + Input Monitoring, then enable focus in the menu bar."
