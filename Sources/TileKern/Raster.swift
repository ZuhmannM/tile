import CoreGraphics

/// Das 3 × 3-Raster eines Bildschirms: Spalte links/mitte/rechts, Zeile
/// oben/voll/unten. Jede Zone hat darin eine Lage – und ein Fensterrahmen auch,
/// wenn er an den Bildschirmrändern anliegt, also eingerastet aussieht (egal ob
/// Tile oder macOS ihn dorthin gesetzt hat).
public enum Raster {
    public enum Spalte: Sendable, Equatable { case links, mitte, rechts }
    public enum Zeile: Sendable, Equatable { case oben, voll, unten }

    /// Wo eine Zone im Raster liegt. Drittel zählen zu ihrer Seite.
    public static func lage(_ z: Zone) -> (spalte: Spalte, zeile: Zeile) {
        switch z {
        case .maximieren: return (.mitte, .voll)
        case .linkeHaelfte, .linkesDrittel, .linkeZweiDrittel: return (.links, .voll)
        case .rechteHaelfte, .rechtesDrittel, .rechteZweiDrittel: return (.rechts, .voll)
        case .mittleresDrittel: return (.mitte, .voll)
        case .obereHaelfte: return (.mitte, .oben)
        case .untereHaelfte: return (.mitte, .unten)
        case .obenLinks: return (.links, .oben)
        case .obenRechts: return (.rechts, .oben)
        case .untenLinks: return (.links, .unten)
        case .untenRechts: return (.rechts, .unten)
        }
    }

    public static func zone(_ s: Spalte, _ z: Zeile) -> Zone {
        switch (s, z) {
        case (.links, .voll): return .linkeHaelfte
        case (.rechts, .voll): return .rechteHaelfte
        case (.links, .oben): return .obenLinks
        case (.rechts, .oben): return .obenRechts
        case (.links, .unten): return .untenLinks
        case (.rechts, .unten): return .untenRechts
        case (.mitte, .voll): return .maximieren
        case (.mitte, .oben): return .obereHaelfte
        case (.mitte, .unten): return .untereHaelfte
        }
    }

    /// Lage eines Fensterrahmens – nur, wenn er links oder rechts *und* oben oder
    /// unten an den sichtbaren Bereich reicht. Ein frei stehendes Fenster hat keine.
    /// „Reicht an“ heißt: bis zur Kante oder darüber hinaus – so zählt auch ein
    /// Fenster, das macOS bis unter den Dock-Platz gekachelt hat.
    public static func lage(von r: CGRect, in v: CGRect, toleranz: CGFloat = 14) -> (spalte: Spalte, zeile: Zeile)? {
        let links = r.minX <= v.minX + toleranz, rechts = r.maxX >= v.maxX - toleranz
        let oben = r.minY <= v.minY + toleranz, unten = r.maxY >= v.maxY - toleranz
        let spalte: Spalte
        if links && rechts { spalte = .mitte } else if links { spalte = .links } else if rechts { spalte = .rechts } else { return nil }
        let zeile: Zeile
        if oben && unten { zeile = .voll } else if oben { zeile = .oben } else if unten { zeile = .unten } else { return nil }
        return (spalte, zeile)
    }
}

/// Die Trennlinie zwischen zwei eingerasteten Fenstern – wie unter Windows.
///
/// Kann eine App nicht so schmal (oder niedrig) werden wie ihre Zone, wandert
/// die Linie zu ihr, und das Fenster auf der anderen Seite füllt genau den
/// Rest. Partner ist nur das jeweils vorderste Fenster direkt jenseits der
/// Linie, das am Rand anliegt – nie ein frei stehendes oder verdecktes.
public enum Trennlinie {

    /// Welche Rahmen (Indizes in `nachbarn`, vorne zuerst) sind Partner einer
    /// Zone? Pro Rasterfeld zählt nur das vorderste Fenster – und nur, wenn es
    /// zu mindestens der Hälfte zu sehen ist. Ein Fenster, das hinter anderen
    /// verschwunden ist, verschiebt keine Linie.
    public static func partner(fuer zone: Zone, nachbarn: [CGRect], sichtbar v: CGRect) -> [Int] {
        let z = Raster.lage(zone)
        guard z.spalte != .mitte else { return [] }  // voll/obere/untere Hälfte haben keine Seitenpartner
        return vorderste(nachbarn, in: v).filter {
            $0.lage.spalte != .mitte && istPartner(z, $0.lage, rahmen: nachbarn[$0.index], zielZone: zone, sichtbar: v)
        }.map(\.index)
    }

    private typealias Lage = (spalte: Raster.Spalte, zeile: Raster.Zeile)

    /// Pro Rasterfeld das vorderste anliegende Fenster, wenn es mindestens zur Hälfte zu sehen ist.
    private static func vorderste(_ nachbarn: [CGRect], in v: CGRect) -> [(index: Int, lage: Lage)] {
        var gesehen: [String] = []
        var ergebnis: [(index: Int, lage: Lage)] = []
        for (i, r) in nachbarn.enumerated() {
            guard let n = Raster.lage(von: r, in: v) else { continue }
            guard sichtbarerAnteil(r, verdecktVon: Array(nachbarn[..<i])) >= 0.5 else { continue }
            let feld = "\(n.spalte)-\(n.zeile)"
            if gesehen.contains(feld) { continue }    // dahinter liegendes Fenster im selben Feld
            gesehen.append(feld)
            ergebnis.append((i, n))
        }
        return ergebnis
    }

    /// Von der Vorauswahl-Leiste abgelegt gilt die Zone genau wie gezeigt; statt
    /// ihrer weichen die Nachbarn. `w` steht schon in `zone`: Welche Fenster (Indizes
    /// in `nachbarn`, vorne zuerst) ragen hinein, und wohin rücken sie?
    ///
    /// Gekürzt wird nur zur eigenen Bildschirmkante hin und nur, wer daneben (oder
    /// darüber/darunter) steht. Alles andere bleibt, wo es ist: freie und verdeckte
    /// Fenster, maximierte, und eine Hälfte, auf die ein Viertel gelegt wurde. Eine
    /// Lücke füllt niemand auf – dafür fragt danach Snap Assist.
    public static func weichen(vor w: CGRect, zone: Zone, nachbarn: [CGRect], sichtbar v: CGRect,
                               abstand: CGFloat = 0, minimum: CGFloat = 200) -> [(index: Int, rahmen: CGRect)] {
        guard zone != .maximieren else { return [] }
        let z = Raster.lage(zone)
        return vorderste(nachbarn, in: v.insetBy(dx: abstand, dy: abstand)).compactMap { i, n in
            let p = nachbarn[i]
            let s = p.intersection(w)
            guard !s.isNull, s.width > 1, s.height > 1 else { return nil }
            // Eine Spalte neben n? Das mittlere Drittel hat auf beiden Seiten eine.
            let mittig = z.spalte == .mitte && z.zeile == .voll
            var k = p
            if n.spalte == .rechts && (z.spalte == .links || mittig) {
                k = CGRect(x: w.maxX + abstand, y: p.minY, width: p.maxX - w.maxX - abstand, height: p.height)
            } else if n.spalte == .links && (z.spalte == .rechts || mittig) {
                k = CGRect(x: p.minX, y: p.minY, width: w.minX - abstand - p.minX, height: p.height)
            } else if n.zeile == .unten && z.zeile == .oben {
                k = CGRect(x: p.minX, y: w.maxY + abstand, width: p.width, height: p.maxY - w.maxY - abstand)
            } else if n.zeile == .oben && z.zeile == .unten {
                k = CGRect(x: p.minX, y: p.minY, width: p.width, height: w.minY - abstand - p.minY)
            }
            guard k != p, k.width >= minimum, k.height >= minimum else { return nil }
            return (i, k.integral)
        }
    }

    /// Das Ziel einer Zone, an die Linie der Partner gelegt: Ragt ein Partner
    /// hinein (Mindestbreite), endet es an seiner Kante. Lässt ein Partner, der
    /// die ganze Höhe (bzw. Breite) des Ziels abdeckt, eine Lücke, reicht es bis
    /// an seine Kante – wie Windows den Rest auffüllt. Es bleibt immer mindestens
    /// `minimum` übrig.
    /// `belegt`: die übrigen sichtbaren Fenster – eine Lücke, in der eines von
    /// ihnen steht (z. B. das mittlere Drittel), wird nie gefüllt.
    public static func bisZurLinie(_ ziel: CGRect, zone: Zone, partner: [CGRect], sichtbar v: CGRect,
                                   belegt: [CGRect] = [], minimum: CGFloat = 200) -> CGRect {
        let z = Raster.lage(zone)
        // Auffüllen nur bei Hälften und Vierteln – ein gewähltes Drittel bleibt ein Drittel.
        let darfFuellen = [Zone.linkeHaelfte, .rechteHaelfte, .obenLinks, .obenRechts, .untenLinks, .untenRechts].contains(zone)
        var t = ziel
        for p in partner {
            guard let n = Raster.lage(von: p, in: v) else { continue }
            let ganzeHoehe = darfFuellen && p.minY <= t.minY + 1 && p.maxY >= t.maxY - 1
            let ganzeBreite = darfFuellen && p.minX <= t.minX + 1 && p.maxX >= t.maxX - 1
            var k = t
            if z.spalte == .links && n.spalte == .rechts
                && (p.minX < t.maxX || (ganzeHoehe && !lueckeBelegt(CGRect(x: t.maxX, y: t.minY, width: p.minX - t.maxX, height: t.height), belegt))) {
                k = CGRect(x: t.minX, y: t.minY, width: p.minX - t.minX, height: t.height)
            } else if z.spalte == .rechts && n.spalte == .links
                && (p.maxX > t.minX || (ganzeHoehe && !lueckeBelegt(CGRect(x: p.maxX, y: t.minY, width: t.minX - p.maxX, height: t.height), belegt))) {
                k = CGRect(x: p.maxX, y: t.minY, width: t.maxX - p.maxX, height: t.height)
            } else if z.spalte == n.spalte && z.zeile == .oben && n.zeile == .unten
                && (p.minY < t.maxY || (ganzeBreite && !lueckeBelegt(CGRect(x: t.minX, y: t.maxY, width: t.width, height: p.minY - t.maxY), belegt))) {
                let (x0, x1) = spaltenkante(t, an: p, spalte: z.spalte)
                k = CGRect(x: x0, y: t.minY, width: x1 - x0, height: p.minY - t.minY)
            } else if z.spalte == n.spalte && z.zeile == .unten && n.zeile == .oben
                && (p.maxY > t.minY || (ganzeBreite && !lueckeBelegt(CGRect(x: t.minX, y: p.maxY, width: t.width, height: t.minY - p.maxY), belegt))) {
                let (x0, x1) = spaltenkante(t, an: p, spalte: z.spalte)
                k = CGRect(x: x0, y: p.maxY, width: x1 - x0, height: t.maxY - p.maxY)
            }
            if k.width >= minimum && k.height >= minimum { t = k }
        }
        return t.integral
    }

    /// Steht in der Lücke schon ein Fenster (überwiegend darin und sie zur Hälfte füllend)?
    private static func lueckeBelegt(_ luecke: CGRect, _ belegt: [CGRect]) -> Bool {
        guard luecke.width > 0, luecke.height > 0 else { return false }
        return belegt.contains { w in
            let s = w.intersection(luecke)
            guard !s.isNull else { return false }
            let f = s.width * s.height
            return f >= w.width * w.height * 0.5 && f >= luecke.width * luecke.height * 0.5
        }
    }

    /// Zwei Viertel übereinander: Ragt eines wegen seiner Mindestbreite weiter ins
    /// Bild, richtet sich das andere an dessen Kante aus – sonst bliebe ein Loch.
    private static func spaltenkante(_ r: CGRect, an a: CGRect, spalte: Raster.Spalte) -> (CGFloat, CGFloat) {
        switch spalte {
        case .rechts: return (min(r.minX, a.minX), r.maxX)
        case .links: return (r.minX, max(r.maxX, a.maxX))
        case .mitte: return (r.minX, r.maxX)
        }
    }

    /// Ein Partner sollte an die neue Linie rücken, seine App ließ ihn aber nicht
    /// so schmal werden (`erreicht` größer als verlangt). Dann bleibt er an
    /// seiner Bildschirmkante stehen, statt über den Rand hinauszuragen.
    public static func amRandVerankert(_ erreicht: CGRect, vorher p: CGRect, sichtbar v: CGRect) -> CGRect {
        guard let n = Raster.lage(von: p, in: v) else { return erreicht }
        var o = erreicht.origin
        switch n.spalte {
        case .rechts: o.x = p.maxX - erreicht.width
        case .links: o.x = p.minX
        case .mitte: break
        }
        switch n.zeile {
        case .unten: o.y = p.maxY - erreicht.height
        case .oben: o.y = p.minY
        case .voll: break
        }
        return CGRect(origin: o, size: erreicht.size)
    }

    /// Das neue Fenster (`ist`) ist breiter/höher als seine Zone und ragt in
    /// einen Partner: der Partner rückt bis zur neuen Linie. `nil` = nichts zu tun.
    public static func partnerRueckt(_ p: CGRect, zone: Zone, ist w: CGRect, sichtbar v: CGRect,
                                     minimum: CGFloat = 200) -> CGRect? {
        guard let n = Raster.lage(von: p, in: v) else { return nil }
        let z = Raster.lage(zone)
        var k = p
        if z.spalte == .links && n.spalte == .rechts && w.maxX > p.minX {
            k = CGRect(x: w.maxX, y: p.minY, width: p.maxX - w.maxX, height: p.height)
        } else if z.spalte == .rechts && n.spalte == .links && w.minX < p.maxX {
            k = CGRect(x: p.minX, y: p.minY, width: w.minX - p.minX, height: p.height)
        } else if z.spalte == n.spalte && z.zeile == .oben && n.zeile == .unten && w.maxY > p.minY {
            let (x0, x1) = spaltenkante(p, an: w, spalte: z.spalte)
            k = CGRect(x: x0, y: w.maxY, width: x1 - x0, height: p.maxY - w.maxY)
        } else if z.spalte == n.spalte && z.zeile == .unten && n.zeile == .oben && w.minY < p.maxY {
            let (x0, x1) = spaltenkante(p, an: w, spalte: z.spalte)
            k = CGRect(x: x0, y: p.minY, width: x1 - x0, height: w.minY - p.minY)
        }
        guard k != p, k.width >= minimum, k.height >= minimum else { return nil }
        return k.integral
    }

    /// Wie viel von `r` ist zu sehen, wenn `davor` darüber liegen? Auf einem
    /// 16 × 16-Raster gezählt – genau genug und unabhängig von der Fensterzahl.
    public static func sichtbarerAnteil(_ r: CGRect, verdecktVon davor: [CGRect]) -> CGFloat {
        guard !davor.isEmpty, r.width > 0, r.height > 0 else { return 1 }
        let n = 16
        var frei = 0
        for ix in 0..<n {
            for iy in 0..<n {
                let p = CGPoint(x: r.minX + (CGFloat(ix) + 0.5) * r.width / CGFloat(n),
                                y: r.minY + (CGFloat(iy) + 0.5) * r.height / CGFloat(n))
                if !davor.contains(where: { $0.contains(p) }) { frei += 1 }
            }
        }
        return CGFloat(frei) / CGFloat(n * n)
    }

    private static func istPartner(_ z: (spalte: Raster.Spalte, zeile: Raster.Zeile),
                                   _ n: (spalte: Raster.Spalte, zeile: Raster.Zeile),
                                   rahmen r: CGRect, zielZone: Zone, sichtbar v: CGRect) -> Bool {
        let ziel = Layout.rechteck(fuer: zielZone, in: v)
        // Senkrechte Linie: andere Spalte, überdeckt sich in der Höhe.
        if z.spalte != n.spalte {
            return min(r.maxY, ziel.maxY) - max(r.minY, ziel.minY) > 0
        }
        // Waagrechte Linie: gleiche Spalte, Viertel oben gegen Viertel unten.
        return (z.zeile == .oben && n.zeile == .unten) || (z.zeile == .unten && n.zeile == .oben)
    }
}
