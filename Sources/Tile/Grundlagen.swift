import AppKit
import TileKern
import os

enum Log {
    static let allgemein = Logger(subsystem: "de.szsoftware.tile", category: "allgemein")
    static let ziehen = Logger(subsystem: "de.szsoftware.tile", category: "ziehen")
    static let fenster = Logger(subsystem: "de.szsoftware.tile", category: "fenster")
}

/// Ein Bildschirm, umgerechnet in den Oben-links-Raum der Bedienungshilfen.
struct Bildschirm {
    let screen: NSScreen
    /// Voller Rahmen mit Menüleiste und Dock – bis hierhin kommt der Zeiger.
    let rahmen: CGRect
    /// Was Fenster belegen dürfen: ohne Menüleiste und sichtbares Dock.
    let sichtbar: CGRect
}

@MainActor
enum Bildschirme {
    private static var cache: (zeit: TimeInterval, schirme: [Bildschirm])?
    private static let beobachter: NSObjectProtocol = NotificationCenter.default.addObserver(
        forName: NSApplication.didChangeScreenParametersNotification,
        object: nil,
        queue: .main
    ) { _ in
        MainActor.assumeIsolated {
            cache = nil
        }
    }

    /// Höhe des Menüleisten-Bildschirms – Bezugspunkt beider Koordinatenräume.
    static var hauptHoehe: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    static func alle() -> [Bildschirm] {
        _ = beobachter
        let jetzt = ProcessInfo.processInfo.systemUptime
        if let c = cache, jetzt - c.zeit < 0.5 {
            return c.schirme
        }
        let h = hauptHoehe
        let schirme = NSScreen.screens
        let rahmen = schirme.map { Geometrie.spiegeln($0.frame, hauptHoehe: h) }
        // Wie macOS beim Kacheln: Menüleiste oben und Dock unten bleiben frei.
        var sichtbar = schirme.map { Geometrie.spiegeln($0.visibleFrame, hauptHoehe: h) }
        // Das Dock unten springt zu dem Bildschirm, an dessen Unterkante die Maus
        // zuletzt war – sein Platz bleibt deshalb auf jedem Bildschirm frei.
        if dockUnten {
            let hoehe = Geometrie.dockHoehe(rahmen: rahmen, sichtbar: sichtbar)
            sichtbar = zip(sichtbar, rahmen).map { Geometrie.mitDockPlatz(sichtbar: $0, rahmen: $1, dockHoehe: hoehe) }
        }
        let ergebnis = schirme.indices.map { Bildschirm(screen: schirme[$0], rahmen: rahmen[$0], sichtbar: sichtbar[$0]) }
        cache = (jetzt, ergebnis)
        return ergebnis
    }

    /// Steht das Dock unten (Werkseinstellung)? Links oder rechts bleibt es auf
    /// seinem Bildschirm, dann gilt jeweils der eigene sichtbare Bereich.
    private static var dockUnten: Bool {
        (CFPreferencesCopyAppValue("orientation" as CFString, "com.apple.dock" as CFString) as? String ?? "bottom") == "bottom"
    }

    /// Mauszeiger im Oben-links-Raum.
    static func zeiger() -> CGPoint {
        Geometrie.spiegeln(NSEvent.mouseLocation, hauptHoehe: hauptHoehe)
    }

    static func unter(_ p: CGPoint) -> Bildschirm? {
        let a = alle()
        guard let i = Geometrie.bildschirmIndex(fuer: p, in: a.map(\.rahmen)) else { return nil }
        return a[i]
    }

    static func fuer(_ r: CGRect) -> Bildschirm? {
        let a = alle()
        guard let i = Geometrie.bildschirmIndex(fuer: r, in: a.map(\.rahmen)) else { return nil }
        return a[i]
    }

    /// Oben-links-Rechteck → AppKit-Fensterrahmen.
    static func appKit(_ r: CGRect) -> CGRect {
        Geometrie.spiegeln(r, hauptHoehe: hauptHoehe)
    }
}

// MARK: - Namen für Menü, Einstellungen und Snap Assist

extension Zone {
    var name: String {
        switch self {
        case .maximieren: L("zone.maximieren")
        case .linkeHaelfte: L("zone.linkeHaelfte")
        case .rechteHaelfte: L("zone.rechteHaelfte")
        case .obereHaelfte: L("zone.obereHaelfte")
        case .untereHaelfte: L("zone.untereHaelfte")
        case .obenLinks: L("zone.obenLinks")
        case .obenRechts: L("zone.obenRechts")
        case .untenLinks: L("zone.untenLinks")
        case .untenRechts: L("zone.untenRechts")
        case .linkesDrittel: L("zone.linkesDrittel")
        case .mittleresDrittel: L("zone.mittleresDrittel")
        case .rechtesDrittel: L("zone.rechtesDrittel")
        case .linkeZweiDrittel: L("zone.linkeZweiDrittel")
        case .rechteZweiDrittel: L("zone.rechteZweiDrittel")
        }
    }

    /// „Welches Fenster … ?“
    var zielText: String {
        switch self {
        case .maximieren: L("zone.ziel.maximieren")
        case .linkeHaelfte: L("zone.ziel.linkeHaelfte")
        case .rechteHaelfte: L("zone.ziel.rechteHaelfte")
        case .obereHaelfte: L("zone.ziel.obereHaelfte")
        case .untereHaelfte: L("zone.ziel.untereHaelfte")
        case .obenLinks: L("zone.ziel.obenLinks")
        case .obenRechts: L("zone.ziel.obenRechts")
        case .untenLinks: L("zone.ziel.untenLinks")
        case .untenRechts: L("zone.ziel.untenRechts")
        case .linkesDrittel: L("zone.ziel.linkesDrittel")
        case .mittleresDrittel: L("zone.ziel.mittleresDrittel")
        case .rechtesDrittel: L("zone.ziel.rechtesDrittel")
        case .linkeZweiDrittel: L("zone.ziel.linkeZweiDrittel")
        case .rechteZweiDrittel: L("zone.ziel.rechteZweiDrittel")
        }
    }
}

extension Fensteraktion {
    var name: String {
        switch self {
        case .pfeil(.links): L("aktion.pfeil.links")
        case .pfeil(.rechts): L("aktion.pfeil.rechts")
        case .pfeil(.hoch): L("aktion.pfeil.hoch")
        case .pfeil(.runter): L("aktion.pfeil.runter")
        case .einrasten(let z): z.name
        case .zentrieren: L("aktion.zentrieren")
        case .wiederherstellen: L("aktion.wiederherstellen")
        case .naechsterBildschirm: L("aktion.naechsterBildschirm")
        case .vorherigerBildschirm: L("aktion.vorherigerBildschirm")
        }
    }
}
