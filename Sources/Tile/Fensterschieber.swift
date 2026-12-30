import AppKit
import TileKern

/// Merkt sich, welche Fenster Tile eingerastet hat – wie groß sie vorher
/// waren und wo sie jetzt stehen. Daraus ergeben sich die Fugen: Eingerastete
/// Fenster auf demselben Bildschirm teilen sich ihre Kanten.
@MainActor
final class Einrastgedaechtnis {
    struct Eintrag {
        var vorher: CGRect
        var eingerastet: CGRect
        var zone: Zone?
        /// Die Zone davor – damit ⌃⌥↓ aus „voll“ genau dorthin zurückführt.
        var vorigeZone: Zone?
    }

    private var eintraege: [CGWindowID: Eintrag] = [:]
    private var reihenfolge: [CGWindowID] = []

    func merken(id: CGWindowID, vorher: CGRect, eingerastet: CGRect, zone: Zone?) {
        var vorher = vorher
        var vorigeZone: Zone?
        // Steht das Fenster noch dort, wo Tile es zuletzt hingesetzt hat, gilt
        // weiter die Größe von *vor* dem ersten Einrasten – links → oben links →
        // wiederherstellen landet wieder beim Original.
        if let alt = eintraege[id], Geometrie.ungefaehrGleich(alt.eingerastet, vorher, toleranz: 4) {
            vorher = alt.vorher
            // Gleiche Zone (z. B. nur anderer Bildschirm): die Kette davor bleibt.
            vorigeZone = alt.zone == zone ? alt.vorigeZone : alt.zone
        }
        eintraege[id] = Eintrag(vorher: vorher, eingerastet: eingerastet, zone: zone, vorigeZone: vorigeZone)
        reihenfolge.removeAll { $0 == id }
        reihenfolge.append(id)
        if reihenfolge.count > 300 { eintraege[reihenfolge.removeFirst()] = nil }
    }

    /// Neue Lage eines weiterhin eingerasteten Fensters (Fuge verschoben) –
    /// die Größe von vor dem Einrasten bleibt.
    func verschoben(_ id: CGWindowID, nach rahmen: CGRect, zone: Zone?) {
        eintraege[id]?.eingerastet = rahmen
        eintraege[id]?.zone = zone
    }

    func eintrag(_ id: CGWindowID) -> Eintrag? { eintraege[id] }

    func vergessen(_ id: CGWindowID) {
        eintraege[id] = nil
        reihenfolge.removeAll { $0 == id }
    }
}

/// Setzt Fensterrahmen und führt die Fensteraktionen aus.
@MainActor
final class Fensterschieber {
    let einstellungen: Einstellungen
    let gedaechtnis = Einrastgedaechtnis()

    init(einstellungen: Einstellungen) {
        self.einstellungen = einstellungen
    }

    var abstand: CGFloat { CGFloat(einstellungen.abstand) }

    /// Nur der Selbsttest schaltet das ab, um exakte Zonen zu prüfen.
    var trennlinieAktiv = true

    // MARK: Rahmen setzen

    /// Setzt den Rahmen und gibt zurück, was die App tatsächlich angenommen hat.
    @discardableResult
    func setzeRahmen(_ ziel: CGRect, fuer f: AXFenster) -> CGRect? {
        // Chrome, Electron & Co. animieren jede Größenänderung, solange eine
        // Bedienungshilfe „AXEnhancedUserInterface“ gesetzt hat – das macht das
        // Einrasten zäh. Für die Dauer des Setzens aus, danach wie vorher.
        let app = AXUIElementCreateApplication(f.pid)
        var erweitert: CFTypeRef?
        let warErweitert = AXUIElementCopyAttributeValue(app, "AXEnhancedUserInterface" as CFString, &erweitert) == .success
            && (erweitert as? NSNumber)?.boolValue == true
        if warErweitert { AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse) }
        defer { if warErweitert { AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue) } }

        // Erst so klein, dass das Fenster überall hinpasst, dann an die neue
        // Stelle, dann die volle Größe. Umgekehrt kappt macOS die Größe am alten
        // Bildschirm – „voll“ auf dem großen Monitor blieb so bei MacBook-Höhe.
        let alt = f.rahmen
        let schirmWechsel = alt.map { Bildschirme.fuer($0)?.screen != Bildschirme.fuer(ziel)?.screen } ?? false
        if let alt {
            let zwischen = CGSize(width: min(alt.width, ziel.width), height: min(alt.height, ziel.height))
            if !Geometrie.ungefaehrGleich(zwischen, alt.size, toleranz: 0.5) { f.setzeGroesse(zwischen) }
        }
        f.setzePosition(ziel.origin)
        f.setzeGroesse(ziel.size)
        var vorherIst: CGRect?
        for _ in 0..<2 {
            guard let ist = f.rahmen else { break }
            if abs(ist.minX - ziel.minX) > 1 || abs(ist.minY - ziel.minY) > 1 { f.setzePosition(ziel.origin) }
            // Deutlich kleiner als verlangt: macOS hat den Bildschirmwechsel noch
            // nicht verarbeitet – kurz warten, noch einmal. (Zeichenraster wie im
            // Terminal fehlt nur ein paar Punkt und zählt nicht.)
            guard schirmWechsel,
                  ziel.width - ist.width > 30 || ziel.height - ist.height > 30,
                  vorherIst.map({ !Geometrie.ungefaehrGleich($0, ist, toleranz: 1) }) ?? true else { break }
            vorherIst = ist
            usleep(50_000)
            f.setzeGroesse(ziel.size)
        }
        return f.rahmen
    }

    /// Leichter Weg für das Mitziehen an der Linie (viele Male pro Sekunde):
    /// wächst das Fenster, erst Lage dann Größe, sonst umgekehrt – so ragt es
    /// zwischendurch nie über den Bildschirmrand.
    func folgeRahmen(_ ziel: CGRect, fuer f: AXFenster, alt: CGRect) {
        if ziel.width > alt.width + 0.5 || ziel.height > alt.height + 0.5 {
            f.setzePosition(ziel.origin)
            f.setzeGroesse(ziel.size)
        } else {
            f.setzeGroesse(ziel.size)
            f.setzePosition(ziel.origin)
        }
    }

    /// Rastet ein Fenster in eine Zone ein und merkt sich die Größe davor.
    ///
    /// Trennlinie wie unter Windows: Steht auf der anderen Seite der Linie ein
    /// eingerastetes Fenster, dessen App nicht schmaler kann, endet die Zone an
    /// dessen Kante. Kann umgekehrt dieses Fenster nicht so schmal werden, rückt
    /// der Partner. Partner ist nur das vorderste Fenster direkt jenseits der
    /// Linie, das am Rand anliegt – sonst ist das Ziel genau die Zone.
    ///
    /// `exakt` (auf der Vorauswahl-Leiste abgelegt): Das gezeigte Layout gilt, die
    /// Trennlinie verschiebt das Ziel nicht. Stattdessen weichen die Nachbarn.
    ///
    /// `partnerRuecken: false` (fester Platz): Nur dieses Fenster wird bewegt.
    @discardableResult
    func einrasten(_ f: AXFenster, in zone: Zone, auf b: Bildschirm, vorher: CGRect? = nil, exakt: Bool = false,
                   partnerRuecken: Bool = true) -> CGRect {
        zuletztGerueckt = [:]
        let id = f.fensterID
        let alt = vorher ?? f.rahmen
        var ziel = Layout.rechteck(fuer: zone, in: b.sichtbar, abstand: abstand)
        // Mit Fuge liegen Fenster nicht am Rand an – die Linie gilt nur randlos.
        let nachbarn = trennlinieAktiv && (abstand == 0 || exakt) && zone != .maximieren
            ? Fensterkatalog.sichtbareFenster(auf: b, ausser: id, ausgeschlossen: Set(einstellungen.ausgeschlosseneApps))
            : []
        let partner = exakt ? [] : Trennlinie.partner(fuer: zone, nachbarn: nachbarn.map(\.rahmen), sichtbar: b.sichtbar).map { nachbarn[$0] }
        if !partner.isEmpty {
            let partnerIDs = Set(partner.map(\.id))
            let belegt = nachbarn.filter { !partnerIDs.contains($0.id) }.map(\.rahmen)
            ziel = Trennlinie.bisZurLinie(ziel, zone: zone, partner: partner.map(\.rahmen), sichtbar: b.sichtbar, belegt: belegt)
        }
        var ist = setzeRahmen(ziel, fuer: f)

        // Hat die App eine Mindestgröße, ragt das Fenster über die Zone hinaus.
        // Dann an der Bildschirmkante ausrichten statt darüber hinaus.
        if let i = ist, i.width > ziel.width + 1 || i.height > ziel.height + 1 {
            var o = i.origin
            // Ob die Zone den Bildschirmrand berührt, ohne Fuge gerechnet – mit Fuge
            // endet `ziel` um `abstand` davor, der Vergleich träfe sonst nie.
            let roh = Layout.rechteck(fuer: zone, in: b.sichtbar)
            if i.width > ziel.width + 1, abs(roh.maxX - b.sichtbar.maxX) < 1 { o.x = ziel.maxX - i.width }
            if i.height > ziel.height + 1, abs(roh.maxY - b.sichtbar.maxY) < 1 { o.y = ziel.maxY - i.height }
            if o != i.origin { f.setzePosition(o); ist = f.rahmen }
            Log.fenster.notice("App hat eine Mindestgröße: \((ist ?? i).size.debugDescription, privacy: .public)")
            // Die Linie wandert mit: Partner rücken bis zur Kante dieses Fensters.
            if let w = ist, partnerRuecken {
                for p in partner {
                    guard let neu = Trennlinie.partnerRueckt(p.rahmen, zone: zone, ist: w, sichtbar: b.sichtbar) else { continue }
                    rueckePartner(p, auf: neu, sichtbar: b.sichtbar)
                }
            }
        }
        if exakt {
            for (i, neu) in Trennlinie.weichen(vor: ist ?? ziel, zone: zone, nachbarn: nachbarn.map(\.rahmen), sichtbar: b.sichtbar, abstand: abstand) {
                rueckePartner(nachbarn[i], auf: neu, sichtbar: b.sichtbar)
            }
        }
        if let id, let alt {
            gedaechtnis.merken(id: id, vorher: alt, eingerastet: ist ?? ziel, zone: zone)
        }
        Log.fenster.notice("eingerastet \(zone.rawValue, privacy: .public): Ziel \(ziel.debugDescription, privacy: .public), erreicht \((ist ?? .null).debugDescription, privacy: .public)")
        return ziel
    }

    /// Wohin beim letzten Einrasten Nachbarn gerückt sind. Die Fensterliste des
    /// Systems hinkt kurz nach – Snap Assist fragt aber sofort, was noch frei ist.
    private(set) var zuletztGerueckt: [CGWindowID: CGRect] = [:]

    private func rueckePartner(_ p: Fensterkatalog.SichtbaresFenster, auf neu: CGRect, sichtbar: CGRect) {
        guard !einstellungen.istAusgeschlossen(pid: p.pid),
              let ax = AXFenster.fenster(von: p.pid).first(where: { $0.fensterID == p.id }) else { return }
        var erreicht = setzeRahmen(neu, fuer: ax) ?? neu
        if erreicht.width > neu.width + 1 || erreicht.height > neu.height + 1 {
            // Partner kann nicht so schmal: bleibt an seiner Bildschirmkante.
            let fest = Trennlinie.amRandVerankert(erreicht, vorher: p.rahmen, sichtbar: sichtbar)
            ax.setzePosition(fest.origin)
            erreicht = ax.rahmen ?? fest
            Log.fenster.notice("Partner kann nicht schmaler, bleibt am Rand: \(erreicht.debugDescription, privacy: .public)")
        } else {
            Log.fenster.notice("Partner rückt an die Linie: \(erreicht.debugDescription, privacy: .public)")
        }
        zuletztGerueckt[p.id] = erreicht
        gedaechtnis.verschoben(p.id, nach: erreicht, zone: gedaechtnis.eintrag(p.id)?.zone)
    }

    /// Steht das Fenster gerade in einer Zone? Erst geometrisch, dann über das
    /// Gedächtnis – Terminal & Co. runden auf Zeichenraster und treffen die Zone nie genau.
    func eingerasteteZone(_ f: AXFenster, rahmen: CGRect, auf b: Bildschirm) -> Zone? {
        if let z = Layout.zone(passendZu: rahmen, in: b.sichtbar, abstand: abstand, toleranz: 4) { return z }
        if let id = f.fensterID, let e = gedaechtnis.eintrag(id), let z = e.zone,
           Geometrie.ungefaehrGleich(e.eingerastet, rahmen, toleranz: 2) { return z }
        // Liegt es am Rand an (Linie verschoben, von macOS gekachelt, Mindestgröße),
        // zählt die Seite, an der es steht.
        let bereich = abstand > 0 ? b.sichtbar.insetBy(dx: abstand, dy: abstand) : b.sichtbar
        if let l = Raster.lage(von: rahmen, in: bereich) { return Raster.zone(l.spalte, l.zeile) }
        return nil
    }

    /// Aus welcher Zone kam ein maximiertes Fenster? `nil`, wenn es vorher frei
    /// war oder Tile es nicht maximiert hat.
    private func vorVoll(_ f: AXFenster, rahmen: CGRect) -> Zone? {
        guard let id = f.fensterID, let e = gedaechtnis.eintrag(id), e.zone == .maximieren,
              Geometrie.ungefaehrGleich(e.eingerastet, rahmen, toleranz: 4) else { return nil }
        return e.vorigeZone
    }

    /// Ein maximiertes Fenster wieder normal: auf die Größe von vorher – und hat
    /// macOS es maximiert (Doppelklick auf die Titelleiste, Ziehen nach oben),
    /// kennt Tile die nicht: dann eine normale Größe mittig.
    private func ausVollZurueck(_ f: AXFenster, rahmen: CGRect, auf b: Bildschirm) {
        if wiederherstellen(f) { return }
        let normal = CGSize(width: (b.sichtbar.width * 2 / 3).rounded(), height: (b.sichtbar.height * 3 / 4).rounded())
        setzeRahmen(Geometrie.zentriert(normal, in: b.sichtbar), fuer: f)
    }

    @discardableResult
    func wiederherstellen(_ f: AXFenster) -> Bool {
        guard let id = f.fensterID, let e = gedaechtnis.eintrag(id) else { return false }
        var ziel = e.vorher
        // Liegt der alte Rahmen auf keinem Bildschirm mehr (Monitor abgesteckt),
        // mittig auf den Bildschirm des Fensters.
        let sichtbar = Bildschirme.alle().contains { b in
            let s = b.sichtbar.intersection(ziel)
            return !s.isNull && s.width * s.height >= ziel.width * ziel.height * 0.3
        }
        if !sichtbar, let b = Bildschirme.fuer(f.rahmen ?? ziel) {
            ziel = Geometrie.zentriert(ziel.size, in: b.sichtbar)
        }
        setzeRahmen(ziel, fuer: f)
        gedaechtnis.vergessen(id)
        return true
    }

    // MARK: Aktionen (Tastenkürzel, Menü)

    struct Ergebnis {
        let fenster: AXFenster
        let zone: Zone
        let bildschirm: Bildschirm
    }

    /// Führt eine Aktion am Fenster mit dem Fokus aus. Liefert das Ergebnis,
    /// wenn ein Fenster in eine Zone eingerastet ist (für Snap Assist).
    /// `fenster`: nur für den App-Test – sonst gilt das Fenster mit dem Fokus.
    @discardableResult
    func ausfuehren(_ aktion: Fensteraktion, fenster: AXFenster? = nil) -> Ergebnis? {
        guard let f = fenster ?? AXFenster.fokussiertes(), let rahmen = f.rahmen, let b = Bildschirme.fuer(rahmen) else {
            NSSound.beep()
            return nil
        }
        if einstellungen.istAusgeschlossen(pid: f.pid) {
            Log.fenster.debug("Aktion für ausgeschlossene App ignoriert")
            return nil
        }
        // Im macOS-Vollbild (grüner Knopf) führen nur ⌃⌥↓ und ⌃⌥↩ heraus – zurück auf „voll“.
        // ⌃⌥⌘← / → nehmen den ganzen Vollbild-Schreibtisch mit auf den anderen Bildschirm.
        if f.istVollbild {
            switch aktion {
            case .pfeil(let p):
                if Pfeilsteuerung.schritt(von: nil, pfeil: p, imVollbild: true) == .vollbildVerlassen { f.setzeVollbild(false) }
            case .einrasten(.maximieren):
                f.setzeVollbild(false)
            case .naechsterBildschirm, .vorherigerBildschirm:
                guard let ziel = nachbarBildschirm(von: b, weiter: aktion == .naechsterBildschirm) else { NSSound.beep(); return nil }
                vollbildUmziehen(f, nach: ziel)
            default:
                NSSound.beep()
            }
            return nil
        }
        switch aktion {
        case .pfeil(let p):
            // Wie unter Windows: Das Ziel hängt nur davon ab, wo das Fenster steht.
            let jetzt = eingerasteteZone(f, rahmen: rahmen, auf: b)
            let schritt = Pfeilsteuerung.schritt(von: jetzt, pfeil: p, vorVoll: vorVoll(f, rahmen: rahmen))
            Log.fenster.notice("Pfeil \(String(describing: p), privacy: .public): steht \(jetzt?.rawValue ?? "frei", privacy: .public) → \(String(describing: schritt), privacy: .public)")
            switch schritt {
            case .zone(let zone):
                einrasten(f, in: zone, auf: b, vorher: rahmen)
                return Ergebnis(fenster: f, zone: zone, bildschirm: b)
            case .wiederherstellen:
                ausVollZurueck(f, rahmen: rahmen, auf: b)
            case .vollbild:
                if !f.setzeVollbild(true) { NSSound.beep() }  // App kennt kein Vollbild
            case .vollbildVerlassen:
                f.setzeVollbild(false)
            case .minimieren:
                f.setzeMinimiert(true)
            case .nichts:
                break
            }

        case .einrasten(let zone):
            // ⌃⌥↩ schaltet normal ↔ voll – zurück genau dorthin, wo es vorher war.
            if zone == .maximieren, eingerasteteZone(f, rahmen: rahmen, auf: b) == .maximieren {
                if let z = vorVoll(f, rahmen: rahmen), z != .maximieren {
                    einrasten(f, in: z, auf: b, vorher: rahmen)
                    return Ergebnis(fenster: f, zone: z, bildschirm: b)
                }
                ausVollZurueck(f, rahmen: rahmen, auf: b)
                return nil
            }
            einrasten(f, in: zone, auf: b, vorher: rahmen)
            return Ergebnis(fenster: f, zone: zone, bildschirm: b)

        case .zentrieren:
            let ziel = Geometrie.zentriert(rahmen.size, in: b.sichtbar)
            let ist = setzeRahmen(ziel, fuer: f)
            if let id = f.fensterID { gedaechtnis.merken(id: id, vorher: rahmen, eingerastet: ist ?? ziel, zone: nil) }

        case .wiederherstellen:
            if !wiederherstellen(f) { NSSound.beep() }

        case .naechsterBildschirm, .vorherigerBildschirm:
            guard let ziel = nachbarBildschirm(von: b, weiter: aktion == .naechsterBildschirm) else { NSSound.beep(); return nil }
            if let zone = eingerasteteZone(f, rahmen: rahmen, auf: b) {
                einrasten(f, in: zone, auf: ziel, vorher: rahmen)
                return Ergebnis(fenster: f, zone: zone, bildschirm: ziel)
            }
            setzeRahmen(Geometrie.uebertragen(rahmen, von: b.sichtbar, nach: ziel.sichtbar), fuer: f)
        }
        return nil
    }

    // MARK: Bildschirmwechsel

    /// Der Bildschirm daneben in Leserichtung (links → rechts, oben → unten),
    /// am Ende wieder von vorn. `nil` bei nur einem Bildschirm.
    private func nachbarBildschirm(von b: Bildschirm, weiter: Bool) -> Bildschirm? {
        let alle = Bildschirme.alle()
        guard alle.count > 1, let i = alle.firstIndex(where: { $0.screen == b.screen }) else { return nil }
        let ordnung = Geometrie.reihenfolge(alle.map(\.rahmen))
        guard let stelle = ordnung.firstIndex(of: i) else { return nil }
        let schritt = weiter ? 1 : -1
        return alle[ordnung[(stelle + schritt + ordnung.count) % ordnung.count]]
    }

    /// Läuft gerade ein Vollbild-Umzug? Dann zählen weitere Drücke nicht –
    /// sonst stolpern zwei Umzüge über dieselbe Animation.
    private var vollbildUmzugLaeuft = false

    /// Zieht ein Fenster im macOS-Vollbild samt seinem Schreibtisch auf einen
    /// anderen Bildschirm. Dafür gibt es keine öffentliche Schnittstelle – also
    /// genau das, was man sonst von Hand macht: Vollbild aus, Fenster rüber,
    /// Vollbild wieder an. macOS legt den neuen Vollbild-Schreibtisch auf den
    /// Bildschirm, auf dem das Fenster steht.
    ///
    /// Entscheidend ist das Warten: „Kein Vollbild mehr“ und die alte Größe meldet
    /// macOS schon zu Beginn der Animation. Fertig ist der Wechsel erst, wenn das
    /// Fenster wieder auf einem normalen Schreibtisch liegt – wer vorher schiebt
    /// oder das Vollbild wieder einschaltet, wird ignoriert.
    private func vollbildUmziehen(_ f: AXFenster, nach ziel: Bildschirm) {
        guard !vollbildUmzugLaeuft else { return }
        vollbildUmzugLaeuft = true
        let zielSchirm = ziel.screen
        Task { @MainActor in
            defer { vollbildUmzugLaeuft = false }
            guard f.setzeVollbild(false) else { NSSound.beep(); return }
            if f.fensterID != nil {
                guard await Self.warte(bis: { !f.istVollbild && f.schreibtisch == .normal }, hoechstens: 5) else {
                    Log.fenster.notice("Vollbild-Umzug: Fenster verlässt das Vollbild nicht")
                    NSSound.beep()
                    return
                }
            } else {
                // Fenster ohne Nummer: nur die Uhr bleibt.
                guard await Self.warte(bis: { !f.istVollbild }, hoechstens: 5) else { NSSound.beep(); return }
                try? await Task.sleep(for: .milliseconds(1200))
            }
            try? await Task.sleep(for: .milliseconds(100))

            guard let rahmen = f.rahmen, let jetzt = Bildschirme.fuer(rahmen) else { return }
            let schirm = Bildschirme.alle().first { $0.screen == zielSchirm } ?? ziel
            // Lage und Größe wie gehabt, nur auf dem anderen Bildschirm – verlässt
            // man dort später das Vollbild, steht das Fenster vernünftig da.
            if jetzt.screen != schirm.screen {
                setzeRahmen(Geometrie.uebertragen(rahmen, von: jetzt.sichtbar, nach: schirm.sichtbar), fuer: f)
            }
            let angekommen = await Self.warte(bis: { f.rahmen.flatMap { Bildschirme.fuer($0) }?.screen == schirm.screen }, hoechstens: 1)
            guard angekommen else {
                Log.fenster.notice("Vollbild-Umzug: Fenster ließ sich nicht verschieben")
                NSSound.beep()
                return
            }
            try? await Task.sleep(for: .milliseconds(100))

            // Nimmt die App das Vollbild nicht gleich an, noch einmal.
            var drin = false
            for _ in 0..<3 where !drin {
                f.setzeVollbild(true)
                drin = await Self.warte(bis: { f.istVollbild }, hoechstens: 1.5)
            }
            if drin, f.fensterID != nil {
                // Weitere Drücke erst, wenn der neue Vollbild-Schreibtisch steht.
                _ = await Self.warte(bis: { f.schreibtisch == .vollbild }, hoechstens: 3)
            }
            Log.fenster.notice("Vollbild-Umzug: \(drin ? "angekommen" : "Vollbild nicht angenommen", privacy: .public) auf \(schirm.rahmen.debugDescription, privacy: .public)")
            if !drin { NSSound.beep() }
        }
    }

    private static func warte(bis bedingung: () -> Bool, hoechstens sekunden: Double) async -> Bool {
        let ende = Date().addingTimeInterval(sekunden)
        while Date() < ende {
            if bedingung() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return bedingung()
    }
}
