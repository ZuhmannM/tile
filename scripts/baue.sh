#!/bin/bash
# Baut Tile.app, signiert sie und spielt sie auf Wunsch nach /Applications.
#
#   ./scripts/baue.sh                 → build/Tile.app
#   ./scripts/baue.sh --installieren  → zusätzlich nach /Applications und starten
#
# Signiert wird mit dem ersten „Apple Development“-Zertifikat im Schlüsselbund.
# Das ist wichtig: Die Freigabe „Bedienungshilfen“ hängt an der Signatur. Mit
# derselben Identität bleibt sie über jeden Neubau erhalten; ad hoc signiert
# (ohne Zertifikat) müsste man sie nach jedem Bau neu erteilen.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Tile.app"
ID="de.szsoftware.tile"

echo "▸ Zusicherungen"
swift test

echo "▸ Bauen"
swift build -c release --product Tile

if [ ! -f Resources/AppIcon.icns ]; then
  echo "▸ App-Symbol"
  swift scripts/symbol.swift Resources/AppIcon.icns
fi

echo "▸ Bündel"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Tile "$APP/Contents/MacOS/Tile"
# Debug-Symbole raus, sonst stehen Pfade des Baurechners im Programm.
strip -S "$APP/Contents/MacOS/Tile"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Resources/de.lproj "$APP/Contents/Resources/de.lproj"
cp -R Resources/en.lproj "$APP/Contents/Resources/en.lproj"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(date +%Y%m%d%H%M)" "$APP/Contents/Info.plist"

IDENTITAET=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 "Apple Development" | sed -E 's/.*"(.*)"/\1/' || true)
if [ -z "$IDENTITAET" ]; then
  IDENTITAET="-"
  echo "⚠︎ Kein Apple-Development-Zertifikat – ad hoc signiert. Die Bedienungshilfen-Freigabe muss nach jedem Bau neu erteilt werden."
fi
echo "▸ Signieren mit: $IDENTITAET"
codesign --force --sign "$IDENTITAET" --identifier "$ID" --timestamp=none "$APP"
codesign --verify --strict "$APP"
echo "✓ $APP"

if [ "${1:-}" = "--installieren" ]; then
  echo "▸ Installieren"
  if pgrep -x Tile >/dev/null; then
    osascript -e "tell application id \"$ID\" to quit" >/dev/null 2>&1 || true
    sleep 1
    pkill -x Tile 2>/dev/null || true
  fi
  rm -rf /Applications/Tile.app
  ditto "$APP" /Applications/Tile.app
  open /Applications/Tile.app
  echo "✓ /Applications/Tile.app gestartet"
fi
