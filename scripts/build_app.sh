#!/bin/zsh
# Construit l'appli MAiLS (SwiftPM → .app), la signe (certificat stable, voir DEV/_TOOLS/sign_app.sh) et NE LA LANCE PAS.
#   scripts/build_app.sh dev     → build/MAiLS Dev.app          (identifiant fr.stephan.mails.dev : données et Trousseau à part)
#   scripts/build_app.sh local   → ~/Applications/Applications Personnelles/MAiLS.app   (ma version locale, signature locale)
# Pas de notarisation, pas de GitHub : voir « compile, notarise et pousse ».
set -euo pipefail
cd "$(dirname "$0")/.."
MODE="${1:-dev}"
SIGN="/Volumes/OWC 6To/TAF/DEV/_TOOLS/sign_app.sh"
VERSION="${MAILS_VERSION:-1.10.1}"

case "$MODE" in
  dev)   APP="build/MAiLS Dev.app"; BUNDLE_ID="fr.stephan.mails.dev"; DISPLAY="MAiLS Dev" ;;
  local) APP="$HOME/Applications/Applications Personnelles/MAiLS.app"; BUNDLE_ID="fr.stephan.mails"; DISPLAY="MAiLS" ;;
  *) echo "usage : $0 dev|local" >&2; exit 2 ;;
esac

swift build -c release --product MAiLS --arch arm64 >/dev/null
BIN=".build/arm64-apple-macosx/release"
[ -x "$BIN/MAiLS" ] || BIN=".build/release"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/MAiLS" "$APP/Contents/MacOS/MAiLS"
for l in Resources/*.lproj; do cp -R "$l" "$APP/Contents/Resources/"; done
for b in "$BIN"/*.bundle(N); do cp -R "$b" "$APP/Contents/Resources/"; done   # ressources des dépendances
ICON_KEY=""
if [ -f assets/MAiLS.icns ]; then cp assets/MAiLS.icns "$APP/Contents/Resources/AppIcon.icns"; ICON_KEY="<key>CFBundleIconFile</key><string>AppIcon</string>"; fi

# Pastille quand MAiLS est quittée : greffon de tuile du Dock et agent (même exécutable, sans interface).
PLUGIN="$APP/Contents/PlugIns/MAiLSDockTile.docktileplugin"
mkdir -p "$PLUGIN/Contents/MacOS" "$APP/Contents/Library/LaunchAgents"
swiftc -O -target arm64-apple-macos15.0 -swift-version 5 -parse-as-library -emit-library -Xlinker -bundle \
  -module-name MAiLSDockTile -o "$PLUGIN/Contents/MacOS/MAiLSDockTile" DockPlugin/DockTile.swift
cat > "$PLUGIN/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>MAiLSDockTile</string>
<key>CFBundleIdentifier</key><string>$BUNDLE_ID.dockplugin</string>
<key>CFBundlePackageType</key><string>BNDL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>NSPrincipalClass</key><string>MAiLSDockTile</string>
</dict></plist>
PLIST
cat > "$APP/Contents/Library/LaunchAgents/$BUNDLE_ID.badge.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$BUNDLE_ID.badge</string>
<key>BundleProgram</key><string>Contents/MacOS/MAiLS</string>
<key>ProgramArguments</key><array><string>MAiLS</string><string>--badge</string></array>
<key>AssociatedBundleIdentifiers</key><array><string>$BUNDLE_ID</string></array>
<key>RunAtLoad</key><true/>
<key>StartInterval</key><integer>300</integer>
<key>ProcessType</key><string>Background</string>
</dict></plist>
PLIST

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleDisplayName</key><string>$DISPLAY</string>
<key>CFBundleName</key><string>$DISPLAY</string>
<key>CFBundleExecutable</key><string>MAiLS</string>
<key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
<key>CFBundleLocalizations</key><array><string>fr</string><string>en</string><string>es</string><string>it</string></array>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>$BUNDLE_ID.mailto</string><key>CFBundleTypeRole</key><string>Viewer</string><key>CFBundleURLSchemes</key><array><string>mailto</string></array></dict></array>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSDockTilePlugIn</key><string>MAiLSDockTile.docktileplugin</string>
<key>NSContactsUsageDescription</key><string>MAiLS reads your contacts to suggest addresses as you type a recipient, and to show the names of the blocked senders you import.</string>
$ICON_KEY
</dict></plist>
PLIST

SIGN_ENTITLEMENTS="Resources/MAiLS.entitlements" "$SIGN" "$APP" "$VERSION" >/dev/null
# Le Dock garde l'ancienne image d'une appli remplacée (tuile vide) : on lui signale la nouvelle.
touch "$APP"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP" >/dev/null 2>&1 || true
echo "OK : $APP ($BUNDLE_ID)"
