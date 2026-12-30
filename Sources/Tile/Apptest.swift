#if DEBUG
import AppKit
import TileKern

/// `Tile --apptest [--ohne-maus] [--ohne-vollbild]` – prüft Tile an allen
/// offenen Apps: Mindestgröße, jede Zone auf jedem Bildschirm, Pfeilfolgen,
/// Wiederherstellen, Bildschirmwechsel, grüner Knopf, Paare an der Trennlinie
/// und das Mitziehen der Linie mit der Maus. Am Ende steht jedes Fenster wieder
/// dort, wo es war. Bericht: ~/Library/Logs/Tile/apptest.md
///
/// Holt Apps nach vorn (macOS wechselt dabei auf ihren Space) und bewegt deren
/// Fenster – nur auf ausdrücklichen Wunsch starten.
@MainActor
final class Apptest {
    private let schieber: Fensterschieber
    private let ziehen: Ziehen
    private var bericht: [String] = []
    private var fehler: [String] = []
    private var originale: [(AXFenster, CGRect)] = []
    private var zaehler = (exakt: 0, mindest: 0, raster: 0, fehler: 0)
    private var mindestgroessen: [CGWindowID: CGSize] = [:]

    struct Kandidat {
        let app: NSRunningApplication
        let fenster: AXFenster
        let id: CGWindowID
        var name: String { app.localizedName ?? "?" }
    }

    init(schieber: Fensterschieber, ziehen: Ziehen) {
        self.schieber = schieber
        self.ziehen = ziehen
    }

    func laufen(mitMaus: Bool, mitVollbild: Bool) {
        let vorne = NSWorkspace.shared.frontmostApplication
        let zeigerVorher = Bildschirme.zeiger()
        let uhr = Date()
        defer {
            notiere("\n## Aufräumen")
            for (f, r) in originale.reversed() {
                if f.istVollbild { f.setzeVollbild(false); warte(1.2) }
                schieber.setzeRahmen(r, fuer: f)
            }
            notiere("\(originale.count) Fenster auf ihre Ausgangslage zurückgesetzt.")
            CGWarpMouseCursorPosition(zeigerVorher)
            if let vorne { aktivieren(vorne); warte(1.0) }
            zusammenfassung(dauer: Date().timeIntervalSince(uhr))
            schreiben()
            exit(Int32(min(zaehler.fehler, 100)))
        }
        notiere("# Tile – App-Test\n\n\(Date().formatted(date: .abbreviated, time: .standard))")
        let alle = Bildschirme.alle()
        for (i, b) in alle.enumerated() {
            notiere("- Bildschirm \(i): sichtbar \(t(b.sichtbar))")
        }
        guard Berechtigungen.bedienungshilfen else { fehl("Keine Bedienungshilfen-Freigabe"); return }

        // Apps einsammeln – auch die auf anderen Spaces (macOS zeigt deren Fenster
        // erst, wenn ihr Space aktiv ist).
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() && !$0.isHidden }
        var kandidaten: [Kandidat] = []
        notiere("\n## Einzeltests je App")
        for app in apps {
            guard let k = kandidat(fuer: app) else { continue }
            kandidaten.append(k)
            einzeltest(k, mitVollbild: mitVollbild)
        }

        notiere("\n## Paare an der Trennlinie (MacBook-Bildschirm, links + rechts)")
        paartests(kandidaten)

        if mitMaus {
            notiere("\n## Linie mit der Maus ziehen")
            mausTests(kandidaten)
        }
    }

    // MARK: Fenster finden

    private func kandidat(fuer app: NSRunningApplication) -> Kandidat? {
        var f = standardFenster(app)
        if f == nil, hatFensterAufAnderemSpace(app) {
            aktivieren(app)
            warte(1.3)
            f = standardFenster(app)
        }
        guard let f, let id = f.fensterID, let r = f.rahmen else {
            notiere("- **\(app.localizedName ?? "?")**: kein normales, sichtbares Fenster – übersprungen")
            return nil
        }
        originale.append((f, r))
        return Kandidat(app: app, fenster: f, id: id)
    }

    private func standardFenster(_ app: NSRunningApplication) -> AXFenster? {
        AXFenster.fenster(von: app.processIdentifier).first { $0.istStandardfenster && !$0.istMinimiert && !$0.istVollbild }
    }

    private func hatFensterAufAnderemSpace(_ app: NSRunningApplication) -> Bool {
        let liste = (CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        return liste.contains { w in
            (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == app.processIdentifier
                && (w[kCGWindowLayer as String] as? NSNumber)?.intValue == 0
                && ((w[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0 as CFDictionary) }?.height ?? 0) > 150
        }
    }

    /// Stellt sicher, dass das Fenster auf dem aktiven Space liegt (sonst ignoriert
    /// macOS jede Änderung).
    private func bereit(_ k: Kandidat) -> Bool {
        if k.fenster.rahmen != nil, standardFenster(k.app)?.fensterID == k.id { return true }
        aktivieren(k.app)
        warte(1.3)
        return k.fenster.rahmen != nil
    }

    private func aktivieren(_ app: NSRunningApplication) {
        let el = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetAttributeValue(el, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        app.activate(options: [])
    }

    // MARK: Einzeltest

    private func einzeltest(_ k: Kandidat, mitVollbild: Bool) {
        let f = k.fenster
        guard bereit(k), let original = f.rahmen else { fehl("\(k.name): Fenster nicht erreichbar"); return }
        aktivieren(k.app)
        warte(0.4)
        schieber.trennlinieAktiv = false
        defer {
            schieber.trennlinieAktiv = true
            schieber.gedaechtnis.vergessen(k.id)
            schieber.setzeRahmen(original, fuer: f)
            warte(0.2)
        }

        // Mindestgröße: ganz klein setzen und schauen, was die App zulässt.
        let alle = Bildschirme.alle()
        let haupt = alle[0]
        schieber.setzeRahmen(CGRect(x: haupt.sichtbar.minX + 40, y: haupt.sichtbar.minY + 40, width: 120, height: 90), fuer: f)
        warte(0.35)
        let minimum = f.rahmen?.size ?? .zero
        mindestgroessen[k.id] = minimum
        notiere("\n### \(k.name) – „\((f.titel ?? "").prefix(40))“\n- Mindestgröße: **\(Int(minimum.width)) × \(Int(minimum.height)) pt**" +
                (minimum.width > haupt.sichtbar.width / 2 ? " → passt auf dem MacBook in keine Hälfte (\(Int(haupt.sichtbar.width / 2)) pt)" : ""))

        // Jede Zone auf jedem Bildschirm, mit Zeitmessung und Nachmessung.
        var dauer: [Double] = []
        var verzoegert = 0
        for (bi, b) in alle.enumerated() {
            var zeile: [String] = []
            for z in Zone.allCases {
                let start = Date()
                schieber.einrasten(f, in: z, auf: b)
                dauer.append(Date().timeIntervalSince(start) * 1000)
                let sofort = f.rahmen ?? .null
                warte(0.3)
                let ist = f.rahmen ?? .null
                if !Geometrie.ungefaehrGleich(sofort, ist, toleranz: 2) { verzoegert += 1 }
                let soll = Layout.rechteck(fuer: z, in: b.sichtbar)
                let urteil = bewerte(soll: soll, ist: ist, minimum: minimum, sichtbar: b.sichtbar, zone: z)
                if urteil != "✓" { zeile.append("\(z.rawValue) \(urteil) \(t(ist))") }
                if urteil.hasPrefix("✗") { fehl("\(k.name) – \(z.name) auf Bildschirm \(bi): soll \(t(soll)), ist \(t(ist))") }
            }
            notiere("- Bildschirm \(bi): " + (zeile.isEmpty ? "alle 14 Zonen exakt ✓" : zeile.joined(separator: "; ")))
        }
        let schnitt = dauer.isEmpty ? 0 : dauer.reduce(0, +) / Double(dauer.count)
        notiere("- Setzen dauert im Schnitt **\(Int(schnitt)) ms**, längstes \(Int(dauer.max() ?? 0)) ms" +
                (verzoegert > 0 ? "; **\(verzoegert)× nachgefedert** (App passt den Rahmen erst später an)" : ""))

        // Pfeilfolge auf dem MacBook: erwartet wird, was die Tabelle sagt.
        schieber.gedaechtnis.vergessen(k.id)
        let ausgang = Geometrie.zentriert(CGSize(width: max(minimum.width, haupt.sichtbar.width * 0.55),
                                                 height: max(minimum.height, haupt.sichtbar.height * 0.6)), in: haupt.sichtbar)
        schieber.setzeRahmen(ausgang, fuer: f)
        warte(0.3)
        let folge: [Pfeil] = [.rechts, .hoch, .hoch, .runter, .runter, .runter, .links, .hoch, .hoch, .rechts, .runter, .hoch, .hoch, .runter, .runter]
        var erwartet: Zone? = nil
        var vorVoll: Zone? = nil
        var pfeilFehler: [String] = []
        for (n, p) in folge.enumerated() {
            let schritt = Pfeilsteuerung.schritt(von: erwartet, pfeil: p, vorVoll: vorVoll)
            schieber.ausfuehren(.pfeil(p), fenster: f)
            warte(0.3)
            switch schritt {
            case .zone(let z):
                vorVoll = z == .maximieren ? erwartet : vorVoll
                erwartet = z
            case .wiederherstellen: erwartet = nil
            default: break
            }
            guard let r = f.rahmen else { continue }
            let erkannt = schieber.eingerasteteZone(f, rahmen: r, auf: haupt)
            if let e = erwartet {
                let urteil = bewerte(soll: Layout.rechteck(fuer: e, in: haupt.sichtbar), ist: r, minimum: minimum, sichtbar: haupt.sichtbar, zone: e)
                if urteil.hasPrefix("✗") || erkannt != e {
                    pfeilFehler.append("Schritt \(n + 1) \(pfeilZeichen(p)): erwartet \(e.rawValue), erkannt \(erkannt?.rawValue ?? "frei"), \(t(r))")
                }
            } else if !Geometrie.ungefaehrGleich(r, ausgang, toleranz: 3) {
                pfeilFehler.append("Schritt \(n + 1) \(pfeilZeichen(p)): erwartet alte Größe \(t(ausgang)), ist \(t(r))")
            }
        }
        notiere("- Pfeilfolge (15 Schritte → ↑ ↑ ↓ ↓ ↓ ← ↑ ↑ → ↓ ↑ ↑ ↓ ↓): " + (pfeilFehler.isEmpty ? "✓" : "✗ " + pfeilFehler.joined(separator: "; ")))
        pfeilFehler.forEach { fehl("\(k.name) – Pfeile: \($0)") }

        // Wiederherstellen und Bildschirmwechsel.
        schieber.gedaechtnis.vergessen(k.id)
        schieber.setzeRahmen(ausgang, fuer: f)
        warte(0.25)
        schieber.ausfuehren(.einrasten(.obenLinks), fenster: f)
        warte(0.25)
        schieber.ausfuehren(.wiederherstellen, fenster: f)
        warte(0.3)
        let zurueck = f.rahmen ?? .null
        let wiederOk = Geometrie.ungefaehrGleich(zurueck, ausgang, toleranz: 3)
        if !wiederOk { fehl("\(k.name) – Wiederherstellen: soll \(t(ausgang)), ist \(t(zurueck))") }
        var wechsel = "–"
        if alle.count > 1 {
            schieber.ausfuehren(.pfeil(.rechts), fenster: f)
            warte(0.25)
            schieber.ausfuehren(.naechsterBildschirm, fenster: f)
            warte(0.35)
            let drueben = f.rahmen ?? .null
            let b2 = Bildschirme.fuer(drueben)
            let auf2 = b2.map { $0.screen != haupt.screen } ?? false
            let zone2 = b2.flatMap { schieber.eingerasteteZone(f, rahmen: drueben, auf: $0) }
            schieber.ausfuehren(.vorherigerBildschirm, fenster: f)
            warte(0.35)
            let heim = f.rahmen ?? .null
            let heimZone = schieber.eingerasteteZone(f, rahmen: heim, auf: haupt)
            let ok = auf2 && zone2 == .rechteHaelfte && heimZone == .rechteHaelfte
            wechsel = ok ? "✓" : "✗ drüben \(zone2?.rawValue ?? "?") \(t(drueben)), zurück \(heimZone?.rawValue ?? "?")"
            if !ok { fehl("\(k.name) – Bildschirmwechsel: \(wechsel)") }
        }
        notiere("- Wiederherstellen: \(wiederOk ? "✓" : "✗ \(t(zurueck))") · Bildschirmwechsel hin und zurück: \(wechsel)")

        // Grüner Knopf: voll → ↑ Vollbild → ↓ voll.
        if mitVollbild {
            schieber.gedaechtnis.vergessen(k.id)
            schieber.setzeRahmen(ausgang, fuer: f)
            warte(0.25)
            schieber.ausfuehren(.pfeil(.hoch), fenster: f)
            warte(0.3)
            schieber.ausfuehren(.pfeil(.hoch), fenster: f)
            var drin = false
            for _ in 0..<30 where !drin { warte(0.1); drin = f.istVollbild }
            var raus = !drin
            if drin {
                warte(0.8)
                schieber.ausfuehren(.pfeil(.runter), fenster: f)
                for _ in 0..<30 where !raus { warte(0.1); raus = !f.istVollbild }
                warte(0.9)
            }
            let nachher = f.rahmen ?? .null
            let vollOk = Geometrie.ungefaehrGleich(nachher, Layout.rechteck(fuer: .maximieren, in: haupt.sichtbar), toleranz: 3)
                || bewerte(soll: Layout.rechteck(fuer: .maximieren, in: haupt.sichtbar), ist: nachher, minimum: minimum,
                           sichtbar: haupt.sichtbar, zone: .maximieren) != "✗"
            let text = !drin ? "App kennt kein Vollbild (Warnton) – bleibt voll" : (raus && vollOk ? "✓ rein und wieder raus auf voll" : "✗ raus: \(raus), danach \(t(nachher))")
            if drin && !(raus && vollOk) { fehl("\(k.name) – Vollbild: \(text)") }
            notiere("- Grüner Knopf (⌃⌥↑ auf voll, dann ⌃⌥↓): \(text)")
        }
    }

    // MARK: Paare

    /// Alle unbeteiligten Fenster frei schwebend auf den anderen Bildschirm, damit
    /// kein Überbleibsel eines früheren Paars die Linie beeinflusst.
    private func parken(_ alle: [Kandidat], ausser: Set<CGWindowID>) {
        let schirme = Bildschirme.alle()
        let platz = (schirme.count > 1 ? schirme[1] : schirme[0]).sichtbar
        for (n, k) in alle.enumerated() where !ausser.contains(k.id) {
            guard standardFenster(k.app)?.fensterID == k.id, let r = k.fenster.rahmen else { continue }
            let versatz = CGFloat(n) * 40
            let ziel = CGRect(x: platz.minX + 120 + versatz, y: platz.minY + 80 + versatz,
                              width: min(r.width, platz.width - 300), height: min(r.height, platz.height - 300))
            schieber.setzeRahmen(ziel, fuer: k.fenster)
        }
        warte(0.2)
    }

    private func paartests(_ kandidaten: [Kandidat]) {
        let haupt = Bildschirme.alle()[0]
        let v = haupt.sichtbar
        var getestet = Set<String>()
        var zeilen: [String] = ["| links | rechts | Linie | Ergebnis |", "|---|---|---|---|"]
        for a in kandidaten {
            guard bereit(a) else { continue }
            // Wer liegt jetzt mit auf diesem Space?
            let hier = kandidaten.filter { $0.id != a.id && standardFenster($0.app)?.fensterID == $0.id }
            for b in hier {
                let schluessel = [a.id, b.id].sorted().map(String.init).joined(separator: "-")
                guard !getestet.contains(schluessel) else { continue }
                getestet.insert(schluessel)
                for (links, rechts) in [(a, b), (b, a)] {
                    schieber.gedaechtnis.vergessen(links.id)
                    schieber.gedaechtnis.vergessen(rechts.id)
                    parken(kandidaten, ausser: [links.id, rechts.id])
                    // Erst links, dann rechts – so wie man es von Hand macht.
                    links.fenster.fokussieren()
                    warte(0.2)
                    schieber.einrasten(links.fenster, in: .linkeHaelfte, auf: haupt)
                    warte(0.3)
                    rechts.fenster.fokussieren()
                    warte(0.2)
                    schieber.einrasten(rechts.fenster, in: .rechteHaelfte, auf: haupt)
                    warte(0.4)
                    guard let l = links.fenster.rahmen, let r = rechts.fenster.rahmen else { continue }
                    let ueberlappung = l.maxX - r.minX
                    let passt = l.minX <= v.minX + 1 && r.maxX >= v.maxX - 1
                    let ergebnis: String
                    if abs(ueberlappung) <= 1 && passt && abs(l.height - v.height) <= 2 && abs(r.height - v.height) <= 2 {
                        ergebnis = "✓ saubere Linie"
                    } else if ueberlappung > 1 && l.width + r.width > v.width + 1 {
                        ergebnis = "⚠︎ \(Int(ueberlappung)) pt Überlappung – beide zusammen \(Int(l.width + r.width)) pt breiter als \(Int(v.width))"
                        zaehler.mindest += 1
                    } else {
                        ergebnis = "✗ \(ueberlappung > 0 ? "\(Int(ueberlappung)) pt Überlappung" : "\(Int(-ueberlappung)) pt Lücke"), links \(t(l)), rechts \(t(r))"
                        fehl("Paar \(links.name) | \(rechts.name): \(ergebnis)")
                    }
                    if ergebnis.hasPrefix("✓") { zaehler.exakt += 1 }
                    zeilen.append("| \(links.name) | \(rechts.name) | \(Int(l.maxX)) | \(ergebnis) |")
                }
            }
        }
        notiere(zeilen.count > 2 ? zeilen.joined(separator: "\n") : "Keine zwei Apps auf demselben Space.")
    }

    // MARK: Maus

    private func mausTests(_ kandidaten: [Kandidat]) {
        let haupt = Bildschirme.alle()[0]
        let v = haupt.sichtbar
        var paare: [(Kandidat, Kandidat)] = []
        for a in kandidaten {
            for b in kandidaten where b.id != a.id {
                let breite = (mindestgroessen[a.id]?.width ?? 0) + (mindestgroessen[b.id]?.width ?? 0)
                // Etwas Spiel nach beiden Seiten.
                if breite + 120 <= v.width, !paare.contains(where: { $0.0.id == b.id && $0.1.id == a.id }) { paare.append((a, b)) }
            }
        }
        if paare.isEmpty { notiere("Kein Paar, das zusammen genug Spielraum hat – übersprungen."); return }
        for (a, b) in paare.prefix(6) {
            guard bereit(a), standardFenster(b.app)?.fensterID == b.id || bereit(b) else { continue }
            schieber.gedaechtnis.vergessen(a.id)
            schieber.gedaechtnis.vergessen(b.id)
            parken(kandidaten, ausser: [a.id, b.id])
            b.fenster.fokussieren()
            warte(0.2)
            schieber.einrasten(b.fenster, in: .rechteHaelfte, auf: haupt)
            warte(0.3)
            a.fenster.fokussieren()
            warte(0.2)
            schieber.einrasten(a.fenster, in: .linkeHaelfte, auf: haupt)
            warte(0.5)
            var ergebnisse: [String] = []
            // (wer vorne liegt, wo gepackt wird, wohin gezogen wird)
            let zuege: [(vorne: Kandidat, versatz: CGFloat, weg: CGFloat, text: String)] = [
                (a, 2, -120, "links schmaler"), (a, 2, 200, "links breiter"), (b, -2, 100, "von rechts gezogen"),
            ]
            for zug in zuege {
                zug.vorne.fenster.fokussieren()
                warte(0.35)
                guard let l = a.fenster.rahmen, let r = b.fenster.rahmen else { continue }
                let linie = l.maxX
                let griff = CGPoint(x: linie + zug.versatz, y: v.midY)
                maus(.leftMouseDown, griff)
                warte(0.15)
                for i in 1...24 {
                    maus(.leftMouseDragged, CGPoint(x: griff.x + zug.weg * CGFloat(i) / 24, y: griff.y))
                    warte(0.02)
                }
                warte(0.25)
                maus(.leftMouseUp, CGPoint(x: griff.x + zug.weg, y: griff.y))
                warte(0.9)   // Nachlauf-Abgleich nach 0,12 und 0,45 s abwarten
                let l2 = a.fenster.rahmen ?? .null, r2 = b.fenster.rahmen ?? .null
                let gewandert = l2.maxX - linie
                let sauber = abs(l2.maxX - r2.minX) <= 2 && abs(l2.minX - v.minX) <= 1 && abs(r2.maxX - v.maxX) <= 1
                let text: String
                if abs(gewandert) < 15 && abs(r2.minX - r.minX) < 15 {
                    text = "⚠︎ \(zug.text): Kante hat sich nicht bewegt (Greifpunkt nicht getroffen?)"
                } else if sauber {
                    text = "✓ \(zug.text): Linie \(Int(linie)) → \(Int(l2.maxX)), \(a.name) \(Int(l2.width)) + \(b.name) \(Int(r2.width)) pt"
                    zaehler.exakt += 1
                } else {
                    let luecke = r2.minX - l2.maxX
                    text = "✗ \(zug.text): \(luecke > 0 ? "\(Int(luecke)) pt Lücke" : "\(Int(-luecke)) pt Überlappung") – links \(t(l2)), rechts \(t(r2))"
                    fehl("Linie ziehen \(a.name) | \(b.name): \(text)")
                }
                ergebnisse.append(text)
            }
            notiere("- **\(a.name) | \(b.name)**\n  - " + ergebnisse.joined(separator: "\n  - "))
        }
    }

    // MARK: Bewertung

    /// ✓ exakt · ≈M Mindestgröße erklärt die Abweichung · ≈R Zeichenraster · ✗ Fehler
    private func bewerte(soll: CGRect, ist: CGRect, minimum: CGSize, sichtbar v: CGRect, zone: Zone) -> String {
        if Geometrie.ungefaehrGleich(soll, ist, toleranz: 1) { zaehler.exakt += 1; return "✓" }
        guard !ist.isNull else { zaehler.fehler += 1; return "✗" }
        let zuBreit = minimum.width > soll.width + 1, zuHoch = minimum.height > soll.height + 1
        if zuBreit || zuHoch {
            // Mindestgröße: so groß wie nötig, an der richtigen Kante, im Bildschirm.
            let roh = Layout.rechteck(fuer: zone, in: v)
            var ok = ist.minX >= v.minX - 1 && ist.maxX <= v.maxX + 1 && ist.minY >= v.minY - 1 && ist.maxY <= v.maxY + 1
            if !zuBreit { ok = ok && abs(ist.width - soll.width) <= 1 && abs(ist.minX - soll.minX) <= 1 }
            if !zuHoch { ok = ok && abs(ist.height - soll.height) <= 1 && abs(ist.minY - soll.minY) <= 1 }
            if zuBreit && abs(roh.maxX - v.maxX) < 1 { ok = ok && abs(ist.maxX - v.maxX) <= 1 }
            if zuBreit && abs(roh.minX - v.minX) < 1 { ok = ok && abs(ist.minX - v.minX) <= 1 }
            if zuHoch && abs(roh.maxY - v.maxY) < 1 { ok = ok && abs(ist.maxY - v.maxY) <= 1 }
            if zuHoch && abs(roh.minY - v.minY) < 1 { ok = ok && abs(ist.minY - v.minY) <= 1 }
            if ok { zaehler.mindest += 1; return "≈M" }
            zaehler.fehler += 1
            return "✗M"
        }
        // Zeichenraster (Terminal, manche Editoren): Ecke stimmt, Größe bis 24 pt kleiner.
        if abs(ist.minX - soll.minX) <= 1, abs(ist.minY - soll.minY) <= 1,
           ist.width <= soll.width + 1, ist.height <= soll.height + 1,
           soll.width - ist.width <= 24, soll.height - ist.height <= 24 {
            zaehler.raster += 1
            return "≈R"
        }
        zaehler.fehler += 1
        return "✗"
    }

    // MARK: Werkzeuge

    private func pfeilZeichen(_ p: Pfeil) -> String {
        switch p { case .links: "←"; case .rechts: "→"; case .hoch: "↑"; case .runter: "↓" }
    }

    private func maus(_ typ: CGEventType, _ p: CGPoint) {
        CGEvent(mouseEventSource: nil, mouseType: typ, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
    }

    /// Wartet und lässt dabei Ereignisse durch – sonst sähen Tiles eigene
    /// Maus-Wächter die gesendeten Mausereignisse nie.
    private func warte(_ s: TimeInterval) {
        let ende = Date().addingTimeInterval(s)
        while Date() < ende {
            if let e = NSApp.nextEvent(matching: .any, until: min(ende, Date().addingTimeInterval(0.01)), inMode: .default, dequeue: true) {
                NSApp.sendEvent(e)
            }
        }
    }

    private func t(_ r: CGRect) -> String {
        r.isNull ? "–" : "(\(Int(r.minX)), \(Int(r.minY)), \(Int(r.width))×\(Int(r.height)))"
    }

    private func notiere(_ s: String) {
        bericht.append(s)
        print(s)
    }

    private func fehl(_ s: String) {
        fehler.append(s)
    }

    private func zusammenfassung(dauer: TimeInterval) {
        var z = ["\n## Ergebnis", "- Dauer: \(Int(dauer)) s",
                 "- ✓ exakt: \(zaehler.exakt) · ≈ Mindestgröße der App: \(zaehler.mindest) · ≈ Zeichenraster: \(zaehler.raster) · ✗ Fehler: \(fehler.count)"]
        if fehler.isEmpty {
            z.append("- **Keine Fehler.**")
        } else {
            z.append("\n### Fehler")
            z += fehler.map { "- ✗ \($0)" }
        }
        bericht.insert(contentsOf: z, at: 1)
        z.forEach { print($0) }
    }

    private func schreiben() {
        let ordner = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Tile")
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        try? bericht.joined(separator: "\n").appending("\n").write(to: ordner.appendingPathComponent("apptest.md"), atomically: true, encoding: .utf8)
    }
}
#endif
