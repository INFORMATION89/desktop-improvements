#!/usr/bin/env bash
# Build the macOS app bundle (Rust core + SwiftUI shell).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PATH="$HOME/.cargo/bin:$PATH"

# The Command Line Tools ship the newest SDK without SwiftUI's macro plugin.
# When Xcode is absent, build against the newest 26.x SDK, which does not need
# it and still provides Liquid Glass. An explicit SDKROOT always wins.
if [[ -z ${SDKROOT:-} && $(xcode-select -p) == */CommandLineTools ]]; then
    for sdk in /Library/Developer/CommandLineTools/SDKs/MacOSX26.[0-9]*.sdk; do
        export SDKROOT=$sdk
    done
fi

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

SIGN_KEYCHAIN="$HOME/Library/Application Support/DesktopImprovements/DesktopImprovements.keychain-db"
SIGN_IDENTITY="Desktop Improvements Dev"
SIGN_KEYCHAIN_PASSWORD="${DI_SIGNING_KEYCHAIN_PASSWORD:-desktop-improvements-dev}"

if [[ -f "$SIGN_KEYCHAIN" ]] && security find-identity -p codesigning -v "$SIGN_KEYCHAIN" | grep -q "$SIGN_IDENTITY"; then
    echo "==> Signing with the local development identity"
    security unlock-keychain -p "$SIGN_KEYCHAIN_PASSWORD" "$SIGN_KEYCHAIN"
    codesign --force --keychain "$SIGN_KEYCHAIN" --sign "$SIGN_IDENTITY" \
        --entitlements "$ROOT/apps/macos/Resources/DesktopImprovements.entitlements" \
        "$APP"
else
    echo "==> Ad-hoc signing (no local signing identity found)"
    codesign --force --sign - \
        --entitlements "$ROOT/apps/macos/Resources/DesktopImprovements.entitlements" \
        "$APP" 2>/dev/null || codesign --force --sign - "$APP"
fi
codesign --verify --strict "$APP"

echo "Built: $APP"
echo "Open it once, grant Accessibility + Input Monitoring, then enable focus in the menu bar."
