#!/bin/zsh
# Builds LiquidCode.app into ./build. Usage: scripts/build-app.sh [--install]
#   GITHUB_CLIENT_ID=Iv1.xxxx scripts/build-app.sh   bakes a GitHub OAuth client ID into the app.
#   DISCORD_CLIENT_ID=1234…   scripts/build-app.sh   bakes a Discord Application ID into the app.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "▸ Building release binary…"
swift build -c release --product LiquidCode -j "${JOBS:-3}"
BIN="$(swift build -c release --show-bin-path)/LiquidCode"

APP="$ROOT/build/LiquidCode.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/LiquidCode"

# SwiftPM resource bundles from dependencies (if any)
for bundle in "$(dirname "$BIN")"/*.bundle(N); do
  cp -R "$bundle" "$APP/Contents/Resources/"
done

echo "▸ Rendering icon…"
ICONSET="$ROOT/build/AppIcon.iconset"
rm -rf "$ICONSET"; mkdir -p "$ICONSET"
"$BIN" --render-icon "$ROOT/build/icon_1024.png"
for size in 16 32 128 256 512; do
  sips -z $size $size "$ROOT/build/icon_1024.png" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z $double $double "$ROOT/build/icon_1024.png" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>LiquidCode</string>
  <key>CFBundleDisplayName</key><string>LiquidCode</string>
  <key>CFBundleIdentifier</key><string>com.liquidcode.app</string>
  <key>CFBundleExecutable</key><string>LiquidCode</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSSupportsAutomaticTermination</key><false/>
  <key>LCGitHubClientID</key><string>${GITHUB_CLIENT_ID:-}</string>
  <key>LCDiscordClientID</key><string>${DISCORD_CLIENT_ID:-}</string>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>Folder</string>
      <key>CFBundleTypeRole</key><string>Editor</string>
      <key>LSItemContentTypes</key><array><string>public.folder</string></array>
    </dict>
    <dict>
      <key>CFBundleTypeName</key><string>Source Code</string>
      <key>CFBundleTypeRole</key><string>Editor</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <key>LSItemContentTypes</key><array><string>public.source-code</string><string>public.plain-text</string><string>public.json</string><string>net.daringfireball.markdown</string></array>
    </dict>
  </array>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
echo "✓ Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf /Applications/LiquidCode.app
  cp -R "$APP" /Applications/
  echo "✓ Installed to /Applications/LiquidCode.app"
fi
