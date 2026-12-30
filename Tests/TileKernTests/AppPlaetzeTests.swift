import XCTest
@testable import TileKern

final class AppPlaetzeTests: XCTestCase {
    private let rahmen = CGRect(x: 100, y: 100, width: 600, height: 400)

    private func neuling() -> AppPlaetze.Neuling {
        .init(standardfenster: true, minimiert: false, vollbild: false, handAmWerk: false,
              rahmen: rahmen, vorhandene: [])
    }

    func testLesenUeberspringtKaputtes() {
        let gespeichert: [String: Any] = ["a.b": "obenLinks", "c.d": "gibtEsNicht", "e.f": 3, "": "maximieren"]
        XCTAssertEqual(AppPlaetze.lesen(gespeichert), ["a.b": .obenLinks])
        XCTAssertEqual(AppPlaetze.lesen(nil), [:])
        XCTAssertEqual(AppPlaetze.lesen("Unsinn"), [:])
        XCTAssertEqual(AppPlaetze.lesen(["a.b"]), [:])
    }

    func testSpeichernUndLesen() {
        let plaetze: [String: Zone] = ["a.b": .rechtesDrittel, "c.d": .maximieren]
        XCTAssertEqual(AppPlaetze.lesen(AppPlaetze.speicherform(plaetze)), plaetze)
    }

    func testBeobachtetWirdNurZugeordnetesOhneAusschluss() {
        let plaetze: [String: Zone] = ["a.b": .obenLinks, "ich": .maximieren]
        func b(_ id: String?, aus: Set<String> = []) -> Bool {
            AppPlaetze.beobachten(id, plaetze: plaetze, ausgeschlossen: aus, eigene: "ich")
        }
        XCTAssertTrue(b("a.b"))
        XCTAssertFalse(b("a.b", aus: ["a.b"]))
        XCTAssertFalse(b("ich"))
        XCTAssertFalse(b("x.y"))
        XCTAssertFalse(b(nil))
    }

    func testNurNormaleNeueFensterWerdenGesetzt() {
        XCTAssertTrue(AppPlaetze.setzen(neuling()))
        var n = neuling(); n.standardfenster = false
        XCTAssertFalse(AppPlaetze.setzen(n))
        n = neuling(); n.minimiert = true
        XCTAssertFalse(AppPlaetze.setzen(n))
        n = neuling(); n.vollbild = true
        XCTAssertFalse(AppPlaetze.setzen(n))
        n = neuling(); n.handAmWerk = true
        XCTAssertFalse(AppPlaetze.setzen(n))
    }

    func testNeuerTabBleibtLiegenVersetztesFensterNicht() {
        var n = neuling(); n.vorhandene = [rahmen]
        XCTAssertFalse(AppPlaetze.setzen(n))
        n.vorhandene = [rahmen.offsetBy(dx: 22, dy: 22)]
        XCTAssertTrue(AppPlaetze.setzen(n))
    }

    func testNachsetzenNurOhneNutzer() {
        let anderswo = rahmen.offsetBy(dx: 50, dy: 0)
        XCTAssertTrue(AppPlaetze.nachsetzen(erreicht: rahmen, jetzt: anderswo, nutzerAktiv: false))
        XCTAssertFalse(AppPlaetze.nachsetzen(erreicht: rahmen, jetzt: anderswo, nutzerAktiv: true))
        XCTAssertFalse(AppPlaetze.nachsetzen(erreicht: rahmen, jetzt: rahmen.offsetBy(dx: 2, dy: 0), nutzerAktiv: false))
    }
}
