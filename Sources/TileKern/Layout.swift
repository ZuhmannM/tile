import CoreGraphics

/// Rechnet eine Zone in ein Fensterrechteck um.
///
/// Randlos heißt hier: Die Teilrechtecke einer Aufteilung decken den sichtbaren
/// Bereich lückenlos ab, ohne Überlappung und ohne Ein-Punkt-Spalt. Deshalb wird
/// nicht `breite / 2` gerechnet, sondern an ganzzahligen Schnittkanten geteilt –
/// links endet genau dort, wo rechts beginnt.
public enum Layout {

    /// Das Zielrechteck einer Zone innerhalb von `sichtbar` (Bildschirm ohne
    /// Menüleiste und Dock). `abstand` > 0 lässt rundum gleich breite Fugen.
    public static func rechteck(fuer zone: Zone, in sichtbar: CGRect, abstand: CGFloat = 0) -> CGRect {
        let x0 = sichtbar.minX, x1 = sichtbar.maxX
        let y0 = sichtbar.minY, y1 = sichtbar.maxY
        let mitteX = x0 + (sichtbar.width / 2).rounded(.down)
        let mitteY = y0 + (sichtbar.height / 2).rounded(.down)
        let drittel1 = x0 + (sichtbar.width / 3).rounded()
        let drittel2 = x0 + (sichtbar.width * 2 / 3).rounded()

        let roh: CGRect
        switch zone {
        case .maximieren:        roh = spanne(x0, x1, y0, y1)
        case .linkeHaelfte:      roh = spanne(x0, mitteX, y0, y1)
        case .rechteHaelfte:     roh = spanne(mitteX, x1, y0, y1)
        case .obereHaelfte:      roh = spanne(x0, x1, y0, mitteY)
        case .untereHaelfte:     roh = spanne(x0, x1, mitteY, y1)
        case .obenLinks:         roh = spanne(x0, mitteX, y0, mitteY)
        case .obenRechts:        roh = spanne(mitteX, x1, y0, mitteY)
        case .untenLinks:        roh = spanne(x0, mitteX, mitteY, y1)
        case .untenRechts:       roh = spanne(mitteX, x1, mitteY, y1)
        case .linkesDrittel:     roh = spanne(x0, drittel1, y0, y1)
        case .mittleresDrittel:  roh = spanne(drittel1, drittel2, y0, y1)
        case .rechtesDrittel:    roh = spanne(drittel2, x1, y0, y1)
        case .linkeZweiDrittel:  roh = spanne(x0, drittel2, y0, y1)
        case .rechteZweiDrittel: roh = spanne(drittel1, x1, y0, y1)
        }
        return abstand > 0 ? mitFugen(roh, in: sichtbar, abstand: abstand) : roh
    }

    /// Welche Zone dieses Rechteck schon belegt – für „Ist das Fenster eingerastet?“
    /// und „Ist die andere Hälfte schon voll?“. `toleranz` fängt Apps ab, die in
    /// Zeichenschritten skalieren (Terminal) oder um einen Punkt runden.
    public static func zone(passendZu rechteck: CGRect, in sichtbar: CGRect, abstand: CGFloat = 0,
                            toleranz: CGFloat = 3) -> Zone? {
        Zone.allCases.first { z in
            Geometrie.ungefaehrGleich(Layout.rechteck(fuer: z, in: sichtbar, abstand: abstand), rechteck, toleranz: toleranz)
        }
    }

    private static func spanne(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGRect {
        CGRect(x: a, y: c, width: b - a, height: d - c)
    }

    /// Außenkanten rücken um den vollen Abstand ein, Innenkanten um die Hälfte –
    /// so sind zwei benachbarte Fenster genau `abstand` voneinander entfernt.
    private static func mitFugen(_ r: CGRect, in sichtbar: CGRect, abstand: CGFloat) -> CGRect {
        let halb = abstand / 2
        let links = abs(r.minX - sichtbar.minX) < 0.5 ? abstand : halb
        let rechts = abs(r.maxX - sichtbar.maxX) < 0.5 ? abstand : halb
        let oben = abs(r.minY - sichtbar.minY) < 0.5 ? abstand : halb
        let unten = abs(r.maxY - sichtbar.maxY) < 0.5 ? abstand : halb
        return CGRect(x: (r.minX + links).rounded(), y: (r.minY + oben).rounded(),
                      width: (r.width - links - rechts).rounded(), height: (r.height - oben - unten).rounded())
    }
}
