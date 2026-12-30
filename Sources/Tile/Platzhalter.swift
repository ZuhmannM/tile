import AppKit
import ApplicationServices
import Combine
import TileKern

/// Feste Plätze: Öffnet eine zugeordnete App ein neues Fenster, rastet Tile es in
/// ihrer Zone ein. Beobachtet wird nur, was zugeordnet ist und läuft – ohne
/// Zuordnung passiert hier nichts.
///
/// Lebt so lange wie Tile; deshalb darf der C-Rückruf unbesehen auf ihn zeigen.
@MainActor
final class Platzhalter {
    private final class App {
        let bundleID: String
        var beobachter: AXObserver?
        /// Schon gesehene Fenster – jedes wird höchstens einmal gesetzt.
        var bekannt: Set<CGWindowID> = []
        /// Zum Vergessen beim Schließen: Manche Apps öffnen dasselbe Fenster
        /// (gleiche Nummer) wieder, dann zählt es erneut als neu.
        var elemente: [(element: AXUIElement, id: CGWindowID)] = []
        var anmeldung: Task<Void, Never>?

        init(bundleID: String) { self.bundleID = bundleID }
    }

    private let einstellungen: Einstellungen
    private let schieber: Fensterschieber
    private var apps: [pid_t: App] = [:]
    /// Alle laufenden Prozesse, um Neue und Beendete zu erkennen.
    private var laufende: Set<pid_t> = []
    /// Nicht erreichbar gewesen – nächster Versuch, wenn die App nach vorne kommt.
    private var gescheitert: Set<pid_t> = []
    private var plaetze: [String: Zone] = [:]
    private var ausgeschlossen: Set<String> = []
    private var abos = Set<AnyCancellable>()

    /// Direkt nach dem Start antwortet die Schnittstelle einer App oft noch nicht.
    private static let anmeldepausen = [100, 200, 400, 800, 1500, 3000, 5000]
    /// So lange nach dem Setzen wird nachgesehen, ob die App den Rahmen zurückgeholt hat.
    private static let nachpruefung = 500
    /// Kurz vor dem Setzen: Ein wiederhergestelltes Vollbild-Fenster ist dann als solches erkennbar.
    private static let setzpause = 300
    /// So lange bleibt ein geschlossenes Fenster noch bekannt (Tabwechsel).
    private static let vergessenspause = 300

    init(einstellungen: Einstellungen, schieber: Fensterschieber) {
        self.einstellungen = einstellungen
        self.schieber = schieber
    }

    func starten() {
        guard abos.isEmpty else { return }
        einstellungen.$appPlaetze
            .combineLatest(einstellungen.$ausgeschlosseneApps)
            .sink { [weak self] plaetze, aus in
                self?.plaetze = plaetze
                self?.ausgeschlossen = Set(aus)
                self?.abgleichen()
            }
            .store(in: &abos)
        // Nicht didLaunch/didTerminate: Die kommen für Menüleisten- und
        // Hintergrund-Apps (LSUIElement) nicht.
        laufende = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
        NSWorkspace.shared.publisher(for: \.runningApplications)
            .sink { [weak self] jetzt in self?.laufendeGeaendert(jetzt) }
            .store(in: &abos)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .sink { [weak self] n in
                guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      self?.gescheitert.remove(app.processIdentifier) != nil else { return }
                self?.anmelden(app, neuGestartet: false)
            }
            .store(in: &abos)
    }

    private func laufendeGeaendert(_ jetzt: [NSRunningApplication]) {
        let pids = Set(jetzt.map(\.processIdentifier))
        for pid in laufende.subtracting(pids) {
            abmelden(pid)
            gescheitert.remove(pid)
        }
        let neue = pids.subtracting(laufende)
        laufende = pids
        for app in jetzt where neue.contains(app.processIdentifier) { anmelden(app, neuGestartet: true) }
    }

    // MARK: Beobachter

    private func abgleichen() {
        for (pid, app) in apps where !beobachten(app.bundleID) { abmelden(pid) }
        guard !plaetze.isEmpty else { return }
        for app in NSWorkspace.shared.runningApplications { anmelden(app, neuGestartet: false) }
    }

    private func beobachten(_ bundleID: String?) -> Bool {
        AppPlaetze.beobachten(bundleID, plaetze: plaetze, ausgeschlossen: ausgeschlossen, eigene: Bundle.main.bundleIdentifier)
    }

    /// `neuGestartet`: Alle Fenster der App sind neu. Sonst bleiben die offenen, wo sie sind.
    private func anmelden(_ laufend: NSRunningApplication, neuGestartet: Bool) {
        let pid = laufend.processIdentifier
        guard apps[pid] == nil, pid > 0, pid != getpid(), !laufend.isTerminated,
              let bundleID = laufend.bundleIdentifier, beobachten(bundleID) else { return }
        let app = App(bundleID: bundleID)
        apps[pid] = app
        if !neuGestartet { app.bekannt = AXFenster.offene(von: pid) }
        app.anmeldung = Task { [weak self] in
            for pause in [0] + Self.anmeldepausen {
                try? await Task.sleep(for: .milliseconds(pause))
                guard let self, !Task.isCancelled, self.apps[pid] === app else { return }
                if self.beobachterAnlegen(pid, app, neuGestartet: neuGestartet) {
                    // Das erste Fenster kann vor dem Beobachter da gewesen sein –
                    // und manche Apps brauchen dafür noch einen Moment.
                    for spaeter in [0, 500, 1000] {
                        try? await Task.sleep(for: .milliseconds(spaeter))
                        guard !Task.isCancelled, self.apps[pid] === app else { return }
                        self.durchsehen(pid, neuGestartet: neuGestartet)
                    }
                    return
                }
            }
            guard let self, !Task.isCancelled, self.apps[pid] === app else { return }
            self.apps[pid] = nil
            self.gescheitert.insert(pid)
            Log.fenster.notice("Fester Platz: \(bundleID, privacy: .public) ist nicht erreichbar")
        }
    }

    private func beobachterAnlegen(_ pid: pid_t, _ app: App, neuGestartet: Bool) -> Bool {
        let rueckruf: AXObserverCallback = { _, element, meldung, zeiger in
            guard let zeiger else { return }
            // Die Quelle hängt an der Hauptschleife.
            MainActor.assumeIsolated {
                let halter = Unmanaged<Platzhalter>.fromOpaque(zeiger).takeUnretainedValue()
                if meldung as String == kAXWindowCreatedNotification {
                    halter.aufgetaucht(AXFenster(element: element))
                } else {
                    halter.geschlossen(element)
                }
            }
        }
        var neu: AXObserver?
        guard AXObserverCreate(pid, rueckruf, &neu) == .success, let beobachter = neu else { return false }
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.5)
        guard AXObserverAddNotification(beobachter, element, kAXWindowCreatedNotification as CFString,
                                        Unmanaged.passUnretained(self).toOpaque()) == .success else { return false }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(beobachter), .commonModes)
        app.beobachter = beobachter
        // Schon offene Fenster: merken, wann sie geschlossen werden. War die App
        // schon da, zählt alles, was sie nennt – auch minimiert oder versteckt.
        for f in AXFenster.fenster(von: pid) {
            if let id = f.fensterID, !neuGestartet || app.bekannt.contains(id) { merken(f, id, app) }
        }
        if !neuGestartet { tabGeschwisterMerken(pid, app) }
        return true
    }

    /// Weggeblendete Tabs (macOS-Fenstertabs) liegen deckungsgleich auf einem
    /// bekannten Fenster. Sie tauchen beim Wechseln auf und sind dann nicht neu.
    private func tabGeschwisterMerken(_ pid: pid_t, _ app: App) {
        let rahmen = AXFenster.rahmenAller(von: pid)
        let bekannte = app.bekannt.compactMap { rahmen[$0] }
        for (id, r) in rahmen where bekannte.contains(where: { Geometrie.ungefaehrGleich($0, r, toleranz: 1) }) {
            app.bekannt.insert(id)
        }
    }

    private func abmelden(_ pid: pid_t) {
        guard let app = apps.removeValue(forKey: pid) else { return }
        app.anmeldung?.cancel()
        // Mit der Quelle kommt kein Rückruf mehr; den Rest räumt das Freigeben auf.
        if let b = app.beobachter {
            CFRunLoopSourceInvalidate(AXObserverGetRunLoopSource(b))
        }
    }

    // MARK: Fenster

    /// Nach dem Anmelden: was schon da ist, bevor die erste Meldung kam.
    private func durchsehen(_ pid: pid_t, neuGestartet: Bool) {
        guard neuGestartet else { return }
        for f in AXFenster.fenster(von: pid) { aufgetaucht(f) }
    }

    private func merken(_ f: AXFenster, _ id: CGWindowID, _ app: App) {
        app.bekannt.insert(id)
        guard let b = app.beobachter, !app.elemente.contains(where: { $0.id == id }) else { return }
        app.elemente.append((f.element, id))
        AXObserverAddNotification(b, f.element, kAXUIElementDestroyedNotification as CFString,
                                  Unmanaged.passUnretained(self).toOpaque())
    }

    private func geschlossen(_ element: AXUIElement) {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        guard let app = apps[pid], let i = app.elemente.firstIndex(where: { CFEqual($0.element, element) }) else { return }
        let id = app.elemente.remove(at: i).id
        // Beim Schließen oder Wechseln eines Tabs verschwindet das Element, bevor
        // das nächste da ist: erst kurz danach vergessen, und nur, was wirklich zu ist.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(Self.vergessenspause))
            guard let self, self.apps[pid] === app, !AXFenster.offene(von: pid).contains(id) else { return }
            app.bekannt.remove(id)
        }
    }

    /// Ist die Maus gerade am Werk? Auch kurz nach dem Loslassen: Manche Apps legen
    /// das Fenster eines herausgezogenen Tabs erst dann an.
    private var handAmWerk: Bool {
        NSEvent.pressedMouseButtons != 0 || Self.sekundenSeit(.leftMouseDragged) < 0.3
    }

    private static func sekundenSeit(_ art: CGEventType) -> Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: art)
    }

    private func aufgetaucht(_ f: AXFenster, hand: Bool? = nil, versuch: Int = 0) {
        guard let app = apps[f.pid], beobachten(app.bundleID) else { return }
        // Zählt der Moment des Auftauchens, nicht der eines späteren Versuchs.
        let hand = hand ?? handAmWerk
        guard let id = f.fensterID, let rahmen = f.rahmen, f.unterrolle != nil else {
            // Eben erst angelegt und noch ohne Auskunft: kurz warten.
            guard versuch < 3 else { return }
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(150))
                self?.aufgetaucht(f, hand: hand, versuch: versuch + 1)
            }
            return
        }
        // Bekannt, aber vielleicht mit neuem Element (Tabwechsel): wieder mithören.
        guard !app.bekannt.contains(id) else { return merken(f, id, app) }
        let rahmenDerApp = AXFenster.rahmenAller(von: f.pid)
        let neuling = AppPlaetze.Neuling(
            standardfenster: f.istStandardfenster, minimiert: f.istMinimiert, vollbild: f.istVollbild,
            handAmWerk: hand, rahmen: rahmen,
            vorhandene: app.bekannt.compactMap { rahmenDerApp[$0] })
        // Was (noch) kein normales Fenster ist, darf später noch eins werden.
        if neuling.standardfenster { merken(f, id, app) }
        guard AppPlaetze.setzen(neuling) else { return }
        gleichSetzen(f, id, app)
    }

    /// Erst nach einer kurzen Pause: Ein wiederhergestelltes Vollbild-Fenster
    /// darf nicht mitten in der Animation verschoben werden.
    private func gleichSetzen(_ f: AXFenster, _ id: CGWindowID, _ app: App) {
        let gemerkt = schieber.gedaechtnis.eintrag(id)?.eingerastet
        let seit = ProcessInfo.processInfo.systemUptime
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(Self.setzpause))
            guard let self, self.apps[f.pid] === app, self.beobachten(app.bundleID),
                  !f.istMinimiert, !f.istVollbild, f.schreibtisch == .normal,
                  !self.nutzerAktiv(id, seit: seit, gemerkt: gemerkt) else { return }
            self.setzen(f, id, app, nachpruefen: true)
        }
    }

    /// Geklickt, gezogen oder mit Tile verschoben: Finger weg.
    private func nutzerAktiv(_ id: CGWindowID, seit: TimeInterval, gemerkt: CGRect?) -> Bool {
        handAmWerk || Self.sekundenSeit(.leftMouseDown) < ProcessInfo.processInfo.systemUptime - seit
            || schieber.gedaechtnis.eintrag(id)?.eingerastet != gemerkt
    }

    private func setzen(_ f: AXFenster, _ id: CGWindowID, _ app: App, nachpruefen: Bool) {
        guard let zone = plaetze[app.bundleID], let rahmen = f.rahmen, let b = Bildschirme.fuer(rahmen) else { return }
        // Von selbst geöffnet: andere Fenster bleiben, wo der Nutzer sie hat.
        schieber.einrasten(f, in: zone, auf: b, partnerRuecken: false)
        guard nachpruefen, let erreicht = f.rahmen else { return }
        let gemerkt = schieber.gedaechtnis.eintrag(id)?.eingerastet
        let gesetzt = ProcessInfo.processInfo.systemUptime
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(Self.nachpruefung))
            guard let self, self.apps[f.pid] === app, self.beobachten(app.bundleID),
                  !f.istMinimiert, !f.istVollbild, let jetzt = f.rahmen else { return }
            let aktiv = self.nutzerAktiv(id, seit: gesetzt, gemerkt: gemerkt)
            if AppPlaetze.nachsetzen(erreicht: erreicht, jetzt: jetzt, nutzerAktiv: aktiv) {
                self.setzen(f, id, app, nachpruefen: false)
            }
        }
    }
}
