import CoreGraphics

public enum Geometrie {

    /// AppKit-Raum (unten links, y nach oben) ↔ Oben-links-Raum. Die Abbildung
    /// ist ihre eigene Umkehrung. `hauptHoehe` ist die Höhe von `NSScreen.screens[0]`
    /// – dem Bildschirm mit der Menüleiste, nicht `NSScreen.main`.
    public static func spiegeln(_ r: CGRect, hauptHoehe: CGFloat) -> CGRect {
        CGRect(x: r.minX, y: hauptHoehe - r.maxY, width: r.width, height: r.height)
    }

    public static func spiegeln(_ p: CGPoint, hauptHoehe: CGFloat) -> CGPoint {
        CGPoint(x: p.x, y: hauptHoehe - p.y)
    }

    /// Wie hoch das Dock ist, gemessen an dem Bildschirm, auf dem es gerade
    /// steht (größter Abstand unten zwischen Rahmen und sichtbarem Bereich).
    /// Ein ausgeblendetes Dock lässt nur einen schmalen Streifen – das zählt nicht.
    public static func dockHoehe(rahmen: [CGRect], sichtbar: [CGRect], mindestens: CGFloat = 12) -> CGFloat {
        zip(rahmen, sichtbar).map { f, v in f.maxY - v.maxY }.filter { $0 >= mindestens }.max() ?? 0
    }

    /// Das Dock springt zu dem Bildschirm, an dessen Unterkante die Maus zuletzt
    /// war. Damit eine Hälfte nie darunter verschwindet, bleibt sein Platz auf
    /// jedem Bildschirm frei – wie ein fester Rand unten.
    public static func mitDockPlatz(sichtbar v: CGRect, rahmen f: CGRect, dockHoehe: CGFloat) -> CGRect {
        guard dockHoehe > 0 else { return v }
        let unten = min(v.maxY, f.maxY - dockHoehe)
        return CGRect(x: v.minX, y: v.minY, width: v.width, height: max(unten - v.minY, 0))
    }

    public static func ungefaehrGleich(_ a: CGRect, _ b: CGRect, toleranz: CGFloat = 2) -> Bool {
        abs(a.minX - b.minX) <= toleranz && abs(a.minY - b.minY) <= toleranz
            && abs(a.width - b.width) <= toleranz && abs(a.height - b.height) <= toleranz
    }

    public static func ungefaehrGleich(_ a: CGSize, _ b: CGSize, toleranz: CGFloat = 1) -> Bool {
        abs(a.width - b.width) <= toleranz && abs(a.height - b.height) <= toleranz
    }

    /// Der Bildschirm, der den Punkt enthält – sonst der nächstgelegene. Ein
    /// Zeiger genau auf maxY gehört rechnerisch zu keinem Bildschirm.
    public static func bildschirmIndex(fuer p: CGPoint, in rahmen: [CGRect]) -> Int? {
        if let i = rahmen.firstIndex(where: { $0.contains(p) }) { return i }
        return rahmen.indices.min { abstand(p, rahmen[$0]) < abstand(p, rahmen[$1]) }
    }

    /// Der Bildschirm mit der größten Überdeckung – für „Auf welchem Bildschirm
    /// steht dieses Fenster?“.
    public static func bildschirmIndex(fuer r: CGRect, in rahmen: [CGRect]) -> Int? {
        var bester: Int?
        var besteFlaeche: CGFloat = 0
        for (i, f) in rahmen.enumerated() {
            let s = f.intersection(r)
            let flaeche = s.isNull ? 0 : s.width * s.height
            if flaeche > besteFlaeche { besteFlaeche = flaeche; bester = i }
        }
        return bester ?? bildschirmIndex(fuer: CGPoint(x: r.midX, y: r.midY), in: rahmen)
    }

    /// Ränder dieses Bildschirms, an die ein anderer Bildschirm grenzt. Dort
    /// rutscht der Zeiger hinüber, statt am Rand zu bleiben.
    /// Mit `bei` zählt eine Kante nur dort als geteilt, wo der Nachbar wirklich
    /// anliegt – ein höherer externer Bildschirm grenzt nur auf einem Stück an.
    public static func geteilteRaender(von f: CGRect, unter rahmen: [CGRect], bei p: CGPoint? = nil) -> Set<Rand> {
        var raender = Set<Rand>()
        for g in rahmen where g != f {
            var ueberlapptSenkrecht = min(f.maxY, g.maxY) - max(f.minY, g.minY) > 0
            var ueberlapptWaagrecht = min(f.maxX, g.maxX) - max(f.minX, g.minX) > 0
            if let p {
                ueberlapptSenkrecht = ueberlapptSenkrecht && p.y >= g.minY - 1 && p.y <= g.maxY + 1
                ueberlapptWaagrecht = ueberlapptWaagrecht && p.x >= g.minX - 1 && p.x <= g.maxX + 1
            }
            if ueberlapptSenkrecht && abs(g.maxX - f.minX) < 1 { raender.insert(.links) }
            if ueberlapptSenkrecht && abs(g.minX - f.maxX) < 1 { raender.insert(.rechts) }
            if ueberlapptWaagrecht && abs(g.maxY - f.minY) < 1 { raender.insert(.oben) }
            if ueberlapptWaagrecht && abs(g.minY - f.maxY) < 1 { raender.insert(.unten) }
        }
        return raender
    }

    /// Der nächste Bildschirm in einer Richtung (für ⌃⌥← auf ein schon links
    /// eingerastetes Fenster: weiter auf den linken Nachbarn).
    public static func nachbar(von index: Int, richtung: Richtung, in rahmen: [CGRect]) -> Int? {
        guard rahmen.indices.contains(index) else { return nil }
        let f = rahmen[index]
        let kandidaten = rahmen.indices.filter { i in
            i != index && (richtung == .links ? rahmen[i].midX < f.midX : rahmen[i].midX > f.midX)
        }
        return kandidaten.min { abs(rahmen[$0].midX - f.midX) + abs(rahmen[$0].midY - f.midY) * 0.5
            < abs(rahmen[$1].midX - f.midX) + abs(rahmen[$1].midY - f.midY) * 0.5 }
    }

    /// Bildschirme in Lesereihenfolge (links nach rechts, dann oben nach unten) –
    /// für „nächster/vorheriger Bildschirm“.
    public static func reihenfolge(_ rahmen: [CGRect]) -> [Int] {
        rahmen.indices.sorted { a, b in
            rahmen[a].minX != rahmen[b].minX ? rahmen[a].minX < rahmen[b].minX : rahmen[a].minY < rahmen[b].minY
        }
    }

    /// Ein frei stehendes Fenster auf einen anderen Bildschirm übertragen: Lage
    /// anteilig, Größe beibehalten, aber nie größer als der Zielbereich.
    public static func uebertragen(_ r: CGRect, von a: CGRect, nach b: CGRect) -> CGRect {
        let breite = min(r.width, b.width), hoehe = min(r.height, b.height)
        let spielraumA = CGSize(width: max(a.width - r.width, 1), height: max(a.height - r.height, 1))
        let anteilX = min(max((r.minX - a.minX) / spielraumA.width, 0), 1)
        let anteilY = min(max((r.minY - a.minY) / spielraumA.height, 0), 1)
        return CGRect(x: (b.minX + anteilX * (b.width - breite)).rounded(),
                      y: (b.minY + anteilY * (b.height - hoehe)).rounded(),
                      width: breite, height: hoehe)
    }

    /// Wurde das Fenster an einer Kante gepackt (Größe ändern) statt an der
    /// Titelleiste oder im Inhalt? macOS legt den Greifbereich zum Größeziehen
    /// ein paar Punkt um die Fensterkante – auch knapp außerhalb des Rahmens.
    public static func greiftKante(_ p: CGPoint, rahmen r: CGRect, breite: CGFloat = 7) -> Bool {
        guard r.insetBy(dx: -1, dy: -1).contains(p) else { return true }
        return p.x - r.minX < breite || r.maxX - p.x < breite || r.maxY - p.y < breite || p.y - r.minY < 4
    }

    /// Mittig im Bereich, Größe beibehalten (aber eingepasst).
    public static func zentriert(_ groesse: CGSize, in sichtbar: CGRect) -> CGRect {
        let breite = min(groesse.width, sichtbar.width), hoehe = min(groesse.height, sichtbar.height)
        return CGRect(x: (sichtbar.midX - breite / 2).rounded(), y: (sichtbar.midY - hoehe / 2).rounded(),
                      width: breite, height: hoehe)
    }

    /// Ein eingerastetes Fenster wird weggezogen: zurück auf die alte Größe, und
    /// zwar so, dass der Zeiger an derselben relativen Stelle der Titelleiste
    /// bleibt – sonst hinge das Fenster plötzlich neben dem Zeiger.
    public static func zurueckgesetzt(alteGroesse: CGSize, aktuell: CGRect, zeiger: CGPoint) -> CGRect {
        let anteil = aktuell.width > 0 ? min(max((zeiger.x - aktuell.minX) / aktuell.width, 0), 1) : 0.5
        let x = zeiger.x - anteil * alteGroesse.width
        return CGRect(x: x.rounded(), y: aktuell.minY, width: alteGroesse.width, height: alteGroesse.height)
    }

    private static func abstand(_ p: CGPoint, _ r: CGRect) -> CGFloat {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX)
        let dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return dx * dx + dy * dy
    }
}
