#!/bin/bash
# Builds RelicLens.app from the Swift sources in this folder and opens it.
cd "$(dirname "$0")" || exit 1
exec > >(tee build.log) 2>&1

echo "== Building RelicLens ($(date))"
APP="RelicLens.app"
rm -rf build "$APP"
mkdir -p build "$APP/Contents/MacOS" "$APP/Contents/Resources"

xcrun -sdk macosx swiftc \
  -O -swift-version 5 -parse-as-library \
  -target "$(uname -m)-apple-macos14.0" \
  Sources/*.swift \
  -o "build/RelicLens"
STATUS=$?
if [ $STATUS -ne 0 ]; then
  echo "== BUILD FAILED (exit $STATUS)"
  exit $STATUS
fi

cp build/RelicLens "$APP/Contents/MacOS/RelicLens"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP" && echo "== Signed (ad-hoc)"

pkill -x RelicLens 2>/dev/null
sleep 1
open "$APP"
echo "== BUILD OK, RelicLens launched. You can close this window."
