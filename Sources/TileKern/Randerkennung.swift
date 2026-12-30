import CoreGraphics

/// Wo macOS beim Ziehen selbst kachelt. Dort zeigt Tile keine Vorschau und rastet
/// nicht ein – sonst kacheln beide. Die Drittel am unteren Rand kennt macOS nicht,
/// die bleiben immer bei Tile.
public struct MacOSRaender: Equatable, Sendable {
    /// links, rechts und alle vier Ecken
    public let seiten: Bool
    /// der obere Rand (zur Menüleiste ziehen)
    public let oben: Bool

    public init(seiten: Bool, oben: Bool) {
        self.seiten = seiten
        self.oben = oben
    }

    /// Gehört dieser Randtreffer macOS? `amOberenRand`: Der Zeiger liegt ganz oben
    /// an – in einer Ecke meldet die `Randerkennung` nur den seitlichen Rand.
    public func uebernimmt(_ t: Randerkennung.Treffer, amOberenRand: Bool) -> Bool {
        if oben && (amOberenRand || t.rand == .oben) { return true }
        switch t.zone {
        case .linkeHaelfte, .rechteHaelfte, .obenLinks, .obenRechts, .untenLinks, .untenRechts: return seiten
        default: return false
        }
    }

    /// Steht der Zeiger in der Menüleiste, während macOS dort kachelt?
    public func anMenueleiste(_ p: CGPoint, sichtbar: CGRect) -> Bool {
        oben && p.y < sichtbar.minY
    }
}

/// Erkennt, über welcher Zone der Mauszeiger beim Ziehen eines Fensters steht.
///
/// Belegung (wie Magnet/Windows):
///  - oberer Rand, Mitte        → maximieren
///  - linker / rechter Rand     → linke / rechte Hälfte
///  - die vier Ecken            → Viertel
///  - unterer Rand              → Drittel, je nachdem wo entlang des Rands
public struct Randerkennung: Sendable {
    /// Wie nah (in Punkt) der Zeiger am Rand sein muss.
    public var randBreite: CGFloat
    /// Wie weit eine Ecke vom Eckpunkt aus entlang beider Ränder reicht.
    public var eckenGroesse: CGFloat

    public init(randBreite: CGFloat = 5, eckenGroesse: CGFloat = 120) {
        self.randBreite = randBreite
        self.eckenGroesse = eckenGroesse
    }

    public struct Treffer: Equatable, Sendable {
        public let zone: Zone
        /// Der Rand, an dem der Zeiger anliegt – für „Teilt sich der Rand mit
        /// einem Nachbarbildschirm?“ (dann erst nach kurzem Verweilen auslösen).
        public let rand: Rand
    }

    /// Fangbereich an einer Kante zu einem Nachbarbildschirm. Dort rutscht der
    /// Zeiger sonst sofort hinüber; ein breiterer Streifen (plus kurzes Halten,
    /// siehe Ziehen) macht die Kante überhaupt erst erreichbar.
    public static let geteilteRandBreite: CGFloat = 14

    /// `bildschirm` ist der *volle* Bildschirmrahmen (mit Menüleiste und Dock),
    /// denn nur dessen Kante kann der Zeiger wirklich erreichen. `geteilt` sind
    /// die Ränder, an die ein anderer Bildschirm grenzt.
    public func treffer(bei p: CGPoint, bildschirm f: CGRect, geteilt: Set<Rand> = []) -> Treffer? {
        guard f.width > 0, f.height > 0 else { return nil }
        // Die Ecke darf höchstens ein Drittel des Rands einnehmen – sonst
        // verschluckt sie auf kleinen Bildschirmen die Hälften.
        let eckeX = min(eckenGroesse, f.width / 3)
        let eckeY = min(eckenGroesse, f.height / 3)
        func breite(_ r: Rand) -> CGFloat { geteilt.contains(r) ? max(randBreite, Self.geteilteRandBreite) : randBreite }

        // Der Zeiger kommt am rechten/unteren Rand nur bis maxX-1/maxY-1, mancher
        // Umrechnungsweg liefert genau maxY – darum Abstand statt Gleichheit.
        let amLinkenRand = p.x - f.minX <= breite(.links)
        let amRechtenRand = f.maxX - p.x <= breite(.rechts) + 1
        let amOberenRand = p.y - f.minY <= breite(.oben)
        let amUnterenRand = f.maxY - p.y <= breite(.unten) + 1

        let obenBand = p.y - f.minY <= eckeY
        let untenBand = f.maxY - p.y <= eckeY
        let linksBand = p.x - f.minX <= eckeX
        let rechtsBand = f.maxX - p.x <= eckeX

        if amLinkenRand {
            if obenBand { return Treffer(zone: .obenLinks, rand: .links) }
            if untenBand { return Treffer(zone: .untenLinks, rand: .links) }
            return Treffer(zone: .linkeHaelfte, rand: .links)
        }
        if amRechtenRand {
            if obenBand { return Treffer(zone: .obenRechts, rand: .rechts) }
            if untenBand { return Treffer(zone: .untenRechts, rand: .rechts) }
            return Treffer(zone: .rechteHaelfte, rand: .rechts)
        }
        if amOberenRand {
            if linksBand { return Treffer(zone: .obenLinks, rand: .oben) }
            if rechtsBand { return Treffer(zone: .obenRechts, rand: .oben) }
            return Treffer(zone: .maximieren, rand: .oben)
        }
        if amUnterenRand {
            if linksBand { return Treffer(zone: .untenLinks, rand: .unten) }
            if rechtsBand { return Treffer(zone: .untenRechts, rand: .unten) }
            let anteil = (p.x - f.minX) / f.width
            if anteil < 1.0 / 3 { return Treffer(zone: .linkesDrittel, rand: .unten) }
            if anteil < 2.0 / 3 { return Treffer(zone: .mittleresDrittel, rand: .unten) }
            return Treffer(zone: .rechtesDrittel, rand: .unten)
        }
        return nil
    }
}
