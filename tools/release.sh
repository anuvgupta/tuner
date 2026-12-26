#!/bin/bash
# Build the macOS app, sign it with Developer ID and make a notarized installer package.
#
#   tools/release.sh 1.0.0     writes build/release/GuitarTuner-1.0.0.pkg
#
# Needs, in the login keychain: "Developer ID Application" and "Developer ID Installer"
# certificates, and a notary login saved with `xcrun notarytool store-credentials`.
# Set NOTARY_PROFILE to use a login saved under another name.
set -euo pipefail
VERSION=${1:?usage: tools/release.sh <version>}
PROFILE=${NOTARY_PROFILE:-claw-notary}
ROOT=$(cd "$(dirname "$0")/.." && pwd); cd "$ROOT"
OUT=$ROOT/build/release; APP=$OUT/root/GuitarTuner.app; PKG=$OUT/GuitarTuner-$VERSION.pkg

echo "Building…"
rm -rf "$OUT"; mkdir -p "$OUT/root"
xcodebuild build -project GuitarTuner.xcodeproj -scheme GuitarTuner -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$OUT/derived" \
  MARKETING_VERSION="$VERSION" > "$OUT/build.log" 2>&1 \
  || { grep error: "$OUT/build.log" | head; echo "Build failed: $OUT/build.log"; exit 1; }
cp -R "$OUT/derived/Build/Products/Release/GuitarTuner.app" "$APP"

echo "Signing…"
codesign --force --timestamp --options runtime --entitlements Support/macOS.entitlements \
  --sign "Developer ID Application" "$APP"
codesign --verify --strict --deep "$APP"

echo "Packaging…"
pkgbuild --analyze --root "$OUT/root" "$OUT/component.plist" >/dev/null
# Always install into /Applications, never over a copy found somewhere else.
/usr/libexec/PlistBuddy -c "Set :0:BundleIsRelocatable false" "$OUT/component.plist"
pkgbuild --root "$OUT/root" --component-plist "$OUT/component.plist" --install-location /Applications \
  --identifier com.anuvgupta.tuner.pkg --version "$VERSION" \
  --sign "Developer ID Installer" --timestamp "$PKG" >/dev/null

echo "Notarizing…"
xcrun notarytool submit "$PKG" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$PKG"
spctl --assess --type install --verbose "$PKG"
echo "Ready: $PKG"
