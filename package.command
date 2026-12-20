#!/bin/bash
# Packages RelicLens as a ready-to-run app for a GitHub Release.
#
#   ./package.command              builds dist/RelicLens.dmg and dist/RelicLens.zip (removes intermediate dist/RelicLens.app)
#   ./package.command --upload     also attaches the DMG and zip to the GitHub Release
#                                  whose tag matches Info.plist (needs the gh CLI)
#
# RelicLens.dmg is for first-time downloads (drag RelicLens to Applications).
# RelicLens.zip is what the built-in updater downloads. Every release needs both.
#
# The app is universal (Apple Silicon + Intel). Signing:
#  - With a "Developer ID Application" certificate in the keychain, it signs with the
#    hardened runtime and, if NOTARY_PROFILE names a notarytool keychain profile,
#    notarizes and staples it, so it opens without any Gatekeeper warning.
#  - Otherwise it signs ad-hoc (no personal certificate names end up in the app). Users
#    then confirm it once under System Settings > Privacy & Security > Open Anyway.
#    The designated requirement is tied to the bundle ID, so the Screen Recording
#    permission is meant to survive updates.
cd "$(dirname "$0")" || exit 1
set -e
set -o pipefail

APP_NAME="RelicLens"
BUNDLE_ID="com.ben.reliclens"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)"
TAG="v$VERSION"
DIST="dist"
APP="$DIST/$APP_NAME.app"
ZIP="$DIST/$APP_NAME.zip"
DMG="$DIST/$APP_NAME.dmg"

echo "== Packaging $APP_NAME $VERSION"
rm -rf "$DIST"
mkdir -p "$DIST/obj"

for ARCH in arm64 x86_64; do
  echo "== Compiling for $ARCH"
  xcrun -sdk macosx swiftc \
    -O -swift-version 5 -parse-as-library \
    -target "$ARCH-apple-macos14.0" \
    Sources/*.swift \
    -o "$DIST/obj/$APP_NAME-$ARCH"
done

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "$DIST/obj/$APP_NAME-arm64" "$DIST/obj/$APP_NAME-x86_64" -output "$APP/Contents/MacOS/$APP_NAME"
cp Info.plist "$APP/Contents/Info.plist"
cp LICENSE "$APP/Contents/Resources/LICENSE"
rm -rf "$DIST/obj"

IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Developer ID Application/ {print $2; exit}')"
if [ -n "$IDENTITY" ]; then
  echo "== Signing with Developer ID"
  codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
else
  echo "== Signing ad-hoc (no Developer ID certificate found)"
  codesign --force --sign - -r="designated => identifier \"$BUNDLE_ID\"" "$APP"
fi
codesign --verify --strict --verbose=1 "$APP"

ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

if [ -n "$IDENTITY" ] && [ -n "$NOTARY_PROFILE" ]; then
  echo "== Notarizing (this can take a few minutes)"
  xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP"
  rm -f "$ZIP"
  ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
fi

echo "== Making the disk image"
STAGE="$DIST/dmg"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/$APP_NAME.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "$APP_NAME $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"
rm -rf "$STAGE"
if [ -n "$IDENTITY" ]; then
  codesign --force --timestamp --sign "$IDENTITY" "$DMG"
  if [ -n "$NOTARY_PROFILE" ]; then
    echo "== Notarizing the disk image"
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
  fi
fi
hdiutil verify -quiet "$DMG"

lipo -info "$APP/Contents/MacOS/$APP_NAME"
rm -rf "$APP"
echo "== Built $DMG ($(du -h "$DMG" | cut -f1 | tr -d ' ')) and $ZIP ($(du -h "$ZIP" | cut -f1 | tr -d ' '))"

if [ "$1" = "--upload" ]; then
  echo "== Uploading to the GitHub Release $TAG"
  gh release upload "$TAG" "$DMG" "$ZIP" --clobber
  echo "== Uploaded"
fi
