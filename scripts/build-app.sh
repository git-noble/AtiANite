#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_PKG_DIR="$ROOT_DIR/AtiaNiteApp"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/AtiaNite.app"

# Support dynamic version stamping from git tags (e.g. APP_VERSION=v1.2.0 -> 1.2.0)
RAW_VERSION="${APP_VERSION:-1.0.0}"
APP_SHORT_VERSION="${RAW_VERSION#v}"
APP_BUILD_NUMBER="${APP_BUILD:-$(date +%Y%m%d%H)}"

echo "1/4 Syncing shared/catalog.json -> Swift resources & Web Picker..."
mkdir -p "$APP_PKG_DIR/Sources/AtiaNiteCore/Resources"
cp "$ROOT_DIR/shared/catalog.json" "$APP_PKG_DIR/Sources/AtiaNiteCore/Resources/catalog.json"
cp "$ROOT_DIR/shared/catalog.json" "$ROOT_DIR/web/catalog.json"

echo "2/4 Building AtiaNite (release)..."
cd "$APP_PKG_DIR"
swift build --disable-sandbox -c release

BIN_PATH="$(swift build --disable-sandbox -c release --show-bin-path)"
EXECUTABLE="$BIN_PATH/AtiaNite"

echo "3/4 Assembling macOS app bundle at $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$EXECUTABLE" "$APP_BUNDLE/Contents/MacOS/AtiaNite"
cp "$ROOT_DIR/shared/catalog.json" "$APP_BUNDLE/Contents/Resources/catalog.json"

if [[ -f "$ROOT_DIR/assets/AppIcon.icns" ]]; then
  cp "$ROOT_DIR/assets/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

# Copy SwiftPM resource bundles if present
for bundle in "$BIN_PATH"/*.bundle; do
  if [[ -d "$bundle" ]]; then
    cp -R "$bundle" "$APP_BUNDLE/Contents/Resources/"
  fi
done

cat > "$APP_BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>AtiaNite</string>
  <key>CFBundleExecutable</key>
  <string>AtiaNite</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>com.atia.atianite</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>AtiaNite</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${APP_SHORT_VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${APP_BUILD_NUMBER}</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeRole</key>
      <string>Viewer</string>
      <key>CFBundleURLName</key>
      <string>com.atia.atianite.deeplink</string>
      <key>CFBundleURLSchemes</key>
      <array>
        <string>atianite</string>
        <string>ninitemac</string>
      </array>
    </dict>
  </array>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key>
      <string>AtiaNite Profile</string>
      <key>CFBundleTypeRole</key>
      <string>Viewer</string>
      <key>LSHandlerRank</key>
      <string>Owner</string>
      <key>CFBundleTypeExtensions</key>
      <array>
        <string>atianite</string>
        <string>ninitemac</string>
      </array>
    </dict>
  </array>
</dict>
</plist>
PLIST

echo "4/4 Ad-hoc code signing AtiaNite.app..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo ""
echo "✅ Built successfully: $APP_BUNDLE (v${APP_SHORT_VERSION}, build ${APP_BUILD_NUMBER})"
echo "   Launch it with: open \"$APP_BUNDLE\""
echo "   Or copy it to /Applications to register atianite:// deep links and .atianite files."
