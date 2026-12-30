import AppKit
import Combine
import TileKern

/// Beobachtet die Maus systemweit.
///
/// - Wird ein Fenster an einen Rand oder in eine Ecke gezogen, zeigt Tile die
///   Vorschau und rastet es beim Loslassen ein. Wo macOS selbst kachelt, hält
///   Tile sich heraus.
/// - Während des Ziehens steht oben die Vorauswahl-Leiste bereit; auf einer
///   ihrer Kacheln losgelassen, rastet das Fenster dort ein.
/// - Wird ein eingerastetes Fenster an seiner Kante größer gezogen, gehen die
///   eingerasteten Nachbarn an dieser Fuge live mit – wie unter Windows.
///
/// Verschieben oder Größe ändern? Das entscheidet die Stelle des Mausdrucks:
/// an der Fensterkante = Größe, sonst (Titelleiste, Inhalt) = Verschieben. Die
/// Fenstergröße allein taugt nicht – macOS und manche Apps ändern sie beim
/// Losziehen selbst.
@MainActor
final class Ziehen {
    private let einstellungen: Einstellungen
    private let schieber: Fensterschieber
    let vorschau = Vorschau()
    let leistenpanel = Leistenpanel()

    /// Nach jedem Einrasten durch Ziehen (für Snap Assist). Zuletzt: die übrigen
    /// Zonen des Layouts, wenn das Fenster auf der Leiste abgelegt wurde.
    var nachEinrasten: ((AXFenster, Zone, Bildschirm, [Zone]?) -> Void)?

    private struct Druck {
        let fenster: AXFenster
        let rahmen: CGRect
        let start: CGPoint
        let anDerKante: Bool
        /// Die Maus ist weit weg, das Fenster steht laut App noch: bis dahin weiter fragen.
        var nachfragenBis: TimeInterval?
        /// Oben in der Titelleiste (oder Werkzeugleiste) gepackt – nur dann ist
        /// Wegziehen „ein eingerastetes Fenster wieder frei machen“.
        var anTitelleiste: Bool { !anDerKante && start.y - rahmen.minY <= 60 }
    }

    private struct Bewegung {
        let fenster: AXFenster
        let fensterID: CGWindowID?
        /// Rahmen vor dem Ziehen – oder vor dem früheren Einrasten, wenn Tile
        /// das Fenster beim Wegziehen auf die alte Größe zurückgesetzt hat.
        let vorher: CGRect
        let bildschirme: [Bildschirm]
        /// Einmal je Zug gelesen.
        let macOS = MacOSRaender(seiten: MacOSKachelung.seitenAktiv, oben: MacOSKachelung.obenAktiv)
        /// Je Bildschirm eine, in derselben Reihenfolge; leer, wenn die Leiste aus ist.
        var leisten: [Leiste]
        var ablauf = Leistenablauf()
        var ziel: Ziel?
        var bildschirm: Bildschirm?
    }

    /// Worüber der Zeiger steht – dort rastet das Fenster beim Loslassen ein.
    private enum Ziel: Equatable {
        case rand(Randerkennung.Treffer)
        case leiste(Leiste.Treffer)

        var zone: Zone {
            switch self {
            case .rand(let t): t.zone
            case .leiste(let t): t.zone
            }
        }
    }

    /// Druck auf die Linie zwischen eingerasteten Fenstern.
    private struct Linienziehen {
        struct Teil {
            let id: CGWindowID
            let fenster: AXFenster
            let start: CGRect
            /// links bzw. oberhalb der Linie
            let vorne: Bool
        }
        let linie: Linienzug.Linie
        let teile: [Teil]
        let startZeiger: CGPoint
        let abstand: CGFloat
        /// Das Fenster, dessen Kante der Nutzer gerade zieht.
        var fuehrer: CGWindowID?
        var zuletztGesetzt: [CGWindowID: CGRect] = [:]
        /// Mitzieher, die an ihrer Mindestgröße hängen: ihre Kante an der Linie.
        var blockiert: [CGWindowID: CGFloat] = [:]
        /// Apps, deren AXEnhancedUserInterface während des Ziehens vorübergehend aus ist.
        var erweitertePIDs: Set<pid_t> = []
        var geprueftePIDs: Set<pid_t> = []
    }

    private enum Zustand {
        case ruhe
        case gedrueckt(Druck)
        case verschieben(Bewegung)
        case linie(Linienziehen)
        /// Text markieren, Ziehen im Inhalt, abgebrochen – bis zum Loslassen nichts tun.
        case uebergehen
    }

    /// Nur für den Selbsttest: Rand-Einrasten und Leiste an, ohne die Einstellungen anzufassen.
    var erzwingen = false
    private var eigenesZiehen: Bool { einstellungen.ziehenAktiv || erzwingen }
    private var leisteAn: Bool { einstellungen.leisteAktiv || erzwingen }

    /// So oft sieht Tile spätestens nach, ob überhaupt noch gezogen wird.
    private static let kontrollabstand: TimeInterval = 2
    /// So lange fragt Tile nach, wenn das Fenster der Maus nicht zu folgen scheint.
    private static let nachfragedauer: TimeInterval = 1

    private var zustand: Zustand = .ruhe
    private var waechter: [Any] = []
    private var escWaechter: Any?
    private var abos = Set<AnyCancellable>()
    private var verweilen: DispatchWorkItem?
    private var nachfrage: DispatchWorkItem?
    private var leistenwecker: (zeit: TimeInterval, arbeit: DispatchWorkItem)?
    private var letztePruefung: TimeInterval = 0
    private var letzterDruck: TimeInterval = -1
    private var generation = 0
    private var nachlaufErweitertePIDs: Set<pid_t> = []

    init(einstellungen: Einstellungen, schieber: Fensterschieber) {
        self.einstellungen = einstellungen
        self.schieber = schieber
    }

    var laeuft: Bool { !waechter.isEmpty }

    func starten() {
        guard waechter.isEmpty else { return }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp], handler: { [weak self] e in
            self?.verarbeite(e)
        }) { waechter.append(m) }
        einstellungen.$leisteAktiv
            .filter { !$0 }
            .sink { [weak self] _ in self?.leisteAbgeschaltet() }
            .store(in: &abos)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.bildschirmeGeaendert() }
            .store(in: &abos)
        if let b = Bildschirme.alle().first { leistenpanel.vorbereiten(Leiste(arbeitsflaeche: b.sichtbar)) }
        Log.ziehen.notice("Ziehen-Wächter gestartet")
    }

    func anhalten() {
        generation += 1
        waechter.forEach(NSEvent.removeMonitor)
        waechter = []
        abos = []
        erweiterteWiederherstellen(nachlaufErweitertePIDs)
        nachlaufErweitertePIDs = []
        zuruecksetzen()
    }

    private func verarbeite(_ e: NSEvent) {
        switch e.type {
        case .leftMouseDown:
            // Manche Wege liefern denselben Druck zweimal – nur einmal auswerten.
            guard e.timestamp != letzterDruck else { return }
            letzterDruck = e.timestamp
            gedrueckt()
        case .leftMouseDragged: gezogen()
        case .leftMouseUp: losgelassen()
        default: break
        }
    }

    // MARK: Maus gedrückt

    private func gedrueckt() {
        generation += 1
        erweiterteWiederherstellen(nachlaufErweitertePIDs)
        nachlaufErweitertePIDs = []
        zuruecksetzen()
        // Auch ohne Rand-Einrasten und Leiste wach: Mittellinie und Wegziehen gelten
        // für alle Fenster, die Tile per Tastenkürzel eingerastet hat.
        let e = einstellungen
        guard eigenesZiehen || leisteAn || e.fugenMitziehen || e.zuruecksetzenBeimWegziehen, AXIsProcessTrusted() else { return }
        let p = Bildschirme.zeiger()
        let unter = AXFenster.unter(p)
        if let unter, e.istAusgeschlossen(pid: unter.pid) {
            Log.ziehen.debug("Druck auf ausgeschlossene App ignoriert")
            return
        }
        // Auf der Linie zwischen zwei eingerasteten Fenstern? Dann folgt beim
        // Größeziehen das andere – egal, welches Fenster unter dem Zeiger liegt.
        if e.fugenMitziehen, let l = linieUnter(p) {
            zustand = .linie(l)
            return
        }
        guard let f = unter else { return }
        guard f.pid != getpid(), !e.istAusgeschlossen(pid: f.pid), f.istStandardfenster, !f.istVollbild, let r = f.rahmen else {
            Log.ziehen.debug("Druck auf kein normales Fenster")
            return
        }
        let kante = Geometrie.greiftKante(p, rahmen: r)
        zustand = .gedrueckt(Druck(fenster: f, rahmen: r, start: p, anDerKante: kante))
        Log.ziehen.debug("Druck auf Fenster \(r.debugDescription, privacy: .public), Kante: \(kante)")
    }

    // MARK: Maus gezogen

    private func gezogen() {
        switch zustand {
        case .gedrueckt(var d):
            // Höchstens alle 20 ms bei der App nachfragen, beim Nachfragen seltener.
            let jetzt = ProcessInfo.processInfo.systemUptime
            guard jetzt - letztePruefung > (d.nachfragenBis == nil ? 0.02 : 0.05) else { return }
            letztePruefung = jetzt
            let p = Bildschirme.zeiger()
            guard let r = d.fenster.rahmen else { zustand = .uebergehen; return }
            let bewegt = abs(r.minX - d.rahmen.minX) > 1 || abs(r.minY - d.rahmen.minY) > 1
            let groesser = !Geometrie.ungefaehrGleich(r.size, d.rahmen.size, toleranz: 1)
            if d.anDerKante && groesser {
                zustand = .uebergehen   // Größe ändern ohne Nachbarn an einer Linie
            } else if bewegt {
                // Titelleiste/Inhalt gepackt und das Fenster wandert: verschieben –
                // auch wenn sich dabei die Größe ändert (macOS holt bei manchen
                // Fenstern beim Losziehen die alte Größe zurück).
                beginneVerschieben(d, aktuell: r, zeiger: p)
            } else if d.nachfragenBis != nil || hypot(p.x - d.start.x, p.y - d.start.y) > 90 {
                // Im Inhalt gepackt: Text markieren. An der Titelleiste kann die App
                // bei schnellem Ziehen nur hinterherhinken – eine Weile weiter fragen.
                let bis = d.nachfragenBis ?? jetzt + Self.nachfragedauer
                guard d.anTitelleiste, jetzt < bis else {
                    Log.ziehen.notice("Maus 90 pt gezogen, Fenster steht – kein Fensterziehen")
                    zustand = .uebergehen
                    return
                }
                d.nachfragenBis = bis
                zustand = .gedrueckt(d)
                planeNachfrage()
            }
        case .verschieben(var b):
            aktualisiere(&b, nachVerweilen: false)
            zustand = .verschieben(b)
        case .linie(var l):
            let jetzt = ProcessInfo.processInfo.systemUptime
            guard jetzt - letztePruefung > 0.016 else { return }
            letztePruefung = jetzt
            linieNachziehen(&l)
        default:
            break
        }
    }

    /// Wer schnell zieht und dann stillhält, schickt keine Mausereignisse mehr –
    /// das Fenster kommt trotzdem erst jetzt an.
    private func planeNachfrage() {
        guard nachfrage == nil else { return }
        let arbeit = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.nachfrage = nil
            guard case .gedrueckt = self.zustand else { return }
            self.letztePruefung = 0
            self.gezogen()
        }
        nachfrage = arbeit
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: arbeit)
    }

    private func beginneVerschieben(_ d: Druck, aktuell r: CGRect, zeiger p: CGPoint) {
        guard !einstellungen.istAusgeschlossen(pid: d.fenster.pid) else {
            zustand = .uebergehen
            return
        }
        var vorher = d.rahmen
        let id = d.fenster.fensterID
        // Eingerastetes Fenster wird weggezogen: zurück auf die alte Größe.
        if einstellungen.zuruecksetzenBeimWegziehen, d.anTitelleiste, let id, let e = schieber.gedaechtnis.eintrag(id),
           Geometrie.ungefaehrGleich(e.eingerastet, d.rahmen, toleranz: 4) {
            let neu = Geometrie.zurueckgesetzt(alteGroesse: e.vorher.size, aktuell: r, zeiger: p)
            d.fenster.setzeGroesse(neu.size)
            d.fenster.setzePosition(neu.origin)
            vorher = e.vorher
            schieber.gedaechtnis.vergessen(id)
            Log.ziehen.notice("eingerastetes Fenster weggezogen → alte Größe \(neu.size.debugDescription, privacy: .public)")
        }
        // Weder Rand-Einrasten noch Leiste: Tile hat mit diesem Zug nichts mehr zu tun.
        guard eigenesZiehen || leisteAn else {
            zustand = .uebergehen
            return
        }
        Log.ziehen.notice("Verschieben erkannt")
        if escWaechter == nil {
            // Esc während des Ziehens: nicht einrasten.
            escWaechter = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in
                if e.keyCode == 53 { self?.abbrechen("mit Esc") }
            }
        }
        let schirme = Bildschirme.alle()
        var b = Bewegung(fenster: d.fenster, fensterID: id, vorher: vorher, bildschirme: schirme,
                         leisten: leisteAn ? schirme.map { Leiste(arbeitsflaeche: $0.sichtbar) } : [])
        if let i = Geometrie.bildschirmIndex(fuer: p, in: schirme.map(\.rahmen)), b.leisten.indices.contains(i) {
            b.ablauf.beginnen(zeiger: p, leiste: b.leisten[i], zeit: ProcessInfo.processInfo.systemUptime)
        }
        aktualisiere(&b, nachVerweilen: false)
        zustand = .verschieben(b)
    }

    // MARK: Linie zwischen Fenstern

    private func linieUnter(_ p: CGPoint) -> Linienziehen? {
        guard let b = Bildschirme.unter(p) else { return nil }
        let fenster = Fensterkatalog.sichtbareFenster(auf: b, ausser: nil, ausgeschlossen: Set(einstellungen.ausgeschlosseneApps))
            .filter { !einstellungen.istAusgeschlossen(pid: $0.pid) }
        let abstand = schieber.abstand
        guard let t = Linienzug.linie(bei: p, fenster: fenster.map(\.rahmen), sichtbar: b.sichtbar, abstand: abstand) else { return nil }
        var teile: [Linienziehen.Teil] = []
        for (i, vorne) in t.vorne.map({ ($0, true) }) + t.hinten.map({ ($0, false) }) {
            let w = fenster[i]
            guard let ax = AXFenster.fenster(von: w.pid, zeitlimit: 0.2).first(where: { $0.fensterID == w.id }) else { continue }
            teile.append(.init(id: w.id, fenster: ax, start: w.rahmen, vorne: vorne))
        }
        guard teile.contains(where: \.vorne), teile.contains(where: { !$0.vorne }) else { return nil }
        Log.ziehen.notice("Druck auf Linie \(t.linie.senkrecht ? "senkrecht" : "waagrecht", privacy: .public) bei \(Int(t.linie.lage)), \(teile.count) Fenster")
        return Linienziehen(linie: t.linie, teile: teile, startZeiger: p, abstand: abstand)
    }

    /// Wer seine Kante an der Linie bewegt, führt – alle anderen an der Linie folgen.
    private func linieNachziehen(_ l: inout Linienziehen) {
        var neueLage: CGFloat?
        for teil in l.teile where l.fuehrer == nil || teil.id == l.fuehrer {
            guard l.zuletztGesetzt[teil.id] == nil, let r = teil.fenster.rahmen else { continue }
            if Linienzug.verschoben(von: teil.start, jetzt: r, linie: l.linie, vorne: teil.vorne) {
                // Nur wenn noch nichts gezogen wird und oben an der Titelleiste
                // gepackt wurde, ist das ein echtes Verschieben. Sonst ist es ein
                // Ausreißer (Fenster an seiner Mindestgröße) – ignorieren, nie
                // das Fenster aus der Halbansicht werfen.
                let druck = Druck(fenster: teil.fenster, rahmen: teil.start, start: l.startZeiger, anDerKante: false)
                if l.fuehrer == nil && druck.anTitelleiste {
                    Log.ziehen.notice("an der Titelleiste neben der Linie gepackt: verschieben")
                    erweiterteWiederherstellen(l.erweitertePIDs)
                    zustand = .gedrueckt(druck)
                    letztePruefung = 0
                    gezogen()
                    return
                }
                Log.ziehen.notice("Ausreißer beim Linienzug ignoriert: \(r.debugDescription, privacy: .public), Start \(teil.start.debugDescription, privacy: .public)")
                continue
            }
            if let neu = Linienzug.neueLage(von: teil.start, jetzt: r, linie: l.linie, vorne: teil.vorne, abstand: l.abstand) {
                if l.fuehrer == nil { Log.ziehen.notice("Linie wird gezogen") }
                l.fuehrer = teil.id
                neueLage = neu
                break
            }
        }
        guard let neu = neueLage else {
            let p = Bildschirme.zeiger()
            if l.fuehrer == nil && hypot(p.x - l.startZeiger.x, p.y - l.startZeiger.y) > 90 {
                erweiterteWiederherstellen(l.erweitertePIDs)
                zustand = .uebergehen
            } else {
                zustand = .linie(l)
            }
            return
        }
        folgerAnpassen(&l, neu: neu)
        zustand = .linie(l)
    }

    /// Alle anderen Fenster an der Linie auf die neue Lage. Kann eines nicht so
    /// klein werden (Mindestgröße der App), bleibt es an seinem Rand stehen und
    /// merkt sich, wie weit die Linie höchstens gehen darf.
    private func folgerAnpassen(_ l: inout Linienziehen, neu: CGFloat) {
        for teil in l.teile where teil.id != l.fuehrer {
            // Nie schmaler als 120 pt – weiter darf die Linie für dieses Fenster nicht.
            let erlaubt = Linienzug.begrenzt(neu, fuer: teil.start, linie: l.linie, vorne: teil.vorne, abstand: l.abstand)
            guard let ziel = Linienzug.anLinie(teil.start, linie: l.linie, neu: erlaubt, vorne: teil.vorne, abstand: l.abstand) else { continue }
            var grenze: CGFloat? = abs(erlaubt - neu) > 0.5 ? erlaubt : nil
            let alt = l.zuletztGesetzt[teil.id] ?? teil.start
            if !Geometrie.ungefaehrGleich(alt, ziel, toleranz: 0.5) {
                let pid = teil.fenster.pid
                if !l.geprueftePIDs.contains(pid) {
                    l.geprueftePIDs.insert(pid)
                    let app = AXUIElementCreateApplication(pid)
                    var erweitert: CFTypeRef?
                    if AXUIElementCopyAttributeValue(app, "AXEnhancedUserInterface" as CFString, &erweitert) == .success,
                       (erweitert as? NSNumber)?.boolValue == true {
                        AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse)
                        l.erweitertePIDs.insert(pid)
                    }
                }
                schieber.folgeRahmen(ziel, fuer: teil.fenster, alt: alt)
                l.zuletztGesetzt[teil.id] = ziel
            }
            // Mindestgröße der App größer als verlangt: am Rand stehen lassen, Linie dort.
            if let ist = teil.fenster.rahmen, ist.width > ziel.width + 1 || ist.height > ziel.height + 1 {
                let fest = Linienzug.verankert(ist, start: teil.start, linie: l.linie, vorne: teil.vorne)
                if !Geometrie.ungefaehrGleich(fest, ist, toleranz: 0.5) { teil.fenster.setzePosition(fest.origin) }
                l.zuletztGesetzt[teil.id] = fest
                grenze = Linienzug.innereKante(fest, linie: l.linie, vorne: teil.vorne, abstand: l.abstand)
            }
            l.blockiert[teil.id] = grenze
        }
    }

    /// Beim Loslassen: Hängt ein Mitzieher an seiner Mindestgröße, rückt das
    /// gezogene Fenster zurück an seine Kante – eine saubere Linie statt Überlappung.
    private func fuehrerEinruecken(_ l: inout Linienziehen) {
        guard let fid = l.fuehrer, let fuehrer = l.teile.first(where: { $0.id == fid }),
              !l.blockiert.isEmpty, let r = fuehrer.fenster.rahmen else { return }
        let kante = Linienzug.innereKante(r, linie: l.linie, vorne: fuehrer.vorne, abstand: l.abstand)
        // Wer vorne hängt, kann nicht schmaler: Linie mindestens dort. Wer hinten hängt: höchstens dort.
        let teile = Dictionary(l.teile.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let untergrenze = l.blockiert.filter { teile[$0.key]?.vorne == true }.map(\.value).max() ?? -.infinity
        let obergrenze = l.blockiert.filter { teile[$0.key]?.vorne == false }.map(\.value).min() ?? .infinity
        guard untergrenze <= obergrenze else { return }
        let ziel = min(max(kante, untergrenze), obergrenze)
        guard abs(ziel - kante) > 1, let rahmen = Linienzug.anLinie(fuehrer.start, linie: l.linie, neu: ziel, vorne: fuehrer.vorne, abstand: l.abstand) else { return }
        schieber.setzeRahmen(rahmen, fuer: fuehrer.fenster)
        folgerAnpassen(&l, neu: ziel)
        Log.ziehen.notice("Linie an Mindestgröße eingerückt: \(Int(ziel))")
    }

    /// Nach dem Loslassen: Manche Apps melden ihre endgültige Größe erst etwas
    /// später – dann noch einmal abgleichen und die Linie merken.
    private func nachlauf(_ start: Linienziehen, verzoegerungen: [Double] = [0.12, 0.45]) {
        let g = generation
        var l = start
        nachlaufErweitertePIDs.formUnion(l.erweitertePIDs)
        for (n, d) in verzoegerungen.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + d) { [weak self] in
                guard let self, self.generation == g else { return }
                let letzter = n == verzoegerungen.count - 1
                defer {
                    if letzter {
                        self.erweiterteWiederherstellen(self.nachlaufErweitertePIDs)
                        self.nachlaufErweitertePIDs = []
                    }
                }
                guard let fid = l.fuehrer, let fuehrer = l.teile.first(where: { $0.id == fid }),
                      let r = fuehrer.fenster.rahmen else { return }
                if let neu = Linienzug.neueLage(von: fuehrer.start, jetzt: r, linie: l.linie, vorne: fuehrer.vorne, abstand: l.abstand) {
                    self.folgerAnpassen(&l, neu: neu)
                }
                self.fuehrerEinruecken(&l)
                self.nachlaufErweitertePIDs.formUnion(l.erweitertePIDs)
                guard letzter else { return }
                for teil in l.teile {
                    if let r = teil.fenster.rahmen, let e = self.schieber.gedaechtnis.eintrag(teil.id) {
                        self.schieber.gedaechtnis.verschoben(teil.id, nach: r, zone: e.zone)
                    }
                }
            }
        }
    }

    // MARK: Maus losgelassen

    private func losgelassen() {
        defer { zuruecksetzen() }
        switch zustand {
        case .verschieben(let b):
            vorschau.verbergen()
            guard let ziel = b.ziel, let schirm = b.bildschirm else {
                Log.ziehen.notice("losgelassen ohne Zone")
                return
            }
            let f = b.fenster, vorher = b.vorher, g = generation
            var rest: [Zone]?
            if case .leiste(let t) = ziel, let i = b.bildschirme.firstIndex(where: { $0.screen == schirm.screen }) {
                rest = b.leisten[i].restzonen(nach: t)
            }
            // macOS legt das Fenster erst nach dem Loslassen ab – einen Takt später einrasten.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { [weak self] in
                guard let self, self.generation == g else { return }
                self.schieber.einrasten(f, in: ziel.zone, auf: schirm, vorher: vorher, exakt: rest != nil)
                self.nachEinrasten?(f, ziel.zone, schirm, rest)
            }
        case .linie(var l):
            linieNachziehen(&l)
            guard case .linie(var fertig) = zustand, fertig.fuehrer != nil else { return }
            fuehrerEinruecken(&fertig)
            zustand = .ruhe
            nachlauf(fertig)
            Log.ziehen.notice("Linie losgelassen")
        default:
            break
        }
    }

    private func abbrechen(_ grund: String) {
        guard case .verschieben = zustand else { return }
        generation += 1
        entferneEscWaechter()
        verweilenAbbrechen()
        leisteBeenden()
        vorschau.verbergen()
        zustand = .uebergehen
        Log.ziehen.notice("\(grund, privacy: .public) abgebrochen")
    }

    /// Monitor an- oder abgesteckt, Auflösung geändert: Die beim Ziehbeginn
    /// gemerkten Rahmen stimmen nicht mehr. Nur das Dock bewegt (das meldet macOS
    /// genauso, etwa wenn es dem Zeiger folgt)? Dann läuft der Zug weiter.
    private func bildschirmeGeaendert() {
        guard case .verschieben(let b) = zustand else { return }
        let jetzt = NSScreen.screens.map { Geometrie.spiegeln($0.frame, hauptHoehe: Bildschirme.hauptHoehe) }
        if jetzt != b.bildschirme.map(\.rahmen) { abbrechen("durch Bildschirmwechsel") }
    }

    private func zuruecksetzen() {
        entferneEscWaechter()
        verweilenAbbrechen()
        nachfrage?.cancel()
        nachfrage = nil
        leisteBeenden()
        switch zustand {
        case .verschieben:
            vorschau.verbergen()
        case .linie(let l):
            erweiterteWiederherstellen(l.erweitertePIDs)
        default:
            break
        }
        zustand = .ruhe
    }

    private func entferneEscWaechter() {
        if let m = escWaechter {
            NSEvent.removeMonitor(m)
            escWaechter = nil
        }
    }

    private func erweiterteWiederherstellen(_ pids: Set<pid_t>) {
        for pid in pids {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
    }

    // MARK: Vorauswahl-Leiste

    /// Führt die Leiste auf dem Bildschirm unter dem Zeiger nach und liefert die
    /// getroffene Kachel. `anRandzone`: Der Zeiger liegt an einem Rand, der etwas auslöst.
    private func leisteNachfuehren(_ b: inout Bewegung, zeiger p: CGPoint, schirm i: Int, anRandzone: Bool) -> Leiste.Treffer? {
        guard b.leisten.indices.contains(i) else { return nil }
        let leiste = b.leisten[i]
        let jetzt = ProcessInfo.processInfo.systemUptime
        b.ablauf.bewegen(zeiger: p, leiste: leiste, zeit: jetzt, anRandzone: anRandzone)
        leistenpanel.zeigen(leiste, offen: b.ablauf.zustand == .offen, treffer: b.ablauf.treffer)
        stelleLeistenwecker(min(b.ablauf.naechstePruefung ?? .infinity, jetzt + Self.kontrollabstand))
        return b.ablauf.treffer
    }

    /// Beim Stillhalten kommen keine Mausereignisse – zur nächsten Frist selbst nachsehen.
    private func stelleLeistenwecker(_ frist: TimeInterval?) {
        // Beim Bewegen rückt die Frist nur nach hinten. Ein früherer Wecker darf
        // dann klingeln und stellt sich neu, statt bei jedem Ereignis ersetzt zu werden.
        if let frist, let w = leistenwecker, w.zeit <= frist { return }
        leistenwecker?.arbeit.cancel()
        leistenwecker = nil
        guard let frist else { return }
        let arbeit = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.leistenwecker = nil
            guard case .verschieben(var b) = self.zustand else { return }
            guard Self.mausGedrueckt else {
                self.loslassenAbwarten()
                return
            }
            self.aktualisiere(&b, nachVerweilen: false)
            self.zustand = .verschieben(b)
        }
        leistenwecker = (frist, arbeit)
        let dauer = max(frist - ProcessInfo.processInfo.systemUptime, 0.005)
        DispatchQueue.main.asyncAfter(deadline: .now() + dauer, execute: arbeit)
    }

    private static var mausGedrueckt: Bool { NSEvent.pressedMouseButtons & 1 != 0 }

    /// Die Taste ist oben, das Loslassen aber noch nicht gemeldet. Meist kommt es
    /// gleich noch und rastet normal ein – ging es verloren (Ruhezustand,
    /// Benutzerwechsel), endet der Zug hier, ohne einzurasten.
    private func loslassenAbwarten() {
        let g = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, self.generation == g, case .verschieben = self.zustand, !Self.mausGedrueckt else { return }
            self.abbrechen("ohne gemeldetes Loslassen")
        }
    }

    private func leisteBeenden() {
        stelleLeistenwecker(nil)
        leistenpanel.verbergen()
    }

    /// Einstellung während eines Zugs ausgeschaltet: ohne Leiste weiterziehen.
    private func leisteAbgeschaltet() {
        leisteBeenden()
        guard case .verschieben(var b) = zustand else { return }
        b.leisten = []
        aktualisiere(&b, nachVerweilen: false)
        zustand = .verschieben(b)
    }

    // MARK: Zone unter dem Zeiger

    private func aktualisiere(_ b: inout Bewegung, nachVerweilen: Bool) {
        let p = Bildschirme.zeiger()
        let alle = b.bildschirme
        let rahmen = alle.map(\.rahmen)
        guard let i = Geometrie.bildschirmIndex(fuer: p, in: rahmen) else { return }
        let schirm = alle[i]
        let geteilt = Geometrie.geteilteRaender(von: schirm.rahmen, unter: rahmen, bei: p)
        let erkennung = Randerkennung(randBreite: 5, eckenGroesse: CGFloat(einstellungen.eckenGroesse))
        let roh = erkennung.treffer(bei: p, bildschirm: schirm.rahmen, geteilt: geteilt)
        let amOberenRand = p.y - schirm.rahmen.minY <= erkennung.randBreite
        let beiMacOS = roh.map { b.macOS.uebernimmt($0, amOberenRand: amOberenRand) } ?? false
        let t = eigenesZiehen && !beiMacOS ? roh : nil

        let anRandzone = beiMacOS || t != nil || b.macOS.anMenueleiste(p, sichtbar: schirm.sichtbar)

        // Die Leiste geht vor: Wer auf einer Kachel steht, meint die Kachel.
        if let k = leisteNachfuehren(&b, zeiger: p, schirm: i, anRandzone: anRandzone) {
            verweilenAbbrechen()
            setzeZiel(&b, .leiste(k), auf: schirm)
            return
        }

        // An einer Kante zum Nachbarbildschirm rutscht der Zeiger beim Hinüberziehen
        // nur kurz vorbei – dort erst nach kurzem Halten einrasten, sonst blitzt
        // die Vorschau bei jedem Bildschirmwechsel auf. Wer schon an dieser Kante
        // steht und nur entlang wandert (Hälfte → Ecke), muss nicht erneut halten.
        if let t, geteilt.contains(t.rand), !nachVerweilen {
            var schonDa = false
            if case .rand(let alt) = b.ziel { schonDa = alt.rand == t.rand && schirm.screen == b.bildschirm?.screen }
            if !schonDa {
                setzeZiel(&b, nil, auf: schirm)
                planeVerweilen()
                return
            }
        }
        // Kante verlassen: Halten beginnt beim nächsten Mal von vorn.
        verweilenAbbrechen()
        setzeZiel(&b, t.map(Ziel.rand), auf: schirm)
    }

    /// Zeichnet und tippt nur, wenn sich das Ziel wirklich ändert.
    private func setzeZiel(_ b: inout Bewegung, _ ziel: Ziel?, auf schirm: Bildschirm) {
        if ziel == b.ziel && (ziel == nil || schirm.screen == b.bildschirm?.screen) { return }
        b.ziel = ziel
        b.bildschirm = ziel == nil ? nil : schirm
        guard let ziel else {
            vorschau.verbergen()
            return
        }
        vorschau.zeigen(Layout.rechteck(fuer: ziel.zone, in: schirm.sichtbar, abstand: schieber.abstand), unter: b.fensterID)
        Log.ziehen.notice("Zone \(ziel.zone.rawValue, privacy: .public)")
        if einstellungen.haptik {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    private func verweilenAbbrechen() {
        verweilen?.cancel()
        verweilen = nil
    }

    private func planeVerweilen() {
        guard verweilen == nil else { return }
        let arbeit = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.verweilen = nil
            guard case .verschieben(var b) = self.zustand else { return }
            self.aktualisiere(&b, nachVerweilen: true)
            self.zustand = .verschieben(b)
        }
        verweilen = arbeit
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: arbeit)
    }
}
