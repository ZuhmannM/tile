#!/bin/bash
# Verpackt Tile als DMG für andere Macs (Apple-Chip und Intel, ab macOS 14).
#
#   ./scripts/verpacken.sh            → dist/Tile-<Version>.dmg
#
# Ohne „Developer ID“-Zertifikat ist die App nicht notarisiert: Der Empfänger
# muss sie beim ersten Start einmal unter Systemeinstellungen → Datenschutz &
# Sicherheit → „Trotzdem öffnen“ freigeben (steht in der Anleitung im DMG).
#
# Mit „Developer ID Application“-Zertifikat im Schlüsselbund und einmal
# `xcrun notarytool store-credentials tile-notar` öffnet sie sich ohne Umweg:
#   TILE_NOTAR_PROFIL=tile-notar ./scripts/verpacken.sh
set -euo pipefail
cd "$(dirname "$0")/.."

ID="de.szsoftware.tile"
NOTAR_PROFIL="${TILE_NOTAR_PROFIL:-}"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
DIST="dist"
APP="$DIST/Tile.app"
STAGE="$DIST/dmg"
DMG="$DIST/Tile-$VERSION.dmg"

echo "▸ Zusicherungen"
swift test

echo "▸ Universal bauen (Apple-Chip + Intel)"
swift build -c release --arch arm64 --arch x86_64 --product Tile
BIN="$(swift build -c release --arch arm64 --arch x86_64 --product Tile --show-bin-path)/Tile"
lipo -info "$BIN"

[ -f Resources/AppIcon.icns ] || swift scripts/symbol.swift Resources/AppIcon.icns

echo "▸ Bündel"
rm -rf "$DIST"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Tile"
# Debug-Symbole raus, sonst stehen Pfade des Baurechners im Programm.
strip -S "$APP/Contents/MacOS/Tile"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Resources/de.lproj "$APP/Contents/Resources/de.lproj"
cp -R Resources/en.lproj "$APP/Contents/Resources/en.lproj"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(date +%Y%m%d%H%M)" "$APP/Contents/Info.plist"

DEVID=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 "Developer ID Application" | sed -E 's/.*"(.*)"/\1/' || true)
ENTW=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 "Apple Development" | sed -E 's/.*"(.*)"/\1/' || true)
if [ -n "$DEVID" ]; then
  IDENTITAET="$DEVID"; ZEIT="--timestamp"
else
  IDENTITAET="${ENTW:--}"; ZEIT="--timestamp=none"
fi
echo "▸ Signieren mit: $IDENTITAET (Hardened Runtime)"
codesign --force --options runtime $ZEIT --sign "$IDENTITAET" --identifier "$ID" "$APP"
codesign --verify --strict --verbose=1 "$APP"

echo "▸ DMG"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
# Anleitung: Schritt „Trotzdem öffnen“ nur, wenn nicht notarisiert wird; danach durchnummerieren.
python3 - "$STAGE" "${NOTAR_PROFIL:+notarisiert}" <<'PY'
import re, sys
ordner, notarisiert = sys.argv[1], sys.argv[2] == "notarisiert"
for quelle, ziel in [("ReadMe.txt", "How to Install.txt"), ("Anleitung.txt", "Anleitung (Deutsch).txt")]:
    s = open(f"Resources/{quelle}", encoding="utf-8").read()
    if notarisiert:
        s = re.sub(r"\[\[NUR-OHNE-NOTARISIERUNG\]\]\n.*?\[\[ENDE\]\]\n", "", s, flags=re.S)
        n = iter(range(1, 20))
        s = re.sub(r"^(\d+)\. ", lambda m: f"{next(n)}. ", s, flags=re.M)
    else:
        s = s.replace("[[NUR-OHNE-NOTARISIERUNG]]\n", "").replace("[[ENDE]]\n", "")
    open(f"{ordner}/{ziel}", "w", encoding="utf-8").write(s)
PY
hdiutil create -volname "Tile" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"

if [ -n "$NOTAR_PROFIL" ]; then
  if [ -z "$DEVID" ]; then
    echo "✗ Notarisieren braucht ein „Developer ID Application“-Zertifikat." >&2
    exit 1
  fi
  echo "▸ Notarisieren"
  codesign --force --timestamp --sign "$DEVID" "$DMG"
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTAR_PROFIL" --wait
  xcrun stapler staple "$DMG"
fi

echo "✓ $DMG ($(du -h "$DMG" | cut -f1))"
