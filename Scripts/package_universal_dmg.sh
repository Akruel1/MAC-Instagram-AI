#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck disable=SC1091
source "$ROOT/Scripts/version.env"

APP_ROOT="${IAS_APP_OUTPUT_DIR:-$ROOT/build/apps}"
APP_SRC="$APP_ROOT/InstagramAIStudio-${VERSION}-macOS-universal.app"
OUT_DIR="${IAS_RELEASE_OUTPUT_DIR:-$ROOT/build/release}"
DMG_NAME="MAC-Instagram-AI-v${VERSION}-universal.dmg"
DMG_PATH="$OUT_DIR/$DMG_NAME"
VOL_NAME="Instagram AI Studio"
ASSET_DIR="$ROOT/Resources/Installer"
RENDERER="$ROOT/Scripts/render_installer_background.swift"
BACKGROUND_SVG="$ASSET_DIR/background.svg"

if [[ ! -d "$APP_SRC" ]]; then
  echo "error: missing universal app: $APP_SRC" >&2
  echo "Run: Scripts/package_universal_app.sh release adhoc" >&2
  exit 1
fi
if [[ ! -f "$BACKGROUND_SVG" || ! -f "$RENDERER" ]]; then
  echo "error: branded installer assets are incomplete (need $BACKGROUND_SVG and $RENDERER)" >&2
  exit 1
fi

MIN_MACOS=$(/usr/libexec/PlistBuddy -c 'Print LSMinimumSystemVersion' "$APP_SRC/Contents/Info.plist")
[[ -n "$MIN_MACOS" ]] || { echo "error: app Info.plist has no LSMinimumSystemVersion" >&2; exit 1; }

mkdir -p "$OUT_DIR"
WORK_DIR="$(mktemp -d "$OUT_DIR/.dmg-universal.XXXXXX")"
STAGE="$WORK_DIR/stage"
RW_DMG="$WORK_DIR/styled.dmg"
FINAL_DMG="$WORK_DIR/$DMG_NAME"
MOUNT_POINT="$WORK_DIR/mount"
MOUNTED=0
cleanup() {
  if (( MOUNTED )); then hdiutil detach "$MOUNT_POINT" -quiet || true; fi
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT INT TERM
mkdir -p "$STAGE" "$MOUNT_POINT" "$STAGE/.background"

app_manifest() {
  ( cd "$1"; find -s . \( -type f -o -type l \) -print | while IFS= read -r relative_path; do
      if [[ -L "$relative_path" ]]; then
        printf 'L %s %s\n' "$relative_path" "$(readlink "$relative_path")"
      else
        printf 'F %s ' "$relative_path"
        shasum -a 256 "$relative_path" | cut -d ' ' -f 1
      fi
    done )
}
app_manifest "$APP_SRC" > "$WORK_DIR/source-app.manifest"

if ! swift "$RENDERER" "$STAGE/.background/background.png" "$VERSION" "$MIN_MACOS"; then
  echo "error: installer background renderer failed; refusing to create an unbranded DMG" >&2
  exit 1
fi
[[ -s "$STAGE/.background/background.png" ]] || { echo "error: renderer produced no background image" >&2; exit 1; }
ditto --rsrc --extattr --acl "$APP_SRC" "$STAGE/${DISPLAY_NAME}.app"
app_manifest "$STAGE/${DISPLAY_NAME}.app" > "$WORK_DIR/staged-app.manifest"
if ! cmp -s "$WORK_DIR/source-app.manifest" "$WORK_DIR/staged-app.manifest"; then
  echo "error: staged app bundle differs from source; refusing to package" >&2
  exit 1
fi
ln -s /Applications "$STAGE/Applications"

# Secret hygiene: refuse if common secret filenames sneak into the staged app.
if find "$STAGE" \( -name '.env' -o -name '*.pem' -o -name '*secret*' -o -name 'credentials.json' \) | grep -q .; then
  echo "error: refusing to package — secret-like files found in stage" >&2
  find "$STAGE" \( -name '.env' -o -name '*.pem' -o -name '*secret*' -o -name 'credentials.json' \) >&2
  exit 1
fi

hdiutil create -quiet -volname "$VOL_NAME" -srcfolder "$STAGE" -format UDRW "$RW_DMG"
hdiutil attach "$RW_DMG" -readwrite -noverify -noautoopen -mountpoint "$MOUNT_POINT" >/dev/null
MOUNTED=1

# Finder styling failures are fatal: a release image must never silently lose its design.
osascript - "$MOUNT_POINT" "${DISPLAY_NAME}.app" <<'APPLESCRIPT'
on run argv
  set mountPath to item 1 of argv
  set appName to item 2 of argv
  set mountAlias to (POSIX file mountPath) as alias
  tell application "Finder"
    open mountAlias
    set theWindow to container window of mountAlias
    set current view of theWindow to icon view
    set toolbar visible of theWindow to false
    set statusbar visible of theWindow to false
    set pathbar visible of theWindow to false
    set sidebar width of theWindow to 0
    set bounds of theWindow to {160, 120, 840, 586}
    set icon size of (icon view options of theWindow) to 96
    set arrangement of (icon view options of theWindow) to not arranged
    set background picture of (icon view options of theWindow) to (POSIX file (mountPath & "/.background/background.png")) as alias
    set position of item appName of mountAlias to {184, 207}
    set position of item "Applications" of mountAlias to {496, 207}
    set selection to {}
    update mountAlias without registering applications
  end tell
  delay 2
end run
APPLESCRIPT

hdiutil detach "$MOUNT_POINT" -quiet
MOUNTED=0
hdiutil convert "$RW_DMG" -quiet -format UDZO -imagekey zlib-level=9 -o "$FINAL_DMG"
hdiutil verify "$FINAL_DMG" >/dev/null

# Keep the last successful artifact as a sidecar before atomically replacing it.
if [[ -e "$DMG_PATH" ]]; then cp -p "$DMG_PATH" "$DMG_PATH.previous.$(date +%Y%m%d-%H%M%S)"; fi
mv -f "$FINAL_DMG" "$DMG_PATH"
shasum -a 256 "$DMG_PATH" | tee "$DMG_PATH.sha256"
echo "==> Branded universal DMG created: $DMG_PATH (minimum macOS $MIN_MACOS)"
file "$DMG_PATH"
lipo -info "$APP_SRC/Contents/MacOS/InstagramAIStudio" || true
codesign -dv --verbose=2 "$APP_SRC" 2>&1 | head -20 || true
