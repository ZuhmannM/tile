import AppKit
import SwiftUI
import TileKern

/// Zeigt die Vorauswahl-Leiste: erst den Griff, aufgeklappt die Layout-Kacheln.
/// Anders als die `Vorschau` liegt sie *über* dem gezogenen Fenster – das hängt
/// am Zeiger und würde die Kacheln sonst verdecken. Nur Anzeige: Klicks gehen
/// hindurch, was getroffen ist, entscheidet `Ziehen`.
@MainActor
final class Leistenpanel {
    private let panel: NSPanel
    private let modell = LeistenModell()
    private(set) var sichtbar = false
    private var generation = 0

    init() {
        panel = AnzeigePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
        let host = NSHostingView(rootView: LeistenAnsicht(modell: modell))
        // Der Rahmen kommt immer von hier; Menüleiste und Kameraaussparung schieben nichts.
        host.sizingOptions = []
        host.safeAreaRegions = []
        panel.contentView = host
    }

    /// Für den Selbsttest.
    var fensterNummer: Int { panel.windowNumber }
    var istOffen: Bool { sichtbar && modell.offen }

    /// Einmal unsichtbar durchrechnen, damit der erste Zug nicht ruckelt.
    func vorbereiten(_ leiste: Leiste) {
        guard !sichtbar, !leiste.gruppen.isEmpty else { return }
        einrichten(leiste)
        panel.contentView?.layoutSubtreeIfNeeded()
    }

    /// Darf bei jeder Mausbewegung kommen: Gezeichnet wird nur, was sich geändert hat.
    func zeigen(_ leiste: Leiste, offen: Bool, treffer: Leiste.Treffer?) {
        guard !leiste.gruppen.isEmpty else {
            verbergen()
            return
        }
        if !sichtbar || modell.leiste?.rahmen != leiste.rahmen {
            // Neu oder auf einem anderen Bildschirm: dort frisch einblenden, nicht hinüberrutschen.
            sichtbar = true
            generation += 1
            panel.alphaValue = 0
            einrichten(leiste)
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.15
                panel.animator().alphaValue = 1
            }
        }
        if modell.offen != offen { modell.offen = offen }
        if modell.treffer != treffer { modell.treffer = treffer }
    }

    func verbergen() {
        guard sichtbar else { return }
        sichtbar = false
        generation += 1
        let g = generation
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == g else { return }
                self.panel.orderOut(nil)
            }
        })
    }

    /// Zugeklappt an die Stelle dieser Leiste setzen, ohne Animation.
    private func einrichten(_ leiste: Leiste) {
        var ruhig = Transaction()
        ruhig.disablesAnimations = true
        withTransaction(ruhig) {
            modell.offen = false
            modell.treffer = nil
            modell.leiste = leiste
        }
        let rand = LeistenAnsicht.rand
        panel.setFrame(Bildschirme.appKit(leiste.rahmen.insetBy(dx: -rand, dy: -rand)), display: true)
    }
}

/// Nimmt nie Tastatur oder Fokus und bleibt genau dort, wo es hingesetzt wird.
private final class AnzeigePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
}

// MARK: - Oberfläche

@MainActor
final class LeistenModell: ObservableObject {
    @Published var leiste: Leiste?
    @Published var offen = false
    @Published var treffer: Leiste.Treffer?
}

/// Griff und Leiste sind dieselbe Fläche: Sie wächst vom Griff aus auf, die
/// Kacheln darin stehen von Anfang an an ihrem Platz.
struct LeistenAnsicht: View {
    /// Platz rundum für den Schatten.
    static let rand: CGFloat = 24

    @ObservedObject var modell: LeistenModell
    @Environment(\.accessibilityReduceMotion) private var ohneBewegung

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let l = modell.leiste { flaeche(l) }
        }
        .animation(ohneBewegung ? nil : .easeOut(duration: 0.18), value: modell.offen)
        .animation(ohneBewegung ? nil : .easeOut(duration: 0.08), value: modell.treffer)
        .accessibilityHidden(true)
    }

    private func flaeche(_ l: Leiste) -> some View {
        let r = modell.offen ? l.rahmen : l.griff
        let radius: CGFloat = modell.offen ? 18 : l.griff.height / 2
        let form = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return Color.clear
            .frame(width: r.width, height: r.height)
            .overlay(alignment: .top) { kacheln(l).opacity(modell.offen ? 1 : 0) }
            .overlay {
                Capsule()
                    .fill(Color.primary.opacity(0.45))
                    .frame(width: 36, height: 4)
                    .opacity(modell.offen ? 0 : 1)
            }
            .clipShape(form)
            // Darunter hängt das gezogene Fenster mit beliebigem Inhalt – reines Glas
            // wäre davor nicht lesbar, deshalb fast deckend.
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.88).shadow(.drop(color: .black.opacity(0.3), radius: 9, y: 3)), in: form)
            .background { Color.clear.glasHintergrund(eckenRadius: radius) }
            .overlay { form.strokeBorder(Color.primary.opacity(0.22), lineWidth: 1) }
            .offset(x: r.minX - l.rahmen.minX + Self.rand, y: r.minY - l.rahmen.minY + Self.rand)
    }

    /// Alle Kacheln, jede genau auf dem Rahmen aus dem Kern – dort wird auch getroffen.
    private func kacheln(_ l: Leiste) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(l.gruppen.indices, id: \.self) { g in
                ForEach(l.gruppen[g].kacheln.indices, id: \.self) { k in
                    let r = l.gruppen[g].kacheln[k].rahmen
                    KachelAnsicht(getroffen: modell.treffer?.gruppe == g && modell.treffer?.kachel == k)
                        .frame(width: r.width, height: r.height)
                        .offset(x: r.minX - l.rahmen.minX, y: r.minY - l.rahmen.minY)
                }
            }
        }
        .frame(width: l.rahmen.width, height: l.rahmen.height)
    }
}

private struct KachelAnsicht: View {
    let getroffen: Bool

    var body: some View {
        let form = RoundedRectangle(cornerRadius: 5, style: .continuous)
        form
            .fill(getroffen ? Color(nsColor: .controlAccentColor) : Color.primary.opacity(0.16))
            .overlay { form.strokeBorder(Color.primary.opacity(getroffen ? 0 : 0.28), lineWidth: 1) }
    }
}
