import AppKit
import ScreenCaptureKit

/// Ein Fenster, das Snap Assist anbieten kann.
struct Fensterkandidat {
    let id: CGWindowID
    let fenster: AXFenster
    let titel: String
    let appName: String
    let symbol: NSImage
    let rahmen: CGRect
    let minimiert: Bool
    /// Die App ist ausgeblendet (⌘H).
    let ausgeblendet: Bool
}

enum Fensterkatalog {
    struct App {
        let pid: pid_t
        let bundleID: String?
        let name: String
        let symbol: NSImage
        let ausgeblendet: Bool
    }

    /// Laufende Apps mit Fenstern – auf dem Hauptthread holen (NSWorkspace, Symbole).
    static func apps() -> [App] {
        let eigene = getpid()
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != eigene && !$0.isTerminated }
            .map { a in
                App(pid: a.processIdentifier, bundleID: a.bundleIdentifier, name: a.localizedName ?? "App",
                    symbol: a.icon ?? NSWorkspace.shared.icon(for: .application), ausgeblendet: a.isHidden)
            }
    }

    /// Alle Fenster, die Snap Assist anbieten kann – vorderste zuerst, dann
    /// minimierte, dann die von ausgeblendeten Apps. Darf im Hintergrund laufen.
    static func kandidaten(apps: [App], ausser: Set<CGWindowID>, ausgeschlossen: Set<String> = []) -> [Fensterkandidat] {
        // Stapelreihenfolge vom Fensterserver: vorne zuerst, nur der aktuelle Space.
        let liste = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        var rang: [CGWindowID: Int] = [:]
        for (i, w) in liste.enumerated() {
            guard (w[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let n = (w[kCGWindowNumber as String] as? NSNumber)?.uint32Value else { continue }
            rang[n] = i
        }

        var ergebnis: [(kandidat: Fensterkandidat, sortierung: Int)] = []
        for app in apps {
            if let id = app.bundleID, ausgeschlossen.contains(id) { continue }
            for f in AXFenster.fenster(von: app.pid, zeitlimit: 0.3) {
                guard let id = f.fensterID, !ausser.contains(id), f.istStandardfenster, !f.istVollbild else { continue }
                let minimiert = f.istMinimiert
                let aufSchirm = rang[id] != nil
                // Weder sichtbar noch minimiert noch ausgeblendet: liegt auf einem anderen Space.
                guard aufSchirm || minimiert || app.ausgeblendet else { continue }
                guard let r = f.rahmen, r.width >= 60, r.height >= 40 else { continue }
                let titel = (f.titel ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let k = Fensterkandidat(id: id, fenster: f, titel: titel.isEmpty ? app.name : titel, appName: app.name,
                                        symbol: app.symbol, rahmen: r, minimiert: minimiert,
                                        ausgeblendet: app.ausgeblendet && !aufSchirm)
                let sortierung = aufSchirm ? rang[id]! : (minimiert ? 100_000 : 200_000) + ergebnis.count
                ergebnis.append((k, sortierung))
            }
        }
        return ergebnis.sorted { $0.sortierung < $1.sortierung }.map(\.kandidat)
    }

    struct SichtbaresFenster {
        let id: CGWindowID
        let pid: pid_t
        let rahmen: CGRect
    }

    /// Sichtbare Fenster anderer Apps, die überwiegend auf diesem Bildschirm
    /// liegen – vorderstes zuerst. Für die Trennlinie: Wer steht auf der anderen Seite?
    static func sichtbareFenster(auf b: Bildschirm, ausser: CGWindowID?, ausgeschlossen: Set<String> = []) -> [SichtbaresFenster] {
        let eigene = getpid()
        let regulaerePIDs = Set(NSWorkspace.shared.runningApplications
            .filter { app in
                guard app.activationPolicy == .regular else { return false }
                if let id = app.bundleIdentifier, ausgeschlossen.contains(id) { return false }
                return true
            }
            .map(\.processIdentifier))
        let liste = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        return liste.compactMap { w in
            guard (w[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let n = (w[kCGWindowNumber as String] as? NSNumber)?.uint32Value, n != ausser,
                  let pid = (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, pid != eigene,
                  regulaerePIDs.contains(pid),
                  let d = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: d as CFDictionary),
                  r.width >= 100, r.height >= 100 else { return nil }
            let s = r.intersection(b.sichtbar)
            guard !s.isNull, s.width * s.height >= r.width * r.height * 0.5 else { return nil }
            return SichtbaresFenster(id: n, pid: pid, rahmen: r)
        }
    }

    /// Rahmen aller sichtbaren normalen Fenster (Oben-links-Raum) – für
    /// „Ist die andere Seite schon belegt?“.
    static func sichtbareRahmen(ausser: Set<CGWindowID>) -> [CGRect] {
        let eigene = getpid()
        let liste = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        return liste.compactMap { w in
            guard (w[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let n = (w[kCGWindowNumber as String] as? NSNumber)?.uint32Value, !ausser.contains(n),
                  (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value != eigene,
                  let d = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: d as CFDictionary) else { return nil }
            return r
        }
    }
}

/// Vorschaubilder für Snap Assist über ScreenCaptureKit. Nur mit der Freigabe
/// „Bildschirmaufnahme“ – ohne sie zeigt Snap Assist App-Symbole.
enum Vorschaubilder {
    static func aufnehmen(_ ids: [CGWindowID], maxKante: CGFloat) async -> [CGWindowID: CGImage] {
        guard Berechtigungen.bildschirmaufnahme, !ids.isEmpty else { return [:] }
        guard let inhalt = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else { return [:] }
        let gesucht = Set(ids)
        let fenster = inhalt.windows.filter { gesucht.contains($0.windowID) }
        var bilder: [CGWindowID: CGImage] = [:]
        await withTaskGroup(of: (CGWindowID, CGImage?).self) { gruppe in
            for w in fenster {
                gruppe.addTask {
                    let filter = SCContentFilter(desktopIndependentWindow: w)
                    let konfig = SCStreamConfiguration()
                    let skala = min(1, maxKante / max(w.frame.width, w.frame.height, 1)) * 2 // Retina
                    konfig.width = max(Int(w.frame.width * skala), 2)
                    konfig.height = max(Int(w.frame.height * skala), 2)
                    konfig.showsCursor = false
                    konfig.ignoreShadowsSingleWindow = true
                    let bild = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: konfig)
                    return (w.windowID, bild)
                }
            }
            for await (id, bild) in gruppe {
                if let bild { bilder[id] = bild }
            }
        }
        return bilder
    }
}
