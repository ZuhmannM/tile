#if DEBUG
import AppKit
import TileKern
import SwiftUI

/// `Tile --bilder <Ordner>` – rendert Einrichtung, Einstellungen und Snap Assist
/// als PNG (hell und dunkel), ohne dass jemand ein Bildschirmfoto machen muss.
/// Glas und Milchglas brauchen echten Hintergrund und erscheinen hier nur angedeutet.
@MainActor
enum Bildausgabe {
    static func schreiben(nach pfad: String, einstellungen: Einstellungen, status: Systemstatus, kuerzel: Tastenkuerzel) {
        let ordner = URL(fileURLWithPath: pfad)
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)

        let modell = AssistModell()
        let beispiele: [(String, String)] = [
            ("Projektplan.pages", "Pages"), ("Posteingang – 3 ungelesen", "Mail"), ("example.com", "Safari"),
            ("Notizen zur Reise", "Notizen"), ("main.swift", "Xcode"),
        ]
        let symbole = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.icon)
        modell.karten = beispiele.enumerated().map { i, b in
            AssistKarte(id: CGWindowID(i + 1), titel: b.0, appName: b.1,
                        symbol: symbole.isEmpty ? NSApp.applicationIconImage : symbole[i % symbole.count],
                        bild: nil, hinweis: i == 4 ? L("assist.hinweis.minimiert") : nil)
        }
        let flaeche = CGSize(width: 756 - 76, height: 945 - 76 - 64)
        let raster = AssistRaster.aufteilung(anzahl: modell.karten.count, flaeche: flaeche)
        modell.spalten = raster.spalten
        modell.karte = raster.karte
        modell.ueberschrift = L("assist.ueberschrift", Zone.rechteHaelfte.zielText)
        modell.auswahl = 1

        // Wunschgrößen der Fenster – die Fenster werden nie höher als der Bildschirm.
        print("Einrichtung möchte", NSHostingView(rootView: EinrichtungAnsicht(status: status, einstellungen: einstellungen, fertig: {})).fittingSize)
        print("Einstellungen möchten", NSHostingView(rootView: EinstellungenAnsicht(einstellungen: einstellungen, status: status, kuerzel: kuerzel)).fittingSize)
        for (name, erscheinung) in [("hell", NSAppearance.Name.aqua), ("dunkel", .darkAqua)] {
            let a = NSAppearance(named: erscheinung)!
            rendern(EinrichtungAnsicht(status: status, einstellungen: einstellungen, fertig: {}), groesse: nil, erscheinung: a,
                    nach: ordner.appendingPathComponent("einrichtung-\(name).png"))
            rendern(EinstellungenAnsicht(einstellungen: einstellungen, status: status, kuerzel: kuerzel), groesse: nil, erscheinung: a,
                    nach: ordner.appendingPathComponent("einstellungen-\(name).png"))
            rendern(AssistAnsicht(modell: modell).background(Schreibtisch()), groesse: CGSize(width: 756, height: 945), erscheinung: a,
                    nach: ordner.appendingPathComponent("assist-\(name).png"))
        }
    }

    private static func rendern<V: View>(_ ansicht: V, groesse: CGSize?, erscheinung: NSAppearance, nach url: URL) {
        let host = NSHostingView(rootView: ansicht.background(Color(nsColor: .windowBackgroundColor)))
        host.appearance = erscheinung
        let g = groesse ?? host.fittingSize
        let fenster = NSWindow(contentRect: CGRect(x: -20000, y: -20000, width: g.width, height: g.height),
                               styleMask: [.borderless], backing: .buffered, defer: false)
        fenster.appearance = erscheinung
        fenster.contentView = host
        host.frame = CGRect(origin: .zero, size: g)
        fenster.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        fenster.orderOut(nil)
    }
}

/// Bunter Hintergrund, damit man das Snap-Assist-Panel davor beurteilen kann.
private struct Schreibtisch: View {
    var body: some View {
        LinearGradient(colors: [Color(red: 0.25, green: 0.45, blue: 0.85), Color(red: 0.55, green: 0.3, blue: 0.75)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
#endif
