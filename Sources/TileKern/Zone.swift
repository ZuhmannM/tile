import CoreGraphics

// Alle Rechtecke im Kern leben im „Oben-links-Raum“: Ursprung oben links am
// Hauptbildschirm, y wächst nach unten – derselbe Raum wie die Bedienungshilfen-
// Schnittstelle (AXPosition) und CGWindowList. AppKit (unten links, y nach oben)
// wird nur an der Grenze umgerechnet, siehe `Geometrie.spiegeln`.

/// Ein Bereich, in den ein Fenster einrasten kann.
public enum Zone: String, CaseIterable, Codable, Sendable {
    case maximieren
    case linkeHaelfte, rechteHaelfte, obereHaelfte, untereHaelfte
    case obenLinks, obenRechts, untenLinks, untenRechts
    case linkesDrittel, mittleresDrittel, rechtesDrittel
    case linkeZweiDrittel, rechteZweiDrittel
}

/// Eine Pfeiltaste (⌃⌥ + Pfeil), siehe `Pfeilsteuerung`.
public enum Pfeil: Hashable, Sendable {
    case links, rechts, hoch, runter
}

/// Was ein Tastenkürzel oder Menüpunkt auslöst.
public enum Fensteraktion: Hashable, Sendable {
    /// Ein Schritt wie unter Windows – das Ziel hängt davon ab, wo das Fenster steht.
    case pfeil(Pfeil)
    /// Genau diese Zone, egal wo das Fenster steht (Menü, Buchstaben-Kürzel).
    case einrasten(Zone)
    case zentrieren
    case wiederherstellen
    case naechsterBildschirm
    case vorherigerBildschirm
}

/// Ein Bildschirmrand.
public enum Rand: Hashable, Sendable {
    case links, rechts, oben, unten
}

public enum Richtung: Sendable {
    case links, rechts
}
