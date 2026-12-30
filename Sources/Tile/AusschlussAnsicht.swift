import SwiftUI

/// Verwaltung der App-Ausschlussliste in den Einstellungen.
struct AusschlussAbschnitt: View {
    @ObservedObject var einstellungen: Einstellungen

    var body: some View {
        Section {
            if einstellungen.ausgeschlosseneApps.isEmpty {
                Text(L("ausschluss.leer"))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(einstellungen.ausgeschlosseneApps, id: \.self) { bundleID in
                    AppZeile(bundleID: bundleID, entfernen: { einstellungen.einschliessen(bundleID) }) {}
                }
            }
            AppHinzufuegen(panelKnopf: L("ausschluss.panel.knopf"),
                           schonDabei: { einstellungen.istAusgeschlossen(bundleID: $0) },
                           hinzufuegen: { einstellungen.ausschliessen($0) })
        } header: {
            Text(L("ausschluss.titel"))
        } footer: {
            Text(L("ausschluss.fusszeile"))
        }
    }
}
