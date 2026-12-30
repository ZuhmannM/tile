import CoreGraphics
import Foundation
import TileKern
import XCTest

final class LeisteTests: XCTestCase {

    private func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
        CGRect(x: x, y: y, width: w, height: h)
    }

    private func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    private func mitte(_ q: CGRect) -> CGPoint { p(q.midX, q.midY) }

    private var sichtbar: CGRect { r(0, 37, 1512, 945) }

    private var flaechen: [CGRect] {
        [
            sichtbar,
            r(0, 25, 3440, 1415),        // breiter externer Bildschirm
            r(0, 25, 1024, 743),         // klein
            r(0, 25, 640, 400),          // noch kleiner: Leiste wird verkleinert
            r(0, 25, 512, 300),
            r(-1281, -900, 1281, 777),   // links oben daneben, ungerade
            r(-1080, -411, 1080, 1895),  // Hochformat mit negativem Ursprung
            r(1512, 0, 301, 700),        // schmales Hochformat
            r(100, 25, 700, 90),         // sehr flach
        ]
    }

    // MARK: - Aufbau

    func testGruppenInReihenfolge() {
        XCTAssertEqual(Leiste(arbeitsflaeche: sichtbar).gruppen.map { $0.kacheln.map(\.zone) }, [
            [.linkeHaelfte, .rechteHaelfte],
            [.linkeZweiDrittel, .rechtesDrittel],
            [.linkesDrittel, .rechteZweiDrittel],
            [.linkesDrittel, .mittleresDrittel, .rechtesDrittel],
            [.linkeHaelfte, .obenRechts, .untenRechts],
            [.obenLinks, .obenRechts, .untenRechts, .untenLinks],
        ], "Querformat")
        XCTAssertEqual(Leiste(arbeitsflaeche: r(0, 25, 1080, 1895)).gruppen.map { $0.kacheln.map(\.zone) }, [
            [.obereHaelfte, .untereHaelfte],
            [.obenLinks, .obenRechts, .untenRechts, .untenLinks],
            [.obereHaelfte, .untenLinks, .untenRechts],
            [.maximieren],
        ], "Hochformat")
        XCTAssertEqual(Leiste(arbeitsflaeche: r(0, 0, 1000, 1000)).gruppen.count, 6, "quadratisch zählt als Querformat")
    }

    func testGruppenDeckenDieFlaecheGenauAb() {
        for f in flaechen {
            for g in Leiste(arbeitsflaeche: f).gruppen {
                let ziele = g.kacheln.map { Layout.rechteck(fuer: $0.zone, in: f) }
                XCTAssertEqual(ziele.reduce(0) { $0 + $1.width * $1.height }, f.width * f.height, "\(g.kacheln.map(\.zone)) füllt \(f)")
                XCTAssertFalse(ueberlappen(ziele), "\(g.kacheln.map(\.zone)) überlappt nicht")
            }
        }
    }

    func testKachelnLiegenInIhrerGruppe() {
        for f in flaechen {
            let l = Leiste(arbeitsflaeche: f)
            XCTAssertFalse(l.gruppen.isEmpty, "\(f) hat eine Leiste")
            XCTAssertFalse(ueberlappen(l.gruppen.map(\.rahmen)), "Gruppen überlappen nicht (\(f))")
            for g in l.gruppen {
                XCTAssertTrue(l.rahmen.contains(g.rahmen), "Gruppe liegt in der Leiste (\(f))")
                XCTAssertFalse(ueberlappen(g.kacheln.map(\.rahmen)), "Kacheln überlappen nicht (\(f))")
                XCTAssertEqual(g.kacheln.map(\.rahmen).reduce(.null) { $0.union($1) }, g.rahmen, "Kacheln reichen genau bis an den Gruppenrand (\(f))")
                for k in g.kacheln {
                    XCTAssertTrue(k.rahmen.width >= 5 && k.rahmen.height >= 5, "\(k.zone) hat eine Fläche (\(f)): \(k.rahmen)")
                    XCTAssertEqual(k.rahmen, k.rahmen.integral, "\(k.zone) liegt auf ganzen Punkten (\(f))")
                    // Lage wie die echte Zone: gleiche Mitte, auf die Gruppe umgerechnet.
                    let ziel = Layout.rechteck(fuer: k.zone, in: f)
                    XCTAssertEqual((k.rahmen.midX - g.rahmen.minX) / g.rahmen.width, (ziel.midX - f.minX) / f.width, accuracy: 0.06, "\(k.zone) waagrecht (\(f))")
                    XCTAssertEqual((k.rahmen.midY - g.rahmen.minY) / g.rahmen.height, (ziel.midY - f.minY) / f.height, accuracy: 0.06, "\(k.zone) senkrecht (\(f))")
                }
            }
        }
    }

    func testGroesseUndLuecken() {
        for f in [sichtbar, r(0, 25, 1024, 743)] {
            let l = Leiste(arbeitsflaeche: f)
            XCTAssertTrue(l.gruppen.allSatisfy { $0.rahmen.size == CGSize(width: 96, height: 60) }, "volle Größe auch bei 1024 pt")
            XCTAssertGreaterThanOrEqual(l.gruppen.flatMap(\.kacheln).map(\.rahmen.width).min()!, 28, "schmalste Kachel gut zu treffen")
            let k = l.gruppen[0].kacheln
            XCTAssertEqual(k[1].rahmen.minX - k[0].rahmen.maxX, 4, "Lücke zwischen den Kacheln")
        }
    }

    // MARK: - Lage

    func testLeisteLiegtObenMittigInDerArbeitsflaeche() {
        for f in flaechen {
            let l = Leiste(arbeitsflaeche: f)
            XCTAssertTrue(f.contains(l.rahmen), "Leiste \(l.rahmen) liegt in \(f)")
            XCTAssertEqual(l.rahmen.midX, f.midX, accuracy: 1, "mittig (\(f))")
            XCTAssertEqual(l.rahmen.minY, f.minY + Leiste.abstandOben, "Abstand nach oben (\(f))")
            XCTAssertTrue(l.rahmen.contains(l.griff), "Griff liegt in der Leiste (\(f))")
            XCTAssertEqual(l.griff.midX, l.rahmen.midX, accuracy: 1, "Griff mittig (\(f))")
            XCTAssertTrue(l.annaeherungszone.contains(l.griff), "Annäherungszone umfasst den Griff (\(f))")
            XCTAssertTrue(l.haltezone.contains(l.annaeherungszone), "Annäherungszone liegt in der Haltezone (\(f))")
            // Auch ohne Menüleiste (Arbeitsfläche beginnt ganz oben) bleibt der Randstreifen frei.
            XCTAssertGreaterThan(l.annaeherungszone.minY, f.minY + Randerkennung().randBreite, "oberste Kante bleibt frei (\(f))")
        }
    }

    func testZuKleineFlaecheHatKeineLeiste() {
        for f in [CGRect.zero, r(0, 0, 100, 60), r(0, 0, 1500, 30)] {
            let l = Leiste(arbeitsflaeche: f)
            XCTAssertTrue(l.gruppen.isEmpty && l.rahmen.isNull && l.griff.isNull, "keine Leiste in \(f)")
            XCTAssertNil(l.treffer(bei: .zero))
            var a = Leistenablauf()
            a.beginnen(zeiger: .zero, leiste: l, zeit: 0)
            XCTAssertEqual(a.bewegen(zeiger: .zero, leiste: l, zeit: 9), .griff, "ohne Leiste klappt nichts auf")
            XCTAssertNil(a.naechstePruefung)
        }
    }

    // MARK: - Treffer

    func testKachelmitteTrifftIhreZone() {
        for f in flaechen {
            let l = Leiste(arbeitsflaeche: f)
            for (g, gruppe) in l.gruppen.enumerated() {
                for (k, kachel) in gruppe.kacheln.enumerated() {
                    let t = l.treffer(bei: mitte(kachel.rahmen))
                    XCTAssertTrue(t?.gruppe == g && t?.kachel == k && t?.zone == kachel.zone, "\(kachel.zone) in Gruppe \(g) (\(f)): \(String(describing: t))")
                }
            }
        }
    }

    func testLuecken() {
        let l = Leiste(arbeitsflaeche: sichtbar)
        let haelften = l.gruppen[0]
        let links = haelften.kacheln[0].rahmen, rechts = haelften.kacheln[1].rahmen
        XCTAssertEqual(l.treffer(bei: p(links.maxX + 1, links.midY))?.zone, .linkeHaelfte, "Lücke, näher links")
        XCTAssertEqual(l.treffer(bei: p(rechts.minX - 1, links.midY))?.zone, .rechteHaelfte, "Lücke, näher rechts")

        // Überall in einer Gruppe gibt es einen Treffer, auch im Kreuz der Viertel.
        for g in l.gruppen {
            for x in stride(from: g.rahmen.minX, to: g.rahmen.maxX, by: 1) {
                for y in stride(from: g.rahmen.minY, to: g.rahmen.maxY, by: 1) {
                    XCTAssertNotNil(l.treffer(bei: p(x, y)), "Loch bei \(x), \(y)")
                }
            }
        }

        let zwischen = (l.gruppen[0].rahmen.maxX + l.gruppen[1].rahmen.minX) / 2
        XCTAssertNil(l.treffer(bei: p(zwischen, l.rahmen.midY)), "zwischen zwei Gruppen")
        XCTAssertNil(l.treffer(bei: p(l.rahmen.minX + 2, l.rahmen.midY)), "Innenrand der Leiste")
        XCTAssertNil(l.treffer(bei: p(l.rahmen.midX, l.rahmen.maxY + 5)), "unter der Leiste")
        XCTAssertNil(l.treffer(bei: p(l.rahmen.midX, sichtbar.minY)), "oberste Kante")
    }

    // MARK: - Restzonen

    func testRestzonen() {
        let l = Leiste(arbeitsflaeche: sichtbar)
        func rest(_ g: Int, _ k: Int) -> [Zone] { l.restzonen(nach: l.treffer(bei: mitte(l.gruppen[g].kacheln[k].rahmen))!) }

        XCTAssertEqual(rest(0, 0), [.rechteHaelfte])
        XCTAssertEqual(rest(1, 1), [.linkeZweiDrittel])
        XCTAssertEqual(rest(2, 0), [.rechteZweiDrittel])
        XCTAssertEqual(rest(3, 0), [.mittleresDrittel, .rechtesDrittel], "nicht rechte zwei Drittel wie ohne Leiste")
        XCTAssertEqual(rest(3, 1), [.linkesDrittel, .rechtesDrittel])
        XCTAssertEqual(rest(3, 2), [.linkesDrittel, .mittleresDrittel])
        XCTAssertEqual(rest(4, 0), [.obenRechts, .untenRechts], "linke Hälfte + zwei Viertel")
        XCTAssertEqual(rest(4, 1), [.untenRechts, .linkeHaelfte])
        XCTAssertEqual(rest(4, 2), [.linkeHaelfte, .obenRechts])
        for k in 0..<4 {
            XCTAssertEqual(rest(5, k), Assist.folgeZonen(nach: l.gruppen[5].kacheln[k].zone), "Viertel wie Snap Assist")
        }

        let hoch = Leiste(arbeitsflaeche: r(0, 25, 1080, 1895))
        XCTAssertEqual(hoch.restzonen(nach: hoch.treffer(bei: mitte(hoch.gruppen[3].rahmen))!), [], "maximieren lässt nichts frei")
        XCTAssertEqual(hoch.restzonen(nach: l.treffer(bei: mitte(l.gruppen[5].rahmen))!), [], "Treffer aus einer anderen Leiste")
    }

    // MARK: - Ablauf: öffnen

    private var leiste: Leiste { Leiste(arbeitsflaeche: sichtbar) }
    private var fern: CGPoint { p(300, 700) }

    /// Krumme Startzeit wie eine echte Systemuhr – deckt Rundungsfehler bei den Fristen auf.
    private let t0: TimeInterval = 81234.567

    private func gezogen(bei q: CGPoint) -> Leistenablauf {
        var a = Leistenablauf()
        a.beginnen(zeiger: q, leiste: leiste, zeit: t0)
        return a
    }

    func testBeginnenUndBeenden() {
        var a = Leistenablauf()
        XCTAssertEqual(a.zustand, .verborgen)
        XCTAssertNil(a.naechstePruefung)
        XCTAssertEqual(a.bewegen(zeiger: mitte(leiste.griff), leiste: leiste, zeit: t0), .verborgen, "ohne Ziehen passiert nichts")
        a.beginnen(zeiger: fern, leiste: leiste, zeit: t0)
        XCTAssertEqual(a.zustand, .griff)
        a.beenden()
        XCTAssertEqual(a.zustand, .verborgen)
        XCTAssertNil(a.naechstePruefung)

        a = offenDurchAnnaeherung()
        a.beenden()
        XCTAssertEqual(a.zustand, .verborgen, "auch aus offen")
    }

    func testAnnaeherungOeffnet() {
        var a = gezogen(bei: fern)
        let q = mitte(leiste.griff)
        XCTAssertEqual(a.bewegen(zeiger: q, leiste: leiste, zeit: t0 + 0.1), .griff)
        XCTAssertEqual(a.naechstePruefung!, t0 + 0.25, accuracy: 0.001)
        XCTAssertEqual(a.bewegen(zeiger: p(q.x + 30, q.y + 20), leiste: leiste, zeit: t0 + 0.2), .griff, "noch zu kurz")
        XCTAssertEqual(a.bewegen(zeiger: q, leiste: leiste, zeit: a.naechstePruefung!), .offen, "Bewegung in der Zone stört nicht")
        XCTAssertNil(a.naechstePruefung, "über der Leiste läuft keine Frist")
    }

    /// Maximiertes Fenster mittig an der Titelleiste gegriffen: Der Zeiger steht
    /// sofort beim Griff, ist aber nicht hingefahren.
    func testZiehbeginnAmGriffZaehltNichtAlsAnnaeherung() {
        for start in [mitte(leiste.griff), p(leiste.griff.midX, sichtbar.minY + 2), p(leiste.griff.midX, sichtbar.minY - 10)] {
            var a = gezogen(bei: start)
            // Kleine Wege in der Zone, nie stillgehalten.
            for i in 1...20 {
                let q = p(leiste.griff.midX + CGFloat(i % 2) * 20, sichtbar.minY + 20)
                XCTAssertEqual(a.bewegen(zeiger: q, leiste: leiste, zeit: t0 + Double(i) * 0.05), .griff, "Start \(start)")
            }
            // Einmal weg und zurück: jetzt zählt es.
            a.bewegen(zeiger: p(leiste.griff.midX, 400), leiste: leiste, zeit: t0 + 2)
            a.bewegen(zeiger: mitte(leiste.griff), leiste: leiste, zeit: t0 + 3)
            XCTAssertEqual(a.bewegen(zeiger: p(leiste.griff.midX + 10, leiste.griff.midY), leiste: leiste, zeit: t0 + 3.16), .offen)
        }
    }

    // MARK: - Ablauf: gültiger Treffer

    func testKachelGiltErstNachKurzerZeit() {
        let kachel = mitte(leiste.gruppen[3].kacheln[1].rahmen)
        XCTAssertTrue(leiste.annaeherungszone.contains(kachel))
        var a = gezogen(bei: fern)
        a.bewegen(zeiger: kachel, leiste: leiste, zeit: t0 + 1)
        a.bewegen(zeiger: kachel, leiste: leiste, zeit: a.naechstePruefung!)
        XCTAssertEqual(a.zustand, .offen)
        XCTAssertNil(a.treffer, "gerade erst aufgeklappt")
        XCTAssertEqual(a.naechstePruefung!, t0 + 1.3, accuracy: 0.001)
        a.bewegen(zeiger: kachel, leiste: leiste, zeit: a.naechstePruefung!)
        XCTAssertEqual(a.treffer, leiste.treffer(bei: kachel), "Zeiger ruht: gilt nach der Frist von selbst")
        XCTAssertNil(a.naechstePruefung)

        a.bewegen(zeiger: p(leiste.rahmen.midX, leiste.rahmen.maxY + 5), leiste: leiste, zeit: t0 + 2)
        XCTAssertNil(a.treffer, "neben der Kachel")
        a.bewegen(zeiger: kachel, leiste: leiste, zeit: t0 + 2.1)
        XCTAssertNotNil(a.treffer)
        a.beenden()
        XCTAssertNil(a.treffer)
    }

    func testDurchStillhaltenGeoeffnetGiltErstNachBewegung() {
        // Start auf einer Kachel, z. B. an der Titelleiste eines maximierten Fensters.
        let kachel = mitte(leiste.gruppen[3].kacheln[1].rahmen)
        var a = offenDurchStillhalten(bei: kachel)
        for dt in [0.6, 1, 5, 20] {
            a.bewegen(zeiger: kachel, leiste: leiste, zeit: t0 + dt)
            XCTAssertNil(a.treffer, "liegen geblieben nach \(dt) s")
        }
        XCTAssertNil(a.naechstePruefung, "ohne Bewegung ändert sich nichts")
        a.bewegen(zeiger: p(kachel.x + 4, kachel.y), leiste: leiste, zeit: t0 + 21)
        XCTAssertNil(a.treffer, "Zittern ist keine Wahl")
        a.bewegen(zeiger: p(kachel.x + 7, kachel.y), leiste: leiste, zeit: t0 + 22)
        XCTAssertEqual(a.treffer?.zone, .mittleresDrittel)
        a.bewegen(zeiger: kachel, leiste: leiste, zeit: t0 + 23)
        XCTAssertEqual(a.treffer?.zone, .mittleresDrittel, "einmal bewegt genügt")
    }

    func testDurchfahrenOeffnetNicht() {
        var a = gezogen(bei: fern)
        a.bewegen(zeiger: mitte(leiste.griff), leiste: leiste, zeit: t0 + 0.1)
        a.bewegen(zeiger: p(1300, 60), leiste: leiste, zeit: t0 + 0.2)
        XCTAssertEqual(a.bewegen(zeiger: mitte(leiste.griff), leiste: leiste, zeit: t0 + 0.3), .griff, "Zeit beginnt von vorn")
    }

    func testStillhaltenOeffnet() {
        var a = gezogen(bei: fern)
        XCTAssertEqual(a.naechstePruefung!, t0 + 0.5, accuracy: 0.001)
        XCTAssertEqual(a.bewegen(zeiger: p(303, 702), leiste: leiste, zeit: t0 + 0.4), .griff)
        XCTAssertEqual(a.bewegen(zeiger: p(303, 702), leiste: leiste, zeit: a.naechstePruefung!), .offen, "Zittern unter 4 pt zählt als still")
    }

    func testBewegungOeffnetNicht() {
        var a = gezogen(bei: fern)
        // Langsam, aber stetig: 2 pt alle 50 ms.
        for i in 1...100 {
            XCTAssertEqual(a.bewegen(zeiger: p(300 + CGFloat(i) * 2, 700), leiste: leiste, zeit: t0 + Double(i) * 0.05), .griff)
        }
    }

    func testAmRandKlapptNichtsAuf() {
        var a = gezogen(bei: fern)
        let rand = p(0, 500)
        for i in 1...20 {
            XCTAssertEqual(a.bewegen(zeiger: rand, leiste: leiste, zeit: t0 + Double(i) * 0.1, anRandzone: true), .griff)
        }
        XCTAssertNil(a.naechstePruefung)
        a.bewegen(zeiger: p(200, 500), leiste: leiste, zeit: t0 + 3)
        XCTAssertEqual(a.bewegen(zeiger: p(200, 500), leiste: leiste, zeit: a.naechstePruefung!), .offen, "abseits vom Rand wieder möglich")
    }

    func testRandzoneBrichtAnnaeherungAb() {
        var a = gezogen(bei: fern)
        let q = mitte(leiste.griff)
        a.bewegen(zeiger: q, leiste: leiste, zeit: t0 + 1)
        XCTAssertEqual(a.bewegen(zeiger: q, leiste: leiste, zeit: t0 + 1.2, anRandzone: true), .griff, "am Rand, obwohl die Zeit um ist")
        XCTAssertNil(a.naechstePruefung)
        a.bewegen(zeiger: q, leiste: leiste, zeit: t0 + 1.3)
        XCTAssertEqual(a.naechstePruefung!, t0 + 1.45, accuracy: 0.001, "danach von vorn")
    }

    func testRandzoneSchliesstOffeneLeisteNicht() {
        var a = offenDurchAnnaeherung()
        let oben = p(leiste.rahmen.midX, sichtbar.minY)
        XCTAssertTrue(leiste.haltezone.contains(oben))
        XCTAssertEqual(a.bewegen(zeiger: oben, leiste: leiste, zeit: t0 + 5, anRandzone: true), .offen)
        XCTAssertNil(a.treffer, "am Rand gilt der Rand")
        // Weit weg am Rand geht sie wie sonst auch zu.
        a.bewegen(zeiger: p(0, 500), leiste: leiste, zeit: t0 + 6, anRandzone: true)
        XCTAssertEqual(a.bewegen(zeiger: p(0, 500), leiste: leiste, zeit: a.naechstePruefung!, anRandzone: true), .griff)
    }

    // MARK: - Ablauf: schließen

    private func offenDurchAnnaeherung() -> Leistenablauf {
        var a = gezogen(bei: fern)
        a.bewegen(zeiger: mitte(leiste.griff), leiste: leiste, zeit: t0)
        a.bewegen(zeiger: mitte(leiste.griff), leiste: leiste, zeit: a.naechstePruefung!)
        XCTAssertEqual(a.zustand, .offen)
        return a
    }

    private func offenDurchStillhalten(bei q: CGPoint) -> Leistenablauf {
        var a = gezogen(bei: q)
        a.bewegen(zeiger: q, leiste: leiste, zeit: a.naechstePruefung!)
        XCTAssertEqual(a.zustand, .offen)
        return a
    }

    func testSchliessenMitHysterese() {
        var a = offenDurchAnnaeherung()
        let l = leiste
        XCTAssertEqual(a.bewegen(zeiger: p(l.rahmen.midX, l.rahmen.maxY + 20), leiste: l, zeit: t0 + 5), .offen, "knapp daneben zählt als darauf")
        XCTAssertNil(a.naechstePruefung)

        let draussen = p(l.rahmen.midX, l.rahmen.maxY + 60)
        XCTAssertEqual(a.bewegen(zeiger: draussen, leiste: l, zeit: t0 + 6), .offen, "nicht sofort")
        XCTAssertEqual(a.naechstePruefung!, t0 + 6.25, accuracy: 0.001)
        a.bewegen(zeiger: mitte(l.rahmen), leiste: l, zeit: t0 + 6.2)
        XCTAssertNil(a.naechstePruefung, "zurück auf der Leiste: Frist verfällt")
        a.bewegen(zeiger: draussen, leiste: l, zeit: t0 + 6.3)
        XCTAssertEqual(a.bewegen(zeiger: draussen, leiste: l, zeit: t0 + 6.5), .offen, "Frist beginnt von vorn")
        XCTAssertEqual(a.bewegen(zeiger: draussen, leiste: l, zeit: a.naechstePruefung!), .griff)
    }

    func testGnadenfristNachStillhalten() {
        var a = offenDurchStillhalten(bei: fern)
        XCTAssertEqual(a.naechstePruefung!, t0 + 2.0, accuracy: 0.001)
        XCTAssertEqual(a.bewegen(zeiger: fern, leiste: leiste, zeit: t0 + 1.9), .offen, "Zeit zum Hinfahren")
        XCTAssertEqual(a.bewegen(zeiger: fern, leiste: leiste, zeit: a.naechstePruefung!), .griff, "niemand kommt: wieder zu")
    }

    func testLangsamesHinfahrenHaeltOffen() {
        var a = offenDurchStillhalten(bei: fern)
        let ziel = mitte(leiste.gruppen[3].rahmen)
        // Fünf Sekunden Weg, weit länger als die Gnadenfrist.
        for i in 1...50 {
            let s = CGFloat(i) / 50
            let q = p(fern.x + (ziel.x - fern.x) * s, fern.y + (ziel.y - fern.y) * s)
            XCTAssertEqual(a.bewegen(zeiger: q, leiste: leiste, zeit: t0 + 0.6 + Double(i) * 0.1), .offen, "Schritt \(i)")
        }
        XCTAssertNil(a.naechstePruefung, "angekommen")
        // Ab jetzt gilt die normale, kurze Frist.
        a.bewegen(zeiger: fern, leiste: leiste, zeit: t0 + 10)
        XCTAssertEqual(a.naechstePruefung!, t0 + 10.25, accuracy: 0.001)
    }

    func testWegfahrenVerlaengertNicht() {
        var a = offenDurchStillhalten(bei: fern)
        for i in 1...14 { a.bewegen(zeiger: p(300, 700 + CGFloat(i) * 10), leiste: leiste, zeit: t0 + 0.5 + Double(i) * 0.1) }
        XCTAssertEqual(a.zustand, .offen)
        XCTAssertEqual(a.bewegen(zeiger: p(300, 850), leiste: leiste, zeit: t0 + 2.01), .griff)
    }

    // MARK: - Ablauf: keine Schleife

    /// Lässt den Zeiger liegen und folgt nur `naechstePruefung`, wie der Aufrufer.
    private func oeffnungen(_ a: inout Leistenablauf, liegenBei q: CGPoint) -> Int {
        var anzahl = 0
        for _ in 0..<50 {
            guard let t = a.naechstePruefung else { return anzahl }
            let vorher = a.zustand
            if a.bewegen(zeiger: q, leiste: leiste, zeit: t) == .offen && vorher != .offen { anzahl += 1 }
        }
        XCTFail("kommt nie zur Ruhe")
        return anzahl
    }

    func testLiegenBleibenOeffnetNurEinmal() {
        var a = gezogen(bei: fern)
        XCTAssertEqual(oeffnungen(&a, liegenBei: fern), 1)
        XCTAssertEqual(a.zustand, .griff)

        // Kleines Rücken reicht nicht, ein deutliches Stück schon.
        a.bewegen(zeiger: p(320, 700), leiste: leiste, zeit: t0 + 100)
        XCTAssertEqual(oeffnungen(&a, liegenBei: p(320, 700)), 0)
        a.bewegen(zeiger: p(400, 700), leiste: leiste, zeit: t0 + 200)
        XCTAssertEqual(oeffnungen(&a, liegenBei: p(400, 700)), 1, "neu gehalten: geht wieder auf")
    }

    func testNachVerlassenLiegenBleibenOeffnetNicht() {
        var a = offenDurchAnnaeherung()
        let q = p(leiste.rahmen.midX, leiste.rahmen.maxY + 40)
        a.bewegen(zeiger: q, leiste: leiste, zeit: t0 + 5)
        XCTAssertEqual(oeffnungen(&a, liegenBei: q), 0)
        XCTAssertEqual(a.zustand, .griff)
        // Zurück zum Griff geht immer.
        a.bewegen(zeiger: mitte(leiste.griff), leiste: leiste, zeit: t0 + 50)
        XCTAssertEqual(a.bewegen(zeiger: mitte(leiste.griff), leiste: leiste, zeit: a.naechstePruefung!), .offen)
    }

    func testAnnaeherungszoneBleibtStabilOffen() {
        for f in flaechen {
            let l = Leiste(arbeitsflaeche: f)
            let z = l.annaeherungszone
            for q in [p(z.minX, z.minY), p(z.maxX - 1, z.minY), p(z.minX, z.maxY - 1), p(z.maxX - 1, z.maxY - 1)] {
                var a = Leistenablauf()
                a.beginnen(zeiger: p(z.minX - 50, z.maxY + 50), leiste: l, zeit: t0)
                a.bewegen(zeiger: q, leiste: l, zeit: t0)
                XCTAssertEqual(a.bewegen(zeiger: q, leiste: l, zeit: a.naechstePruefung!), .offen)
                a.bewegen(zeiger: q, leiste: l, zeit: t0 + 1)
                XCTAssertNil(a.naechstePruefung, "bleibt offen (\(f))")
            }
        }
    }

    func testBildschirmwechselBeginntBeimGriff() {
        var a = offenDurchAnnaeherung()
        let andere = Leiste(arbeitsflaeche: r(-1080, -411, 1080, 1895))
        let q = p(-500, 900)
        XCTAssertEqual(a.bewegen(zeiger: q, leiste: andere, zeit: t0 + 1), .griff, "offene Leiste springt nicht mit")
        XCTAssertEqual(a.naechstePruefung!, t0 + 1.5, accuracy: 0.001)
        XCTAssertEqual(a.bewegen(zeiger: q, leiste: andere, zeit: a.naechstePruefung!), .offen, "Stillhalten zählt dort neu")
    }

    // MARK: - Ablegen: das Layout gilt genau, Nachbarn weichen

    private func zone(_ z: Zone, abstand: CGFloat = 0) -> CGRect { Layout.rechteck(fuer: z, in: sichtbar, abstand: abstand) }

    /// Wohin die Nachbarn rücken, wenn `z` genau eingenommen wird (nil = bleibt).
    private func nach(_ z: Zone, _ nachbarn: [CGRect], abstand: CGFloat = 0) -> [CGRect?] {
        let w = Trennlinie.weichen(vor: zone(z, abstand: abstand), zone: z, nachbarn: nachbarn, sichtbar: sichtbar, abstand: abstand)
        return nachbarn.indices.map { i in w.first { $0.index == i }?.rahmen }
    }

    func testZweiDrittelGegenHalbenNachbarn() {
        XCTAssertEqual(nach(.linkeZweiDrittel, [zone(.rechteHaelfte)]), [zone(.rechtesDrittel)])
        XCTAssertEqual(nach(.rechteZweiDrittel, [zone(.linkeHaelfte)]), [zone(.linkesDrittel)])
        XCTAssertEqual(nach(.linkeZweiDrittel, [zone(.rechteZweiDrittel)]), [zone(.rechtesDrittel)])
        XCTAssertEqual(nach(.linkeZweiDrittel, [zone(.rechteHaelfte, abstand: 8)], abstand: 8), [zone(.rechtesDrittel, abstand: 8)], "mit Fuge")
        // Zwei Viertel übereinander weichen beide zur Seite.
        let viertel = nach(.linkeZweiDrittel, [zone(.obenRechts), zone(.untenRechts)])
        XCTAssertEqual(viertel.map { $0?.minX }, [1008, 1008])
        XCTAssertEqual(viertel.map { $0?.height }, [zone(.obenRechts).height, zone(.untenRechts).height])
    }

    func testHaelfteNebenDrittelLaesstLuecke() {
        XCTAssertEqual(nach(.linkeHaelfte, [zone(.rechtesDrittel)]), [nil], "nichts ragt hinein: niemand rückt")
        XCTAssertEqual(nach(.linkeHaelfte, [zone(.rechteZweiDrittel)]), [zone(.rechteHaelfte)])
        XCTAssertEqual(nach(.linkesDrittel, [zone(.rechteHaelfte)]), [nil])
        XCTAssertEqual(nach(.linkeHaelfte, [zone(.rechteHaelfte)]), [nil], "passt schon")
    }

    func testViertelNebenHaelfte() {
        XCTAssertEqual(nach(.obenLinks, [zone(.rechteHaelfte)]), [nil])
        XCTAssertEqual(nach(.obenLinks, [zone(.rechteZweiDrittel)]), [zone(.rechteHaelfte)])
        XCTAssertEqual(nach(.obenLinks, [zone(.linkeHaelfte)]), [nil], "die Hälfte darunter wird nicht geviertelt")
        let hoch = r(0, 400, 756, 582)
        XCTAssertEqual(nach(.obenLinks, [hoch]), [zone(.untenLinks)], "unteres Fenster ragt über die Mitte")
        XCTAssertEqual(nach(.obereHaelfte, [r(0, 400, 1512, 582)]), [zone(.untereHaelfte)])
    }

    func testMittleresDrittel() {
        XCTAssertEqual(nach(.mittleresDrittel, [zone(.linkeHaelfte), zone(.rechteHaelfte)]), [zone(.linkesDrittel), zone(.rechtesDrittel)])
        XCTAssertEqual(nach(.mittleresDrittel, [zone(.linkesDrittel), zone(.rechtesDrittel)]), [nil, nil])
    }

    func testUnbeteiligteBleibenStehen() {
        let halb = zone(.rechteHaelfte), frei = r(700, 200, 500, 400)
        XCTAssertEqual(nach(.linkeZweiDrittel, [frei]), [nil], "frei stehend")
        XCTAssertEqual(nach(.linkeZweiDrittel, [zone(.maximieren)]), [nil], "maximiert dahinter")
        XCTAssertEqual(nach(.linkeZweiDrittel, [zone(.maximieren), halb]), [nil, nil], "ganz verdeckt")
        XCTAssertEqual(nach(.linkeZweiDrittel, [halb, halb]), [zone(.rechtesDrittel), nil], "nur das vordere")
        XCTAssertEqual(nach(.maximieren, [halb]), [nil])
        // Ein schmaler Rest wäre unbenutzbar: lieber überlappen lassen.
        let klein = r(0, 25, 512, 300)
        XCTAssertTrue(Trennlinie.weichen(vor: Layout.rechteck(fuer: .linkeZweiDrittel, in: klein), zone: .linkeZweiDrittel,
                                         nachbarn: [Layout.rechteck(fuer: .rechteHaelfte, in: klein)], sichtbar: klein).isEmpty)
    }

    /// Für jede Kachel und jeden eingerasteten Nachbarn: Wer rückt, steht danach
    /// ganz neben dem abgelegten Fenster und behält mindestens die halbe Fläche.
    func testWerWeichtUeberlapptNichtMehr() {
        for abstand in [CGFloat(0), 10] {
            for z in Zone.allCases {
                for n in Zone.allCases {
                    let vorher = zone(n, abstand: abstand)
                    guard let neu = nach(z, [vorher], abstand: abstand)[0] else { continue }
                    XCTAssertFalse(ueberlappen([zone(z, abstand: abstand), neu]), "\(z) neben \(n)")
                    XCTAssertTrue(vorher.contains(neu), "\(z) neben \(n): wird nur kleiner")
                    XCTAssertGreaterThanOrEqual(neu.width * neu.height, vorher.width * vorher.height * 0.48, "\(z) neben \(n)")
                }
            }
        }
    }

    // MARK: - Snap Assist nach der Leiste

    private func frei(_ zonen: [Zone], neben z: Zone, _ fenster: [CGRect]) -> [Zone] {
        Assist.freieZonen(zonen, neben: zone(z), in: sichtbar, abstand: 0, fenster: fenster)
    }

    func testFreieZonenNachDerLeiste() {
        XCTAssertEqual(frei([.rechtesDrittel], neben: .linkeZweiDrittel, []), [.rechtesDrittel])
        XCTAssertEqual(frei([.rechtesDrittel], neben: .linkeZweiDrittel, [zone(.rechtesDrittel)]), [], "Nachbar ist gewichen")
        XCTAssertEqual(frei([.rechtesDrittel], neben: .linkeZweiDrittel, [r(912, 37, 600, 945)]), [], "Nachbar kann nicht schmaler, füllt aber")
        XCTAssertEqual(frei([.rechtesDrittel], neben: .linkeZweiDrittel, [r(1008, 37, 504, 472), r(1008, 509, 504, 473)]), [], "zwei teilen sich die Zone")
        XCTAssertEqual(frei([.rechteHaelfte], neben: .linkeHaelfte, [zone(.rechtesDrittel)]), [.rechteHaelfte], "Drittel füllt die Hälfte nicht")
        XCTAssertEqual(frei([.obenRechts, .untenRechts, .untenLinks], neben: .obenLinks, [zone(.rechteHaelfte)]), [.untenLinks], "Hälfte füllt beide Viertel")
        XCTAssertEqual(frei([.obenRechts, .untenRechts, .untenLinks], neben: .obenLinks, [zone(.maximieren)]),
                       [.obenRechts, .untenRechts, .untenLinks], "maximiert dahinter belegt nichts")
        XCTAssertEqual(frei([.rechteHaelfte], neben: .linkeHaelfte, [zone(.maximieren), zone(.rechteHaelfte)]), [.rechteHaelfte], "verdeckt zählt nicht")
        XCTAssertEqual(frei([.rechteHaelfte], neben: .linkeHaelfte, [r(1000, 300, 350, 500), zone(.rechteHaelfte)]), [], "kleines Fenster davor stört nicht")
    }

    // MARK: - Ränder, die macOS gehören

    func testMacOSRaender() {
        let f = r(0, 0, 1512, 982)
        let punkte: [(CGPoint, seite: Bool, oben: Bool)] = [
            (p(0, 500), true, false), (p(1511, 500), true, false),       // Hälften
            (p(0, 981), true, false), (p(1511, 981), true, false),       // untere Ecken am seitlichen …
            (p(60, 981), true, false), (p(1450, 981), true, false),      // … und am unteren Rand
            (p(0, 60), true, false),                                     // obere Ecke, seitlich
            (p(0, 0), true, true), (p(1511, 0), true, true),             // genau in der Ecke
            (p(60, 0), true, true),                                      // obere Ecke, am oberen Rand
            (p(756, 0), false, true),                                    // voll
            (p(300, 981), false, false), (p(756, 981), false, false), (p(1200, 981), false, false), // Drittel
        ]
        for (q, seite, oben) in punkte {
            let t = Randerkennung().treffer(bei: q, bildschirm: f)!
            func gehoert(_ s: Bool, _ o: Bool) -> Bool { MacOSRaender(seiten: s, oben: o).uebernimmt(t, amOberenRand: q.y <= 5) }
            XCTAssertFalse(gehoert(false, false), "\(q)")
            XCTAssertEqual(gehoert(true, false), seite, "\(q) nur Seiten")
            XCTAssertEqual(gehoert(false, true), oben, "\(q) nur oben")
            XCTAssertEqual(gehoert(true, true), seite || oben, "\(q) beides")
        }
    }

    func testMenueleistenband() {
        let an = MacOSRaender(seiten: false, oben: true), aus = MacOSRaender(seiten: true, oben: false)
        XCTAssertTrue(an.anMenueleiste(p(756, 20), sichtbar: sichtbar))
        XCTAssertFalse(an.anMenueleiste(p(756, 37), sichtbar: sichtbar), "darunter beginnt die Leiste")
        XCTAssertFalse(aus.anMenueleiste(p(756, 20), sichtbar: sichtbar))
    }

    private func ueberlappen(_ rechtecke: [CGRect]) -> Bool {
        rechtecke.indices.contains { i in
            rechtecke[(i + 1)...].contains { let s = $0.intersection(rechtecke[i]); return !s.isNull && s.width > 0 && s.height > 0 }
        }
    }
}
