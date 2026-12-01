#!/bin/zsh
# Prepare a local Universal 2 Sparkle release without exporting signing keys.
#
#   Scripts/prepare_sparkle_release.sh --dry-run
#   SPARKLE_APP_PATH=/path/to/universal.app \
#   SPARKLE_OUTPUT_DIR=/tmp/release/sparkle \
#   SPARKLE_DOWNLOAD_URL_PREFIX=https://github.com/Akruel1/MAC-Instagram-AI/releases/download/v0.4.1/ \
#     Scripts/prepare_sparkle_release.sh --prepare
#
# --prepare signs with the existing Sparkle Ed25519 identity in the macOS
# Keychain using Sparkle's official CLI. This script never reads, exports,
# stores, prints, uploads, or deploys private-key bytes. It does not create keys.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck disable=SC1091
source "$ROOT/Scripts/version.env"

FEED_URL='https://akruel1.github.io/MAC-Instagram-AI/appcast.xml'
PAGES_BASE_URL='https://akruel1.github.io/MAC-Instagram-AI/'
DOWNLOAD_URL_PREFIX="${SPARKLE_DOWNLOAD_URL_PREFIX:-}"
MODE="${1:---dry-run}"
OUT_DIR="${SPARKLE_OUTPUT_DIR:-$ROOT/build/sparkle-release}"
APP="${SPARKLE_APP_PATH:-$ROOT/build/apps/InstagramAIStudio-${VERSION}-macOS-universal.app}"
ARCHIVE="$OUT_DIR/InstagramAIStudio-${VERSION}-macOS-universal.zip"
NOTES_NAME="InstagramAIStudio-${VERSION}-macOS-universal.md"
NOTES_FILE="$OUT_DIR/$NOTES_NAME"
NOTES_SOURCE="${SPARKLE_RELEASE_NOTES_FILE:-$ROOT/ReleaseNotes/v${VERSION}.md}"
ACCOUNT="${SPARKLE_KEYCHAIN_ACCOUNT:-ed25519}"

fail() { print -u2 -- "error: $*"; exit 1; }
[[ "$MODE" == '--dry-run' || "$MODE" == '--prepare' ]] || fail 'usage: prepare_sparkle_release.sh [--dry-run|--prepare]'
[[ -d "$APP" ]] || fail "Universal 2 app not found: $APP"
[[ -f "$APP/Contents/Info.plist" && -x "$APP/Contents/MacOS/InstagramAIStudio" ]] || fail 'app bundle is incomplete'
/usr/libexec/PlistBuddy -c 'Print IASArchitectureLabel' "$APP/Contents/Info.plist" | grep -q 'Universal 2'
lipo "$APP/Contents/MacOS/InstagramAIStudio" -verify_arch x86_64 arm64 >/dev/null
lipo "$APP/Contents/Frameworks/Sparkle.framework/Sparkle" -verify_arch x86_64 arm64 >/dev/null

APP_VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")
APP_BUILD=$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$APP/Contents/Info.plist")
APP_BUNDLE_ID=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Contents/Info.plist")
APP_MIN_MACOS=$(/usr/libexec/PlistBuddy -c 'Print LSMinimumSystemVersion' "$APP/Contents/Info.plist")
APP_FEED=$(/usr/libexec/PlistBuddy -c 'Print SUFeedURL' "$APP/Contents/Info.plist" 2>/dev/null || true)
APP_PUBLIC_KEY=$(/usr/libexec/PlistBuddy -c 'Print SUPublicEDKey' "$APP/Contents/Info.plist" 2>/dev/null || true)
[[ "$APP_VERSION" == "$VERSION" ]] || fail "app version ($APP_VERSION) does not match Scripts/version.env ($VERSION)"
[[ "$APP_BUILD" == "$BUILD_NUMBER" ]] || fail "app build ($APP_BUILD) does not match Scripts/version.env ($BUILD_NUMBER)"
[[ "$APP_BUNDLE_ID" == "$BUNDLE_ID" ]] || fail 'app Bundle Identifier does not match Scripts/version.env'
[[ "$APP_MIN_MACOS" == "$MIN_MACOS" ]] || fail "app minimum macOS ($APP_MIN_MACOS) does not match Scripts/version.env ($MIN_MACOS)"
[[ "$APP_FEED" == "$FEED_URL" ]] || fail 'app bundle is not configured for the production HTTPS appcast'
[[ "$APP_PUBLIC_KEY" =~ '^[A-Za-z0-9+/]{42}[AEIMQUYcgkosw048]=$' ]] || fail 'app bundle does not contain a canonical 32-byte Ed25519 public key'
codesign --verify --deep --strict "$APP" >/dev/null || fail 'app bundle code signature verification failed'
if find "$APP/Contents" -type f \( -iname '*private*key*' -o -iname '*.pem' -o -iname '*.p12' \) -print -quit | grep -q .; then
  fail 'app bundle contains a private-key or signing-certificate filename'
fi
while IFS= read -r -d '' candidate; do
  if file -b "$candidate" | grep -q 'Mach-O'; then
    lipo "$candidate" -verify_arch x86_64 arm64 >/dev/null || fail "nested Mach-O is not Universal 2: $candidate"
  fi
done < <(find "$APP/Contents" -type f -print0)

PUBLIC_KEY="${SPARKLE_PUBLIC_KEY:-}"
if [[ -z "$PUBLIC_KEY" && -f "$ROOT/Scripts/sparkle_public_key.env" ]]; then
  # Public trust anchor only; the private key is never accessed by this script.
  # shellcheck disable=SC1091
  source "$ROOT/Scripts/sparkle_public_key.env"
  PUBLIC_KEY="$SPARKLE_PUBLIC_KEY"
fi
[[ "$APP_PUBLIC_KEY" == "$PUBLIC_KEY" ]] || fail 'embedded key differs from Scripts/sparkle_public_key.env'
[[ -s "$NOTES_SOURCE" ]] || fail "plain release notes source not found: $NOTES_SOURCE"

SIGN_UPDATE="${SPARKLE_SIGN_UPDATE:-}"
GENERATE_APPCAST="${SPARKLE_GENERATE_APPCAST:-}"
if [[ -z "$SIGN_UPDATE" || -z "$GENERATE_APPCAST" ]]; then
  while IFS= read -r candidate; do
    [[ -x "$candidate" ]] || continue
    case "$(basename "$candidate")" in
      sign_update) SIGN_UPDATE="$candidate" ;;
      generate_appcast) GENERATE_APPCAST="$candidate" ;;
    esac
  done < <(find "$ROOT/.build" -type f \( -path '*/artifacts/sparkle/Sparkle/bin/sign_update' -o -path '*/artifacts/sparkle/Sparkle/bin/generate_appcast' \) -print 2>/dev/null || true)
fi
[[ -x "$SIGN_UPDATE" && -x "$GENERATE_APPCAST" ]] || fail 'Sparkle 2.10.1 CLI tools are unavailable; resolve Package.swift or set their executable paths'

if [[ "$MODE" == '--dry-run' ]]; then
  [[ "$DOWNLOAD_URL_PREFIX" == https://github.com/Akruel1/MAC-Instagram-AI/releases/download/*/ ]] \
    || fail 'SPARKLE_DOWNLOAD_URL_PREFIX must use the HTTPS URL of the planned GitHub Release tag'
  print -- "Dry-run validation passed: $VERSION ($BUILD_NUMBER), $APP_BUNDLE_ID, Universal 2, macOS ${MIN_MACOS}+"
  print -- 'Production feed/public key, Sparkle tools, and plain release notes are present.'
  print -- 'No Keychain identity was accessed; no artifacts were written or published.'
  exit 0
fi

[[ "$FEED_URL" == 'https://akruel1.github.io/MAC-Instagram-AI/appcast.xml' ]] || fail 'production feed URL mismatch'
[[ "$DOWNLOAD_URL_PREFIX" == https://github.com/Akruel1/MAC-Instagram-AI/releases/download/*/ ]] \
  || fail 'SPARKLE_DOWNLOAD_URL_PREFIX must use the HTTPS URL of the planned GitHub Release tag'
if [[ -e "$OUT_DIR" ]]; then
  [[ -d "$OUT_DIR" ]] || fail 'SPARKLE_OUTPUT_DIR exists and is not a directory'
  [[ -z "$(find "$OUT_DIR" -mindepth 1 -maxdepth 1 -print -quit)" ]] || fail 'SPARKLE_OUTPUT_DIR must be empty to prevent mixing signed releases'
else
  mkdir -p "$OUT_DIR"
fi

ditto -c -k --sequesterRsrc --keepParent "$APP" "$ARCHIVE"
cp "$NOTES_SOURCE" "$NOTES_FILE"
test -s "$ARCHIVE" && test -s "$NOTES_FILE"
(cd "$OUT_DIR" && shasum -a 256 "$(basename "$ARCHIVE")" > "$(basename "$ARCHIVE").sha256")
(cd "$OUT_DIR" && shasum -a 256 -c "$(basename "$ARCHIVE").sha256" >/dev/null)
unzip -t "$ARCHIVE" >/dev/null

# With no key-file or secret arguments, the official tools use the existing
# Sparkle identity in the user's login Keychain.
"$SIGN_UPDATE" --account "$ACCOUNT" "$ARCHIVE"
"$GENERATE_APPCAST" --account "$ACCOUNT" \
  --download-url-prefix "$DOWNLOAD_URL_PREFIX" \
  --release-notes-url-prefix "$PAGES_BASE_URL" \
  --link 'https://github.com/Akruel1/MAC-Instagram-AI/releases' "$OUT_DIR"

APPCAST="$OUT_DIR/appcast.xml"
[[ -s "$APPCAST" ]] || fail 'Sparkle did not generate appcast.xml'
grep -Fq '<!-- sparkle-signatures:' "$APPCAST" || fail 'signed appcast feed signature is missing'
grep -Fq 'sparkle:edSignature=' "$APPCAST" || fail 'update archive signature is missing from appcast'
grep -Fq "$PAGES_BASE_URL$NOTES_NAME" "$APPCAST" || fail 'appcast release notes URL does not match the Pages artifact filename'
grep -Fq "$DOWNLOAD_URL_PREFIX$(basename "$ARCHIVE")" "$APPCAST" || fail 'appcast archive URL does not match the selected Release tag'
(cd "$OUT_DIR" && shasum -a 256 -c "$(basename "$ARCHIVE").sha256" >/dev/null)

# Validate signed outputs with Sparkle's own verifier and the existing local
# Keychain identity. Any Keychain failure aborts preparation (fail closed).
ARCHIVE_SIGNATURE="$(/usr/bin/python3 -c 'import sys,xml.etree.ElementTree as E; r=E.parse(sys.argv[1]).getroot(); n={"s":"http://www.andymatuschak.org/xml-namespaces/sparkle"}; e=r.find("./channel/item/enclosure"); assert e is not None; print(e.attrib["{%s}edSignature" % n["s"]])' "$APPCAST")"
NOTES_SIGNATURE="$(/usr/bin/python3 -c 'import sys,xml.etree.ElementTree as E; r=E.parse(sys.argv[1]).getroot(); n={"s":"http://www.andymatuschak.org/xml-namespaces/sparkle"}; e=r.find("./channel/item/{%s}releaseNotesLink" % n["s"]); assert e is not None; print(e.attrib["{%s}edSignature" % n["s"]])' "$APPCAST")"
"$SIGN_UPDATE" --account "$ACCOUNT" --verify "$ARCHIVE" "$ARCHIVE_SIGNATURE"
"$SIGN_UPDATE" --account "$ACCOUNT" --verify "$NOTES_FILE" "$NOTES_SIGNATURE"
"$SIGN_UPDATE" --account "$ACCOUNT" --verify "$APPCAST"

print -- "Prepared and verified local Sparkle artifacts in $OUT_DIR"
print -- 'Signing and verification used the existing Keychain identity; private key bytes were not exported.'
print -- 'No upload, Release creation, GitHub Pages deployment, or version change occurred.'
