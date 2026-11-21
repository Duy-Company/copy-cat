#!/bin/bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
VERSION=${1:?Usage: scripts/build-dmg.sh X.Y.Z [output.dmg]}
OUTPUT=${2:-"$ROOT/build/Copy-Cat-$VERSION.dmg"}
DMGBUILD=${DMGBUILD:-dmgbuild}
SIGNING_IDENTITY=${SIGNING_IDENTITY:--}

if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  printf '%s\n' 'Use a version in X.Y.Z format.' >&2
  exit 2
fi
if ! command -v "$DMGBUILD" >/dev/null; then
  printf '%s\n' 'Install dmgbuild 1.6.7 or set DMGBUILD to its executable.' >&2
  exit 2
fi

mkdir -p "$(dirname "$OUTPUT")"
OUTPUT="$(cd "$(dirname "$OUTPUT")" && pwd)/$(basename "$OUTPUT")"
if [[ -e "$OUTPUT" ]]; then
  printf 'Output already exists: %s\n' "$OUTPUT" >&2
  exit 2
fi
TEMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/copy-cat-dmg.XXXXXX")
MOUNT_DIR="$TEMP_DIR/verify"
mounted=false
cleanup() {
  if [[ "$mounted" == true ]]; then
    hdiutil detach "$MOUNT_DIR" -quiet || return
  fi
  rm -rf "$TEMP_DIR"
}
trap cleanup EXIT
DERIVED_DATA=${DERIVED_DATA:-"$ROOT/DerivedData/Installer"}

xcodebuild -project "$ROOT/Copy Cat.xcodeproj" -scheme 'Copy Cat' -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$DERIVED_DATA" \
  -disableAutomaticPackageResolution \
  -quiet 'ARCHS=arm64 x86_64' "MARKETING_VERSION=$VERSION" "CURRENT_PROJECT_VERSION=$VERSION" \
  'CODE_SIGN_IDENTITY=-' 'ENABLE_HARDENED_RUNTIME=NO' build

APP="$DERIVED_DATA/Build/Products/Release/Copy Cat.app"
INFO="$APP/Contents/Info.plist"
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
test "$(plutil -extract CFBundleShortVersionString raw -o - "$INFO")" = "$VERSION"
test "$(plutil -extract CFBundleVersion raw -o - "$INFO")" = "$VERSION"
lipo "$APP/Contents/MacOS/Copy Cat" -verify_arch arm64 x86_64
lipo "$SPARKLE/Sparkle" -verify_arch arm64 x86_64

if [[ "$SIGNING_IDENTITY" != '-' ]]; then
  # Sign Sparkle's nested executables before sealing the framework and app.
  for component in "$SPARKLE/Versions/Current/Autoupdate" "$SPARKLE/Versions/Current/Updater.app" \
                   "$SPARKLE/Versions/Current/XPCServices/Installer.xpc" "$SPARKLE/Versions/Current/XPCServices/Downloader.xpc" \
                   "$SPARKLE" "$APP"; do
    codesign --force --sign "$SIGNING_IDENTITY" --timestamp --options runtime \
      --preserve-metadata=identifier,entitlements "$component"
  done
fi
codesign --verify --deep --strict "$APP"
xcrun swift -module-cache-path "$TEMP_DIR/ModuleCache" "$ROOT/scripts/dmg-background.swift" "$TEMP_DIR/background.png"
"$DMGBUILD" -s "$ROOT/scripts/dmg-settings.py" -D "app=$APP" -D "background=$TEMP_DIR/background.png" \
  'Copy Cat' "$TEMP_DIR/Copy Cat.dmg"

if [[ "$SIGNING_IDENTITY" != '-' ]]; then
  codesign --sign "$SIGNING_IDENTITY" --timestamp "$TEMP_DIR/Copy Cat.dmg"
fi
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  notarization=(--keychain-profile "$NOTARY_PROFILE")
  if [[ -n "${NOTARY_KEYCHAIN:-}" ]]; then
    notarization+=(--keychain "$NOTARY_KEYCHAIN")
  fi
  xcrun notarytool submit "$TEMP_DIR/Copy Cat.dmg" "${notarization[@]}" --wait --timeout 30m \
    --output-format json | tee "$TEMP_DIR/notary-result.json"
  test "$(plutil -extract status raw -o - "$TEMP_DIR/notary-result.json")" = Accepted
  xcrun stapler staple "$TEMP_DIR/Copy Cat.dmg"
  xcrun stapler validate "$TEMP_DIR/Copy Cat.dmg"
fi
if [[ "$SIGNING_IDENTITY" != '-' ]]; then
  codesign --verify --strict "$TEMP_DIR/Copy Cat.dmg"
fi
hdiutil verify "$TEMP_DIR/Copy Cat.dmg"
mkdir "$MOUNT_DIR"
hdiutil attach "$TEMP_DIR/Copy Cat.dmg" -readonly -nobrowse -mountpoint "$MOUNT_DIR" -quiet
mounted=true
codesign --verify --deep --strict "$MOUNT_DIR/Copy Cat.app"
test "$(readlink "$MOUNT_DIR/Applications")" = /Applications
hdiutil detach "$MOUNT_DIR" -quiet
mounted=false
mv "$TEMP_DIR/Copy Cat.dmg" "$OUTPUT"
printf 'Built %s\n' "$OUTPUT"
