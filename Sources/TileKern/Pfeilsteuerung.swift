/// Pfeiltasten wie unter Windows (Win + Pfeil): Jeder Druck ist genau ein
/// Schritt, abhängig nur davon, wo das Fenster gerade steht – nie vom Zufall,
/// nie von anderen Fenstern.
///
///     ⌃⌥→  rechte Hälfte          danach ⌃⌥↑  Ecke oben rechts, nochmal ⌃⌥↑  voll
///                                 danach ⌃⌥↓  Ecke unten rechts
///     ⌃⌥↑  frei → voll            ⌃⌥↓  voll → genau dorthin, wo es vorher war
///     ⌃⌥↑  voll → Vollbild (wie der grüne Knopf)   ⌃⌥↓  Vollbild → wieder voll
///     ⌃⌥↓  Ecke unten oder freies Fenster → ins Dock (wie ⌘M)
///
/// ↑ macht das Fenster also immer eine Stufe größer – Ecke, voll, Vollbild –
/// und ↓ nimmt den letzten Schritt zurück. Das geht aus jeder Lage.
/// Ein Pfeil zur anderen Seite behält die Zeile (oben rechts + ⌃⌥← = oben
/// links). Ein Pfeil zur eigenen Seite holt aus der Ecke (oder einem Drittel)
/// zurück auf die ganze Hälfte (oben links + ⌃⌥← = linke Hälfte).
/// Weiter als die ganze Hälfte geht es nicht – auf den anderen Bildschirm geht es
/// nur mit ⌃⌥⌘← / ⌃⌥⌘→, damit ein zweiter Druck nie überrascht.
public enum Pfeilsteuerung {

    public enum Schritt: Equatable, Sendable {
        case zone(Zone)
        /// Zurück auf die Größe von vor dem Einrasten.
        case wiederherstellen
        /// macOS-Vollbild an – wie ein Klick auf den grünen Knopf.
        case vollbild
        /// macOS-Vollbild aus – macOS stellt das Fenster auf „voll“ zurück.
        case vollbildVerlassen
        /// Ins Dock legen – wie ⌘M. Die unterste Stufe.
        case minimieren
        /// Schon am Ziel – nichts tun.
        case nichts
    }

    /// `jetzt` ist die Zone, in der das Fenster gerade steht, `nil` = frei.
    /// `vorVoll` ist die Zone, aus der ein maximiertes Fenster kam (`nil` = es
    /// war frei) – dorthin führt ⌃⌥↓ zurück.
    /// `imVollbild`: Das Fenster ist im macOS-Vollbild (grüner Knopf).
    public static func schritt(von jetzt: Zone?, pfeil: Pfeil, vorVoll: Zone? = nil, imVollbild: Bool = false) -> Schritt {
        if imVollbild {
            return pfeil == .runter ? .vollbildVerlassen : .nichts
        }
        guard let jetzt else {
            switch pfeil {
            case .links: return .zone(.linkeHaelfte)
            case .rechts: return .zone(.rechteHaelfte)
            case .hoch: return .zone(.maximieren)
            case .runter: return .minimieren   // wie unter Windows: frei + ↓ = ins Dock
            }
        }
        if jetzt == .maximieren {
            switch pfeil {
            case .links: return .zone(.linkeHaelfte)
            case .rechts: return .zone(.rechteHaelfte)
            case .hoch: return .vollbild   // eine Stufe über „voll“: der grüne Knopf
            case .runter:
                if let z = vorVoll, z != .maximieren { return .zone(z) }
                return .wiederherstellen
            }
        }
        let (spalte, zeile) = lage(jetzt)
        switch pfeil {
        case .links:
            if spalte == .links { return jetzt == .linkeHaelfte ? .nichts : .zone(.linkeHaelfte) }
            return .zone(zone(.links, zeile))
        case .rechts:
            if spalte == .rechts { return jetzt == .rechteHaelfte ? .nichts : .zone(.rechteHaelfte) }
            return .zone(zone(.rechts, zeile))
        case .hoch:
            switch zeile {
            case .unten: return .zone(zone(spalte, .voll))
            case .voll: return spalte == .mitte ? .zone(.maximieren) : .zone(zone(spalte, .oben))
            case .oben: return .zone(.maximieren)   // oben angekommen: nächste Stufe ist voll
            }
        case .runter:
            switch zeile {
            case .oben: return .zone(zone(spalte, .voll))
            case .voll: return spalte == .mitte ? .wiederherstellen : .zone(zone(spalte, .unten))
            case .unten: return .minimieren   // unten angekommen: nächste Stufe ist das Dock
            }
        }
    }

    private static func lage(_ z: Zone) -> (Raster.Spalte, Raster.Zeile) {
        let l = Raster.lage(z)
        return (l.spalte, l.zeile)
    }

    private static func zone(_ s: Raster.Spalte, _ z: Raster.Zeile) -> Zone { Raster.zone(s, z) }
}
