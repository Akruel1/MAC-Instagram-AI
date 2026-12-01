#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck disable=SC1091
source "$ROOT/Scripts/version.env"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export PATH="$DEVELOPER_DIR/Toolchains/XcodeDefault.xctoolchain/usr/bin:$DEVELOPER_DIR/usr/bin:${PATH:-}"

sign_app_bundle() {
  local app_dir="$1"
  local mode="$2"
  local identity
  local framework="$app_dir/Contents/Frameworks/Sparkle.framework"
  local helpers="$framework/Versions/Current"
  local -a app_signing_options

  case "$mode" in
    none|adhoc)
      # Replace the executable's linker signature with a full ad-hoc bundle signature.
      identity=-
      app_signing_options=()
      ;;
    identity)
      identity="${CODESIGN_IDENTITY:?CODESIGN_IDENTITY required for identity signing}"
      app_signing_options=(--options runtime)
      ;;
    *)
      echo "error: unknown signing mode '$mode'" >&2
      return 1
      ;;
  esac

  # Sign inside out. Sparkle's Downloader XPC service has its own entitlements.
  codesign --force --options runtime --sign "$identity" "$helpers/XPCServices/Installer.xpc"
  codesign --force --options runtime --sign "$identity" --preserve-metadata=entitlements "$helpers/XPCServices/Downloader.xpc"
  codesign --force --options runtime --sign "$identity" "$helpers/Autoupdate"
  codesign --force --options runtime --sign "$identity" "$helpers/Updater.app"
  codesign --force --options runtime --sign "$identity" "$framework"
  codesign --force "${app_signing_options[@]}" --sign "$identity" "$app_dir"
  codesign --verify --deep --strict --verbose=2 "$app_dir"
}

if [[ "${1:-}" == --sign-bundle ]]; then
  sign_app_bundle "$2" "$3"
  exit 0
fi

CONFIGURATION="${1:-release}"
ARCH="${2:-$(uname -m)}"   # x86_64 | arm64
SIGN_MODE="${3:-none}"     # none | adhoc | identity
UPDATE_FEED_URL="${IAS_SPARKLE_FEED_URL:-}"
UPDATE_PUBLIC_KEY="${IAS_SPARKLE_PUBLIC_ED_KEY:-}"
if [[ -z "$UPDATE_PUBLIC_KEY" && -f "$ROOT/Scripts/sparkle_public_key.env" ]]; then
  # The public key is a checked-in trust anchor; the matching private key is never here.
  # shellcheck disable=SC1091
  source "$ROOT/Scripts/sparkle_public_key.env"
  UPDATE_PUBLIC_KEY="$SPARKLE_PUBLIC_KEY"
fi

if [[ -n "$UPDATE_FEED_URL" && -n "$UPDATE_PUBLIC_KEY" ]]; then
  PRODUCTION_FEED_URL='https://akruel1.github.io/MAC-Instagram-AI/appcast.xml'
  if [[ "$UPDATE_FEED_URL" != "$PRODUCTION_FEED_URL" ]]; then
    echo "error: IAS_SPARKLE_FEED_URL must be the Instagram AI Studio GitHub Pages appcast" >&2
    exit 1
  fi
  # 32 bytes in canonical base64, including the final padding bits.
  if [[ ! "$UPDATE_PUBLIC_KEY" =~ '^[A-Za-z0-9+/]{42}[AEIMQUYcgkosw048]=$' ]]; then
    echo "error: IAS_SPARKLE_PUBLIC_ED_KEY must be a base64-encoded 32-byte public key" >&2
    exit 1
  fi
fi

case "$ARCH" in
  x86_64|arm64) ;;
  *)
    echo "error: unsupported arch '$ARCH' (expected x86_64 or arm64)" >&2
    exit 1
    ;;
esac

PRODUCT_DIR="$ROOT/.build/${CONFIGURATION}-${ARCH}"
BIN="$PRODUCT_DIR/InstagramAIStudio"
STAGE_ROOT="${IAS_APP_OUTPUT_DIR:-$ROOT/build/apps}"
APP_DIR="$STAGE_ROOT/InstagramAIStudio-${VERSION}-macOS-${ARCH}.app"
CONTENTS="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"
FRAMEWORKS="$CONTENTS/Frameworks"
ICNS="$ROOT/Resources/AppIcon/AppIcon.icns"

echo "==> Generating app icon (if needed)"
if [[ ! -f "$ICNS" ]]; then
  "$ROOT/Scripts/generate_app_icon.sh"
fi
if [[ ! -f "$ICNS" ]]; then
  echo "error: AppIcon.icns missing. Provide Resources/AppIcon/AppIcon-master.png and run Scripts/generate_app_icon.sh" >&2
  exit 1
fi

echo "==> Building $PRODUCT_NAME ($CONFIGURATION / $ARCH)"
cd "$ROOT"
mkdir -p "$PRODUCT_DIR"

# Build for a specific architecture into an isolated directory.
swift build \
  -c "$CONFIGURATION" \
  --product InstagramAIStudio \
  --arch "$ARCH" \
  --scratch-path "$PRODUCT_DIR"

# SPM may place the binary under arch-specific subfolders depending on toolchain.
if [[ ! -x "$BIN" ]]; then
  FOUND="$(find "$PRODUCT_DIR" -type f -name InstagramAIStudio -perm +111 | head -n 1 || true)"
  if [[ -z "$FOUND" ]]; then
    echo "error: built binary not found under $PRODUCT_DIR" >&2
    exit 1
  fi
  BIN="$FOUND"
fi

echo "==> Verifying Mach-O architecture"
file "$BIN"
lipo -info "$BIN" || true
ACTUAL_ARCH="$(lipo -archs "$BIN" 2>/dev/null || true)"
if [[ "$ACTUAL_ARCH" != *"$ARCH"* ]]; then
  echo "error: binary arch '$ACTUAL_ARCH' does not include requested '$ARCH'" >&2
  exit 1
fi

SPARKLE_FRAMEWORK="$PRODUCT_DIR/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
if [[ ! -d "$SPARKLE_FRAMEWORK" ]]; then
  echo "error: Sparkle SwiftPM framework was not found under $PRODUCT_DIR" >&2
  exit 1
fi
lipo "$SPARKLE_FRAMEWORK/Sparkle" -verify_arch x86_64 arm64

echo "==> Assembling .app bundle"
rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES" "$FRAMEWORKS"
cp "$BIN" "$MACOS_DIR/InstagramAIStudio"
chmod +x "$MACOS_DIR/InstagramAIStudio"
cp "$ICNS" "$RESOURCES/AppIcon.icns"
ditto "$SPARKLE_FRAMEWORK" "$FRAMEWORKS/Sparkle.framework"

ARCH_LABEL="Intel x86_64"
[[ "$ARCH" == "arm64" ]] && ARCH_LABEL="Apple Silicon arm64"

cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>InstagramAIStudio</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>${BUNDLE_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>${DISPLAY_NAME}</string>
  <key>CFBundleDisplayName</key>
  <string>${DISPLAY_NAME}</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${BUILD_NUMBER}</string>
  <key>LSMinimumSystemVersion</key>
  <string>${MIN_MACOS}</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>LSArchitecturePriority</key>
  <array>
    <string>${ARCH}</string>
  </array>
  <key>IASArchitectureLabel</key>
  <string>${ARCH_LABEL}</string>
  <key>SUEnableAutomaticChecks</key>
  <false/>
  <key>SUAllowsAutomaticUpdates</key>
  <false/>
  <key>SURequireSignedFeed</key>
  <true/>
  <key>SUVerifyUpdateBeforeExtraction</key>
  <true/>
  <key>SUSignedFeedFailureExpirationInterval</key>
  <integer>0</integer>
</dict>
</plist>
PLIST

if [[ -n "$UPDATE_FEED_URL" && -n "$UPDATE_PUBLIC_KEY" ]]; then
  plutil -insert SUFeedURL -string "$UPDATE_FEED_URL" "$CONTENTS/Info.plist"
  plutil -insert SUPublicEDKey -string "$UPDATE_PUBLIC_KEY" "$CONTENTS/Info.plist"
else
  echo "==> Update checks disabled: Sparkle feed URL and public key are required"
fi

# PkgInfo for classic Finder recognition
printf 'APPL????' > "$CONTENTS/PkgInfo"

sign_app_bundle "$APP_DIR" "$SIGN_MODE"

echo "Packaged: $APP_DIR"
echo "Version:  $VERSION ($BUILD_NUMBER)"
echo "Arch:     $ARCH ($ARCH_LABEL)"
