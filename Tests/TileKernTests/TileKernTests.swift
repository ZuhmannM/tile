import CoreGraphics
import TileKern
import XCTest

final class TileKernTests: XCTestCase {

    private func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
        CGRect(x: x, y: y, width: w, height: h)
    }

    // MacBook Pro 14": 1512 × 982, Menüleiste 37 → sichtbar 1512 × 945 ab y = 37.
    private var sichtbar: CGRect { r(0, 37, 1512, 945) }
    private var ungerade: CGRect { r(-1281, 0, 1281, 777) } // links daneben, ungerade Breite und Höhe

    // MARK: - Randlose Aufteilung

    func testRandloseAufteilung() {
        for v in [sichtbar, ungerade] {
            let links = Layout.rechteck(fuer: .linkeHaelfte, in: v)
            let rechts = Layout.rechteck(fuer: .rechteHaelfte, in: v)
            XCTAssertEqual(links.maxX, rechts.minX, "Hälften stoßen ohne Spalt aneinander (\(v))")
            XCTAssertTrue(links.minX == v.minX && rechts.maxX == v.maxX, "Hälften reichen von Rand zu Rand")
            XCTAssertTrue(links.height == v.height && links.minY == v.minY, "Hälften sind volle Höhe")
            XCTAssertEqual(links.width + rechts.width, v.width, "Hälften ergeben zusammen die volle Breite")

            let oben = Layout.rechteck(fuer: .obereHaelfte, in: v)
            let unten = Layout.rechteck(fuer: .untereHaelfte, in: v)
            XCTAssertTrue(oben.maxY == unten.minY && unten.maxY == v.maxY && oben.minY == v.minY, "obere/untere Hälfte lückenlos")

            let viertel: [Zone] = [.obenLinks, .obenRechts, .untenLinks, .untenRechts]
            let flaeche = viertel.map { Layout.rechteck(fuer: $0, in: v) }.reduce(0) { $0 + $1.width * $1.height }
            XCTAssertEqual(flaeche, v.width * v.height, "vier Viertel decken genau den Bildschirm")
            let ol = Layout.rechteck(fuer: .obenLinks, in: v), ur = Layout.rechteck(fuer: .untenRechts, in: v)
            XCTAssertTrue(ol.maxX == ur.minX && ol.maxY == ur.minY, "Viertel treffen sich in einem Punkt")

            let d1 = Layout.rechteck(fuer: .linkesDrittel, in: v)
            let d2 = Layout.rechteck(fuer: .mittleresDrittel, in: v)
            let d3 = Layout.rechteck(fuer: .rechtesDrittel, in: v)
            XCTAssertTrue(d1.maxX == d2.minX && d2.maxX == d3.minX && d3.maxX == v.maxX && d1.minX == v.minX, "Drittel lückenlos")
            XCTAssertTrue(abs(d1.width - d3.width) <= 1 && abs(d1.width - d2.width) <= 1, "Drittel gleich breit (±1)")
            let zweiL = Layout.rechteck(fuer: .linkeZweiDrittel, in: v)
            XCTAssertEqual(zweiL.maxX, d3.minX, "linke zwei Drittel enden, wo das rechte Drittel beginnt")
            let zweiR = Layout.rechteck(fuer: .rechteZweiDrittel, in: v)
            XCTAssertTrue(zweiR.minX == d1.maxX && zweiR.maxX == v.maxX, "rechte zwei Drittel beginnen am linken Drittel")

            XCTAssertEqual(Layout.rechteck(fuer: .maximieren, in: v), v, "maximieren füllt den sichtbaren Bereich exakt")
            for z in Zone.allCases {
                let q = Layout.rechteck(fuer: z, in: v)
                XCTAssertEqual(q, q.integral, "\(z) liegt auf ganzen Punkten")
                XCTAssertEqual(Layout.zone(passendZu: q, in: v), z, "\(z) wird an seinem Rechteck wiedererkannt")
            }
        }
    }

    // MARK: - Fugen

    func testFugen() {
        let g: CGFloat = 10
        let l = Layout.rechteck(fuer: .linkeHaelfte, in: sichtbar, abstand: g)
        let rr = Layout.rechteck(fuer: .rechteHaelfte, in: sichtbar, abstand: g)
        XCTAssertEqual(l.minX - sichtbar.minX, g, "Außenfuge links = Abstand")
        XCTAssertEqual(rr.minX - l.maxX, g, "Innenfuge = Abstand")
        XCTAssertEqual(sichtbar.maxX - rr.maxX, g, "Außenfuge rechts = Abstand")
        XCTAssertTrue(l.minY - sichtbar.minY == g && sichtbar.maxY - l.maxY == g, "Fuge oben und unten = Abstand")
        XCTAssertEqual(Layout.zone(passendZu: l, in: sichtbar, abstand: g), .linkeHaelfte, "mit Fuge wiedererkannt")
    }

    // MARK: - Randerkennung

    func testRanderkennung() {
        let schirm = r(0, 0, 1512, 982)
        let e = Randerkennung(randBreite: 5, eckenGroesse: 120)
        func zone(_ x: CGFloat, _ y: CGFloat) -> Zone? { e.treffer(bei: CGPoint(x: x, y: y), bildschirm: schirm)?.zone }

        XCTAssertEqual(zone(756, 0), .maximieren, "oben Mitte → maximieren")
        XCTAssertEqual(zone(756, 4), .maximieren, "knapp unter dem oberen Rand → maximieren")
        XCTAssertNil(zone(756, 30), "Menüleistenhöhe, aber nicht am Rand → nichts")
        XCTAssertEqual(zone(0, 500), .linkeHaelfte, "linker Rand → linke Hälfte")
        XCTAssertEqual(zone(1511, 500), .rechteHaelfte, "rechter Rand (maxX-1) → rechte Hälfte")
        XCTAssertEqual(zone(1512, 500), .rechteHaelfte, "rechter Rand (maxX) → rechte Hälfte")
        XCTAssertEqual(zone(0, 0), .obenLinks, "Ecke oben links")
        XCTAssertEqual(zone(0, 100), .obenLinks, "linker Rand nahe oben → Viertel oben links")
        XCTAssertEqual(zone(100, 0), .obenLinks, "oberer Rand nahe links → Viertel oben links")
        XCTAssertEqual(zone(1511, 0), .obenRechts, "Ecke oben rechts")
        XCTAssertEqual(zone(0, 981), .untenLinks, "Ecke unten links")
        XCTAssertEqual(zone(1511, 981), .untenRechts, "Ecke unten rechts")
        XCTAssertEqual(zone(1511, 900), .untenRechts, "rechter Rand nahe unten → Viertel unten rechts")
        XCTAssertEqual(zone(300, 981), .linkesDrittel, "unterer Rand links → linkes Drittel")
        XCTAssertEqual(zone(756, 982), .mittleresDrittel, "unterer Rand Mitte (maxY) → mittleres Drittel")
        XCTAssertEqual(zone(1200, 981), .rechtesDrittel, "unterer Rand rechts → rechtes Drittel")
        XCTAssertNil(zone(756, 500), "Bildschirmmitte → nichts")
        XCTAssertNil(zone(20, 500), "20 pt vom Rand → nichts")
        XCTAssertEqual(e.treffer(bei: CGPoint(x: 0, y: 500), bildschirm: schirm)?.rand, .links, "Treffer nennt den Rand")

        // Kleiner Bildschirm: Ecken dürfen die Hälften nicht verschlucken.
        let klein = r(0, 0, 300, 240)
        XCTAssertEqual(e.treffer(bei: CGPoint(x: 0, y: 120), bildschirm: klein)?.zone, .linkeHaelfte, "kleiner Bildschirm: Mitte links bleibt Hälfte")

        // Zweiter Bildschirm links mit negativen Koordinaten.
        let links = r(-1920, -200, 1920, 1080)
        XCTAssertEqual(e.treffer(bei: CGPoint(x: -1920, y: 300), bildschirm: links)?.zone, .linkeHaelfte, "negativer Raum: linker Rand")
        XCTAssertEqual(e.treffer(bei: CGPoint(x: -960, y: -200), bildschirm: links)?.zone, .maximieren, "negativer Raum: oberer Rand")
    }

    // MARK: - Dock wandert zwischen den Bildschirmen

    func testDockWandert() {
        // Gemessen 21.10., 18:55: Dock steht auf dem großen Monitor (unten 89 pt), MacBook ohne.
        let mac = r(0, 0, 1512, 982), macSichtbar = r(0, 33, 1512, 949)
        let ext = r(1512, 0, 2560, 1440), extSichtbar = r(1512, 0, 2560, 1351)
        let hoehe = Geometrie.dockHoehe(rahmen: [mac, ext], sichtbar: [macSichtbar, extSichtbar])
        XCTAssertEqual(hoehe, 89, "Dockhöhe vom Bildschirm abgelesen, auf dem es gerade steht")
        XCTAssertEqual(
            Geometrie.mitDockPlatz(sichtbar: macSichtbar, rahmen: mac, dockHoehe: hoehe),
            r(0, 33, 1512, 860),
            "MacBook hält den Dock-Platz frei, auch wenn das Dock gerade drüben ist"
        )
        XCTAssertEqual(
            Geometrie.mitDockPlatz(sichtbar: extSichtbar, rahmen: ext, dockHoehe: hoehe),
            extSichtbar,
            "Bildschirm mit Dock bleibt wie er ist"
        )
        // Ausgeblendetes Dock: nur ein 4-pt-Streifen → kein Platz reserviert.
        XCTAssertEqual(Geometrie.dockHoehe(rahmen: [mac], sichtbar: [r(0, 33, 1512, 945)]), 0, "ausgeblendetes Dock reserviert nichts")
        // Ein Fenster, das macOS bis ganz unten gekachelt hat, zählt trotzdem als eingerastet.
        let v = r(0, 33, 1512, 860)
        XCTAssertTrue(Raster.lage(von: r(0, 33, 756, 949), in: v)! == (.links, .voll), "bis unter den Dock-Platz gekachelt: linke Hälfte")
        XCTAssertNil(Raster.lage(von: r(300, 200, 600, 400), in: v), "frei stehend bleibt frei")
    }

    // MARK: - Koordinaten, Bildschirme

    func testKoordinatenUndBildschirme() {
        let a = r(10, 20, 300, 400)
        XCTAssertEqual(Geometrie.spiegeln(Geometrie.spiegeln(a, hauptHoehe: 982), hauptHoehe: 982), a, "spiegeln ist seine eigene Umkehrung")
        // AppKit: Menüleisten-Bildschirm 0…982, sichtbarer Bereich (0, 0, 1512, 945) → oben links y = 37.
        XCTAssertEqual(Geometrie.spiegeln(r(0, 0, 1512, 945), hauptHoehe: 982), r(0, 37, 1512, 945), "sichtbarer Bereich landet unter der Menüleiste")
        // Bildschirm oberhalb des Hauptbildschirms: AppKit y = 982 → oben links negativ.
        XCTAssertEqual(Geometrie.spiegeln(r(0, 982, 1920, 1080), hauptHoehe: 982), r(0, -1080, 1920, 1080), "Bildschirm darüber hat negatives y")
        XCTAssertEqual(Geometrie.spiegeln(CGPoint(x: 5, y: 982), hauptHoehe: 982), CGPoint(x: 5, y: 0), "Zeiger ganz oben → y 0")

        let schirme = [r(0, 0, 1512, 982), r(1512, -100, 1920, 1080), r(-1280, 0, 1280, 800)]
        XCTAssertEqual(Geometrie.bildschirmIndex(fuer: CGPoint(x: 1600, y: 0), in: schirme), 1, "Punkt rechts → zweiter Bildschirm")
        XCTAssertEqual(Geometrie.bildschirmIndex(fuer: CGPoint(x: 700, y: 982), in: schirme), 0, "Punkt genau auf maxY → nächster Bildschirm")
        XCTAssertEqual(Geometrie.bildschirmIndex(fuer: r(1400, 100, 400, 300), in: schirme), 1, "Fenster mit mehr Fläche rechts → zweiter")
        XCTAssertEqual(Geometrie.geteilteRaender(von: schirme[0], unter: schirme), [.links, .rechts], "Hauptbildschirm teilt linken und rechten Rand")
        XCTAssertEqual(Geometrie.geteilteRaender(von: schirme[1], unter: schirme), [.links], "rechter Bildschirm teilt nur links")
        XCTAssertEqual(Geometrie.nachbar(von: 0, richtung: .links, in: schirme), 2, "linker Nachbar")
        XCTAssertEqual(Geometrie.nachbar(von: 0, richtung: .rechts, in: schirme), 1, "rechter Nachbar")
        XCTAssertNil(Geometrie.nachbar(von: 2, richtung: .links, in: schirme), "ganz links: kein Nachbar")
        XCTAssertEqual(Geometrie.reihenfolge(schirme), [2, 0, 1], "Reihenfolge links nach rechts")

        // Aufbau: MacBook (0,0,1512,982), externer rechts (1512,0,2560,1440) – höher als das MacBook.
        let aufbau = [r(0, 0, 1512, 982), r(1512, 0, 2560, 1440)]
        XCTAssertEqual(
            Geometrie.geteilteRaender(von: aufbau[1], unter: aufbau, bei: CGPoint(x: 1512, y: 500)),
            [.links],
            "externer: linke Kante neben dem MacBook geteilt"
        )
        XCTAssertTrue(
            Geometrie.geteilteRaender(von: aufbau[1], unter: aufbau, bei: CGPoint(x: 1512, y: 1200)).isEmpty,
            "externer: linke Kante unterhalb des MacBooks frei"
        )
        XCTAssertEqual(
            Geometrie.geteilteRaender(von: aufbau[0], unter: aufbau, bei: CGPoint(x: 1511, y: 500)),
            [.rechts],
            "MacBook: rechte Kante geteilt"
        )
        let einzeln = [r(0, 0, 1512, 982)]
        XCTAssertTrue(Geometrie.geteilteRaender(von: einzeln[0], unter: einzeln).isEmpty, "einzelner Bildschirm teilt nichts")

        let va = r(0, 37, 1512, 945), vb = r(1512, 0, 1920, 1055)
        let f = r(100, 137, 800, 600)
        let u = Geometrie.uebertragen(f, von: va, nach: vb)
        XCTAssertTrue(vb.contains(u) && u.size == f.size, "übertragenes Fenster liegt im Ziel und behält die Größe")
        let riesig = Geometrie.uebertragen(r(0, 0, 3000, 2000), von: va, nach: vb)
        XCTAssertTrue(riesig.width <= vb.width && riesig.height <= vb.height, "zu großes Fenster wird eingepasst")
        let z = Geometrie.zentriert(CGSize(width: 800, height: 600), in: va)
        XCTAssertTrue(z.midX == va.midX && abs(z.midY - va.midY) <= 0.5, "zentriert")

        // Zurücksetzen beim Wegziehen: Zeiger bleibt an derselben relativen Stelle.
        let eingerastet = r(0, 37, 756, 945)
        let zeiger = CGPoint(x: 378, y: 50) // Mitte der Titelleiste
        let neu = Geometrie.zurueckgesetzt(alteGroesse: CGSize(width: 400, height: 300), aktuell: eingerastet, zeiger: zeiger)
        XCTAssertEqual(neu.size, CGSize(width: 400, height: 300), "alte Größe")
        XCTAssertLessThanOrEqual(abs(neu.midX - zeiger.x), 0.5, "Zeiger bleibt mittig")
        XCTAssertEqual(neu.minY, eingerastet.minY, "Oberkante bleibt")
        let amRand = Geometrie.zurueckgesetzt(alteGroesse: CGSize(width: 400, height: 300), aktuell: eingerastet, zeiger: CGPoint(x: 740, y: 50))
        XCTAssertTrue(amRand.minX <= 740 && amRand.maxX >= 740, "Zeiger weit rechts bleibt im Fenster")
    }

    // MARK: - Snap Assist

    func testSnapAssist() {
        XCTAssertEqual(Assist.folgeZonen(nach: .linkeHaelfte), [.rechteHaelfte], "links → rechts anbieten")
        XCTAssertEqual(Assist.folgeZonen(nach: .rechteHaelfte), [.linkeHaelfte], "rechts → links anbieten")
        XCTAssertTrue(Assist.folgeZonen(nach: .maximieren).isEmpty, "maximiert → nichts anbieten")
        XCTAssertEqual(Set(Assist.folgeZonen(nach: .obenLinks)), [.obenRechts, .untenRechts, .untenLinks], "Viertel → die drei anderen")

        for z in Zone.allCases where z != .maximieren {
            let folgen = Assist.folgeZonen(nach: z)
            XCTAssertFalse(folgen.contains(z), "\(z) bietet sich nicht selbst an")
            // Die eingerastete Zone und ihre Folgezonen decken den Bildschirm genau einmal ab.
            let alle = [z] + folgen
            let summe = alle.map { Layout.rechteck(fuer: $0, in: sichtbar) }.reduce(0) { $0 + $1.width * $1.height }
            XCTAssertEqual(summe, sichtbar.width * sichtbar.height, "\(z) + Folgezonen füllen den Bildschirm genau")
            for (i, a) in alle.enumerated() {
                for b in alle[(i + 1)...] {
                    let s = Layout.rechteck(fuer: a, in: sichtbar).intersection(Layout.rechteck(fuer: b, in: sichtbar))
                    XCTAssertTrue(s.isNull || s.width * s.height == 0, "\(a) und \(b) überlappen nicht")
                }
            }
        }

        let rechts = Layout.rechteck(fuer: .rechteHaelfte, in: sichtbar)
        XCTAssertTrue(
            Assist.freieFolgeZonen(nach: .linkeHaelfte, in: sichtbar, abstand: 0, belegteRahmen: [rechts]).isEmpty,
            "rechte Hälfte schon belegt → kein Vorschlag"
        )
        XCTAssertEqual(
            Assist.freieFolgeZonen(nach: .linkeHaelfte, in: sichtbar, abstand: 0, belegteRahmen: [r(5, 50, 600, 400)]),
            [.rechteHaelfte],
            "frei stehendes Fenster belegt nichts"
        )
    }

    // MARK: - Geteilte Kante zum Nachbarbildschirm

    func testGeteilteKante() {
        let e = Randerkennung(randBreite: 5, eckenGroesse: 120)
        // MacBook links, externer Bildschirm rechts: rechter Rand geteilt.
        let mac = r(0, 0, 1512, 982)
        XCTAssertNil(e.treffer(bei: CGPoint(x: 1502, y: 500), bildschirm: mac), "ungeteilt: 10 pt vor dem Rand nichts")
        XCTAssertEqual(
            e.treffer(bei: CGPoint(x: 1502, y: 500), bildschirm: mac, geteilt: [.rechts])?.zone,
            .rechteHaelfte,
            "geteilt: breiterer Fangbereich trifft die rechte Hälfte"
        )
        XCTAssertNil(
            e.treffer(bei: CGPoint(x: 10, y: 500), bildschirm: mac, geteilt: [.rechts]),
            "geteilt rechts verbreitert nicht den linken Rand"
        )
    }

    // MARK: - Kante oder Titelleiste gepackt

    func testKanteOderTitelleiste() {
        let f = r(100, 100, 800, 600)
        XCTAssertFalse(Geometrie.greiftKante(CGPoint(x: 500, y: 115), rahmen: f), "Titelleiste Mitte: verschieben")
        XCTAssertTrue(Geometrie.greiftKante(CGPoint(x: 897, y: 400), rahmen: f), "rechte Kante: Größe ändern")
        XCTAssertTrue(Geometrie.greiftKante(CGPoint(x: 102, y: 400), rahmen: f), "linke Kante: Größe ändern")
        XCTAssertTrue(Geometrie.greiftKante(CGPoint(x: 500, y: 698), rahmen: f), "untere Kante: Größe ändern")
        XCTAssertTrue(Geometrie.greiftKante(CGPoint(x: 500, y: 101), rahmen: f), "oberste Pixel: Größe ändern")
        XCTAssertTrue(Geometrie.greiftKante(CGPoint(x: 904, y: 400), rahmen: f), "knapp außerhalb: Größe ändern")
        XCTAssertFalse(Geometrie.greiftKante(CGPoint(x: 500, y: 400), rahmen: f), "im Inhalt: keine Kante")
    }

    // MARK: - Linie ziehen (wie Windows)

    func testLinienzug() {
        let v = r(0, 33, 1512, 949)
        let links = Layout.rechteck(fuer: .linkeHaelfte, in: v)   // 0…756
        let rechts = Layout.rechteck(fuer: .rechteHaelfte, in: v) // 756…1512

        // Druck genau auf die Linie, knapp links und knapp rechts davon – egal, welches Fenster unter dem Zeiger liegt.
        for x in [756.0, 750.0, 762.0] {
            let t = Linienzug.linie(bei: CGPoint(x: x, y: 500), fenster: [links, rechts], sichtbar: v)
            XCTAssertTrue(
                t?.linie == Linienzug.Linie(senkrecht: true, lage: 756) && t?.vorne == [0] && t?.hinten == [1],
                "Druck bei x=\(Int(x)) trifft die Linie zwischen links und rechts"
            )
        }
        XCTAssertNil(Linienzug.linie(bei: CGPoint(x: 700, y: 500), fenster: [links, rechts], sichtbar: v), "56 pt daneben: keine Linie")
        XCTAssertNil(Linienzug.linie(bei: CGPoint(x: 756, y: 500), fenster: [links], sichtbar: v), "ohne Nachbarn: keine Linie")

        // Ein frei stehendes Fenster davor verdeckt die Linie nicht, solange beide noch zur Hälfte sichtbar sind.
        let frei = r(600, 300, 300, 200)
        XCTAssertEqual(
            Linienzug.linie(bei: CGPoint(x: 756, y: 800), fenster: [frei, links, rechts], sichtbar: v)?.hinten,
            [2],
            "frei stehendes Fenster davor stört nicht"
        )
        // Ein volles Fenster davor: alles dahinter verdeckt → keine Linie.
        XCTAssertNil(Linienzug.linie(bei: CGPoint(x: 756, y: 500), fenster: [v, links, rechts], sichtbar: v), "verdeckt: keine Linie")

        // Verschobene Linie (Spotify 800 breit rechts): Linie bei 712.
        let spotify = r(712, 33, 800, 949), schmalLinks = r(0, 33, 712, 949)
        XCTAssertEqual(
            Linienzug.linie(bei: CGPoint(x: 714, y: 400), fenster: [schmalLinks, spotify], sichtbar: v)?.linie.lage,
            712,
            "Linie folgt der verschobenen Fuge"
        )

        // Rechts zwei Viertel, links eine Hälfte: beide Viertel hängen an der Linie.
        let or_ = Layout.rechteck(fuer: .obenRechts, in: v), ur = Layout.rechteck(fuer: .untenRechts, in: v)
        let t3 = Linienzug.linie(bei: CGPoint(x: 756, y: 200), fenster: [links, or_, ur], sichtbar: v)
        XCTAssertTrue(t3?.vorne == [0] && t3?.hinten == [1, 2], "Hälfte links gegen zwei Viertel rechts")

        // Waagrechte Linie zwischen oben rechts und unten rechts.
        let t4 = Linienzug.linie(bei: CGPoint(x: 1100, y: or_.maxY + 2), fenster: [links, or_, ur], sichtbar: v)
        XCTAssertTrue(t4?.linie.senkrecht == false && t4?.vorne == [1] && t4?.hinten == [2], "waagrechte Linie zwischen den rechten Vierteln")

        // Linkes Fenster wird an der Kante 100 pt schmaler gezogen → Linie bei 656, rechtes wächst.
        let linie = Linienzug.Linie(senkrecht: true, lage: 756)
        let schmaler = r(0, 33, 656, 949)
        XCTAssertEqual(Linienzug.neueLage(von: links, jetzt: schmaler, linie: linie, vorne: true), 656, "neue Linie vom linken Fenster abgelesen")
        XCTAssertEqual(Linienzug.anLinie(rechts, linie: linie, neu: 656, vorne: false), r(656, 33, 856, 949), "rechtes Fenster wächst bis zur Linie")

        // Rechtes Fenster wird an seiner linken Kante gezogen → linkes folgt.
        let rechtsSchmaler = r(900, 33, 612, 949)
        XCTAssertEqual(Linienzug.neueLage(von: rechts, jetzt: rechtsSchmaler, linie: linie, vorne: false), 900, "neue Linie vom rechten Fenster abgelesen")
        XCTAssertEqual(Linienzug.anLinie(links, linie: linie, neu: 900, vorne: true), r(0, 33, 900, 949), "linkes Fenster wächst bis zur Linie")

        // Ganzes Fenster verschoben statt Größe geändert → keine Linie, als verschoben erkannt.
        let weg = r(-50, 33, 756, 949)
        XCTAssertNil(Linienzug.neueLage(von: links, jetzt: weg, linie: linie, vorne: true), "verschoben ist kein Linienzug")
        XCTAssertTrue(Linienzug.verschoben(von: links, jetzt: weg, linie: linie, vorne: true), "Verschieben wird erkannt")
        XCTAssertFalse(Linienzug.verschoben(von: links, jetzt: schmaler, linie: linie, vorne: true), "Größe ändern ist kein Verschieben")

        // TextEdit rundet beim Größeziehen: äußere Kante wandert 2 pt – trotzdem Größeziehen, kein Verschieben.
        let gerundet = r(900, 33, 610, 949) // rechts 1510 statt 1512
        XCTAssertEqual(Linienzug.neueLage(von: rechts, jetzt: gerundet, linie: linie, vorne: false), 900, "2 pt Rundung an der Außenkante stört nicht")
        XCTAssertFalse(Linienzug.verschoben(von: rechts, jetzt: gerundet, linie: linie, vorne: false), "2 pt Rundung ist kein Verschieben")

        // Mitziehendes Fenster mit Mindestbreite 600 sollte 520 werden: bleibt am rechten Rand.
        let uhrErreicht = r(992, 33, 600, 949)
        XCTAssertEqual(
            Linienzug.verankert(uhrErreicht, start: rechts, linie: linie, vorne: false),
            r(912, 33, 600, 949),
            "Fenster mit Mindestbreite bleibt am rechten Rand statt hinauszuragen"
        )
        XCTAssertEqual(Linienzug.innereKante(r(912, 33, 600, 949), linie: linie, vorne: false), 912, "Linie endet an seiner Innenkante")
        XCTAssertEqual(Linienzug.anLinie(links, linie: linie, neu: 912, vorne: true), r(0, 33, 912, 949), "gezogenes Fenster rückt beim Loslassen auf diese Linie")

        // Ganz weit nach rechts gezogen: rechtes Fenster behält 120 pt, Linie hält dort.
        XCTAssertEqual(Linienzug.begrenzt(1493, fuer: rechts, linie: linie, vorne: false), 1392, "rechtes Fenster begrenzt die Linie auf 1392")
        XCTAssertEqual(Linienzug.begrenzt(800, fuer: rechts, linie: linie, vorne: false), 800, "mit Platz: Linie frei")
        XCTAssertEqual(Linienzug.begrenzt(40, fuer: links, linie: linie, vorne: true), 120, "linkes Fenster begrenzt die Linie auf 120")

        // Nie unter das Minimum.
        XCTAssertNil(Linienzug.anLinie(rechts, linie: linie, neu: 1450, vorne: false), "Nachbar nicht unter 120 pt")

        // Waagrecht: oberes Viertel wird länger → unteres wird kürzer.
        let lw = Linienzug.Linie(senkrecht: false, lage: or_.maxY)
        XCTAssertEqual(
            Linienzug.anLinie(ur, linie: lw, neu: or_.maxY + 60, vorne: false),
            r(ur.minX, or_.maxY + 60, ur.width, ur.height - 60),
            "unteres Viertel folgt waagrechter Linie"
        )
    }

    // MARK: - Linie ziehen mit Fugenabstand

    func testLinienzugMitAbstand() {
        let v = r(0, 37, 1512, 945)
        let g: CGFloat = 10

        // Senkrechte Fuge zwischen linker und rechter Hälfte.
        let links = Layout.rechteck(fuer: .linkeHaelfte, in: v, abstand: g)
        let rechts = Layout.rechteck(fuer: .rechteHaelfte, in: v, abstand: g)
        XCTAssertEqual(rechts.minX - links.maxX, g, "Ausgangslage hat exakt 10 pt Fuge")
        let mitteX = links.maxX + g / 2

        // Treffer in der Mitte der Fuge sowie an beiden inneren Fensterkanten.
        for x in [mitteX, links.maxX, rechts.minX, links.maxX - 5, rechts.minX + 5] {
            let t = Linienzug.linie(bei: CGPoint(x: x, y: 500), fenster: [links, rechts], sichtbar: v, abstand: g)
            XCTAssertEqual(t?.linie, Linienzug.Linie(senkrecht: true, lage: mitteX), "Treffer bei x=\(x)")
            XCTAssertEqual(t?.vorne, [0])
            XCTAssertEqual(t?.hinten, [1])
        }
        XCTAssertNil(
            Linienzug.linie(bei: CGPoint(x: mitteX - 40, y: 500), fenster: [links, rechts], sichtbar: v, abstand: g),
            "weit weg von der Fuge: kein Treffer"
        )

        let linieV = Linienzug.Linie(senkrecht: true, lage: mitteX)

        // Linkes Fenster wird 100 pt schmaler gezogen → Mitte wandert 100 pt nach links, rechtes behält exakt 10 pt Fuge.
        let linksSchmaler = r(links.minX, links.minY, links.width - 100, links.height)
        let neuV = Linienzug.neueLage(von: links, jetzt: linksSchmaler, linie: linieV, vorne: true, abstand: g)
        XCTAssertEqual(neuV, linksSchmaler.maxX + g / 2, "neueLage gibt Fugenmitte zurück")
        let rechtsNeu = Linienzug.anLinie(rechts, linie: linieV, neu: neuV!, vorne: false, abstand: g)
        XCTAssertNotNil(rechtsNeu)
        XCTAssertEqual(rechtsNeu!.minX - linksSchmaler.maxX, g, "10 pt Fuge bleibt beim Verkleinern links erhalten")
        XCTAssertEqual(rechtsNeu!.maxX, rechts.maxX, "Außenkante rechts bleibt unverändert")

        // Rechtes Fenster wird 80 pt nach rechts verkleinert → linkes wächst, Fuge bleibt exakt 10 pt.
        let rechtsSchmaler = r(rechts.minX + 80, rechts.minY, rechts.width - 80, rechts.height)
        let neuV2 = Linienzug.neueLage(von: rechts, jetzt: rechtsSchmaler, linie: linieV, vorne: false, abstand: g)
        XCTAssertEqual(neuV2, rechtsSchmaler.minX - g / 2, "neueLage vom rechten Fenster gibt Fugenmitte zurück")
        let linksNeu = Linienzug.anLinie(links, linie: linieV, neu: neuV2!, vorne: true, abstand: g)
        XCTAssertNotNil(linksNeu)
        XCTAssertEqual(rechtsSchmaler.minX - linksNeu!.maxX, g, "10 pt Fuge bleibt beim Verkleinern rechts erhalten")
        XCTAssertEqual(linksNeu!.minX, links.minX, "Außenkante links bleibt unverändert")

        // innereKante liefert die Fugenmitte konsistent für beide Seiten.
        XCTAssertEqual(Linienzug.innereKante(links, linie: linieV, vorne: true, abstand: g), mitteX)
        XCTAssertEqual(Linienzug.innereKante(rechts, linie: linieV, vorne: false, abstand: g), mitteX)
        let linksAnKante = Linienzug.anLinie(links, linie: linieV, neu: Linienzug.innereKante(rechtsSchmaler, linie: linieV, vorne: false, abstand: g), vorne: true, abstand: g)
        XCTAssertEqual(rechtsSchmaler.minX - linksAnKante!.maxX, g, "innereKante + anLinie hält exakt 10 pt Abstand")

        // begrenzt berücksichtigt den halben Abstand, sodass minimum exakt eingehalten wird.
        let limitLinks = Linienzug.begrenzt(0, fuer: links, linie: linieV, vorne: true, abstand: g, minimum: 120)
        XCTAssertEqual(limitLinks, links.minX + 120 + g / 2)
        XCTAssertEqual(Linienzug.anLinie(links, linie: linieV, neu: limitLinks, vorne: true, abstand: g, minimum: 120)?.width, 120)

        let limitRechts = Linienzug.begrenzt(2000, fuer: rechts, linie: linieV, vorne: false, abstand: g, minimum: 120)
        XCTAssertEqual(limitRechts, rechts.maxX - 120 - g / 2)
        XCTAssertEqual(Linienzug.anLinie(rechts, linie: linieV, neu: limitRechts, vorne: false, abstand: g, minimum: 120)?.width, 120)

        // Waagrechte Fuge zwischen oben rechts und unten rechts.
        let or_ = Layout.rechteck(fuer: .obenRechts, in: v, abstand: g)
        let ur = Layout.rechteck(fuer: .untenRechts, in: v, abstand: g)
        XCTAssertEqual(ur.minY - or_.maxY, g, "Ausgangslage waagrecht hat exakt 10 pt Fuge")
        let mitteY = or_.maxY + g / 2

        let th = Linienzug.linie(bei: CGPoint(x: or_.midX, y: mitteY), fenster: [links, or_, ur], sichtbar: v, abstand: g)
        XCTAssertEqual(th?.linie, Linienzug.Linie(senkrecht: false, lage: mitteY))
        XCTAssertEqual(th?.vorne, [1])
        XCTAssertEqual(th?.hinten, [2])

        let linieH = Linienzug.Linie(senkrecht: false, lage: mitteY)
        let orGroesser = r(or_.minX, or_.minY, or_.width, or_.height + 60)
        let neuH = Linienzug.neueLage(von: or_, jetzt: orGroesser, linie: linieH, vorne: true, abstand: g)
        XCTAssertEqual(neuH, orGroesser.maxY + g / 2)
        let urNeu = Linienzug.anLinie(ur, linie: linieH, neu: neuH!, vorne: false, abstand: g)
        XCTAssertNotNil(urNeu)
        XCTAssertEqual(urNeu!.minY - orGroesser.maxY, g, "10 pt Fuge waagrecht bleibt erhalten")
        XCTAssertEqual(urNeu!.maxY, ur.maxY, "Unterkante bleibt unverändert")

        let urKuerzer = r(ur.minX, ur.minY - 50, ur.width, ur.height + 50)
        let neuH2 = Linienzug.neueLage(von: ur, jetzt: urKuerzer, linie: linieH, vorne: false, abstand: g)
        XCTAssertEqual(neuH2, urKuerzer.minY - g / 2)
        let orNeu = Linienzug.anLinie(or_, linie: linieH, neu: neuH2!, vorne: true, abstand: g)
        XCTAssertNotNil(orNeu)
        XCTAssertEqual(urKuerzer.minY - orNeu!.maxY, g, "10 pt Fuge waagrecht bleibt beim Ziehen von unten erhalten")
        XCTAssertEqual(orNeu!.minY, or_.minY, "Oberkante bleibt unverändert")

        XCTAssertEqual(Linienzug.innereKante(or_, linie: linieH, vorne: true, abstand: g), mitteY)
        XCTAssertEqual(Linienzug.innereKante(ur, linie: linieH, vorne: false, abstand: g), mitteY)

        let limitOben = Linienzug.begrenzt(0, fuer: or_, linie: linieH, vorne: true, abstand: g, minimum: 120)
        XCTAssertEqual(limitOben, or_.minY + 120 + g / 2)
        XCTAssertEqual(Linienzug.anLinie(or_, linie: linieH, neu: limitOben, vorne: true, abstand: g, minimum: 120)?.height, 120)

        let limitUnten = Linienzug.begrenzt(2000, fuer: ur, linie: linieH, vorne: false, abstand: g, minimum: 120)
        XCTAssertEqual(limitUnten, ur.maxY - 120 - g / 2)
        XCTAssertEqual(Linienzug.anLinie(ur, linie: linieH, neu: limitUnten, vorne: false, abstand: g, minimum: 120)?.height, 120)
    }

    // MARK: - Pfeilsteuerung (wie Windows)

    func testPfeilsteuerung() {
        func s(_ von: Zone?, _ p: Pfeil) -> Pfeilsteuerung.Schritt { Pfeilsteuerung.schritt(von: von, pfeil: p) }

        // Freies Fenster
        XCTAssertEqual(s(nil, .rechts), .zone(.rechteHaelfte), "frei + → = rechte Hälfte")
        XCTAssertEqual(s(nil, .links), .zone(.linkeHaelfte), "frei + ← = linke Hälfte")
        XCTAssertEqual(s(nil, .hoch), .zone(.maximieren), "frei + ↑ = maximieren")
        XCTAssertEqual(s(nil, .runter), .minimieren, "frei + ↓ = ins Dock")

        // Windows-Folge: → dann ↑ / ↓
        XCTAssertEqual(s(.rechteHaelfte, .hoch), .zone(.obenRechts), "rechte Hälfte + ↑ = oben rechts")
        XCTAssertEqual(s(.rechteHaelfte, .runter), .zone(.untenRechts), "rechte Hälfte + ↓ = unten rechts")
        XCTAssertEqual(s(.linkeHaelfte, .hoch), .zone(.obenLinks), "linke Hälfte + ↑ = oben links")
        XCTAssertEqual(s(.linkeHaelfte, .runter), .zone(.untenLinks), "linke Hälfte + ↓ = unten links")
        XCTAssertEqual(s(.obenRechts, .runter), .zone(.rechteHaelfte), "oben rechts + ↓ = zurück zur rechten Hälfte")
        XCTAssertEqual(s(.untenRechts, .hoch), .zone(.rechteHaelfte), "unten rechts + ↑ = zurück zur rechten Hälfte")

        // Zur Seite: Zeile bleibt
        XCTAssertEqual(s(.obenRechts, .links), .zone(.obenLinks), "oben rechts + ← = oben links")
        XCTAssertEqual(s(.untenLinks, .rechts), .zone(.untenRechts), "unten links + → = unten rechts")
        XCTAssertEqual(s(.linkeHaelfte, .rechts), .zone(.rechteHaelfte), "linke Hälfte + → = rechte Hälfte")

        // Ganz außen: nichts – kein Sprung auf den anderen Bildschirm
        XCTAssertEqual(s(.rechteHaelfte, .rechts), .nichts, "rechte Hälfte + → = bleibt")

        // Pfeil zur eigenen Seite: aus der Ecke zurück auf die ganze Hälfte.
        XCTAssertEqual(s(.obenRechts, .rechts), .zone(.rechteHaelfte), "oben rechts + → = rechte Hälfte")
        XCTAssertEqual(s(.untenRechts, .rechts), .zone(.rechteHaelfte), "unten rechts + → = rechte Hälfte")
        XCTAssertEqual(s(.obenLinks, .links), .zone(.linkeHaelfte), "oben links + ← = linke Hälfte")
        XCTAssertEqual(s(.untenLinks, .links), .zone(.linkeHaelfte), "unten links + ← = linke Hälfte")
        XCTAssertEqual(s(.linkesDrittel, .links), .zone(.linkeHaelfte), "linkes Drittel + ← = linke Hälfte")
        XCTAssertEqual(s(.rechteZweiDrittel, .rechts), .zone(.rechteHaelfte), "rechte zwei Drittel + → = rechte Hälfte")
        XCTAssertEqual(s(.linkeHaelfte, .links), .nichts, "linke Hälfte + ← = bleibt")
        XCTAssertEqual(s(.obenLinks, .hoch), .zone(.maximieren), "oben links + ↑ = voll")
        XCTAssertEqual(s(.obenRechts, .hoch), .zone(.maximieren), "oben rechts + ↑ = voll")
        XCTAssertEqual(s(.untenLinks, .runter), .minimieren, "unten links + ↓ = ins Dock")
        XCTAssertEqual(s(.untenRechts, .runter), .minimieren, "unten rechts + ↓ = ins Dock")

        // Maximiert
        XCTAssertEqual(s(.maximieren, .runter), .wiederherstellen, "maximiert (vorher frei) + ↓ = alte Größe")
        XCTAssertEqual(
            Pfeilsteuerung.schritt(von: .maximieren, pfeil: .runter, vorVoll: .obenRechts),
            .zone(.obenRechts),
            "maximiert aus der Ecke + ↓ = zurück in die Ecke"
        )
        XCTAssertEqual(
            Pfeilsteuerung.schritt(von: .maximieren, pfeil: .runter, vorVoll: .rechteHaelfte),
            .zone(.rechteHaelfte),
            "maximiert aus der Hälfte + ↓ = zurück in die Hälfte"
        )

        // Normal ↔ voll aus jeder Lage: ↑ so oft wie nötig führt immer zu voll, ↓ danach genau einen Schritt zurück.
        for start in [nil] + Zone.allCases.map(Optional.some) {
            var z = start, schritte = 0
            while z != .maximieren && schritte < 4 {
                guard case .zone(let neu) = s(z, .hoch) else { break }
                z = neu
                schritte += 1
            }
            XCTAssertEqual(z, .maximieren, "\(start.map { "\($0)" } ?? "frei"): mit ↑ in höchstens 3 Schritten voll")
        }
        for vorher in [Zone.obenLinks, .obenRechts, .obereHaelfte] {
            guard case .zone(let voll) = s(vorher, .hoch) else { continue }
            XCTAssertEqual(Pfeilsteuerung.schritt(von: voll, pfeil: .runter, vorVoll: vorher), .zone(vorher), "\(vorher) ↑ ↓ = wieder \(vorher)")
        }

        XCTAssertEqual(s(.maximieren, .hoch), .vollbild, "voll + ↑ = Vollbild (grüner Knopf)")
        func v(_ p: Pfeil) -> Pfeilsteuerung.Schritt { Pfeilsteuerung.schritt(von: .maximieren, pfeil: p, imVollbild: true) }
        XCTAssertEqual(v(.runter), .vollbildVerlassen, "Vollbild + ↓ = zurück auf voll")
        XCTAssertTrue(v(.hoch) == .nichts && v(.links) == .nichts && v(.rechts) == .nichts, "Vollbild + ↑ ← → = bleibt")
        XCTAssertEqual(Pfeilsteuerung.schritt(von: nil, pfeil: .runter, imVollbild: true), .vollbildVerlassen, "Vollbild verlassen hängt nicht an der Zone")
        XCTAssertEqual(s(.maximieren, .rechts), .zone(.rechteHaelfte), "maximiert + → = rechte Hälfte")

        // Drittel zählen zu ihrer Seite
        XCTAssertEqual(s(.linkesDrittel, .hoch), .zone(.obenLinks), "linkes Drittel + ↑ = oben links")
        XCTAssertEqual(s(.rechteZweiDrittel, .runter), .zone(.untenRechts), "rechte zwei Drittel + ↓ = unten rechts")

        // Gegenpfeil hebt auf: ↑↓ und ↓↑ führen von jeder Hälfte zurück
        for z in [Zone.linkeHaelfte, .rechteHaelfte] {
            for (hin, zurueck) in [(Pfeil.hoch, Pfeil.runter), (.runter, .hoch)] {
                guard case .zone(let mitte) = s(z, hin) else {
                    XCTFail("\(z) + \(hin) führt in eine Zone")
                    continue
                }
                XCTAssertEqual(s(mitte, zurueck), .zone(z), "\(z) + \(hin) + \(zurueck) = wieder \(z)")
            }
        }

        // Jede Zone hat für jeden Pfeil genau ein Ergebnis, und ein Seitenpfeil landet nie in der Mitte.
        for z in Zone.allCases {
            if case .zone(let ziel) = s(z, .rechts) {
                XCTAssertFalse([.maximieren, .obereHaelfte, .untereHaelfte, .mittleresDrittel].contains(ziel), "\(z) + → landet rechts, nicht in der Mitte")
            }
        }
    }

    // MARK: - Trennlinie (App mit Mindestbreite)

    func testTrennlinie() {
        // MacBook sichtbar (0,33,1512,949), App A kann nicht unter 800 pt.
        let v = r(0, 33, 1512, 949)
        let appARechts = r(712, 33, 800, 949) // an den rechten Rand gerückt
        let appALinks = r(0, 33, 800, 949)
        let links = Layout.rechteck(fuer: .linkeHaelfte, in: v)
        let rechts = Layout.rechteck(fuer: .rechteHaelfte, in: v)

        XCTAssertTrue(Raster.lage(von: appARechts, in: v)! == (.rechts, .voll), "800-pt-Fenster am rechten Rand gilt als rechte Spalte")
        XCTAssertNil(Raster.lage(von: r(300, 200, 600, 400), in: v), "frei stehendes Fenster hat keine Lage")
        XCTAssertTrue(Raster.lage(von: v, in: v)! == (.mitte, .voll), "volles Fenster ist Mitte")

        // Schmales Fenster nach links, App A steht rechts → Linie bei 712.
        let p1 = Trennlinie.partner(fuer: .linkeHaelfte, nachbarn: [appARechts], sichtbar: v)
        XCTAssertEqual(p1, [0], "App A rechts ist Partner der linken Hälfte")
        let ziel1 = Trennlinie.bisZurLinie(links, zone: .linkeHaelfte, partner: [appARechts], sichtbar: v)
        XCTAssertEqual(ziel1, r(0, 33, 712, 949), "linke Hälfte endet an der Kante von App A – keine Überlappung")

        // App A nach links (wird 800 breit), schmales Fenster steht rechts → rückt auf 800.
        let rueck = Trennlinie.partnerRueckt(rechts, zone: .linkeHaelfte, ist: appALinks, sichtbar: v)
        XCTAssertEqual(rueck, r(800, 33, 712, 949), "rechtes Fenster rückt an der Kante von App A")

        // Passt alles: nichts ändert sich.
        XCTAssertEqual(Trennlinie.bisZurLinie(links, zone: .linkeHaelfte, partner: [rechts], sichtbar: v), links, "passende Hälften bleiben exakt")
        XCTAssertNil(Trennlinie.partnerRueckt(rechts, zone: .linkeHaelfte, ist: links, sichtbar: v), "passende Hälfte rückt nicht")

        // Nur das vorderste Fenster pro Feld: dahinter liegendes breites Fenster zählt nicht.
        let vorne = rechts, dahinter = appARechts
        let p2 = Trennlinie.partner(fuer: .linkeHaelfte, nachbarn: [vorne, dahinter], sichtbar: v)
        XCTAssertEqual(p2, [0], "verdecktes Fenster im selben Feld ist kein Partner")

        // Frei stehende, maximierte und gleichseitige Fenster sind keine Partner.
        XCTAssertTrue(
            Trennlinie.partner(fuer: .linkeHaelfte, nachbarn: [r(300, 200, 600, 400), v, links], sichtbar: v).isEmpty,
            "frei, voll oder gleiche Seite: kein Partner"
        )
        XCTAssertTrue(Trennlinie.partner(fuer: .maximieren, nachbarn: [appARechts], sichtbar: v).isEmpty, "voll hat keine Partner")

        // Viertel: unten rechts kann nicht unter 600 pt hoch → oben rechts endet darüber.
        let ur600 = r(756, 382, 756, 600)
        XCTAssertEqual(Trennlinie.partner(fuer: .obenRechts, nachbarn: [ur600], sichtbar: v), [0], "unten rechts ist Partner von oben rechts")
        let orZiel = Trennlinie.bisZurLinie(Layout.rechteck(fuer: .obenRechts, in: v), zone: .obenRechts, partner: [ur600], sichtbar: v)
        XCTAssertTrue(orZiel.maxY == ur600.minY && orZiel.minY == v.minY, "oben rechts endet an der Oberkante von unten rechts")

        // Unten links ist kein Partner von oben rechts (berührt die Linie nicht).
        XCTAssertEqual(
            Trennlinie.partner(fuer: .obenRechts, nachbarn: [Layout.rechteck(fuer: .untenLinks, in: v)], sichtbar: v),
            [],
            "unten links ist kein Partner von oben rechts"
        )

        // Echte Fensterlage (21.10., 16:05), vorne zuerst. Das Fenster, das eingerastet wird (TextEdit), fehlt.
        let spotify = r(712, 33, 800, 949), whatsapp = r(542, 33, 970, 600)
        let finder = r(28, 33, 757, 860), appB = r(0, 33, 1512, 672), uhr = r(756, 33, 756, 860)
        let textEdit2 = r(181, 102, 656, 422)
        let lageJetzt = [textEdit2, spotify, finder, whatsapp, appB, uhr]
        let pEcht = Trennlinie.partner(fuer: .linkeHaelfte, nachbarn: lageJetzt, sichtbar: v)
        XCTAssertEqual(pEcht, [1], "nur das sichtbare Spotify ist Partner – das verdeckte WhatsApp und die Uhr nicht")
        let zielEcht = Trennlinie.bisZurLinie(links, zone: .linkeHaelfte, partner: pEcht.map { lageJetzt[$0] }, sichtbar: v)
        XCTAssertEqual(zielEcht, r(0, 33, 712, 949), "linke Hälfte endet an Spotify (712), nicht am verdeckten WhatsApp (542)")

        // Liegt ein volles Fenster (App A) über allem, ist dahinter niemand Partner.
        XCTAssertTrue(
            Trennlinie.partner(fuer: .linkeHaelfte, nachbarn: [v, spotify, whatsapp], sichtbar: v).isEmpty,
            "hinter einem vollen Fenster verdeckt: kein Partner"
        )
        XCTAssertEqual(Trennlinie.sichtbarerAnteil(spotify, verdecktVon: []), 1, "ohne Verdeckung ganz sichtbar")
        XCTAssertLessThan(Trennlinie.sichtbarerAnteil(whatsapp, verdecktVon: [spotify, finder]), 0.1, "WhatsApp hinter Spotify und Finder fast unsichtbar")

        // Lücke füllen (Windows): Finder steht rechts ab 980, Uhr kommt nach links → reicht bis 980.
        let finderRechts = r(980, 33, 532, 949)
        XCTAssertEqual(
            Trennlinie.bisZurLinie(links, zone: .linkeHaelfte, partner: [finderRechts], sichtbar: v),
            r(0, 33, 980, 949),
            "Lücke zum rechten Partner wird aufgefüllt"
        )

        // Ein Viertel rechts oben deckt die Höhe der linken Hälfte nicht ab → keine Ausdehnung.
        let orSchmal = r(1100, 33, 412, 474)
        XCTAssertEqual(
            Trennlinie.bisZurLinie(links, zone: .linkeHaelfte, partner: [orSchmal], sichtbar: v),
            links,
            "Viertel lässt die Hälfte nicht wachsen"
        )

        // Unten links nach oben links: obere Ecke füllt bis zur Oberkante des unteren Partners.
        let ulTief = r(0, 600, 756, 382)
        let olZiel = Trennlinie.bisZurLinie(Layout.rechteck(fuer: .obenLinks, in: v), zone: .obenLinks, partner: [ulTief], sichtbar: v)
        XCTAssertEqual(olZiel, r(0, 33, 756, 567), "Ecke oben füllt bis zur Linie des unteren Partners")

        // Partner kann nicht schmaler: bleibt an seiner Kante.
        let fensterVorher = r(532, 33, 980, 949)
        let fensterErreicht = r(543, 33, 980, 949) // verlangt war 543…1512, die App blieb 980 breit
        XCTAssertEqual(
            Trennlinie.amRandVerankert(fensterErreicht, vorher: fensterVorher, sichtbar: v),
            fensterVorher,
            "Partner mit Mindestbreite bleibt am rechten Rand statt hinauszuragen"
        )
        XCTAssertEqual(
            Trennlinie.amRandVerankert(r(0, 33, 760, 949), vorher: r(0, 33, 760, 949), sichtbar: v),
            r(0, 33, 760, 949),
            "linker Partner bleibt links verankert"
        )

        // Drei Drittel nebeneinander (⌃⌥D, ⌃⌥F, ⌃⌥G): das rechte bleibt ein Drittel, nichts wird zugedeckt.
        let d1 = Layout.rechteck(fuer: .linkesDrittel, in: v), d2 = Layout.rechteck(fuer: .mittleresDrittel, in: v)
        let d3 = Layout.rechteck(fuer: .rechtesDrittel, in: v)
        let pd = Trennlinie.partner(fuer: .rechtesDrittel, nachbarn: [d2, d1], sichtbar: v).map { [d2, d1][$0] }
        XCTAssertEqual(
            Trennlinie.bisZurLinie(d3, zone: .rechtesDrittel, partner: pd, sichtbar: v, belegt: [d2]),
            d3,
            "rechtes Drittel deckt das mittlere nicht zu"
        )
        XCTAssertEqual(
            Trennlinie.bisZurLinie(d3, zone: .rechtesDrittel, partner: [d1], sichtbar: v),
            d3,
            "gewähltes Drittel bleibt Drittel, auch ohne mittleres Fenster"
        )

        // Lücke mit einem Fenster darin wird auch bei Hälften nicht gefüllt.
        XCTAssertEqual(
            Trennlinie.bisZurLinie(links, zone: .linkeHaelfte, partner: [finderRechts], sichtbar: v, belegt: [r(756, 33, 224, 949)]),
            links,
            "belegte Lücke bleibt frei"
        )

        // Viertel übereinander mit Mindestbreite: unteres richtet sich an der breiteren Kante aus.
        let spotifyOR = r(712, 33, 800, 600), finderUR = Layout.rechteck(fuer: .untenRechts, in: v)
        let urNeu = Trennlinie.partnerRueckt(finderUR, zone: .obenRechts, ist: spotifyOR, sichtbar: v)
        XCTAssertEqual(urNeu, r(712, 633, 800, 349), "Viertel darunter rückt unter Spotify und übernimmt dessen Kante – kein Loch")

        // Terminal (Zeichenraster) 7 pt schmaler als die Hälfte: Linie wird trotzdem erkannt.
        let terminal = r(0, 33, 749, 949)
        XCTAssertNotNil(
            Linienzug.linie(bei: CGPoint(x: 752, y: 400), fenster: [terminal, rechts], sichtbar: v),
            "Linie neben einem Terminal mit Zeichenraster-Rest wird erkannt"
        )
        XCTAssertTrue(Raster.lage(von: r(763, 33, 742, 942), in: v)! == (.rechts, .voll), "Terminal rechts mit 7 pt Rest gilt als rechte Hälfte")

        // Reine Verschiebung um 3 pt ist keine Größenänderung.
        XCTAssertNil(
            Linienzug.neueLage(von: links, jetzt: r(3, 33, 756, 949), linie: Linienzug.Linie(senkrecht: true, lage: 756), vorne: true),
            "3 pt verschoben ist kein Linienzug"
        )

        // Beide zu breit (800 + 970 > 1512): Ziel würde zu klein → bleibt die Zone, nichts Unsinniges.
        let breit970 = r(542, 33, 970, 949)
        let z3 = Trennlinie.bisZurLinie(links, zone: .linkeHaelfte, partner: [breit970], sichtbar: v)
        XCTAssertEqual(z3, r(0, 33, 542, 949), "Linie folgt auch einem sehr breiten Partner, solange ≥ 200 pt bleiben")
    }

    // MARK: - Raster der Vorschlagskarten

    func testAssistRaster() {
        let flaeche = CGSize(width: 700, height: 850)
        let eins = AssistRaster.aufteilung(anzahl: 1, flaeche: flaeche)
        XCTAssertTrue(eins.spalten == 1 && eins.karte.width == 320 && !eins.mussRollen, "eine Karte: groß, aber gedeckelt")

        let vier = AssistRaster.aufteilung(anzahl: 4, flaeche: flaeche)
        XCTAssertTrue(vier.spalten * vier.zeilen >= 4 && !vier.mussRollen, "vier Karten passen")
        XCTAssertLessThanOrEqual(CGFloat(vier.spalten) * vier.karte.width + CGFloat(vier.spalten - 1) * 16, flaeche.width, "Raster passt in die Breite")
        XCTAssertLessThanOrEqual(CGFloat(vier.zeilen) * vier.karte.height + CGFloat(vier.zeilen - 1) * 16, flaeche.height, "Raster passt in die Höhe")

        let viele = AssistRaster.aufteilung(anzahl: 60, flaeche: CGSize(width: 700, height: 400))
        XCTAssertTrue(viele.mussRollen && viele.karte.width >= 150, "viele Fenster: Mindestgröße halten und rollen")

        let schmal = AssistRaster.aufteilung(anzahl: 3, flaeche: CGSize(width: 120, height: 900))
        XCTAssertTrue(schmal.spalten >= 1 && schmal.karte.width <= 120, "schmaler Bereich: Karte nicht breiter als Platz")
    }
}
