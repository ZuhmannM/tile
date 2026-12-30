import AppKit
import ApplicationServices
import Combine
import ServiceManagement
import TileKern

/// Alle Schalter, gespeichert in den Benutzereinstellungen.
@MainActor
final class Einstellungen: ObservableObject {
    private let d = UserDefaults.standard

    /// Vorauswahl-Leiste: Beim Ziehen eines Fensters erscheint oben mittig ein
    /// Griff, der zu Layout-Kacheln aufklappt. Unabhängig vom Rand-Einrasten.
    @Published var leisteAktiv: Bool { didSet { d.set(leisteAktiv, forKey: "vorauswahlLeiste") } }
    /// Tiles eigenes Einrasten beim Ziehen an den Rand. An (Werkseinstellung) –
    /// wo macOS noch selbst kachelt, hält Tile sich zurück (`MacOSKachelung`).
    @Published var ziehenAktiv: Bool { didSet { d.set(ziehenAktiv, forKey: "kachelZiehen") } }
    /// Nebeneinander eingerastete Fenster teilen sich eine Fuge: Zieht man eines
    /// an dieser Kante größer, geht das andere mit.
    @Published var fugenMitziehen: Bool { didSet { d.set(fugenMitziehen, forKey: "fugenMitziehen") } }
    @Published var zuruecksetzenBeimWegziehen: Bool { didSet { d.set(zuruecksetzenBeimWegziehen, forKey: "zuruecksetzenBeimWegziehen") } }
    @Published var haptik: Bool { didSet { d.set(haptik, forKey: "haptik") } }
    @Published var eckenGroesse: Double { didSet { d.set(eckenGroesse, forKey: "eckenGroesse") } }
    @Published var snapAssist: Bool { didSet { d.set(snapAssist, forKey: "snapAssist") } }
    @Published var assistNachKuerzel: Bool { didSet { d.set(assistNachKuerzel, forKey: "assistNachKuerzel") } }
    @Published var vorschaubilder: Bool { didSet { d.set(vorschaubilder, forKey: "vorschaubilder") } }
    @Published var kuerzelAktiv: Bool { didSet { d.set(kuerzelAktiv, forKey: "kuerzelAktiv") } }
    /// Fuge zwischen Fenstern in Punkt. 0 = randlos (Werkseinstellung).
    @Published var abstand: Double { didSet { d.set(abstand, forKey: "abstand") } }
    /// Bundle-IDs von Apps, deren Fenster Tile ignoriert.
    @Published var ausgeschlosseneApps: [String] { didSet { d.set(ausgeschlosseneApps, forKey: "ausgeschlosseneApps") } }

    /// Feste Plätze: Bundle-ID → Zone, in die neue Fenster dieser App kommen.
    @Published var appPlaetze: [String: Zone] { didSet { d.set(AppPlaetze.speicherform(appPlaetze), forKey: "appPlaetze") } }

    /// Den Anmeldestart schaltet Tile genau einmal von selbst ein – danach
    /// entscheidet nur noch der Schalter.
    var anmeldestartAngeboten: Bool {
        get { d.bool(forKey: "anmeldestartAngeboten") }
        set { d.set(newValue, forKey: "anmeldestartAngeboten") }
    }

    var einrichtungGesehen: Bool {
        get { d.bool(forKey: "einrichtungGesehen3") }
        set { d.set(newValue, forKey: "einrichtungGesehen3") }
    }

    init() {
        d.register(defaults: [
            "vorauswahlLeiste": true, "kachelZiehen": true, "fugenMitziehen": true, "zuruecksetzenBeimWegziehen": true, "haptik": true, "eckenGroesse": 120.0,
            "snapAssist": true, "assistNachKuerzel": false, "vorschaubilder": false,
            "kuerzelAktiv": true, "abstand": 0.0, "ausgeschlosseneApps": [String](),
        ])
        leisteAktiv = d.bool(forKey: "vorauswahlLeiste")
        ziehenAktiv = d.bool(forKey: "kachelZiehen")
        fugenMitziehen = d.bool(forKey: "fugenMitziehen")
        zuruecksetzenBeimWegziehen = d.bool(forKey: "zuruecksetzenBeimWegziehen")
        haptik = d.bool(forKey: "haptik")
        eckenGroesse = d.double(forKey: "eckenGroesse")
        snapAssist = d.bool(forKey: "snapAssist")
        assistNachKuerzel = d.bool(forKey: "assistNachKuerzel")
        vorschaubilder = d.bool(forKey: "vorschaubilder")
        kuerzelAktiv = d.bool(forKey: "kuerzelAktiv")
        abstand = d.double(forKey: "abstand")
        let gespeichert = d.stringArray(forKey: "ausgeschlosseneApps") ?? []
        ausgeschlosseneApps = Array(Set(gespeichert.filter { !$0.isEmpty })).sorted()
        appPlaetze = AppPlaetze.lesen(d.object(forKey: "appPlaetze"))
    }

    func istAusgeschlossen(bundleID: String?) -> Bool {
        guard let id = bundleID, !id.isEmpty else { return false }
        return ausgeschlosseneApps.contains(id)
    }

    func istAusgeschlossen(pid: pid_t) -> Bool {
        istAusgeschlossen(bundleID: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier)
    }

    func ausschliessen(_ bundleID: String) {
        let bereinigt = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bereinigt.isEmpty, !ausgeschlosseneApps.contains(bereinigt) else { return }
        ausgeschlosseneApps = (ausgeschlosseneApps + [bereinigt]).sorted()
    }

    func einschliessen(_ bundleID: String) {
        guard ausgeschlosseneApps.contains(bundleID) else { return }
        ausgeschlosseneApps.removeAll { $0 == bundleID }
    }
}

// MARK: - Freigaben

enum Berechtigungen {
    static var bedienungshilfen: Bool { AXIsProcessTrusted() }

    /// Zeigt den Systemdialog und legt Tile in die Liste der Bedienungshilfen.
    /// Räumt vorher einen ggf. veralteten Ad-hoc-Eintrag auf, damit der Schalter
    /// in den Systemeinstellungen direkt für diese Version greift.
    static func bedienungshilfenAnfragen() {
        if !bedienungshilfen, let id = Bundle.main.bundleIdentifier {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            p.arguments = ["reset", "Accessibility", id]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            if (try? p.run()) != nil {
                p.waitUntilExit()
            }
        }
        let optionen = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(optionen)
    }

    static func bedienungshilfenEinstellungen() {
        oeffnen("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    static var bildschirmaufnahme: Bool { CGPreflightScreenCaptureAccess() }

    static func bildschirmaufnahmeAnfragen() { _ = CGRequestScreenCaptureAccess() }

    static func bildschirmaufnahmeEinstellungen() {
        oeffnen("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
    }

    fileprivate static func oeffnen(_ adresse: String) {
        if let url = URL(string: adresse) { NSWorkspace.shared.open(url) }
    }
}

/// Die macOS-eigene Kachelung (seit macOS 15, Schreibtisch & Dock → Fenster):
/// Fenster an den Rand ziehen → macOS teilt auf. Damit nicht beide ihre
/// Aufteilung übereinanderlegen, hält Tile sich an den Rändern zurück, an denen
/// macOS noch selbst kachelt. Umstellen kann das nur der Nutzer.
enum MacOSKachelung {
    private static let bereich = "com.apple.WindowManager" as CFString
    /// Ränder ziehen · zur Menüleiste ziehen · mit ⌥ ziehen
    private static let schluessel = ["EnableTilingByEdgeDrag", "EnableTopTilingByEdgeDrag", "EnableTilingOptionAccelerator"]

    private static func an(_ k: String) -> Bool {
        CFPreferencesAppSynchronize(bereich)
        guard let v = CFPreferencesCopyAppValue(k as CFString, bereich) else { return true } // nicht gesetzt = an
        return (v as? NSNumber)?.boolValue ?? true
    }

    /// macOS kachelt beim Ziehen erst ab macOS 15 – davor gibt es die Schalter nicht.
    static var vorhanden: Bool {
        ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 15, minorVersion: 0, patchVersion: 0))
    }

    /// Kachelt macOS beim Ziehen an den linken oder rechten Rand und in die Ecken?
    /// Jede Abfrage liest den aktuellen Stand – einmal je Ziehbeginn genügt.
    static var seitenAktiv: Bool { vorhanden && an("EnableTilingByEdgeDrag") }

    /// Kachelt macOS beim Ziehen nach oben zur Menüleiste?
    static var obenAktiv: Bool { vorhanden && an("EnableTopTilingByEdgeDrag") }

    /// Kachelt macOS beim Ziehen noch irgendwo selbst?
    static var ziehenAn: Bool { seitenAktiv || obenAktiv }

    /// Schaltet die drei Ziehen-Schalter aus – nur auf Knopfdruck des Nutzers.
    static func ausschalten() {
        for k in schluessel { CFPreferencesSetAppValue(k as CFString, kCFBooleanFalse, bereich) }
        CFPreferencesAppSynchronize(bereich)
    }

    /// Stellt die drei Schalter auf die macOS-Werkseinstellung zurück (an) –
    /// nur auf Knopfdruck des Nutzers.
    static func einschalten() {
        for k in schluessel { CFPreferencesSetAppValue(k as CFString, nil, bereich) }
        CFPreferencesAppSynchronize(bereich)
    }

    static func einstellungenOeffnen() {
        Berechtigungen.oeffnen("x-apple.systempreferences:com.apple.Desktop-Settings.extension")
    }
}

/// Aktive Ecken (Hot Corners): Ziehen in eine Ecke löst dort sonst die
/// macOS-Aktion aus (z. B. Launchpad), statt nur das Viertel zu zeigen.
enum AktiveEcken {
    private static let bereich = "com.apple.dock" as CFString

    /// Ecken, die ohne Zusatztaste etwas auslösen. 1 = keine Aktion; nicht
    /// gesetzt = macOS-Vorgabe (nur unten rechts: Schnelle Notiz, 14).
    static var stoerende: [String] {
        CFPreferencesAppSynchronize(bereich)
        let ecken: [(kuerzel: String, name: String, vorgabe: Int)] = [
            ("tl", L("ecke.obenLinks"), 1), ("tr", L("ecke.obenRechts"), 1), ("bl", L("ecke.untenLinks"), 1), ("br", L("ecke.untenRechts"), 14),
        ]
        return ecken.compactMap { e in
            func zahl(_ k: String) -> Int? {
                (CFPreferencesCopyAppValue("wvous-\(e.kuerzel)-\(k)" as CFString, bereich) as? NSNumber)?.intValue
            }
            return (zahl("corner") ?? e.vorgabe) > 1 && (zahl("modifier") ?? 0) == 0 ? e.name : nil
        }
    }

    static func einstellungenOeffnen() {
        // Schreibtisch & Dock → ganz unten „Aktive Ecken …“
        Berechtigungen.oeffnen("x-apple.systempreferences:com.apple.Desktop-Settings.extension")
    }
}

/// Wo liegt Tile? Anmeldestart und Freigaben hängen am Pfad – aus dem DMG
/// heraus (oder einem Download-Ordner, den macOS „verlagert“) gehen sie verloren.
enum Speicherort {
    static var imProgrammeOrdner: Bool {
        let pfad = Bundle.main.bundlePath
        return pfad.hasPrefix("/Applications/") || pfad.hasPrefix(FileManager.default.homeDirectoryForCurrentUser.path + "/Applications/")
    }

    /// Legt Tile in den Programme-Ordner (bei fehlenden Rechten in den eigenen
    /// ~/Programme) und startet die Kopie als neue Instanz. Liefert eine
    /// Fehlermeldung, wenn das nicht ging – dann läuft diese Instanz weiter.
    @MainActor
    static func indenProgrammeOrdner(fertig: @escaping @MainActor (String?) -> Void) {
        let fm = FileManager.default
        let ziele = [URL(fileURLWithPath: "/Applications"), fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
        // Eine ältere Tile, die schon dort läuft (Anmeldestart), erst beenden.
        let eigene = getpid()
        for alt in NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            where alt.processIdentifier != eigene {
            alt.terminate()
        }
        var ziel: URL?
        var grund = ""
        for ordner in ziele {
            do {
                try fm.createDirectory(at: ordner, withIntermediateDirectories: true)
                let neu = ordner.appendingPathComponent("Tile.app")
                // Erst unter Hilfsnamen kopieren, dann tauschen – scheitert die Kopie,
                // bleibt eine vorhandene Tile unangetastet.
                let zwischen = ordner.appendingPathComponent(".Tile-neu.app")
                try? fm.removeItem(at: zwischen)
                try fm.copyItem(at: Bundle.main.bundleURL, to: zwischen)
                if fm.fileExists(atPath: neu.path) {
                    _ = try fm.replaceItemAt(neu, withItemAt: zwischen)
                } else {
                    try fm.moveItem(at: zwischen, to: neu)
                }
                ziel = neu
                break
            } catch {
                grund = error.localizedDescription
                Log.allgemein.error("Kopieren nach \(ordner.path, privacy: .public): \(grund, privacy: .public)")
            }
        }
        guard let ziel else {
            fertig(L("speicherort.fehler.kopieren", grund))
            return
        }
        let konfig = NSWorkspace.OpenConfiguration()
        konfig.createsNewApplicationInstance = true   // sonst meldet macOS nur diese laufende Instanz
        NSWorkspace.shared.openApplication(at: ziel, configuration: konfig) { app, fehler in
            Task { @MainActor in
                if let app, fehler == nil, app.processIdentifier != eigene {
                    NSApp.terminate(nil)
                } else {
                    fertig(L("speicherort.fehler.starten", ziel.deletingLastPathComponent().path))
                }
            }
        }
    }
}

enum Anmeldestart {
    static var an: Bool { SMAppService.mainApp.status == .enabled }

    static var brauchtZustimmung: Bool { SMAppService.mainApp.status == .requiresApproval }

    /// `true`, wenn der Anmeldestart danach so steht wie gewünscht.
    @discardableResult
    static func setzen(_ an: Bool) -> Bool {
        // Aus dem DMG heraus zeigte der Eintrag auf einen Pfad, den es bald nicht mehr gibt.
        if an && !Speicherort.imProgrammeOrdner { return false }
        do {
            if an { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            Log.allgemein.error("Anmeldestart: \(error.localizedDescription, privacy: .public)")
        }
        // Unter Anmeldeobjekte abgeschaltet? Das nimmt nur der Nutzer selbst dort zurück.
        if an, brauchtZustimmung { SMAppService.openSystemSettingsLoginItems() }
        return Self.an == an
    }
}

/// Live-Stand der Freigaben für Einrichtung und Einstellungen.
@MainActor
final class Systemstatus: ObservableObject {
    @Published private(set) var bedienungshilfen = Berechtigungen.bedienungshilfen
    @Published private(set) var bildschirmaufnahme = Berechtigungen.bildschirmaufnahme
    @Published private(set) var macOSZiehenAn = MacOSKachelung.ziehenAn
    @Published private(set) var anmeldestart = Anmeldestart.an
    @Published private(set) var aktiveEcken = AktiveEcken.stoerende

    private var timer: Timer?
    private var beobachter = 0

    func beobachten() {
        beobachter += 1
        aktualisieren()
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.aktualisieren() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func aufhoeren() {
        beobachter = max(0, beobachter - 1)
        guard beobachter == 0 else { return }
        timer?.invalidate()
        timer = nil
    }

    func aktualisieren() {
        let b = Berechtigungen.bedienungshilfen
        if b != bedienungshilfen { bedienungshilfen = b }
        let s = Berechtigungen.bildschirmaufnahme
        if s != bildschirmaufnahme { bildschirmaufnahme = s }
        let k = MacOSKachelung.ziehenAn
        if k != macOSZiehenAn { macOSZiehenAn = k }
        let a = Anmeldestart.an
        if a != anmeldestart { anmeldestart = a }
        let e = AktiveEcken.stoerende
        if e != aktiveEcken { aktiveEcken = e }
    }
}
