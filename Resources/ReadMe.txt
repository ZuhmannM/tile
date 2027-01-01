How to Install Tile
===================

Tile arranges windows with the mouse and with keyboard shortcuts, much like on
Windows: halves, corners, maximized, full screen. It needs macOS 14 (Sonoma) or
later and runs on Apple silicon and Intel.


1. Install
   Drag “Tile” onto the “Applications” folder in this window.


[[NUR-OHNE-NOTARISIERUNG]]
2. First launch
   Open Tile from the Applications folder. The first time, macOS says it could not
   verify the app, because it does not come from the App Store. To open it anyway
   (only needed once):
     – System Settings → Privacy & Security
     – scroll all the way down to the message that Tile was blocked
     – click “Open Anyway” and confirm with your password or Touch ID
   (On macOS 14 you can also right-click Tile → Open → Open.)


[[ENDE]]
3. Set up – a window guides you through it
   – “Allow Access…” → turn on “Tile” in the “Accessibility” list. This lets Tile
     move windows.
     On macOS 27.3 and later the list is called “System & App Protection Override”, and macOS
     warns you strongly. Click “Override System Protections”, then “OK” on each
     item (scroll down), then “Allow System & App Protection Override”.
     The warning describes what this permission makes possible for any app,
     including changing and deleting data. Tile uses it to move and resize
     windows. It has no networking code and sends nothing anywhere.
   – Leave “Launch at Login” on.
   Tile then sits in the menu bar (the icon with two windows).


4. How it works     (⌃ = control,  ⌥ = option,  ⌘ = command)

   ⌃⌥→  /  ⌃⌥←        right / left half
   then ⌃⌥↑ / ⌃⌥↓      top / bottom corner
                        (⌃⌥→ or ⌃⌥← goes from the corner back to the half)
   ⌃⌥↑                 one step larger: corner → maximized → full screen
   ⌃⌥↓                 one step back – from a bottom corner: to the Dock (like ⌘M)
   ⌃⌥↩                 normal ↔ maximized
   ⌃⌥⌘→  /  ⌃⌥⌘←      to the other display – in full screen, too:
                        the whole full-screen Space moves along

   Two windows side by side: drag the line between them, and the other window
   follows without a gap.

   Layout bar: while you drag a window, a small handle appears at the top center.
   Drag the window there or hold still briefly and it opens into layouts (halves,
   thirds, quarters and more). Release on a tile – done.

   Edges: drag a window left or right = half, into a corner = quarter, to the
   top = maximized, to the bottom = third.

   macOS 15 and later tile windows at the edges themselves by default. While that is
   on, Tile leaves the sides and corners, or the top edge, to macOS; the thirds at
   the bottom always stay with Tile. To let Tile handle everything: Settings →
   General → “macOS is still tiling at the edges” → “Turn Off”. The layout bar works
   either way.

   Fixed places: if an app should always open in the same spot (for example Notes
   at the top left), assign it a place under Settings → Apps. Tile then moves new
   windows of that app there; windows that are already open stay where they are.

   Screen Recording: Tile only asks for this if you turn on “Window previews instead
   of app icons” in Settings (small window images in Snap Assist). It is off by
   default, and then Tile never asks.

   All shortcuts and options: Tile icon in the menu bar → Settings…
   If another app (such as Magnet or Rectangle) already uses the same shortcuts, you
   will see that there under “Shortcuts”.


5. Uninstall
   Tile icon in the menu bar → “Quit Tile”, then drag Tile from the Applications
   folder to the Trash.
