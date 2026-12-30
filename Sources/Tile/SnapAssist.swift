import AppKit
import TileKern
import SwiftUI

/// Snap Assist wie unter Windows: Nach dem Einrasten erscheint im frei
/// gebliebenen Bereich eine Auswahl der übrigen Fenster. Ein Klick (oder ↩)
/// setzt das gewählte Fenster genau dorthin. Bei Vierteln geht es reihum weiter.
@MainActor
final class SnapAssist {
    private let einstellungen: Einstellungen
    private let schieber: Fensterschieber
    private let modell = AssistModell()
    private var panel: AssistPanel?

    private var warteschlange: [Zone] = []
    private var zone: Zone?
    private var bildschirm: Bildschirm?
    private var ausgeschlossen: Set<CGWindowID> = []
    private var kandidaten: [CGWindowID: Fensterkandidat] = [:]
    /// Das zuletzt platzierte Fenster – bekommt den Fokus, wenn Snap Assist endet.
    private var zuletzt: AXFenster?
    /// Jeder Neustart und jedes Schließen zählt hoch; verspätete Hintergrundarbeit
    /// eines alten Durchgangs verwirft sich daran selbst.
    private var durchgang = 0

    private var globaleWaechter: [Any] = []
    private var tastenWaechter: Any?
    private var benachrichtigungen: [NSObjectProtocol] = []

    init(einstellungen: Einstellungen, schieber: Fensterschieber) {
        self.einstellungen = einstellungen
        self.schieber = schieber
        modell.waehlen = { [weak self] id in self?.waehlen(id) }
        modell.schliessen = { [weak self] in self?.schliessen(fokusZurueck: true) }
    }

    var istSichtbar: Bool { panel?.isVisible == true && panel?.alphaValue ?? 0 > 0 }
    var anzahlKarten: Int { modell.karten.count }

    /// Nach dem Einrasten von `f` in `zone`: freie Bereiche anbieten. `restzonen`:
    /// die übrigen Zonen des Layouts, das auf der Vorauswahl-Leiste gewählt wurde.
    func anbieten(nach zone: Zone, auf b: Bildschirm, eingerastet f: AXFenster, restzonen: [Zone]? = nil) {
        schliessen(fokusZurueck: false)
        guard einstellungen.snapAssist else { return }
        let eigene = Set([f.fensterID].compactMap { $0 })
        if let restzonen {
            let fenster = Fensterkatalog.sichtbareFenster(auf: b, ausser: f.fensterID)
                .map { schieber.zuletztGerueckt[$0.id] ?? $0.rahmen }
            let ablage = f.rahmen ?? Layout.rechteck(fuer: zone, in: b.sichtbar, abstand: schieber.abstand)
            warteschlange = Assist.freieZonen(restzonen, neben: ablage, in: b.sichtbar, abstand: schieber.abstand, fenster: fenster)
        } else {
            let belegt = Fensterkatalog.sichtbareRahmen(ausser: eigene)
            warteschlange = Assist.freieFolgeZonen(nach: zone, in: b.sichtbar, abstand: schieber.abstand, belegteRahmen: belegt)
        }
        guard !warteschlange.isEmpty else { return }
        bildschirm = b
        zuletzt = f
        ausgeschlossen = eigene
        durchgang += 1
        // Schon während der Fensterabfrage wachen: Ein Klick oder App-Wechsel in
        // dieser Zeit verwirft das späte Ergebnis, statt ein Panel aufzudrängen.
        waechterAn()
        naechsteZone(durchgang)
    }

    func schliessen(fokusZurueck: Bool) {
        durchgang += 1
        warteschlange = []
        waechterAus()
        if let p = panel, p.isVisible {
            let d = durchgang
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.14
                p.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.durchgang == d else { return }
                    p.orderOut(nil)
                    self.modell.karten = []
                }
            })
        }
        if fokusZurueck { zuletzt?.fokussieren() }
    }

    // MARK: Ablauf

    private func naechsteZone(_ d: Int) {
        guard d == durchgang, bildschirm != nil else { return }
        guard !warteschlange.isEmpty else {
            schliessen(fokusZurueck: true)
            return
        }
        let z = warteschlange.removeFirst()
        let apps = Fensterkatalog.apps()
        let aus = ausgeschlossen
        let ausgeschlosseneApps = Set(einstellungen.ausgeschlosseneApps)
        // Fenster aller Apps abfragen dauert je nach App-Zahl bis zu einigen
        // hundert Millisekunden – nicht auf dem Hauptthread.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let liste = Fensterkatalog.kandidaten(apps: apps, ausser: aus, ausgeschlossen: ausgeschlosseneApps)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, d == self.durchgang, let b = self.bildschirm else { return }
                    if liste.isEmpty {
                        self.schliessen(fokusZurueck: true)
                    } else {
                        self.zeigen(liste, zone: z, auf: b, durchgang: d)
                    }
                }
            }
        }
    }

    private func zeigen(_ liste: [Fensterkandidat], zone z: Zone, auf b: Bildschirm, durchgang d: Int) {
        zone = z
        kandidaten = Dictionary(liste.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let bereich = Layout.rechteck(fuer: z, in: b.sichtbar, abstand: schieber.abstand)

        // Innenfläche: Außenrand 10, Polster 28, Kopfzeile ~64.
        let flaeche = CGSize(width: max(bereich.width - 2 * 10 - 2 * 28, 100),
                             height: max(bereich.height - 2 * 10 - 2 * 28 - 64, 80))
        let raster = AssistRaster.aufteilung(anzahl: liste.count, flaeche: flaeche)
        modell.ueberschrift = L("assist.ueberschrift", z.zielText)
        modell.spalten = raster.spalten
        modell.karte = raster.karte
        modell.mussRollen = raster.mussRollen
        modell.karten = liste.map {
            AssistKarte(id: $0.id, titel: $0.titel, appName: $0.appName, symbol: $0.symbol, bild: nil,
                        hinweis: $0.minimiert ? L("assist.hinweis.minimiert") : ($0.ausgeblendet ? L("assist.hinweis.ausgeblendet") : nil))
        }
        modell.auswahl = 0

        let p = panel ?? bauePanel()
        p.setFrame(Bildschirme.appKit(bereich), display: true)
        if !p.isVisible || p.alphaValue < 1 {
            if !p.isVisible { p.alphaValue = 0 }
            p.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                p.animator().alphaValue = 1
            }
        }
        p.makeKey()
        waechterAn()

        if einstellungen.vorschaubilder, Berechtigungen.bildschirmaufnahme {
            let ids = liste.filter { !$0.minimiert && !$0.ausgeblendet }.map(\.id)
            let kante = max(raster.karte.width, raster.karte.height)
            Task { @MainActor [weak self] in
                let bilder = await Vorschaubilder.aufnehmen(ids, maxKante: kante)
                guard let self, d == self.durchgang else { return }
                for i in self.modell.karten.indices {
                    if let bild = bilder[self.modell.karten[i].id] { self.modell.karten[i].bild = bild }
                }
            }
        }
    }

    private func waehlen(_ id: CGWindowID) {
        guard let k = kandidaten[id], let z = zone, let b = bildschirm else { return }
        // Bis die nächste Zone steht, keine zweite Wahl (Doppelklick, ↩ ↩) –
        // sonst würde dieselbe Zone doppelt verbraucht.
        zone = nil
        let f = k.fenster
        if k.ausgeblendet { NSRunningApplication(processIdentifier: f.pid)?.unhide() }
        if k.minimiert {
            f.setzeMinimiert(false)
            // Das Aufziehen aus dem Dock dauert – danach noch einmal setzen.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                MainActor.assumeIsolated {
                    _ = self?.schieber.einrasten(f, in: z, auf: b)
                }
            }
        }
        schieber.einrasten(f, in: z, auf: b, vorher: k.rahmen)
        zuletzt = f
        ausgeschlossen.insert(id)
        if warteschlange.isEmpty {
            schliessen(fokusZurueck: true)
        } else {
            f.nachVorne()
            durchgang += 1
            naechsteZone(durchgang)
        }
    }

    private func bewege(_ schritt: Int) {
        guard !modell.karten.isEmpty else { return }
        modell.auswahl = min(max(modell.auswahl + schritt, 0), modell.karten.count - 1)
    }

    // MARK: Fenster und Wächter

    private func bauePanel() -> AssistPanel {
        let p = AssistPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .floating
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.becomesKeyOnlyIfNeeded = false
        p.animationBehavior = .none
        p.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
        let host = NSHostingView(rootView: AssistAnsicht(modell: modell))
        host.autoresizingMask = [.width, .height]
        p.contentView = host
        panel = p
        return p
    }

    private func waechterAn() {
        guard globaleWaechter.isEmpty else { return }
        // Klick irgendwo anders: Snap Assist zu, Fokus bleibt, wo geklickt wurde.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.schliessen(fokusZurueck: false) }
        }) { globaleWaechter.append(m) }
        tastenWaechter = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            let verbraucht = MainActor.assumeIsolated {
                guard let self, self.istSichtbar else { return false }
                return self.taste(e)
            }
            return verbraucht ? nil : e
        }
        let nc = NSWorkspace.shared.notificationCenter
        benachrichtigungen.append(nc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.schliessen(fokusZurueck: false) }
        })
        // ⌘Tab, Spotlight & Co.: Eine andere App wird aktiv, ohne dass geklickt wurde.
        // Die App des eben platzierten Fensters zählt nicht – die holt Tile selbst nach vorn.
        benachrichtigungen.append(nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated {
                guard let self, let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.processIdentifier != getpid(), app.processIdentifier != self.zuletzt?.pid else { return }
                self.schliessen(fokusZurueck: false)
            }
        })
        benachrichtigungen.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.schliessen(fokusZurueck: false) }
        })
    }

    private func waechterAus() {
        globaleWaechter.forEach(NSEvent.removeMonitor)
        globaleWaechter = []
        if let t = tastenWaechter { NSEvent.removeMonitor(t) }
        tastenWaechter = nil
        benachrichtigungen.forEach {
            NSWorkspace.shared.notificationCenter.removeObserver($0)
            NotificationCenter.default.removeObserver($0)
        }
        benachrichtigungen = []
    }

    /// Tastatur im Snap Assist. `true` = verbraucht.
    private func taste(_ e: NSEvent) -> Bool {
        switch e.keyCode {
        case 53: schliessen(fokusZurueck: true)                           // esc
        case 36, 76:                                                       // ↩, Enter
            if modell.karten.indices.contains(modell.auswahl) { waehlen(modell.karten[modell.auswahl].id) }
        case 123: bewege(-1)                                               // ←
        case 124: bewege(1)                                                // →
        case 125: bewege(modell.spalten)                                   // ↓
        case 126: bewege(-modell.spalten)                                  // ↑
        case 48: bewege(e.modifierFlags.contains(.shift) ? -1 : 1)         // ⇥
        default:
            // 1…9 wählt direkt
            if let z = e.charactersIgnoringModifiers?.first?.wholeNumberValue, (1...9).contains(z),
               modell.karten.indices.contains(z - 1) {
                waehlen(modell.karten[z - 1].id)
                return true
            }
            return false
        }
        return true
    }
}

/// Darf Tastatur bekommen, ohne Tile zur aktiven App zu machen – die App des
/// eben eingerasteten Fensters bleibt vorne.
final class AssistPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

// MARK: - Oberfläche

@MainActor
final class AssistModell: ObservableObject {
    @Published var karten: [AssistKarte] = []
    @Published var auswahl = 0
    @Published var spalten = 1
    @Published var karte = CGSize(width: 240, height: 165)
    @Published var mussRollen = false
    @Published var ueberschrift = ""
    var waehlen: (CGWindowID) -> Void = { _ in }
    var schliessen: () -> Void = {}
}

struct AssistKarte: Identifiable {
    let id: CGWindowID
    let titel: String
    let appName: String
    let symbol: NSImage
    var bild: CGImage?
    let hinweis: String?
}

struct AssistAnsicht: View {
    @ObservedObject var modell: AssistModell

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 4) {
                Text(modell.ueberschrift)
                    .font(.system(size: 17, weight: .semibold))
                Text(L("assist.untertitel"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            raster
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glasHintergrund(eckenRadius: 22)
        .padding(10)
        // Klick neben die Karten schließt – sonst läge das Panel wie eine
        // unsichtbare Wand über den Fenstern dahinter.
        .contentShape(Rectangle())
        .onTapGesture { modell.schliessen() }
        .accessibilityAction(named: L("assist.schliessen")) { modell.schliessen() }
    }

    @ViewBuilder private var raster: some View {
        let spalten = Array(repeating: GridItem(.fixed(modell.karte.width), spacing: 16), count: max(modell.spalten, 1))
        let gitter = LazyVGrid(columns: spalten, spacing: 16) {
            ForEach(Array(modell.karten.enumerated()), id: \.element.id) { i, k in
                KarteAnsicht(karte: k, groesse: modell.karte, nummer: i + 1, ausgewaehlt: i == modell.auswahl) {
                    modell.waehlen(k.id)
                }
                .onHover { drin in if drin { modell.auswahl = i } }
            }
        }
        if modell.mussRollen {
            ScrollViewReader { leser in
                ScrollView { gitter.padding(6) }
                    .onChange(of: modell.auswahl) { _, neu in
                        guard modell.karten.indices.contains(neu) else { return }
                        withAnimation(.easeOut(duration: 0.15)) { leser.scrollTo(modell.karten[neu].id) }
                    }
            }
        } else {
            gitter
        }
    }
}

private struct KarteAnsicht: View {
    let karte: AssistKarte
    let groesse: CGSize
    let nummer: Int
    let ausgewaehlt: Bool
    let aktion: () -> Void

    var body: some View {
        Button(action: aktion) {
            VStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                    if let bild = karte.bild {
                        Image(decorative: bild, scale: 2)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                            .padding(8)
                    } else {
                        Image(nsImage: karte.symbol)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: min(80, (groesse.height - 48) * 0.62))
                            .shadow(color: .black.opacity(0.15), radius: 3, y: 2)
                    }
                    if let hinweis = karte.hinweis {
                        Text(hinweis)
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.thinMaterial, in: Capsule())
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                            .padding(8)
                    }
                }
                .frame(height: max(groesse.height - 48, 40))

                HStack(spacing: 7) {
                    Image(nsImage: karte.symbol)
                        .resizable()
                        .frame(width: 18, height: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(karte.titel)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(karte.appName)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if nummer <= 9 {
                        Text("\(nummer)")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                            .frame(width: 18, height: 18)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                }
                .padding(.horizontal, 2)
            }
            .padding(8)
            .frame(width: groesse.width, height: groesse.height)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(ausgewaehlt ? Color.accentColor.opacity(0.20) : Color.primary.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(ausgewaehlt ? Color.accentColor : Color.primary.opacity(0.10), lineWidth: ausgewaehlt ? 2.5 : 1)
            )
            .scaleEffect(ausgewaehlt ? 1.03 : 1)
            .animation(.spring(response: 0.26, dampingFraction: 0.78), value: ausgewaehlt)
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(karte.titel), \(karte.appName)")
        .accessibilityHint(L("assist.karte.accessibilityHint"))
    }
}

extension View {
    /// Liquid Glass ab macOS 26, sonst Milchglas.
    @ViewBuilder func glasHintergrund(eckenRadius r: CGFloat) -> some View {
        if #available(macOS 26.0, *) {
            self
                .background(Color(nsColor: .windowBackgroundColor).opacity(0.25), in: RoundedRectangle(cornerRadius: r, style: .continuous))
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: r, style: .continuous))
        } else {
            self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: r, style: .continuous))
        }
    }
}
