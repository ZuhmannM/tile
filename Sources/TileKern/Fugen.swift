import CoreGraphics

/// Die Linie zwischen eingerasteten Fenstern – wie unter Windows: Zieht man an
/// der gemeinsamen Kante, wird das eine Fenster kleiner und das andere im
/// selben Maß größer. Keine Lücke, keine Überlappung.
///
/// Es zählt, was man sieht: Fenster, die am Bildschirmrand anliegen (egal ob
/// Tile oder macOS sie eingerastet hat) und zu mindestens der Hälfte sichtbar
/// sind. Wer gerade gezogen wird, entscheidet nicht der Mauszeiger, sondern
/// welches Fenster seine Kante tatsächlich bewegt.
public enum Linienzug {

    public struct Linie: Equatable, Sendable {
        /// Senkrecht (zwischen links und rechts) oder waagrecht (oben und unten).
        public let senkrecht: Bool
        /// x der senkrechten bzw. y der waagrechten Linie (Mitte der Fuge).
        public let lage: CGFloat

        public init(senkrecht: Bool, lage: CGFloat) {
            self.senkrecht = senkrecht
            self.lage = lage
        }
    }

    public struct Treffer: Equatable, Sendable {
        public let linie: Linie
        /// Fenster links bzw. oberhalb der Linie (Indizes in der Eingabe).
        public let vorne: [Int]
        /// Fenster rechts bzw. unterhalb der Linie.
        public let hinten: [Int]
    }

    /// Liegt der Druckpunkt auf einer Linie zwischen zwei Fenstern?
    /// `fenster` von vorne nach hinten, im Oben-links-Raum.
    public static func linie(bei p: CGPoint, fenster: [CGRect], sichtbar v: CGRect,
                             abstand: CGFloat = 0, fang: CGFloat = 10, toleranz: CGFloat = 24) -> Treffer? {
        let nutz = abstand > 0 ? v.insetBy(dx: abstand, dy: abstand) : v
        let halb = abstand / 2
        // Nur am Rand anliegende, gut sichtbare Fenster – die „eingerasteten“.
        var lagen: [(i: Int, r: CGRect, l: (spalte: Raster.Spalte, zeile: Raster.Zeile))] = []
        for (i, r) in fenster.enumerated() {
            guard let l = Raster.lage(von: r, in: nutz, toleranz: toleranz), !(l.spalte == .mitte && l.zeile == .voll) else { continue }
            guard Trennlinie.sichtbarerAnteil(r, verdecktVon: Array(fenster[..<i])) >= 0.5 else { continue }
            lagen.append((i, r, l))
        }
        // Senkrechte Linie: rechte Kante eines linken Fensters trifft linke Kante eines rechten.
        for a in lagen where a.l.spalte == .links {
            let mitte = a.r.maxX + halb
            guard abs(p.x - mitte) <= fang + halb && p.y >= a.r.minY && p.y <= a.r.maxY else { continue }
            let rechts = lagen.filter { $0.l.spalte == .rechts && abs($0.r.minX - (mitte + halb)) <= toleranz }
            guard rechts.contains(where: { p.y >= $0.r.minY && p.y <= $0.r.maxY }) else { continue }
            let links = lagen.filter { $0.l.spalte == .links && abs($0.r.maxX - (mitte - halb)) <= toleranz }
            return Treffer(linie: Linie(senkrecht: true, lage: mitte), vorne: links.map(\.i), hinten: rechts.map(\.i))
        }
        // Waagrechte Linie: Unterkante eines oberen Fensters trifft Oberkante eines unteren, gleiche Spalte.
        for a in lagen where a.l.zeile == .oben {
            let mitte = a.r.maxY + halb
            guard abs(p.y - mitte) <= fang + halb && p.x >= a.r.minX && p.x <= a.r.maxX else { continue }
            let unten = lagen.filter { $0.l.zeile == .unten && $0.l.spalte == a.l.spalte && abs($0.r.minY - (mitte + halb)) <= toleranz }
            guard unten.contains(where: { p.x >= $0.r.minX && p.x <= $0.r.maxX }) else { continue }
            let oben = lagen.filter { $0.l.zeile == .oben && $0.l.spalte == a.l.spalte && abs($0.r.maxY - (mitte - halb)) <= toleranz }
            return Treffer(linie: Linie(senkrecht: false, lage: mitte), vorne: oben.map(\.i), hinten: unten.map(\.i))
        }
        return nil
    }

    /// Wo steht die Linie jetzt laut Fenster `r` (seine Kante an der Linie)?
    /// `nil`, wenn es seine Kante nicht bewegt hat oder als Ganzes verschoben
    /// wurde. Die äußere Kante darf um ein paar Punkt wandern – Apps wie
    /// TextEdit runden ihre Breite beim Größeziehen.
    public static func neueLage(von start: CGRect, jetzt r: CGRect, linie: Linie, vorne: Bool,
                                abstand: CGFloat = 0, toleranz: CGFloat = 4) -> CGFloat? {
        // Nur eine echte Größenänderung zählt – ein bloß um ein paar Punkt
        // verschobenes Fenster bewegt beide Kanten gleich weit.
        let groesse = linie.senkrecht ? abs(r.width - start.width) : abs(r.height - start.height)
        guard groesse > 1 else { return nil }
        let halb = abstand / 2
        if linie.senkrecht {
            if vorne {
                guard abs(r.minX - start.minX) <= toleranz else { return nil }
                return abs(r.maxX - start.maxX) > 1 ? r.maxX + halb : nil
            }
            guard abs(r.maxX - start.maxX) <= toleranz else { return nil }
            return abs(r.minX - start.minX) > 1 ? r.minX - halb : nil
        }
        if vorne {
            guard abs(r.minY - start.minY) <= toleranz else { return nil }
            return abs(r.maxY - start.maxY) > 1 ? r.maxY + halb : nil
        }
        guard abs(r.maxY - start.maxY) <= toleranz else { return nil }
        return abs(r.minY - start.minY) > 1 ? r.minY - halb : nil
    }

    /// Hat sich das Fenster als Ganzes verschoben (äußere Kante deutlich mitgewandert)?
    public static func verschoben(von start: CGRect, jetzt r: CGRect, linie: Linie, vorne: Bool, toleranz: CGFloat = 8) -> Bool {
        if linie.senkrecht {
            return vorne ? abs(r.minX - start.minX) > toleranz : abs(r.maxX - start.maxX) > toleranz
        }
        return vorne ? abs(r.minY - start.minY) > toleranz : abs(r.maxY - start.maxY) > toleranz
    }

    /// Wie weit darf die Linie wandern, damit dieses Fenster noch mindestens
    /// `minimum` behält? Gibt die erlaubte Lage zurück (gleich `neu`, wenn Platz ist).
    public static func begrenzt(_ neu: CGFloat, fuer r: CGRect, linie: Linie, vorne: Bool,
                                abstand: CGFloat = 0, minimum: CGFloat = 120) -> CGFloat {
        let halb = abstand / 2
        if linie.senkrecht {
            return vorne ? max(neu, r.minX + minimum + halb) : min(neu, r.maxX - minimum - halb)
        }
        return vorne ? max(neu, r.minY + minimum + halb) : min(neu, r.maxY - minimum - halb)
    }

    /// Die Kante eines Fensters an der Linie (als Mitte der Fuge).
    public static func innereKante(_ r: CGRect, linie: Linie, vorne: Bool, abstand: CGFloat = 0) -> CGFloat {
        let kante = linie.senkrecht ? (vorne ? r.maxX : r.minX) : (vorne ? r.maxY : r.minY)
        return vorne ? kante + abstand / 2 : kante - abstand / 2
    }

    /// Ein mitziehendes Fenster konnte nicht so klein werden (Mindestgröße der
    /// App): Es bleibt an seiner äußeren Kante, statt über den Rand zu ragen.
    public static func verankert(_ erreicht: CGRect, start: CGRect, linie: Linie, vorne: Bool) -> CGRect {
        var o = erreicht.origin
        if linie.senkrecht {
            o.x = vorne ? start.minX : start.maxX - erreicht.width
        } else {
            o.y = vorne ? start.minY : start.maxY - erreicht.height
        }
        return CGRect(origin: o, size: erreicht.size)
    }

    /// Rahmen eines Fensters, nachdem die Linie nach `neu` gewandert ist – seine
    /// äußere Kante bleibt. `nil`, wenn es dabei unter `minimum` fiele.
    public static func anLinie(_ r: CGRect, linie: Linie, neu: CGFloat, vorne: Bool,
                               abstand: CGFloat = 0, minimum: CGFloat = 120) -> CGRect? {
        let kante = (vorne ? neu - abstand / 2 : neu + abstand / 2).rounded()
        let k: CGRect
        if linie.senkrecht {
            k = vorne ? CGRect(x: r.minX, y: r.minY, width: kante - r.minX, height: r.height)
                      : CGRect(x: kante, y: r.minY, width: r.maxX - kante, height: r.height)
        } else {
            k = vorne ? CGRect(x: r.minX, y: r.minY, width: r.width, height: kante - r.minY)
                      : CGRect(x: r.minX, y: kante, width: r.width, height: r.maxY - kante)
        }
        guard k.width >= minimum, k.height >= minimum else { return nil }
        return k.integral
    }
}
