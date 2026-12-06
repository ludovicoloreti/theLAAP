#!/bin/bash
# Build the native macOS application and its bundled Go server.
# ./build.sh             binaries only
# ./build.sh --app       theLAAP.app in the repository
# ./build.sh --install   theLAAP.app in /Applications
# ./build.sh --desktop   theLAAP.app on the Desktop
set -euo pipefail
cd "$(dirname "$0")"
QUI="$(pwd)"
BUNDLE_ID="${THELAAP_BUNDLE_ID:-app.thelaap.panel}"
VERSION=$(cat VERSION)
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:$PATH
case "${1:-}" in
  ''|--app|--install|--desktop) ;;
  *) echo "Usage: $0 [--app|--install|--desktop]" >&2; exit 2 ;;
esac
[[ "$BUNDLE_ID" =~ ^[A-Za-z0-9.-]+$ ]] || { echo 'Invalid bundle identifier' >&2; exit 2; }
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo 'Invalid VERSION' >&2; exit 2; }

echo '> building the panel (Go)'
go build -trimpath -ldflags "-X main.buildVersion=$VERSION" -o aipanel ./cmd/thelaap
codesign -s - --force ./aipanel

echo '> building the native application (Swift)'
swiftc -O -warnings-as-errors -target "$(uname -m)-apple-macosx13.0" menubar/theLAAP.swift menubar/StatoMenu.swift menubar/main.swift -o menubar/theLAAP \
  -framework Cocoa -framework WebKit -framework UserNotifications
codesign -s - --force menubar/theLAAP

if [[ "${1:-}" == '' ]]; then
  echo 'Binaries ready. Use ./build.sh --app or ./build.sh --install.'
  exit 0
fi
DEST="$QUI"
case "$1" in
  --install) DEST=/Applications ;;
  --desktop) DEST="$(osascript -e 'POSIX path of (path to desktop folder)')"; DEST="${DEST%/}" ;;
esac
STAGE_ROOT=$(mktemp -d)
trap 'rm -rf "$STAGE_ROOT"' EXIT
APP="$STAGE_ROOT/theLAAP.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>theLAAP</string>
  <key>CFBundleDisplayName</key><string>theLAAP</string>
  <key>CFBundleDevelopmentRegion</key><string>it</string>
  <key>CFBundleLocalizations</key><array><string>it</string><string>en</string></array>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleExecutable</key><string>theLAAP</string>
  <key>CFBundleIconFile</key><string>icona</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>LSUIElement</key><false/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
cp aipanel menubar/theLAAP "$APP/Contents/MacOS/"
mkdir -p "$STAGE_ROOT/icona.iconset"
swift menubar/Icon.swift "$STAGE_ROOT/icona.iconset"
iconutil -c icns "$STAGE_ROOT/icona.iconset" -o "$APP/Contents/Resources/icona.icns"
plutil -lint "$APP/Contents/Info.plist"
codesign -s - --force --deep "$APP"
codesign --verify --deep --strict "$APP"

# Replace only after the complete native bundle has compiled and validated.
# Preserve an existing installation so it can be restored if needed.
if [[ -e "$DEST/theLAAP.app" ]]; then
  BACKUP_ROOT=$(mktemp -d /tmp/theLAAP-backup.XXXXXX)
  ditto "$DEST/theLAAP.app" "$BACKUP_ROOT/theLAAP.app"
  echo "Previous app saved in $BACKUP_ROOT/theLAAP.app"
  rm -rf "$DEST/theLAAP.app"
fi
ditto "$APP" "$DEST/theLAAP.app"
codesign --verify --deep --strict "$DEST/theLAAP.app"
echo "Ready: $DEST/theLAAP.app ($VERSION). Open it to show the native window."
