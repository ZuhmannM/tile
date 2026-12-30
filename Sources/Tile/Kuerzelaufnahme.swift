import AppKit
import Carbon.HIToolbox
import SwiftUI
import TileKern

/// Kompakter Knopf zum Aufnehmen eines eigenen Tastenkürzels für eine `Fensteraktion`.
@MainActor
struct KuerzelAufnehmer: View {
    let aktion: Fensteraktion
    @ObservedObject var kuerzel: Tastenkuerzel
    var onKonflikt: ((Fensteraktion) -> Void)?

    @State private var nimmtAuf = false
    @State private var konfliktAktion: Fensteraktion?
    @State private var monitor = TastaturMonitor()

    init(
        aktion: Fensteraktion,
        kuerzel: Tastenkuerzel,
        onKonflikt: ((Fensteraktion) -> Void)? = nil
    ) {
        self.aktion = aktion
        self.kuerzel = kuerzel
        self.onKonflikt = onKonflikt
    }

    var body: some View {
        HStack(spacing: 6) {
            if let konflikt = konfliktAktion {
                Text(L("kuerzel.konflikt.kurz", konflikt.kurzName))
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            }

            Button {
                if nimmtAuf {
                    aufnahmeBeenden()
                } else {
                    aufnahmeStarten()
                }
            } label: {
                Text(nimmtAuf ? L("kuerzel.aufnehmen.aufforderung") : kuerzel.kombination(fuer: aktion).anzeige)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(nimmtAuf ? Color.accentColor : Color.primary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(nimmtAuf ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.07))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(nimmtAuf ? Color.accentColor : Color.clear, lineWidth: 1.2)
                    )
            }
            .buttonStyle(.plain)
            .help(nimmtAuf ? L("kuerzel.aufnehmen.hilfe.aktiv") : L("kuerzel.aufnehmen.hilfe.inaktiv"))

            if kuerzel.istAngepasst(aktion) {
                Button {
                    aufnahmeBeenden()
                    konfliktAktion = nil
                    kuerzel.zuruecksetzen(fuer: aktion)
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(L("kuerzel.zuruecksetzen.hilfe"))
            }
        }
        .onChange(of: kuerzel.aufnahmeAktion) { _, aktiv in
            if nimmtAuf && aktiv != aktion {
                monitor.stoppen()
                nimmtAuf = false
                konfliktAktion = nil
            }
        }
        .onDisappear {
            aufnahmeBeenden()
        }
    }

    private func aufnahmeStarten() {
        konfliktAktion = nil
        nimmtAuf = true
        kuerzel.aufnahmeStarten(fuer: aktion)
        monitor.starten { eingabe in
            verarbeiten(eingabe)
        }
    }

    private func aufnahmeBeenden() {
        monitor.stoppen()
        if nimmtAuf {
            nimmtAuf = false
            kuerzel.aufnahmeBeenden(fuer: aktion)
        }
    }

    private func verarbeiten(_ eingabe: TastaturEingabe) -> Bool {
        guard kuerzel.aufnahmeAktion == aktion else {
            monitor.stoppen()
            nimmtAuf = false
            return false
        }
        switch eingabe {
        case .abbrechen:
            konfliktAktion = nil
            aufnahmeBeenden()
            return true
        case .ungueltig:
            return true
        case .kombination(let kombi):
            if let konflikt = kuerzel.setzen(kombi, fuer: aktion) {
                konfliktAktion = konflikt
                onKonflikt?(konflikt)
                return true
            }
            konfliktAktion = nil
            aufnahmeBeenden()
            return true
        }
    }
}

private enum TastaturEingabe: Sendable {
    case abbrechen
    case kombination(Tastenkombination)
    case ungueltig

    static func aus(_ event: NSEvent) -> TastaturEingabe {
        let mods = event.modifierFlags.intersection([.control, .option, .shift, .command])
        if Int(event.keyCode) == kVK_Escape && mods.isEmpty {
            return .abbrechen
        }
        if let kombi = Tastenkombination.aus(event) {
            return .kombination(kombi)
        }
        return .ungueltig
    }
}

/// Verwaltet einen lokalen `keyDown`-Monitor und räumt ihn bei `stoppen()` oder `deinit` zuverlässig auf.
@MainActor
private final class TastaturMonitor {
    private nonisolated(unsafe) var token: Any?

    deinit {
        if let token {
            NSEvent.removeMonitor(token)
        }
    }

    func starten(_ handler: @escaping @MainActor (TastaturEingabe) -> Bool) {
        stoppen()
        token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let eingabe = TastaturEingabe.aus(event)
            let verschlucken = MainActor.assumeIsolated {
                handler(eingabe)
            }
            return verschlucken ? nil : event
        }
    }

    func stoppen() {
        if let token {
            NSEvent.removeMonitor(token)
            self.token = nil
        }
    }
}
