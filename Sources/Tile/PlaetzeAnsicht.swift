import SwiftUI
import TileKern

/// Feste Plätze: welche App in welche Zone gehört.
struct PlaetzeAbschnitt: View {
    @ObservedObject var einstellungen: Einstellungen

    /// Ab dieser Zone startet eine neue Zuordnung.
    private static let vorschlag = Zone.linkeHaelfte

    var body: some View {
        Section {
            if einstellungen.appPlaetze.isEmpty {
                Text(L("plaetze.leer"))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(einstellungen.appPlaetze.keys.sorted(), id: \.self) { bundleID in
                    AppZeile(bundleID: bundleID, entfernen: { einstellungen.appPlaetze[bundleID] = nil }) {
                        if einstellungen.istAusgeschlossen(bundleID: bundleID) {
                            Text(L("plaetze.ausgeschlossen"))
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                        Picker(L("plaetze.zone"), selection: zone(bundleID)) {
                            ForEach(Zone.allCases, id: \.self) { Text($0.name).tag($0) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                }
            }
            AppHinzufuegen(panelKnopf: L("plaetze.panel.knopf"),
                           schonDabei: { einstellungen.appPlaetze[$0] != nil || einstellungen.istAusgeschlossen(bundleID: $0) },
                           hinzufuegen: { id in
                               if einstellungen.appPlaetze[id] == nil { einstellungen.appPlaetze[id] = Self.vorschlag }
                           })
        } header: {
            Text(L("plaetze.titel"))
        } footer: {
            Text(L("plaetze.fusszeile"))
        }
    }

    private func zone(_ bundleID: String) -> Binding<Zone> {
        Binding(get: { einstellungen.appPlaetze[bundleID] ?? Self.vorschlag },
                set: { einstellungen.appPlaetze[bundleID] = $0 })
    }
}
