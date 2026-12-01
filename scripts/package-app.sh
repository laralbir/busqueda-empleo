#!/usr/bin/env bash
set -euo pipefail

VERSION="${1:-0.1.0}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/EmpleoRadar.app"
ZIP_NAME="EmpleoRadar-v${VERSION}-macos-arm64.zip"
ZIP_PATH="$DIST_DIR/$ZIP_NAME"

echo "Building EmpleoRadarApp and empleo-daemon (release)..."
cd "$ROOT_DIR"
swift build -c release --product EmpleoRadarApp
swift build -c release --product empleo-daemon

BIN_DIR="$(swift build -c release --show-bin-path)"
GUI_BIN="$BIN_DIR/EmpleoRadarApp"
DAEMON_BIN="$BIN_DIR/empleo-daemon"

rm -rf "$APP_BUNDLE" "$ZIP_PATH"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$GUI_BIN" "$APP_BUNDLE/Contents/MacOS/EmpleoRadar"
cp "$DAEMON_BIN" "$APP_BUNDLE/Contents/MacOS/empleo-daemon"
chmod +x "$APP_BUNDLE/Contents/MacOS/EmpleoRadar" "$APP_BUNDLE/Contents/MacOS/empleo-daemon"

cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>es</string>
    <key>CFBundleExecutable</key>
    <string>EmpleoRadar</string>
    <key>CFBundleIdentifier</key>
    <string>com.laralbir.busqueda-empleo</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>EmpleoRadar</string>
    <key>CFBundleDisplayName</key>
    <string>EmpleoRadar</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

echo "Applying ad-hoc code signature..."
codesign --force --deep --sign - "$APP_BUNDLE"
codesign --verify --deep --strict "$APP_BUNDLE"

echo "Packaging ZIP and SHA-256 checksums..."
ditto -c -k --keepParent "$APP_BUNDLE" "$ZIP_PATH"
(cd "$DIST_DIR" && shasum -a 256 "$ZIP_NAME" > checksums.txt)

echo "Done:"
ls -lh "$ZIP_PATH" "$DIST_DIR/checksums.txt"
cat "$DIST_DIR/checksums.txt"
