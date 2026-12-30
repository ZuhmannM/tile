import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Einstellungen → Apps: feste Plätze und Ausschlussliste.
struct AppsAnsicht: View {
    @ObservedObject var einstellungen: Einstellungen

    var body: some View {
        Form {
            PlaetzeAbschnitt(einstellungen: einstellungen)
            AusschlussAbschnitt(einstellungen: einstellungen)
        }
        .formStyle(.grouped)
    }
}

/// Name und Symbol zu einer Bundle-ID – auch wenn die App nicht (mehr) da ist.
@MainActor
enum AppInfo {
    static func fuer(_ bundleID: String) -> (name: String, symbol: NSImage) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let symbol = NSWorkspace.shared.icon(forFile: url.path)
            let info = Bundle(url: url)?.infoDictionary
            let name = (info?["CFBundleDisplayName"] as? String)
                ?? (info?["CFBundleName"] as? String)
                ?? url.deletingPathExtension().lastPathComponent
            return (name, symbol)
        }
        if let laufend = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            let symbol = laufend.icon ?? NSWorkspace.shared.icon(for: .application)
            let name = laufend.localizedName ?? bundleID
            return (name, symbol)
        }
        return (bundleID, NSWorkspace.shared.icon(for: .application))
    }
}

/// Eine App in einer Liste: Symbol, Name, rechts die eigenen Bedienelemente und Entfernen.
struct AppZeile<Rechts: View>: View {
    let bundleID: String
    let entfernen: () -> Void
    @ViewBuilder var rechts: () -> Rechts

    var body: some View {
        let info = AppInfo.fuer(bundleID)
        HStack(spacing: 10) {
            Image(nsImage: info.symbol)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(info.name)
                    .lineLimit(1)
                if info.name != bundleID {
                    Text(bundleID)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            rechts()
            Button(action: entfernen) {
                Image(systemName: "minus.circle")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help(L("apps.entfernen.hilfe"))
            .accessibilityLabel(L("apps.entfernen.accessibility", info.name))
        }
    }
}

/// „App wählen …“ und „Laufende App hinzufügen“.
struct AppHinzufuegen: View {
    /// Beschriftung des Knopfs in der Dateiauswahl.
    let panelKnopf: String
    /// Schon in der Liste – nicht noch einmal anbieten.
    let schonDabei: (String) -> Bool
    let hinzufuegen: (String) -> Void
    @State private var laufende: [LaufendeApp] = []

    private struct LaufendeApp {
        let bundleID: String
        let name: String
    }

    var body: some View {
        let angebot = laufende.filter { !schonDabei($0.bundleID) }
        HStack(spacing: 10) {
            Button(L("apps.appWaehlen")) {
                appAuswaehlen()
            }
            Menu(L("apps.laufendeHinzufuegen")) {
                if angebot.isEmpty {
                    Text(L("apps.keineLaufenden"))
                } else {
                    ForEach(angebot, id: \.bundleID) { app in
                        Button(app.name) { hinzufuegen(app.bundleID) }
                    }
                }
            }
            .fixedSize()
        }
        .onAppear { laufende = Self.laufendeApps() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
            laufende = Self.laufendeApps()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
            laufende = Self.laufendeApps()
        }
    }

    private static func laufendeApps() -> [LaufendeApp] {
        let eigenePID = getpid()
        let eigeneID = Bundle.main.bundleIdentifier
        var gesehen: Set<String> = []
        return NSWorkspace.shared.runningApplications
            .compactMap { app -> LaufendeApp? in
                guard app.activationPolicy == .regular,
                      !app.isTerminated,
                      app.processIdentifier != eigenePID,
                      let id = app.bundleIdentifier,
                      !id.isEmpty,
                      id != eigeneID,
                      gesehen.insert(id).inserted else { return nil }
                let name = app.localizedName ?? AppInfo.fuer(id).name
                return LaufendeApp(bundleID: id, name: name)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func appAuswaehlen() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = panelKnopf
        let eigeneID = Bundle.main.bundleIdentifier
        let auswerten: (NSApplication.ModalResponse) -> Void = { antwort in
            guard antwort == .OK else { return }
            Task { @MainActor in
                for url in panel.urls {
                    if let id = Bundle(url: url)?.bundleIdentifier, id != eigeneID {
                        hinzufuegen(id)
                    }
                }
            }
        }
        if let fenster = NSApp.keyWindow {
            panel.beginSheetModal(for: fenster, completionHandler: auswerten)
        } else {
            panel.begin(completionHandler: auswerten)
        }
    }
}
