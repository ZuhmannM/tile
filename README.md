# Tile

A menu bar window manager for macOS: drag windows onto layouts, edges and corners, or use keyboard shortcuts.

*by SZ Software*

## Features

- **Layout bar:** while you drag a window, a handle appears at the top center and opens into layouts (halves, thirds, quarters and more).
- **Edge snapping:** left/right for halves, corners for quarters, top to maximize, bottom for thirds, with a preview.
- **Keyboard shortcuts**, customizable. Defaults include `⌃⌥←`/`⌃⌥→` (halves), then `⌃⌥↑`/`⌃⌥↓` (corners), `⌃⌥↩` (maximize), `⌃⌥⌘←`/`⌃⌥⌘→` (other display).
- **Snap Assist:** after snapping, pick another window for the remaining space. Window previews are optional and need Screen Recording permission.
- **Shared edges:** resize one of two neighboring windows and the other follows.
- **Fixed places** for new windows of chosen apps, **excluded apps**, optional gaps between windows, launch at login.
- English interface, with German on Macs set to German. To pick one yourself: System Settings → General → Language & Region → Applications.

## Requirements

- macOS 14 or later
- A Swift toolchain that includes XCTest, such as Xcode (Swift 5.10 or later)

## Build and install

```sh
./scripts/baue.sh                  # run tests and build build/Tile.app
./scripts/baue.sh --installieren   # also copy to /Applications and launch
./scripts/verpacken.sh             # universal (Apple silicon + Intel) DMG in dist/
```

`baue.sh` signs with the first "Apple Development" certificate in your keychain. Without one it signs ad hoc, and you have to grant Accessibility access again after every build.

For a notarized DMG you need a "Developer ID Application" certificate and a stored `notarytool` profile:

```sh
TILE_NOTAR_PROFIL=<profile> ./scripts/verpacken.sh
```

## Permissions

Tile needs **Accessibility** access to move and resize other apps' windows. The setup window takes you there: turn on Tile in System Settings → Privacy & Security → Accessibility.

### The warnings on macOS 27.3 and later

macOS 27.3 calls this list **System & App Protection Override** and shows strong warnings when you turn Tile on:

1. “Choose Apps for ‘Tile’ to Control”: click **Override System Protections**. With **Apps** you would have to pick every app Tile may move.
2. “Your Mac will not be able to protect your data from ‘Tile’”: click **OK** on each item (scroll down to see them all), then **Allow System & App Protection Override**.

These are macOS's own texts for this permission. They describe what the permission makes possible: an app that has it can control other apps as if it were you, including reading, changing and deleting data. What Tile does with it:

- It reads and changes the position and size of windows and brings them to the front.
- It watches mouse clicks and drags, and the Esc key while you drag a window.
- It contains no networking code, so it sends nothing anywhere.

You don't have to take our word for it: the source is all here. You can turn the permission off again at any time in the same list.

## Things to know

- Tile uses **private macOS interfaces** (`_AXUIElementGetWindow`, `CGSCopySpacesForWindows` and related). It is not suitable for the App Store, and a macOS update can break it.
- macOS 15 and later tile windows at the screen edges themselves. While that is on, Tile leaves those edges to macOS. **At the press of a button** ("Turn Off" / "Turn On"), Tile changes the `com.apple.WindowManager` preferences `EnableTilingByEdgeDrag`, `EnableTopTilingByEdgeDrag` and `EnableTilingOptionAccelerator`.

## Contributing

Identifiers and code comments are mostly in German. Interface texts live in `Resources/en.lproj` and `Resources/de.lproj`; a new text needs an entry in both.

## License

[MIT](LICENSE)

---

## Deutsch

Tile ist ein Fenstermanager für die macOS-Menüleiste: Fenster auf Layouts, Ränder und Ecken ziehen oder per Tastenkürzel anordnen, mit Snap Assist, gemeinsamen Fugen und festen Plätzen für Apps.

Voraussetzung ist macOS 14 oder neuer. Bauen und installieren: `./scripts/baue.sh --installieren`. Danach unter Systemeinstellungen → Datenschutz & Sicherheit → Bedienungshilfen den Schalter bei „Tile“ einschalten. Ab macOS 27.3 heißt die Liste „Umgehen von Schutzfunktionen für System und Apps“ und macOS warnt deutlich: „Schutzfunktionen des Systems umgehen“ wählen, jeden Punkt mit „OK“ bestätigen und am Ende erlauben. Die Warnung beschreibt, was die Freigabe technisch ermöglicht. Tile bewegt damit Fenster und enthält keinen Netzwerkcode.

Die Oberfläche ist englisch, auf einem deutsch eingestellten Mac deutsch.

Tile nutzt private macOS-Schnittstellen (kein App Store) und ändert auf Knopfdruck die Kachel-Einstellungen von `com.apple.WindowManager`. Code und Kommentare sind überwiegend auf Deutsch.
