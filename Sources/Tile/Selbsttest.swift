#if DEBUG
import AppKit
import TileKern

/// `Tile --selbsttest [Bundle-ID]` – prüft am echten System, was sich von
/// außen nicht prüfen lässt: Rahmen setzen über die Bedienungshilfen, echtes
/// Ziehen mit der Maus (gepostete Ereignisse), Vorauswahl-Leiste, Vorschau-Lage, Snap Assist.
/// Ergebnis nach ~/Library/Logs/Tile/selbsttest.log, Exit-Code = Zahl der Fehlschläge.
///
/// Bewegt Maus und Fenster der Ziel-App (Standard: TextEdit) – nicht während
/// der Arbeit starten.
@MainActor
final class Selbsttest {
    private let schieber: Fensterschieber
    private let ziehen: Ziehen
    private let assist: SnapAssist
    private var zeilen: [String] = []
    private var fehler = 0

    init(schieber: Fensterschieber, ziehen: Ziehen, assist: SnapAssist) {
        self.schieber = schieber
        self.ziehen = ziehen
        self.assist = assist
    }

    func laufen(bundleID: String, nurRahmen: Bool, ohneMaus: Bool = false) {
        defer { beenden() }
        notiere("Tile-Selbsttest · \(Date())")
        guard Berechtigungen.bedienungshilfen else {
            pruefe(false, "Zugriff auf Bedienungshilfen erteilt")
            return
        }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
            pruefe(false, "\(bundleID) läuft")
            return
        }
        guard let f = AXFenster.fenster(von: app.processIdentifier).first(where: { $0.istStandardfenster && !$0.istMinimiert }),
              let original = f.rahmen, let id = f.fensterID else {
            pruefe(false, "\(bundleID) hat ein normales Fenster")
            return
        }
        let zeigerVorher = Bildschirme.zeiger()
        defer {
            schieber.setzeRahmen(original, fuer: f)
            CGWarpMouseCursorPosition(zeigerVorher)
        }
        notiere("Fenster \(id) „\(f.titel ?? "")“, Rahmen \(text(original))")
        let alle = Bildschirme.alle()
        for (i, b) in alle.enumerated() {
            notiere("Bildschirm \(i): Rahmen \(text(b.rahmen)), sichtbar \(text(b.sichtbar)), geteilte Ränder \(Geometrie.geteilteRaender(von: b.rahmen, unter: alle.map(\.rahmen)))")
        }
        guard let b = Bildschirme.fuer(original) else { return }
        f.fokussieren()
        warte(0.4)

        // Exakte Zonen prüfen – unabhängig davon, welche Fenster sonst noch offen sind.
        schieber.trennlinieAktiv = false

        // 1. Jede Zone direkt setzen und zurücklesen.
        notiere("— Rahmen setzen —")
        for z in Zone.allCases {
            schieber.einrasten(f, in: z, auf: b)
            warte(0.25)
            let soll = Layout.rechteck(fuer: z, in: b.sichtbar, abstand: schieber.abstand)
            let ist = f.rahmen ?? .null
            pruefe(Geometrie.ungefaehrGleich(soll, ist, toleranz: 1), "\(z.name): soll \(text(soll)), ist \(text(ist))")
        }
        if nurRahmen { return }

        // 2. Tastenkürzel-Aktionen am fokussierten Fenster – so wie ⌃⌥… sie auslöst.
        notiere("— Tastenkürzel —")
        let ausgang = CGRect(x: b.sichtbar.midX - 360, y: b.sichtbar.midY - 240, width: 720, height: 480).integral
        schieber.setzeRahmen(ausgang, fuer: f)
        schieber.gedaechtnis.vergessen(id)
        f.fokussieren()
        warte(0.4)
        // Pfeilfolgen wie unter Windows – jeder Schritt hat genau ein Ziel.
        let folge: [(Pfeil, Zone?, String)] = [
            (.rechts, .rechteHaelfte, "→"), (.hoch, .obenRechts, "→ ↑"), (.runter, .rechteHaelfte, "→ ↑ ↓"),
            (.runter, .untenRechts, "→ ↑ ↓ ↓"), (.links, .untenLinks, "… ←"),
            (.hoch, .linkeHaelfte, "… ↑"), (.links, .linkeHaelfte, "… ← bleibt"), (.rechts, .rechteHaelfte, "… →"),
            // Normal ↔ voll aus der Hälfte: ↑ Ecke, ↑ voll, ↓ zurück in die Ecke, ↓ Hälfte.
            (.hoch, .obenRechts, "… ↑"), (.hoch, .maximieren, "… ↑ ↑ = voll"), (.runter, .obenRechts, "… voll ↓ = zurück in die Ecke"),
            (.runter, .rechteHaelfte, "… ↓"),
            // Aus der Ecke mit dem Seitenpfeil zurück auf die ganze Hälfte.
            (.runter, .untenRechts, "… ↓"), (.rechts, .rechteHaelfte, "… Ecke unten rechts + → = Hälfte"),
            (.links, .linkeHaelfte, "… ←"), (.hoch, .obenLinks, "… ↑"), (.links, .linkeHaelfte, "… Ecke oben links + ← = Hälfte"),
        ]
        for (p, erwartet, text) in folge {
            schieber.ausfuehren(.pfeil(p))
            warte(0.3)
            if let z = erwartet {
                let soll = Layout.rechteck(fuer: z, in: b.sichtbar, abstand: schieber.abstand)
                pruefe(Geometrie.ungefaehrGleich(soll, f.rahmen ?? .null, toleranz: 1), "Pfeile \(text) = \(z.name): \(self.text(f.rahmen ?? .null))")
            }
        }
        schieber.setzeRahmen(ausgang, fuer: f)
        schieber.gedaechtnis.vergessen(id)
        warte(0.3)
        schieber.ausfuehren(.pfeil(.hoch))
        warte(0.3)
        let maxPfeil = Layout.rechteck(fuer: .maximieren, in: b.sichtbar, abstand: schieber.abstand)
        pruefe(Geometrie.ungefaehrGleich(maxPfeil, f.rahmen ?? .null, toleranz: 1), "frei + ↑ = maximiert: \(text(f.rahmen ?? .null))")
        schieber.ausfuehren(.pfeil(.runter))
        warte(0.3)
        pruefe(Geometrie.ungefaehrGleich(ausgang, f.rahmen ?? .null, toleranz: 2), "maximiert + ↓ = alte Größe: \(text(f.rahmen ?? .null))")
        // Voll + ↑ = grüner Knopf, ↓ = wieder voll, ↓ = wieder normal.
        schieber.ausfuehren(.pfeil(.hoch))
        warte(0.3)
        schieber.ausfuehren(.pfeil(.hoch))
        var imVollbild = false
        for _ in 0..<40 where !imVollbild {
            warte(0.1)
            imVollbild = f.istVollbild
        }
        pruefe(imVollbild, "voll + ↑ = macOS-Vollbild (grüner Knopf)")
        warte(1.0)
        f.fokussieren()
        warte(0.3)
        schieber.ausfuehren(.pfeil(.runter))
        var draussen = false
        for _ in 0..<40 where !draussen {
            warte(0.1)
            draussen = !f.istVollbild
        }
        warte(1.0)
        pruefe(draussen && Geometrie.ungefaehrGleich(maxPfeil, f.rahmen ?? .null, toleranz: 2),
               "Vollbild + ↓ = wieder voll: \(text(f.rahmen ?? .null))")
        schieber.ausfuehren(.pfeil(.runter))
        warte(0.3)
        pruefe(Geometrie.ungefaehrGleich(ausgang, f.rahmen ?? .null, toleranz: 2), "… ↓ = wieder normal: \(text(f.rahmen ?? .null))")

        // Ecke → voll → anderer Bildschirm → ⌃⌥↓: zurück in die Ecke, auf dem neuen Bildschirm.
        let schirme = Bildschirme.alle()
        if schirme.count > 1 {
            schieber.setzeRahmen(ausgang, fuer: f)
            schieber.gedaechtnis.vergessen(id)
            warte(0.3)
            for p in [Pfeil.rechts, .hoch, .hoch] { schieber.ausfuehren(.pfeil(p), fenster: f); warte(0.3) }
            schieber.ausfuehren(.naechsterBildschirm, fenster: f)
            warte(0.4)
            schieber.ausfuehren(.pfeil(.runter), fenster: f)
            warte(0.4)
            let r = f.rahmen ?? .null
            let drueben = Bildschirme.fuer(r)
            let ecke = drueben.map { Layout.rechteck(fuer: .obenRechts, in: $0.sichtbar) } ?? .null
            pruefe(drueben?.screen != b.screen && Geometrie.ungefaehrGleich(r, ecke, toleranz: 1),
                   "Ecke → voll → ⌃⌥⌘→ → ⌃⌥↓ = Ecke oben rechts auf dem anderen Bildschirm: \(text(r))")
            schieber.ausfuehren(.vorherigerBildschirm, fenster: f)
            warte(0.4)
        }

        // Von macOS maximiert (Tile kennt die Vorgeschichte nicht): ↓ führt trotzdem heraus.
        schieber.gedaechtnis.vergessen(id)
        schieber.setzeRahmen(maxPfeil, fuer: f)
        warte(0.3)
        schieber.ausfuehren(.pfeil(.runter))
        warte(0.3)
        let normal = f.rahmen ?? .null
        pruefe(normal.width < maxPfeil.width - 100 && abs(normal.midX - b.sichtbar.midX) <= 1,
               "fremd maximiert + ↓ = normale Größe mittig: \(text(normal))")
        // ⌃⌥↩ schaltet normal ↔ voll.
        schieber.ausfuehren(.einrasten(.maximieren))
        warte(0.3)
        pruefe(Geometrie.ungefaehrGleich(maxPfeil, f.rahmen ?? .null, toleranz: 1), "⌃⌥↩ = voll")
        schieber.ausfuehren(.einrasten(.maximieren))
        warte(0.3)
        pruefe(Geometrie.ungefaehrGleich(normal, f.rahmen ?? .null, toleranz: 2), "⌃⌥↩ nochmal = wieder normal: \(text(f.rahmen ?? .null))")
        schieber.ausfuehren(.zentrieren)
        warte(0.3)
        let mitte = f.rahmen ?? .null
        pruefe(abs(mitte.midX - b.sichtbar.midX) <= 1 && abs(mitte.midY - b.sichtbar.midY) <= 1, "⌃⌥C zentriert: \(text(mitte))")

        // Trennlinie: Ein zweites Fenster ragt wie eine App mit Mindestbreite 800 über die Mitte.
        if let zweites = AXFenster.fenster(von: app.processIdentifier).first(where: { $0.istStandardfenster && !$0.istMinimiert && $0.fensterID != id }),
           let zweitesOriginal = zweites.rahmen {
            notiere("— Trennlinie —")
            schieber.trennlinieAktiv = true
            defer { schieber.trennlinieAktiv = false }
            let v = b.sichtbar
            let breit = CGRect(x: v.maxX - 800, y: v.minY, width: 800, height: v.height)
            schieber.setzeRahmen(breit, fuer: zweites)
            zweites.nachVorne()
            warte(0.4)
            schieber.einrasten(f, in: .linkeHaelfte, auf: b)
            warte(0.3)
            let l = f.rahmen ?? .null
            pruefe(abs(l.maxX - breit.minX) <= 1 && l.minX == v.minX && abs(l.height - v.height) <= 1,
                   "linke Hälfte endet an der Kante des 800 pt breiten Fensters: \(text(l)) | \(text(zweites.rahmen ?? .null))")
            f.fokussieren()
            warte(0.3)
            schieber.ausfuehren(.pfeil(.hoch))
            warte(0.3)
            let ecke = f.rahmen ?? .null
            pruefe(abs(ecke.maxX - breit.minX) <= 1 && ecke.minY == v.minY && ecke.height < v.height / 2 + 2,
                   "an der Linie erkannt: ↑ = Ecke oben links bis zur Linie \(text(ecke))")
            schieber.setzeRahmen(zweitesOriginal, fuer: zweites)
            warte(0.3)
        }

        if ohneMaus {
            notiere("  Maus-Tests übersprungen (--ohne-maus)")
            return
        }

        // 3. Fugen: zwei Fenster links/rechts, Kante des linken ziehen → rechtes folgt.
        if let zweites = AXFenster.fenster(von: app.processIdentifier).first(where: { $0.istStandardfenster && !$0.istMinimiert && $0.fensterID != id }),
           let zweitesOriginal = zweites.rahmen {
            notiere("— Fugen —")
            defer { schieber.setzeRahmen(zweitesOriginal, fuer: zweites) }
            schieber.einrasten(f, in: .linkeHaelfte, auf: b)
            schieber.einrasten(zweites, in: .rechteHaelfte, auf: b)
            warte(0.4)
            guard let l = f.rahmen, let rr = zweites.rahmen else { return }
            pruefe(abs(l.maxX - rr.minX) <= 1, "links und rechts treffen sich an einer Linie: \(Int(l.maxX)) / \(Int(rr.minX))")
            f.fokussieren()
            warte(0.3)
            // Linie ziehen: erst 140 nach rechts, dann ganz weit nach links (bis an die
            // Mindestbreite des linken Fensters), dann ganz weit nach rechts.
            for (text, ziel) in [("140 pt nach rechts", l.maxX + 140), ("ganz weit nach links", b.sichtbar.minX + 20),
                                 ("ganz weit nach rechts", b.sichtbar.maxX - 20)] {
                guard let vorher = f.rahmen else { break }
                let griff = CGPoint(x: vorher.maxX - 1, y: vorher.midY)
                maus(.leftMouseDown, griff)
                warte(0.12)
                for i in 1...30 {
                    maus(.leftMouseDragged, CGPoint(x: griff.x + (ziel - griff.x) * CGFloat(i) / 30, y: griff.y))
                    warte(0.015)
                }
                warte(0.2)
                maus(.leftMouseUp, CGPoint(x: ziel, y: griff.y))
                warte(0.8)
                let l2 = f.rahmen ?? .null, r2 = zweites.rahmen ?? .null
                let halb = abs(l2.minX - b.sichtbar.minX) <= 1 && abs(r2.maxX - b.sichtbar.maxX) <= 1
                    && abs(l2.height - b.sichtbar.height) <= 1 && abs(r2.height - b.sichtbar.height) <= 1
                pruefe(halb && abs(l2.maxX - r2.minX) <= 2,
                       "Linie \(text): beide bleiben in der Halbansicht, Linie bei \(Int(l2.maxX)) – links \(self.text(l2)), rechts \(self.text(r2))")
            }
        } else {
            notiere("  Fugen übersprungen: kein zweites Fenster von \(bundleID)")
        }

        // 4. Vorauswahl-Leiste: zum Griff ziehen, warten bis sie aufklappt, auf einer
        // Kachel loslassen. Geht auch, solange macOS an den Rändern selbst kachelt.
        ziehen.erzwingen = true
        let start = CGRect(x: b.sichtbar.midX - 360, y: b.sichtbar.midY - 240, width: 720, height: 480).integral
        notiere("— Vorauswahl-Leiste —")
        let leiste = Leiste(arbeitsflaeche: b.sichtbar)
        if let kachel = leiste.gruppen.flatMap(\.kacheln).first(where: { $0.zone == .untenRechts }) {
            schieber.setzeRahmen(start, fuer: f)
            schieber.gedaechtnis.vergessen(id)
            warte(0.3)
            var offen = false, ueberFenster = false, vorschauDa = false
            ziehe(f, nach: CGPoint(x: kachel.rahmen.midX, y: kachel.rahmen.midY),
                  ueber: CGPoint(x: leiste.griff.midX, y: leiste.griff.midY), haltenBevorLoslassen: 0.3) {
                offen = self.ziehen.leistenpanel.istOffen
                ueberFenster = self.liegtUeber(self.ziehen.leistenpanel.fensterNummer, id)
                vorschauDa = self.ziehen.vorschau.sichtbar
            }
            warte(0.5)
            let soll = Layout.rechteck(fuer: kachel.zone, in: b.sichtbar, abstand: schieber.abstand)
            let ist = f.rahmen ?? .null
            pruefe(offen, "Leiste klappt am Griff auf")
            pruefe(ueberFenster, "Leiste liegt über dem gezogenen Fenster")
            pruefe(vorschauDa, "Vorschau erscheint über der Kachel")
            pruefe(Geometrie.ungefaehrGleich(soll, ist, toleranz: 1), "\(kachel.zone.name) über die Leiste: soll \(text(soll)), ist \(text(ist))")
            pruefe(!ziehen.leistenpanel.sichtbar, "Leiste ist nach dem Loslassen weg")
            if assist.istSichtbar { assist.schliessen(fokusZurueck: false); warte(0.3) }
        } else {
            notiere("  übersprungen: Bildschirm zu klein für die Leiste")
        }

        // Ab hier Einrasten am Rand – vollständig prüfbar nur, wenn macOS dort nicht selbst kachelt.
        guard !MacOSKachelung.ziehenAn else {
            notiere("  Rand-Tests übersprungen: macOS kachelt dort noch selbst, Tile hält sich zurück.")
            return
        }

        // 5. Echtes Ziehen an der Titelleiste.
        notiere("— Ziehen mit der Maus —")
        let r = b.rahmen
        let ziele: [(Zone, CGPoint)] = [
            (.linkeHaelfte, CGPoint(x: r.minX, y: r.midY)),
            (.rechteHaelfte, CGPoint(x: r.maxX - 1, y: r.midY)),
            (.maximieren, CGPoint(x: r.midX, y: r.minY)),
            (.obenLinks, CGPoint(x: r.minX, y: r.minY)),
            (.untenRechts, CGPoint(x: r.maxX - 1, y: r.maxY - 1)),
            (.mittleresDrittel, CGPoint(x: r.midX, y: r.maxY - 1)),
        ]
        let geteilt = Geometrie.geteilteRaender(von: b.rahmen, unter: alle.map(\.rahmen))
        for (z, punkt) in ziele {
            schieber.setzeRahmen(start, fuer: f)
            schieber.gedaechtnis.vergessen(id)
            warte(0.3)
            let rand = Randerkennung().treffer(bei: punkt, bildschirm: r)?.rand
            let verweilen = rand.map { geteilt.contains($0) } ?? false
            var vorschauGesehen = false
            var vorschauUnterFenster = false
            ziehe(f, nach: punkt, haltenBevorLoslassen: verweilen ? 0.6 : 0.3) {
                vorschauGesehen = self.ziehen.vorschau.sichtbar
                vorschauUnterFenster = self.liegtDirektUnter(self.ziehen.vorschau.fensterNummer, id)
            }
            warte(0.5)
            let soll = Layout.rechteck(fuer: z, in: b.sichtbar, abstand: schieber.abstand)
            let ist = f.rahmen ?? .null
            pruefe(vorschauGesehen, "\(z.name): Vorschau erscheint beim Ziehen")
            pruefe(vorschauUnterFenster, "\(z.name): Vorschau liegt direkt unter dem gezogenen Fenster")
            pruefe(Geometrie.ungefaehrGleich(soll, ist, toleranz: 1), "\(z.name) per Ziehen: soll \(text(soll)), ist \(text(ist))")
            if assist.istSichtbar {
                notiere("  Snap Assist offen mit \(assist.anzahlKarten) Fenstern")
                assist.schliessen(fokusZurueck: false)
                warte(0.3)
            }
        }

        // 6. Eingerastetes Fenster wegziehen → alte Größe.
        notiere("— Wegziehen —")
        schieber.setzeRahmen(start, fuer: f)
        schieber.gedaechtnis.vergessen(id)
        warte(0.3)
        ziehe(f, nach: CGPoint(x: r.minX, y: r.midY), haltenBevorLoslassen: geteilt.contains(.links) ? 0.6 : 0.3)
        warte(0.5)
        if assist.istSichtbar { assist.schliessen(fokusZurueck: false); warte(0.3) }
        ziehe(f, nach: CGPoint(x: r.midX, y: r.midY), haltenBevorLoslassen: 0.2)
        warte(0.5)
        let nachher = f.rahmen ?? .null
        pruefe(Geometrie.ungefaehrGleich(nachher.size, start.size, toleranz: 2), "Wegziehen holt die alte Größe zurück: \(text(nachher))")

        // 7. Erst nach oben (maximieren), dann dasselbe Fenster nach links.
        notiere("— Maximieren, dann nach links —")
        schieber.setzeRahmen(start, fuer: f)
        schieber.gedaechtnis.vergessen(id)
        warte(0.3)
        ziehe(f, nach: CGPoint(x: r.midX, y: r.minY), haltenBevorLoslassen: 0.3)
        warte(0.5)
        let maxSoll = Layout.rechteck(fuer: .maximieren, in: b.sichtbar, abstand: schieber.abstand)
        pruefe(Geometrie.ungefaehrGleich(maxSoll, f.rahmen ?? .null, toleranz: 1), "nach oben gezogen: maximiert \(text(f.rahmen ?? .null))")
        ziehe(f, nach: CGPoint(x: r.minX, y: r.midY), haltenBevorLoslassen: geteilt.contains(.links) ? 0.6 : 0.3)
        warte(0.5)
        if assist.istSichtbar { assist.schliessen(fokusZurueck: false); warte(0.3) }
        let linksSoll = Layout.rechteck(fuer: .linkeHaelfte, in: b.sichtbar, abstand: schieber.abstand)
        pruefe(Geometrie.ungefaehrGleich(linksSoll, f.rahmen ?? .null, toleranz: 1), "maximiertes Fenster nach links gezogen: linke Hälfte \(text(f.rahmen ?? .null))")
        ziehe(f, nach: CGPoint(x: r.maxX - 1, y: r.midY), haltenBevorLoslassen: geteilt.contains(.rechts) ? 0.6 : 0.3)
        warte(0.5)
        if assist.istSichtbar { assist.schliessen(fokusZurueck: false); warte(0.3) }
        let rechtsSoll = Layout.rechteck(fuer: .rechteHaelfte, in: b.sichtbar, abstand: schieber.abstand)
        pruefe(Geometrie.ungefaehrGleich(rechtsSoll, f.rahmen ?? .null, toleranz: 1), "dann nach rechts gezogen: rechte Hälfte \(text(f.rahmen ?? .null))")

        // 8. Snap Assist nach dem Einrasten, Esc schließt.
        notiere("— Snap Assist —")
        let anzahlAndere = Fensterkatalog.kandidaten(apps: Fensterkatalog.apps(), ausser: [id]).count
        let belegt = Fensterkatalog.sichtbareRahmen(ausser: [id])
        let frei = !Assist.freieFolgeZonen(nach: .linkeHaelfte, in: b.sichtbar, abstand: schieber.abstand, belegteRahmen: belegt).isEmpty
        notiere("  andere Fenster: \(anzahlAndere), rechte Hälfte frei: \(frei)")
        schieber.setzeRahmen(start, fuer: f)
        warte(0.3)
        let uhr = Date()
        ziehe(f, nach: CGPoint(x: r.minX, y: r.midY), haltenBevorLoslassen: geteilt.contains(.links) ? 0.6 : 0.3)
        var offen = false
        for _ in 0..<30 where !offen {
            warte(0.05)
            offen = assist.istSichtbar
        }
        if anzahlAndere > 0 && frei {
            pruefe(offen, "Snap Assist erscheint (\(assist.anzahlKarten) Fenster, nach \(Int(Date().timeIntervalSince(uhr) * 1000)) ms)")
            if offen {
                taste(53) // esc
                warte(0.5)
                pruefe(!assist.istSichtbar, "Esc schließt Snap Assist (Tastatur erreicht das Panel)")
            }
        } else {
            notiere("  übersprungen: keine anderen Fenster oder rechte Hälfte belegt")
            assist.schliessen(fokusZurueck: false)
        }
    }

    // MARK: Werkzeuge

    /// Zieht das Fenster an seiner Titelleiste zum Punkt (Oben-links-Raum) – mit
    /// echten Maus-Ereignissen, wie eine Hand es täte. `ueber`: dort erst kurz halten.
    private func ziehe(_ f: AXFenster, nach ziel: CGPoint, ueber halt: CGPoint? = nil, haltenBevorLoslassen: TimeInterval, waehrendHalten: (() -> Void)? = nil) {
        guard let r = f.rahmen else { return }
        let griff = CGPoint(x: r.midX, y: r.minY + 12)
        maus(.leftMouseDown, griff)
        warte(0.12)
        let schritte = 28
        var von = griff
        for station in [halt, ziel].compactMap({ $0 }) {
            for i in 1...schritte {
                let t = CGFloat(i) / CGFloat(schritte)
                let p = CGPoint(x: von.x + (station.x - von.x) * t, y: von.y + (station.y - von.y) * t)
                maus(.leftMouseDragged, p)
                warte(0.012)
            }
            if station == halt { warte(0.4) }
            von = station
        }
        // Am Ziel noch ein paar kleine Bewegungen, damit die Erkennung sicher feuert.
        for _ in 0..<3 {
            maus(.leftMouseDragged, ziel)
            warte(0.03)
        }
        warte(haltenBevorLoslassen)
        maus(.leftMouseDragged, ziel)
        warte(0.05)
        waehrendHalten?()
        maus(.leftMouseUp, ziel)
    }

    private func maus(_ typ: CGEventType, _ p: CGPoint) {
        CGEvent(mouseEventSource: nil, mouseType: typ, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
    }

    private func taste(_ code: CGKeyCode) {
        CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)?.post(tap: .cghidEventTap)
        CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false)?.post(tap: .cghidEventTap)
    }

    /// Liegt Fenster `oben` im Stapel irgendwo über `unten`?
    private func liegtUeber(_ oben: Int, _ unten: CGWindowID) -> Bool {
        let liste = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        let nummern = liste.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.intValue }
        guard let a = nummern.firstIndex(of: oben), let b = nummern.firstIndex(of: Int(unten)) else { return false }
        return a < b
    }

    /// Liegt Fenster `oben` im Stapel unmittelbar über `unten`? (Nur sichtbare
    /// Fenster mit echtem Inhalt zählen.)
    private func liegtDirektUnter(_ unten: Int, _ oben: CGWindowID) -> Bool {
        let liste = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        let nummern = liste.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.intValue }
        guard let a = nummern.firstIndex(of: Int(oben)), let b = nummern.firstIndex(of: unten) else { return false }
        return b == a + 1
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

    private func pruefe(_ ok: Bool, _ text: String) {
        if !ok { fehler += 1 }
        notiere((ok ? "✓ " : "✗ ") + text)
    }

    private func notiere(_ s: String) {
        zeilen.append(s)
        print(s)
    }

    private func text(_ r: CGRect) -> String {
        r.isNull ? "–" : "(\(Int(r.minX)), \(Int(r.minY)), \(Int(r.width))×\(Int(r.height)))"
    }

    private func beenden() {
        notiere(fehler == 0 ? "✓ Selbsttest bestanden" : "✗ \(fehler) Fehlschläge")
        let ordner = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Tile")
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        try? zeilen.joined(separator: "\n").appending("\n").write(to: ordner.appendingPathComponent("selbsttest.log"), atomically: true, encoding: .utf8)
        exit(Int32(min(fehler, 100)))
    }
}
#endif
