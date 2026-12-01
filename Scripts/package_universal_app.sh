#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
# shellcheck disable=SC1091
source "$ROOT/Scripts/version.env"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export PATH="$DEVELOPER_DIR/Toolchains/XcodeDefault.xctoolchain/usr/bin:$DEVELOPER_DIR/usr/bin:${PATH:-}"

CONFIGURATION="${1:-release}"
SIGN_MODE="${2:-adhoc}"

STAGE_ROOT="${IAS_APP_OUTPUT_DIR:-$ROOT/build/apps}"
APP_DIR="$STAGE_ROOT/InstagramAIStudio-${VERSION}-macOS-universal.app"
CONTENTS="$APP_DIR/Contents"
X86_APP="$STAGE_ROOT/InstagramAIStudio-${VERSION}-macOS-x86_64.app"
ARM_APP="$STAGE_ROOT/InstagramAIStudio-${VERSION}-macOS-arm64.app"
PACKAGER="$ROOT/Scripts/package_macos_app.sh"

echo "==> Building x86_64 slice"
"$PACKAGER" "$CONFIGURATION" x86_64 none

echo "==> Building arm64 slice"
"$PACKAGER" "$CONFIGURATION" arm64 none

echo "==> Assembling Universal 2 bundle"
rm -rf "$APP_DIR"
# Reuse the signed-feed settings, resources, and universal Sparkle framework from the slice.
ditto "$X86_APP" "$APP_DIR"

UNIVERSAL_BIN="$CONTENTS/MacOS/InstagramAIStudio"
lipo -create -output "$UNIVERSAL_BIN" \
  "$X86_APP/Contents/MacOS/InstagramAIStudio" \
  "$ARM_APP/Contents/MacOS/InstagramAIStudio"
chmod +x "$UNIVERSAL_BIN"
lipo "$UNIVERSAL_BIN" -verify_arch x86_64 arm64
lipo "$CONTENTS/Frameworks/Sparkle.framework/Sparkle" -verify_arch x86_64 arm64

PLIST="$CONTENTS/Info.plist"
plutil -replace LSArchitecturePriority -json '["arm64","x86_64"]' "$PLIST"
plutil -replace IASArchitectureLabel -string 'Universal 2 (arm64 + x86_64)' "$PLIST"
"$PACKAGER" --sign-bundle "$APP_DIR" "$SIGN_MODE"

echo "Packaged: $APP_DIR"
echo "Version:  $VERSION ($BUILD_NUMBER)"
lipo -info "$UNIVERSAL_BIN"
