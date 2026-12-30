import CoreGraphics
import Foundation

/// Die Vorauswahl-Leiste: Wer ein Fenster zieht, sieht oben am Bildschirm einen
/// kleinen Griff. Darüber (oder beim Stillhalten) klappt er zu einer Leiste mit
/// fertigen Aufteilungen auf – wie die Snap-Leiste in Windows 11. Losgelassen
/// auf einer Kachel, rastet das Fenster in deren Zone ein.
///
/// Hier steht nur, wo was liegt. Wann die Leiste auf- und zugeht, regelt
/// `Leistenablauf`. Alle Rechtecke im Oben-links-Raum, auf ganzen Punkten.
public struct Leiste: Equatable, Sendable {

    /// Ein Feld in einer Aufteilung, entspricht genau einer Zone.
    public struct Kachel: Equatable, Sendable {
        public let zone: Zone
        public let rahmen: CGRect
    }

    /// Eine Aufteilung als Mini-Bildschirm; die Kacheln reichen bis an seinen Rand.
    public struct Gruppe: Equatable, Sendable {
        public let rahmen: CGRect
        public let kacheln: [Kachel]
    }

    public struct Treffer: Hashable, Sendable {
        /// Index in `gruppen`
        public let gruppe: Int
        /// Index in `gruppen[gruppe].kacheln`
        public let kachel: Int
        public let zone: Zone
    }

    /// Die aufgeklappte Leiste, oben mittig in der Arbeitsfläche. `.null`, wenn
    /// die Fläche für eine Leiste zu klein ist – dann ist `gruppen` leer.
    public let rahmen: CGRect
    /// Der zugeklappte Griff; liegt oben mittig innerhalb von `rahmen`.
    public let griff: CGRect
    public let gruppen: [Gruppe]

    /// Abstand der Leiste zur Oberkante der Arbeitsfläche. Größer als der
    /// Fangstreifen der `Randerkennung`: Ganz oben sitzen Maximieren und Mission Control.
    public static let abstandOben: CGFloat = 12
    /// So weit darf der Zeiger die offene Leiste verlassen, bevor sie zugeht.
    public static let halterand: CGFloat = 24

    private static let gruppenGroesse = CGSize(width: 96, height: 60)
    private static let griffGroesse = CGSize(width: 88, height: 12)
    private static let innenrand: CGFloat = 12
    private static let gruppenabstand: CGFloat = 12
    /// Darunter wären die Kacheln nicht mehr zu treffen.
    private static let kleinsterMassstab: CGFloat = 0.3

    /// Die angebotenen Aufteilungen. Jede deckt den Bildschirm genau ab.
    static func aufteilungen(hochformat: Bool) -> [[Zone]] {
        let viertel: [Zone] = [.obenLinks, .obenRechts, .untenRechts, .untenLinks]
        if hochformat {
            return [
                [.obereHaelfte, .untereHaelfte],
                viertel,
                [.obereHaelfte, .untenLinks, .untenRechts],
                [.maximieren],
            ]
        }
        return [
            [.linkeHaelfte, .rechteHaelfte],
            [.linkeZweiDrittel, .rechtesDrittel],
            [.linkesDrittel, .rechteZweiDrittel],
            [.linkesDrittel, .mittleresDrittel, .rechtesDrittel],
            [.linkeHaelfte, .obenRechts, .untenRechts],
            viertel,
        ]
    }

    /// `arbeitsflaeche` ist der Bildschirm ohne Menüleiste und Dock.
    public init(arbeitsflaeche f: CGRect) {
        let hochformat = f.height > f.width
        let zonen = Self.aufteilungen(hochformat: hochformat)
        let anzahl = CGFloat(zonen.count)
        // Im Hochformat stehen auch die Mini-Bildschirme hochkant.
        let voll = hochformat
            ? CGSize(width: Self.gruppenGroesse.height, height: Self.gruppenGroesse.width)
            : Self.gruppenGroesse
        let volleBreite = anzahl * voll.width + (anzahl - 1) * Self.gruppenabstand + 2 * Self.innenrand
        let volleHoehe = voll.height + 2 * Self.innenrand
        let massstab = min(1, (f.width - 2 * Self.abstandOben) / volleBreite,
                           (f.height - 2 * Self.abstandOben) / volleHoehe)
        guard massstab >= Self.kleinsterMassstab else {
            rahmen = .null
            griff = .null
            gruppen = []
            return
        }

        // Abgerundet, damit die verkleinerte Leiste sicher hineinpasst.
        let gruppe = CGSize(width: (voll.width * massstab).rounded(.down), height: (voll.height * massstab).rounded(.down))
        let innen = (Self.innenrand * massstab).rounded(.down)
        let zwischen = (Self.gruppenabstand * massstab).rounded(.down)
        // Gerade Zahl: Layout teilt die Fuge auf beide Nachbarn auf.
        let fuge: CGFloat = massstab < 0.75 ? 2 : 4

        let breite = anzahl * gruppe.width + (anzahl - 1) * zwischen + 2 * innen
        let leiste = CGRect(x: (f.midX - breite / 2).rounded(), y: f.minY.rounded(.up) + Self.abstandOben,
                            width: breite, height: gruppe.height + 2 * innen)
        rahmen = leiste
        let griffBreite = min(Self.griffGroesse.width, breite)
        griff = CGRect(x: (leiste.midX - griffBreite / 2).rounded(.down), y: leiste.minY,
                       width: griffBreite, height: Self.griffGroesse.height)
        gruppen = zonen.enumerated().map { i, zonen in
            let r = CGRect(x: leiste.minX + innen + CGFloat(i) * (gruppe.width + zwischen), y: leiste.minY + innen,
                           width: gruppe.width, height: gruppe.height)
            // Um die Außenfuge vergrößert, damit nur zwischen den Kacheln Lücken bleiben.
            let schirm = r.insetBy(dx: -fuge, dy: -fuge)
            return Gruppe(rahmen: r, kacheln: zonen.map {
                Kachel(zone: $0, rahmen: Layout.rechteck(fuer: $0, in: schirm, abstand: fuge))
            })
        }
    }

    // MARK: Bereiche für den Ablauf

    /// Solange der Zeiger hier ist, bleibt die offene Leiste offen.
    public var haltezone: CGRect { rahmen.insetBy(dx: -Self.halterand, dy: -Self.halterand) }

    /// Kommt der Zeiger hierher, klappt der Griff auf. Beginnt erst an der
    /// Unterkante des Randstreifens und liegt immer in der Haltezone – sonst ginge
    /// die Leiste gleich wieder zu und wieder auf.
    public var annaeherungszone: CGRect {
        guard !gruppen.isEmpty else { return .null }
        let oben = rahmen.minY - Self.abstandOben / 2
        return CGRect(x: griff.minX - 80, y: oben, width: griff.width + 160, height: griff.maxY + 40 - oben)
            .intersection(haltezone)
    }

    // MARK: Treffer

    /// Die Kachel unter dem Zeiger. In den Lücken einer Gruppe zählt die nächste
    /// Kachel, damit die Auswahl beim Hinüberfahren nicht flackert.
    public func treffer(bei p: CGPoint) -> Treffer? {
        guard let g = gruppen.firstIndex(where: { $0.rahmen.contains(p) }) else { return nil }
        let kacheln = gruppen[g].kacheln
        guard let k = kacheln.indices.min(by: {
            Self.abstand(p, kacheln[$0].rahmen) < Self.abstand(p, kacheln[$1].rahmen)
        }) else { return nil }
        return Treffer(gruppe: g, kachel: k, zone: kacheln[k].zone)
    }

    /// Was in der gewählten Aufteilung noch frei ist, in der Reihenfolge für Snap
    /// Assist: wie `Assist.folgeZonen`, wenn es dieselben Zonen sind, sonst reihum
    /// ab der gewählten Kachel.
    public func restzonen(nach t: Treffer) -> [Zone] {
        guard gruppen.indices.contains(t.gruppe), gruppen[t.gruppe].kacheln.indices.contains(t.kachel) else { return [] }
        let zonen = gruppen[t.gruppe].kacheln.map(\.zone)
        let rest = Array(zonen[(t.kachel + 1)...] + zonen[..<t.kachel])
        let folge = Assist.folgeZonen(nach: zonen[t.kachel])
        return Set(folge) == Set(rest) ? folge : rest
    }

    /// Abstand eines Punkts zu einem Rechteck, 0 wenn er darin liegt.
    static func abstand(_ p: CGPoint, _ r: CGRect) -> CGFloat {
        hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY))
    }
}

/// Wann die Leiste erscheint, aufklappt und wieder zugeht.
///
///     verborgen ──beginnen──▶ griff ◀──────▶ offen ──beenden──▶ verborgen
///
/// Welche Kachel gilt, sagt `treffer` – mit Schutz gegen Versehen.
///
/// Reiner Wert ohne Uhr: Die Zeit kommt vom Aufrufer (monoton, in Sekunden, z. B.
/// `ProcessInfo.systemUptime`). Weil beim Stillhalten keine Mausereignisse
/// kommen, muss er spätestens zu `naechstePruefung` erneut `bewegen` aufrufen –
/// mit der aktuellen Zeigerposition, auch wenn sie sich nicht geändert hat.
public struct Leistenablauf: Sendable {

    public enum Zustand: Equatable, Sendable {
        case verborgen, griff, offen
    }

    /// So lange muss der Zeiger in der Annäherungszone sein.
    public static let annaeherungsdauer: TimeInterval = 0.15
    /// So lange muss er stillstehen …
    public static let stillhaltedauer: TimeInterval = 0.5
    /// … und so weit darf er dabei zittern.
    public static let stillhaltetoleranz: CGFloat = 4
    /// So lange bleibt die Leiste offen, nachdem der Zeiger sie verlassen hat.
    public static let schliessdauer: TimeInterval = 0.25
    /// Durch Stillhalten geöffnet, Zeiger noch weit weg: Zeit zum Hinfahren. Jedes
    /// Näherkommen startet sie neu.
    public static let gnadenfrist: TimeInterval = 1.5
    /// Nach dem Zugehen öffnet Stillhalten erst wieder, wenn der Zeiger so weit
    /// weg war – sonst ginge die Leiste über einem ruhenden Zeiger ewig auf und zu.
    public static let wiederbereitAb: CGFloat = 40
    /// So lange muss die Leiste offen sein, bevor eine Kachel gilt – sonst rastet
    /// ein, wer gerade loslässt, während sie unter dem Zeiger aufklappt.
    public static let trefferAb: TimeInterval = 0.15
    /// Durch Stillhalten geöffnet: So weit muss sich der Zeiger danach bewegen,
    /// bevor eine Kachel gilt. Wer nur innehält, hat keine ausgesucht.
    public static let trefferweg: CGFloat = 6

    public private(set) var zustand: Zustand = .verborgen
    /// Die Kachel, auf der das Fenster beim Loslassen einrastet.
    public private(set) var treffer: Leiste.Treffer?

    /// Leistenrahmen, für den die Messungen gelten; ein anderer heißt: anderer Bildschirm.
    private var leistenrahmen: CGRect = .null
    /// War der Zeiger seit Ziehbeginn schon einmal abseits des Griffs? Wer ein
    /// maximiertes Fenster mittig an der Titelleiste greift, steht sofort in der
    /// Annäherungszone – das ist noch kein Hinfahren.
    private var warAbseits = false
    // Im Zustand griff:
    private var naheSeit: TimeInterval?
    private var ruhepunkt: CGPoint = .zero
    private var ruhtSeit: TimeInterval?
    private var gesperrtUm: CGPoint?
    // Im Zustand offen:
    private var draussenSeit: TimeInterval?
    /// Letzter Fortschritt auf dem Weg zur Leiste; nil, sobald der Zeiger da war.
    private var anfahrt: (seit: TimeInterval, abstand: CGFloat)?
    private var offenSeit: TimeInterval = 0
    /// Hier lag der Zeiger, als Stillhalten die Leiste öffnete; nil, sobald er sich bewegt hat.
    private var geoeffnetUm: CGPoint?
    /// Der Zeiger liegt schon auf einer Kachel, sie gilt aber erst dann.
    private var trefferfrist: TimeInterval?

    public init() {}

    /// Ein Fenster wird gezogen: Griff zeigen.
    public mutating func beginnen(zeiger p: CGPoint, leiste: Leiste, zeit: TimeInterval) {
        self = Leistenablauf()
        zustand = .griff
        leistenrahmen = leiste.rahmen
        bewegen(zeiger: p, leiste: leiste, zeit: zeit)
    }

    /// Bei jeder Mausbewegung und spätestens zu `naechstePruefung`. `leiste` ist die
    /// des Bildschirms unter dem Zeiger; wechselt sie, beginnt dort alles beim Griff.
    /// `anRandzone`: Der Zeiger löst gerade eine Zone am Bildschirmrand aus – dort
    /// klappt nichts auf, denn wer am Rand hält, will diese Zone.
    @discardableResult
    public mutating func bewegen(zeiger p: CGPoint, leiste: Leiste, zeit: TimeInterval,
                                 anRandzone: Bool = false) -> Zustand {
        guard zustand != .verborgen else { return zustand }
        if leiste.rahmen != leistenrahmen {
            self = Leistenablauf()
            zustand = .griff
            leistenrahmen = leiste.rahmen
            warAbseits = true
        }
        guard !leiste.gruppen.isEmpty else { return zustand }
        if !warAbseits { warAbseits = Self.abseits(p, leiste) }
        if zustand == .offen {
            pruefeSchliessen(p, leiste, zeit)
        } else {
            pruefeOeffnen(p, leiste, zeit, anRandzone: anRandzone)
        }
        pruefeTreffer(p, leiste, zeit)
        return zustand
    }

    /// Losgelassen oder abgebrochen.
    public mutating func beenden() {
        self = Leistenablauf()
    }

    /// Wann (auf der Uhr des Aufrufers) sich ohne Mausbewegung etwas ändern kann;
    /// nil: nur bei der nächsten Bewegung.
    public var naechstePruefung: TimeInterval? {
        switch zustand {
        case .verborgen: return nil
        case .griff: return [oeffnenNachAnnaeherung, oeffnenNachStillhalten].compactMap { $0 }.min()
        case .offen: return [schliessen, trefferfrist].compactMap { $0 }.min()
        }
    }

    // MARK: Fristen – genau dieselben Werte für Prüfung und `naechstePruefung`

    private var oeffnenNachAnnaeherung: TimeInterval? { naheSeit.map { $0 + Self.annaeherungsdauer } }
    private var oeffnenNachStillhalten: TimeInterval? {
        gesperrtUm == nil ? ruhtSeit.map { $0 + Self.stillhaltedauer } : nil
    }
    private var schliessen: TimeInterval? {
        if let anfahrt { return anfahrt.seit + Self.gnadenfrist }
        return draussenSeit.map { $0 + Self.schliessdauer }
    }

    private static func erreicht(_ frist: TimeInterval?, _ zeit: TimeInterval) -> Bool {
        frist.map { zeit >= $0 } ?? false
    }

    private mutating func pruefeOeffnen(_ p: CGPoint, _ leiste: Leiste, _ zeit: TimeInterval, anRandzone: Bool) {
        if let s = gesperrtUm, hypot(p.x - s.x, p.y - s.y) >= Self.wiederbereitAb { gesperrtUm = nil }
        guard !anRandzone else {
            naheSeit = nil
            ruhtSeit = nil
            return
        }
        naheSeit = warAbseits && leiste.annaeherungszone.contains(p) ? (naheSeit ?? zeit) : nil
        if ruhtSeit == nil || hypot(p.x - ruhepunkt.x, p.y - ruhepunkt.y) > Self.stillhaltetoleranz {
            ruhepunkt = p
            ruhtSeit = zeit
        }
        let hingefahren = Self.erreicht(oeffnenNachAnnaeherung, zeit)
        guard hingefahren || Self.erreicht(oeffnenNachStillhalten, zeit) else { return }
        zustand = .offen
        offenSeit = zeit
        geoeffnetUm = hingefahren ? nil : p
        naheSeit = nil
        ruhtSeit = nil
        draussenSeit = nil
        anfahrt = leiste.haltezone.contains(p) ? nil : (zeit, Leiste.abstand(p, leiste.haltezone))
    }

    /// Abseits des Griffs – darüber zählt nicht: Dort liegt noch die Titelleiste
    /// eines maximierten Fensters, und wenige Punkte Zittern sind kein Weg.
    private static func abseits(_ p: CGPoint, _ leiste: Leiste) -> Bool {
        let z = leiste.annaeherungszone.insetBy(dx: -stillhaltetoleranz, dy: -stillhaltetoleranz)
        return p.x < z.minX || p.x > z.maxX || p.y > z.maxY
    }

    private mutating func pruefeTreffer(_ p: CGPoint, _ leiste: Leiste, _ zeit: TimeInterval) {
        treffer = nil
        trefferfrist = nil
        guard zustand == .offen else { return }
        if let q = geoeffnetUm, hypot(p.x - q.x, p.y - q.y) >= Self.trefferweg { geoeffnetUm = nil }
        guard geoeffnetUm == nil, let t = leiste.treffer(bei: p) else { return }
        let ab = offenSeit + Self.trefferAb
        if zeit >= ab { treffer = t } else { trefferfrist = ab }
    }

    private mutating func pruefeSchliessen(_ p: CGPoint, _ leiste: Leiste, _ zeit: TimeInterval) {
        if leiste.haltezone.contains(p) {
            anfahrt = nil
            draussenSeit = nil
            return
        }
        if let a = anfahrt {
            // Erst ab einem spürbaren Stück, sonst hielte Zittern die Leiste offen.
            let abstand = Leiste.abstand(p, leiste.haltezone)
            if a.abstand - abstand >= Self.stillhaltetoleranz { anfahrt = (zeit, abstand) }
        } else if draussenSeit == nil {
            draussenSeit = zeit
        }
        guard Self.erreicht(schliessen, zeit) else { return }
        zustand = .griff
        anfahrt = nil
        draussenSeit = nil
        gesperrtUm = p
        ruhepunkt = p
        ruhtSeit = zeit
    }
}
