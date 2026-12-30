import AppKit
import Combine
import TileKern

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private lazy var einstellungen = Einstellungen()
    private lazy var status = Systemstatus()
    private lazy var kuerzel = Tastenkuerzel()
    private lazy var schieber = Fensterschieber(einstellungen: einstellungen)
    private lazy var ziehen = Ziehen(einstellungen: einstellungen, schieber: schieber)
    private lazy var plaetze = Platzhalter(einstellungen: einstellungen, schieber: schieber)
    private lazy var assist = SnapAssist(einstellungen: einstellungen, schieber: schieber)
    private lazy var fenster = Fensterverwaltung(einstellungen: einstellungen, status: status, kuerzel: kuerzel)
    private var menue: Menueleiste?
    private var abos = Set<AnyCancellable>()
    private var freigabeAbo: AnyCancellable?

    nonisolated override init() {
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Eine hängende App darf Tile höchstens eine halbe Sekunde aufhalten
        // (Standard wären sechs). Gilt für alle Bedienungshilfen-Abfragen.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.5)

        ziehen.nachEinrasten = { [weak self] f, zone, b, rest in
            self?.assist.anbieten(nach: zone, auf: b, eingerastet: f, restzonen: rest)
        }

        #if DEBUG
        let argumente = CommandLine.arguments
        if let i = argumente.firstIndex(of: "--bilder"), argumente.indices.contains(i + 1) {
            Bildausgabe.schreiben(nach: argumente[i + 1], einstellungen: einstellungen, status: status, kuerzel: kuerzel)
            exit(0)
        }
        if argumente.contains("--apptest") {
            let andere = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "de.szsoftware.tile")
                .filter { $0.processIdentifier != getpid() }
            if !andere.isEmpty { print("✗ App-Test abgebrochen: Tile läuft schon. Erst beenden."); exit(90) }
            ziehen.starten()
            let test = Apptest(schieber: schieber, ziehen: ziehen)
            DispatchQueue.main.async {
                test.laufen(mitMaus: !argumente.contains("--ohne-maus"), mitVollbild: !argumente.contains("--ohne-vollbild"))
            }
            return
        }
        if let i = argumente.firstIndex(of: "--selbsttest") {
            // Läuft daneben die installierte Tile, verarbeiten zwei Prozesse dieselben
            // Mausereignisse – das Ergebnis wäre Zufall.
            let andere = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "de.szsoftware.tile")
                .filter { $0.processIdentifier != getpid() }
            if !andere.isEmpty {
                print("✗ Selbsttest abgebrochen: Tile läuft schon (pid \(andere.map(\.processIdentifier))). Erst beenden.")
                exit(90)
            }
            ziehen.starten()
            let bundleID = argumente.indices.contains(i + 1) && !argumente[i + 1].hasPrefix("--") ? argumente[i + 1] : "com.apple.TextEdit"
            let test = Selbsttest(schieber: schieber, ziehen: ziehen, assist: assist)
            DispatchQueue.main.async { test.laufen(bundleID: bundleID, nurRahmen: argumente.contains("--nur-rahmen"), ohneMaus: argumente.contains("--ohne-maus")) }
            return
        }
        #endif

        let m = Menueleiste(einstellungen: einstellungen, kuerzel: kuerzel)
        m.aktion = { [weak self] a in self?.aktionAusfuehren(a) }
        m.einstellungenOeffnen = { [weak self] in self?.fenster.einstellungenZeigen() }
        m.einrichtungOeffnen = { [weak self] in self?.fenster.einrichtungZeigen() }
        m.kuerzelOeffnen = { [weak self] in self?.fenster.einstellungenZeigen(tab: .kuerzel) }
        menue = m

        kuerzel.ausloesen = { [weak self] a in self?.aktionAusfuehren(a) }
        einstellungen.$kuerzelAktiv
            .sink { [weak self] an in an ? self?.kuerzel.registrieren() : self?.kuerzel.abmelden() }
            .store(in: &abos)

        if Berechtigungen.bedienungshilfen {
            ziehen.starten()
            plaetze.starten()
        } else {
            aufFreigabeWarten()
        }
        // Direkt aus dem DMG gestartet? Erst in den Programme-Ordner – sonst gehen
        // Anmeldestart und Freigabe beim nächsten Mal verloren.
        if !Speicherort.imProgrammeOrdner {
            let hinweis = NSAlert()
            hinweis.messageText = L("alert.programmeOrdner.titel")
            hinweis.informativeText = L("alert.programmeOrdner.text")
            hinweis.addButton(withTitle: L("alert.programmeOrdner.bewegen"))
            hinweis.addButton(withTitle: L("alert.programmeOrdner.spaeter"))
            NSApp.activate()
            if hinweis.runModal() == .alertFirstButtonReturn {
                Speicherort.indenProgrammeOrdner { [weak self] fehler in
                    guard let fehler else { return }
                    let a = NSAlert()
                    a.messageText = L("alert.programmeOrdner.fehlerTitel")
                    a.informativeText = fehler
                    a.runModal()
                    self?.fenster.einrichtungZeigen()
                }
                // Tile startet gleich aus dem Programme-Ordner neu – hier nichts weiter einrichten.
                return
            }
        }
        // Beim ersten Start aus dem Programme-Ordner soll Tile nach dem Einrichten von selbst
        // wiederkommen – genau einmal; schaltet der Nutzer es danach ab, bleibt es aus. Als
        // erledigt gilt das Angebot erst, wenn der Eintrag wirklich steht.
        if !einstellungen.anmeldestartAngeboten && Speicherort.imProgrammeOrdner {
            if Anmeldestart.an || Anmeldestart.setzen(true) { einstellungen.anmeldestartAngeboten = true }
        }
        if !einstellungen.einrichtungGesehen || !Berechtigungen.bedienungshilfen {
            fenster.einrichtungZeigen()
        }
    }

    /// Doppelklick auf die schon laufende App: Einstellungen.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if Berechtigungen.bedienungshilfen { fenster.einstellungenZeigen() } else { fenster.einrichtungZeigen() }
        return false
    }

    private func aufFreigabeWarten() {
        guard freigabeAbo == nil else { return }
        status.beobachten()
        if status.bedienungshilfen {
            status.aufhoeren()
            ziehen.starten()
            plaetze.starten()
            return
        }
        freigabeAbo = status.$bedienungshilfen
            .filter { $0 }
            .first()
            .sink { [weak self] _ in
                guard let self else { return }
                self.freigabeAbo = nil
                self.status.aufhoeren()
                self.ziehen.starten()
                self.plaetze.starten()
            }
    }

    private func aktionAusfuehren(_ a: Fensteraktion) {
        guard Berechtigungen.bedienungshilfen else {
            fenster.einrichtungZeigen()
            return
        }
        assist.schliessen(fokusZurueck: false)
        guard let e = schieber.ausfuehren(a) else { return }
        if einstellungen.snapAssist && einstellungen.assistNachKuerzel {
            assist.anbieten(nach: e.zone, auf: e.bildschirm, eingerastet: e.fenster)
        }
    }
}
