#!/bin/bash
# Builds RelicLens.app from the Swift sources in this folder and opens it.
cd "$(dirname "$0")" || exit 1
# Only one build at a time.
if ! mkdir .build.lock 2>/dev/null; then
  echo "A build is already running."
  exit 1
fi
trap 'rmdir .build.lock' EXIT
exec > >(tee build.log) 2>&1

echo "== Building RelicLens ($(date))"
APP="RelicLens.app"
rm -rf build
mkdir -p build

xcrun -sdk macosx swiftc \
  -O -swift-version 5 -parse-as-library \
  -target "$(uname -m)-apple-macos14.0" \
  Sources/*.swift \
  -o "build/RelicLens"
STATUS=$?
if [ $STATUS -ne 0 ]; then
  echo "== BUILD FAILED (exit $STATUS). The previous RelicLens.app was left in place."
  exit $STATUS
fi

# Only replace the app once the new build has compiled.
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp build/RelicLens "$APP/Contents/MacOS/RelicLens"
cp Info.plist "$APP/Contents/Info.plist"
# Sign with your Apple Development / Developer ID certificate if you have one, so macOS
# keeps the Screen Recording permission between rebuilds. Otherwise sign ad-hoc.
IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development|Developer ID Application/ {print $2; exit}')"
if [ -n "$IDENTITY" ]; then
  codesign --force --sign "$IDENTITY" "$APP" && echo "== Signed with: $IDENTITY"
else
  # Ad-hoc, but tied to the bundle ID instead of this exact build, so macOS keeps
  # the Screen Recording permission after rebuilds.
  codesign --force --sign - -r='designated => identifier "com.ben.reliclens"' "$APP" \
    && echo "== Signed (ad-hoc, stable identity)"
fi

pkill -x RelicLens 2>/dev/null
sleep 1
open "$APP"
echo "== BUILD OK, RelicLens launched. You can close this window."
