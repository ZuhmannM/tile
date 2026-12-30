import CoreGraphics

/// Snap Assist: Nach dem Einrasten bietet Tile für den frei gebliebenen
/// Bereich die übrigen Fenster an – wie unter Windows.
public enum Assist {

    /// Die Bereiche, die nach dem Einrasten in `zone` noch frei sind, in der
    /// Reihenfolge, in der sie angeboten werden. Viertel laufen im Uhrzeigersinn.
    public static func folgeZonen(nach zone: Zone) -> [Zone] {
        switch zone {
        case .maximieren:        return []
        case .linkeHaelfte:      return [.rechteHaelfte]
        case .rechteHaelfte:     return [.linkeHaelfte]
        case .obereHaelfte:      return [.untereHaelfte]
        case .untereHaelfte:     return [.obereHaelfte]
        case .obenLinks:         return [.obenRechts, .untenRechts, .untenLinks]
        case .obenRechts:        return [.untenRechts, .untenLinks, .obenLinks]
        case .untenRechts:       return [.untenLinks, .obenLinks, .obenRechts]
        case .untenLinks:        return [.obenLinks, .obenRechts, .untenRechts]
        case .linkesDrittel:     return [.rechteZweiDrittel]
        case .rechtesDrittel:    return [.linkeZweiDrittel]
        case .mittleresDrittel:  return [.linkesDrittel, .rechtesDrittel]
        case .linkeZweiDrittel:  return [.rechtesDrittel]
        case .rechteZweiDrittel: return [.linkesDrittel]
        }
    }

    /// Folgezonen ohne die, die schon ein anderes Fenster ausfüllt – wer eine
    /// Seite neu belegt, während die andere schon steht, wird nicht gefragt.
    public static func freieFolgeZonen(nach zone: Zone, in sichtbar: CGRect, abstand: CGFloat,
                                       belegteRahmen: [CGRect]) -> [Zone] {
        folgeZonen(nach: zone).filter { z in
            let ziel = Layout.rechteck(fuer: z, in: sichtbar, abstand: abstand)
            return !belegteRahmen.contains { Geometrie.ungefaehrGleich($0, ziel, toleranz: 4) }
        }
    }

    /// Nach dem Ablegen auf der Vorauswahl-Leiste: welche der übrigen Zonen noch
    /// frei sind. Belegt ist eine Zone, die andere Fenster ausfüllen – genau, oder
    /// weil sie größer sind (Mindestgröße, ganze Hälfte über zwei Vierteln) oder sie
    /// sich teilen. Was halb unter `ablage` oder anderen verschwindet, zählt nicht:
    /// Das maximierte Fenster dahinter belegt nichts.
    /// `fenster`: die übrigen sichtbaren, vorderstes zuerst.
    public static func freieZonen(_ zonen: [Zone], neben ablage: CGRect, in sichtbar: CGRect, abstand: CGFloat,
                                  fenster: [CGRect]) -> [Zone] {
        let zuSehen = fenster.indices.map { Trennlinie.sichtbarerAnteil(fenster[$0], verdecktVon: [ablage] + fenster[..<$0]) }
        return zonen.filter { z in
            let ziel = Layout.rechteck(fuer: z, in: sichtbar, abstand: abstand)
            let fuellend = fenster.indices.filter {
                zuSehen[$0] >= 0.8 || (zuSehen[$0] >= 0.5 && Geometrie.ungefaehrGleich(fenster[$0], ziel, toleranz: 4))
            }.map { fenster[$0] }
            return Trennlinie.sichtbarerAnteil(ziel, verdecktVon: fuellend) > 0.05
        }
    }
}

/// Rasteraufteilung für die Vorschlagskarten im Snap Assist.
public enum AssistRaster {

    public struct Aufteilung: Equatable, Sendable {
        public let spalten: Int
        public let zeilen: Int
        public let karte: CGSize
        /// Passt nicht alles hinein, wird gerollt.
        public let mussRollen: Bool
    }

    /// Wählt die Spaltenzahl, bei der die Karten (Seitenverhältnis ~ 16:11) am
    /// größten werden, ohne `maxBreite` zu überschreiten.
    public static func aufteilung(anzahl: Int, flaeche: CGSize, abstand: CGFloat = 16,
                                  minBreite: CGFloat = 150, maxBreite: CGFloat = 320,
                                  seitenverhaeltnis: CGFloat = 11.0 / 16.0) -> Aufteilung {
        let n = max(anzahl, 1)
        var beste = Aufteilung(spalten: 1, zeilen: n, karte: CGSize(width: minBreite, height: minBreite * seitenverhaeltnis), mussRollen: true)
        var besteBreite: CGFloat = -1
        for spalten in 1...n {
            let zeilen = Int((Double(n) / Double(spalten)).rounded(.up))
            let breiteNachBreite = (flaeche.width - abstand * CGFloat(spalten - 1)) / CGFloat(spalten)
            let breiteNachHoehe = ((flaeche.height - abstand * CGFloat(zeilen - 1)) / CGFloat(zeilen)) / seitenverhaeltnis
            let breite = min(breiteNachBreite, breiteNachHoehe, maxBreite)
            if breite >= minBreite && breite > besteBreite {
                besteBreite = breite
                beste = Aufteilung(spalten: spalten, zeilen: zeilen,
                                   karte: CGSize(width: breite.rounded(.down), height: (breite * seitenverhaeltnis).rounded(.down)),
                                   mussRollen: false)
            }
        }
        if besteBreite < 0 {
            // Zu viele Fenster: so viele Spalten wie in Mindestbreite passen, dann rollen.
            let spalten = max(1, Int(((flaeche.width + abstand) / (minBreite + abstand)).rounded(.down)))
            let breite = min(maxBreite, (flaeche.width - abstand * CGFloat(spalten - 1)) / CGFloat(spalten))
            beste = Aufteilung(spalten: spalten, zeilen: Int((Double(n) / Double(spalten)).rounded(.up)),
                               karte: CGSize(width: breite.rounded(.down), height: (breite * seitenverhaeltnis).rounded(.down)),
                               mussRollen: true)
        }
        return beste
    }
}
