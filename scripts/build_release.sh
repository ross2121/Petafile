#!/bin/zsh
set -e
cd "$(dirname "$0")/.."
python3 scripts/gen_xcodeproj.py
DD=build/ddr
OUT=build/Petalfile.app
rm -rf "$OUT"

if [[ -n "$SIGN_IDENTITY" && -n "$TEAM_ID" ]]; then
  xcodebuild -project Petalfile.xcodeproj -scheme Petalfile -configuration Release -derivedDataPath "$DD" \
    CODE_SIGN_IDENTITY="$SIGN_IDENTITY" DEVELOPMENT_TEAM="$TEAM_ID" OTHER_CODE_SIGN_FLAGS="--timestamp" build
  cp -R "$DD/Build/Products/Release/Petalfile.app" "$OUT"
  codesign --verify --deep --strict --verbose=2 "$OUT"
  echo "Signed with hardened runtime. To notarise:"
  echo "  ditto -c -k --keepParent $OUT build/Petalfile.zip"
  echo "  xcrun notarytool submit build/Petalfile.zip --keychain-profile <profile> --wait"
  echo "  xcrun stapler staple $OUT"
else
  xcodebuild -project Petalfile.xcodeproj -scheme Petalfile -configuration Release -derivedDataPath "$DD" \
    ENABLE_HARDENED_RUNTIME=NO build
  cp -R "$DD/Build/Products/Release/Petalfile.app" "$OUT"
  echo "Local ad-hoc build (hardened runtime off, not notarisable): $OUT"
fi
