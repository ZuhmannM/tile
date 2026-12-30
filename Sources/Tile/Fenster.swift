import AppKit
import TileKern
import SwiftUI

enum EinstellungsTab: Hashable {
    case allgemein
    case kuerzel
    case apps
    case einrichtung
}

@MainActor
final class EinstellungsSteuerung: ObservableObject {
    @Published var tab: EinstellungsTab = .allgemein
}

/// Öffnet Einrichtung und Einstellungen – jeweils höchstens ein Fenster.
@MainActor
final class Fensterverwaltung: NSObject, NSWindowDelegate {
    private let einstellungen: Einstellungen
    private let status: Systemstatus
    private let kuerzel: Tastenkuerzel
    private let einstellungsSteuerung = EinstellungsSteuerung()
    private var einrichtung: NSWindow?
    private var einstellungsFenster: NSWindow?

    init(einstellungen: Einstellungen, status: Systemstatus, kuerzel: Tastenkuerzel) {
        self.einstellungen = einstellungen
        self.status = status
        self.kuerzel = kuerzel
    }

    func einrichtungZeigen() {
        if let w = einrichtung { nachVorne(w); return }
        let ansicht = EinrichtungAnsicht(status: status, einstellungen: einstellungen) { [weak self] in
            self?.einstellungen.einrichtungGesehen = true
            self?.einrichtung?.close()
        }
        let w = baueFenster(ansicht, titel: L("fenster.einrichtung.titel"), durchsichtigerKopf: true, rollbar: true)
        einrichtung = w
        status.beobachten()
        nachVorne(w)
    }

    func einstellungenZeigen(tab: EinstellungsTab = .allgemein) {
        einstellungsSteuerung.tab = tab
        if let w = einstellungsFenster { nachVorne(w); return }
        let ansicht = EinstellungenAnsicht(
            einstellungen: einstellungen,
            status: status,
            kuerzel: kuerzel,
            steuerung: einstellungsSteuerung
        )
        let w = baueFenster(ansicht, titel: L("fenster.einstellungen.titel"), durchsichtigerKopf: false, rollbar: false)
        einstellungsFenster = w
        status.beobachten()
        nachVorne(w)
    }

    /// Fenster so hoch wie sein Inhalt – aber nie höher als der Bildschirm. Auf
    /// kleinen oder skalierten Bildschirmen („Mehr Platz“, „Größerer Text“) wird
    /// der Inhalt dann gerollt statt unten abgeschnitten.
    private func baueFenster<V: View>(_ ansicht: V, titel: String, durchsichtigerKopf: Bool, rollbar: Bool) -> NSWindow {
        let ideal = NSHostingView(rootView: ansicht).fittingSize
        let platz = (NSScreen.main?.visibleFrame.height ?? 800) - (durchsichtigerKopf ? 40 : 70)
        let groesse = NSSize(width: ideal.width, height: min(ideal.height, max(platz, 320)))
        let inhalt: NSViewController
        if rollbar {
            let h = NSHostingController(rootView: ScrollView { ansicht })
            h.sizingOptions = []
            inhalt = h
        } else {
            let h = NSHostingController(rootView: ansicht)
            h.sizingOptions = []
            inhalt = h
        }
        let w = NSWindow(contentViewController: inhalt)
        w.setContentSize(groesse)
        w.title = titel
        w.styleMask = [.titled, .closable, .miniaturizable]
        if durchsichtigerKopf {
            w.styleMask.insert(.fullSizeContentView)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
        }
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.center()
        return w
    }

    private func nachVorne(_ w: NSWindow) {
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
        w.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        guard let w = notification.object as? NSWindow else { return }
        if w === einrichtung {
            einrichtung = nil
            einstellungen.einrichtungGesehen = true
        }
        if w === einstellungsFenster {
            einstellungsFenster = nil
            kuerzel.aufnahmeBeenden()
        }
        status.aufhoeren()
    }
}

// MARK: - Einrichtung

struct EinrichtungAnsicht: View {
    @ObservedObject var status: Systemstatus
    @ObservedObject var einstellungen: Einstellungen
    var fertig: () -> Void

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 88, height: 88)
                Text(L("einrichtung.willkommen"))
                    .font(.system(size: 26, weight: .bold))
                Text(L("einrichtung.untertitel"))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            EinrichtungsSchritte(status: status, einstellungen: einstellungen)
            KuerzelUebersicht()
            VStack(spacing: 8) {
                Button(action: fertig) {
                    Text(status.bedienungshilfen ? L("einrichtung.knopf.losGehts") : L("einrichtung.knopf.spaeter"))
                        .frame(minWidth: 140)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                Text(L("einrichtung.hinweis.menueleiste"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 34)
        .padding(.top, 38)
        .padding(.bottom, 26)
        .frame(width: 560)
    }
}

/// Die Einrichtungsschritte – in der Einrichtung und unter Einstellungen → Einrichtung.
struct EinrichtungsSchritte: View {
    @ObservedObject var status: Systemstatus
    @ObservedObject var einstellungen: Einstellungen

    var body: some View {
        VStack(spacing: 10) {
            Schritt(nummer: 1, titel: L("einrichtung.schritt.bedienungshilfen.titel"),
                    text: status.bedienungshilfen
                        ? L("einrichtung.schritt.bedienungshilfen.erteilt")
                        : L("einrichtung.schritt.bedienungshilfen.fehlt"),
                    erledigt: status.bedienungshilfen) {
                if !status.bedienungshilfen {
                    Button(L("einrichtung.schritt.bedienungshilfen.knopf")) {
                        Berechtigungen.bedienungshilfenAnfragen()
                        Berechtigungen.bedienungshilfenEinstellungen()
                    }
                }
            }
            if !MacOSKachelung.vorhanden {
                // macOS 14 und älter kacheln beim Ziehen nicht selbst – das macht Tile.
                Schritt(nummer: 2, titel: L("einrichtung.schritt.ziehenTile.titel"),
                        text: einstellungen.ziehenAktiv
                            ? L("einrichtung.schritt.ziehenTile.an")
                            : L("einrichtung.schritt.ziehenTile.aus"),
                        erledigt: einstellungen.ziehenAktiv) {
                    Toggle("", isOn: $einstellungen.ziehenAktiv)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
            } else if einstellungen.ziehenAktiv {
                // Solange macOS am Rand noch selbst kachelt, hält Tile sich dort zurück.
                Schritt(nummer: 2, titel: status.macOSZiehenAn
                            ? L("ziehen.macOSKacheltNoch.titel")
                            : L("einrichtung.schritt.ziehenTile.titel"),
                        text: status.macOSZiehenAn
                            ? L("ziehen.macOSKacheltNoch.text")
                            : L("einrichtung.schritt.ziehenTile.an"),
                        erledigt: !status.macOSZiehenAn) {
                    if status.macOSZiehenAn {
                        macOSKnoepfe(titel: L("einrichtung.knopf.ausschalten")) { MacOSKachelung.ausschalten() }
                    }
                }
            } else {
                Schritt(nummer: 2, titel: L("einrichtung.schritt.ziehenMacOS.titel"),
                        text: status.macOSZiehenAn
                            ? L("einrichtung.schritt.ziehenMacOS.an")
                            : L("einrichtung.schritt.ziehenMacOS.aus"),
                        erledigt: status.macOSZiehenAn) {
                    if !status.macOSZiehenAn {
                        macOSKnoepfe(titel: L("einrichtung.knopf.einschalten")) { MacOSKachelung.einschalten() }
                    }
                }
            }
            if !status.aktiveEcken.isEmpty {
                EckenHinweis(ecken: status.aktiveEcken)
            }
            Schritt(nummer: 3, titel: L("einrichtung.schritt.anmeldestart.titel"),
                    text: !Speicherort.imProgrammeOrdner
                        ? L("einrichtung.schritt.anmeldestart.nichtImProgramme")
                        : status.anmeldestart || !Anmeldestart.brauchtZustimmung
                            ? L("einrichtung.schritt.anmeldestart.bereit")
                            : L("einrichtung.schritt.anmeldestart.zustimmung"),
                    erledigt: status.anmeldestart) {
                Toggle("", isOn: Binding(get: { status.anmeldestart }, set: { an in
                    Anmeldestart.setzen(an)
                    status.aktualisieren()
                }))
                .toggleStyle(.switch)
                .labelsHidden()
                .disabled(!Speicherort.imProgrammeOrdner)
            }
        }
    }

    private func macOSKnoepfe(titel: String, aktion: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            Button(titel) {
                aktion()
                status.aktualisieren()
            }
            Button {
                MacOSKachelung.einstellungenOeffnen()
            } label: {
                Image(systemName: "gearshape")
            }
            .help(L("einrichtung.hilfe.schreibtischDock"))
        }
    }
}

/// Aktive Ecken lösen beim Hineinziehen ihre macOS-Aktion aus.
private struct EckenHinweis: View {
    let ecken: [String]

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 17))
                .foregroundStyle(.orange)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("einrichtung.ecken.titel", ecken.joined(separator: ", "))).font(.system(size: 13, weight: .semibold))
                Text(L("einrichtung.ecken.text"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button {
                AktiveEcken.einstellungenOeffnen()
            } label: {
                Image(systemName: "gearshape")
            }
            .help(L("einrichtung.ecken.hilfe"))
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.orange.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.orange.opacity(0.25)))
    }
}

private struct Schritt<Rechts: View>: View {
    let nummer: Int
    let titel: String
    let text: String
    let erledigt: Bool
    @ViewBuilder let rechts: () -> Rechts

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                Circle()
                    .fill(erledigt ? Color.green : Color.accentColor.opacity(0.15))
                    .frame(width: 30, height: 30)
                if erledigt {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                } else {
                    Text("\(nummer)")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: erledigt)
            VStack(alignment: .leading, spacing: 2) {
                Text(titel).font(.system(size: 13, weight: .semibold))
                Text(text)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            rechts()
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.07)))
    }
}

/// Die wichtigsten Kürzel – klein und zum Anschauen.
private struct KuerzelUebersicht: View {
    private let eintraege: [(Zone, String)] = [
        (.rechteHaelfte, "⌃⌥→"),
        (.obenRechts, L("einrichtung.kuerzel.dannHoch")),
        (.untenRechts, L("einrichtung.kuerzel.dannRunter")),
        (.linkeHaelfte, "⌃⌥←"),
        (.maximieren, "⌃⌥↑"),
    ]

    var body: some View {
        HStack(spacing: 14) {
            ForEach(eintraege, id: \.0) { zone, text in
                VStack(spacing: 6) {
                    MiniBildschirm(zone: zone)
                        .frame(width: 66, height: 42)
                    Text(text)
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("einrichtung.kuerzel.accessibility"))
    }
}

struct MiniBildschirm: View {
    let zone: Zone

    var body: some View {
        GeometryReader { g in
            let flaeche = CGRect(origin: .zero, size: g.size).insetBy(dx: 3, dy: 3)
            let z = Layout.rechteck(fuer: zone, in: flaeche)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.35), lineWidth: 1.2)
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Color.accentColor.opacity(0.85))
                    .frame(width: z.width - 1, height: z.height - 1)
                    .offset(x: z.minX + 0.5, y: z.minY + 0.5)
            }
        }
    }
}

// MARK: - Einstellungen

struct EinstellungenAnsicht: View {
    @ObservedObject var einstellungen: Einstellungen
    @ObservedObject var status: Systemstatus
    @ObservedObject var kuerzel: Tastenkuerzel
    @ObservedObject var steuerung: EinstellungsSteuerung
    @State private var konfliktText: String?

    init(
        einstellungen: Einstellungen,
        status: Systemstatus,
        kuerzel: Tastenkuerzel,
        steuerung: EinstellungsSteuerung? = nil
    ) {
        self.einstellungen = einstellungen
        self.status = status
        self.kuerzel = kuerzel
        self.steuerung = steuerung ?? EinstellungsSteuerung()
    }

    var body: some View {
        TabView(selection: $steuerung.tab) {
            allgemein
                .tabItem { Label(L("einstellungen.tab.allgemein"), systemImage: "gearshape") }
                .tag(EinstellungsTab.allgemein)
            tastenkuerzel
                .tabItem { Label(L("einstellungen.tab.kuerzel"), systemImage: "keyboard") }
                .tag(EinstellungsTab.kuerzel)
            AppsAnsicht(einstellungen: einstellungen)
                .tabItem { Label(L("einstellungen.tab.apps"), systemImage: "square.grid.2x2") }
                .tag(EinstellungsTab.apps)
            einrichtung
                .tabItem { Label(L("einstellungen.tab.einrichtung"), systemImage: "checkmark.shield") }
                .tag(EinstellungsTab.einrichtung)
        }
        .frame(width: 560)
        .frame(minHeight: 320, idealHeight: 560)
        .onChange(of: steuerung.tab) { _, neu in
            if neu != .kuerzel {
                kuerzel.aufnahmeBeenden()
            }
        }
    }

    private var allgemein: some View {
        Form {
            Section {
                Toggle(L("einstellungen.allgemein.fugenMitziehen"), isOn: $einstellungen.fugenMitziehen)
                Toggle(L("einstellungen.allgemein.zuruecksetzenBeimWegziehen"), isOn: $einstellungen.zuruecksetzenBeimWegziehen)
            } header: {
                Text(L("einstellungen.allgemein.eingerastet.titel"))
            } footer: {
                Text(L("einstellungen.allgemein.eingerastet.fusszeile"))
            }
            Section {
                Toggle(isOn: $einstellungen.leisteAktiv) {
                    Text(L("einstellungen.allgemein.leiste"))
                    Text(L("einstellungen.allgemein.leiste.erklaerung"))
                }
                Toggle(isOn: $einstellungen.ziehenAktiv) {
                    Text(L("einstellungen.allgemein.ziehenAktiv"))
                    Text(L("einstellungen.allgemein.ziehenAktiv.erklaerung"))
                }
                if einstellungen.ziehenAktiv && status.macOSZiehenAn {
                    LabeledContent {
                        Button(L("einrichtung.knopf.ausschalten")) {
                            MacOSKachelung.ausschalten()
                            status.aktualisieren()
                        }
                    } label: {
                        Text(L("ziehen.macOSKacheltNoch.titel"))
                        Text(L("ziehen.macOSKacheltNoch.text"))
                    }
                }
                LabeledContent(L("einstellungen.allgemein.eckenGroesse")) {
                    HStack {
                        Slider(value: $einstellungen.eckenGroesse, in: 60...260, step: 10)
                            .frame(width: 180)
                        Text("\(Int(einstellungen.eckenGroesse)) pt")
                            .monospacedDigit()
                            .frame(width: 52, alignment: .trailing)
                    }
                }
                .disabled(!einstellungen.ziehenAktiv)
                Toggle(L("einstellungen.allgemein.haptik"), isOn: $einstellungen.haptik)
                    .disabled(!einstellungen.leisteAktiv && !einstellungen.ziehenAktiv)
            } header: {
                Text(L("einstellungen.allgemein.ziehen.titel"))
            }
            Section {
                Toggle(L("einstellungen.allgemein.snapAssist.aktiv"), isOn: $einstellungen.snapAssist)
                Toggle(L("einstellungen.allgemein.snapAssist.nachKuerzel"), isOn: $einstellungen.assistNachKuerzel)
                    .disabled(!einstellungen.snapAssist)
                Toggle(L("einstellungen.allgemein.snapAssist.vorschaubilder"), isOn: $einstellungen.vorschaubilder)
                    .disabled(!einstellungen.snapAssist)
                    .onChange(of: einstellungen.vorschaubilder) { _, an in
                        if an && !Berechtigungen.bildschirmaufnahme { Berechtigungen.bildschirmaufnahmeAnfragen() }
                    }
                if einstellungen.vorschaubilder && !status.bildschirmaufnahme {
                    HStack {
                        Text(L("einstellungen.allgemein.snapAssist.bildschirmaufnahmeHinweis"))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(L("einstellungen.knopf.freigeben")) { Berechtigungen.bildschirmaufnahmeEinstellungen() }
                    }
                }
            } header: {
                Text(L("einstellungen.allgemein.snapAssist.titel"))
            } footer: {
                Text(L("einstellungen.allgemein.snapAssist.fusszeile"))
            }
            Section(L("einstellungen.allgemein.abstand.titel")) {
                LabeledContent(L("einstellungen.allgemein.abstand.fuge")) {
                    HStack {
                        Slider(value: $einstellungen.abstand, in: 0...24, step: 2)
                            .frame(width: 180)
                        Text(einstellungen.abstand == 0 ? L("einstellungen.allgemein.abstand.randlos") : "\(Int(einstellungen.abstand)) pt")
                            .monospacedDigit()
                            .frame(width: 52, alignment: .trailing)
                    }
                }
            }
            Section(L("einstellungen.allgemein.start.titel")) {
                Toggle(L("einstellungen.allgemein.anmeldestart"), isOn: Binding(get: { status.anmeldestart }, set: { an in
                    Anmeldestart.setzen(an)
                    status.aktualisieren()
                }))
                .disabled(!Speicherort.imProgrammeOrdner)
            }
        }
        .formStyle(.grouped)
    }

    private var tastenkuerzel: some View {
        Form {
            Section {
                Toggle(L("einstellungen.kuerzel.aktiv"), isOn: $einstellungen.kuerzelAktiv)
            } footer: {
                Text(L("einstellungen.kuerzel.fusszeile"))
            }
            if let konfliktText {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(konfliktText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            self.konfliktText = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Section {
                ForEach(Tastenkuerzel.alle, id: \.aktion) { eintrag in
                    LabeledContent(eintrag.aktion.name) {
                        HStack(spacing: 8) {
                            if kuerzel.belegtVonAnderen.contains(eintrag.aktion) {
                                Text(L("einstellungen.kuerzel.belegtVonAndererApp")).font(.caption).foregroundStyle(.orange)
                            }
                            KuerzelAufnehmer(aktion: eintrag.aktion, kuerzel: kuerzel) { konflikt in
                                konfliktText = L("einstellungen.kuerzel.konfliktBanner", konflikt.kurzName)
                            }
                        }
                    }
                }
            }
            .disabled(!einstellungen.kuerzelAktiv)
            Section {
                HStack {
                    Spacer()
                    Button(L("einstellungen.kuerzel.zuruecksetzen")) {
                        konfliktText = nil
                        kuerzel.alleZuruecksetzen()
                    }
                    .disabled(!kuerzel.hatAnpassungen)
                }
            }
            .disabled(!einstellungen.kuerzelAktiv)
        }
        .formStyle(.grouped)
        .onChange(of: kuerzel.kombinationen) { _, _ in
            konfliktText = nil
        }
        .onChange(of: kuerzel.aufnahmeAktion) { _, aktiv in
            if aktiv != nil {
                konfliktText = nil
            }
        }
    }

    private var einrichtung: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                EinrichtungsSchritte(status: status, einstellungen: einstellungen)
                Schritt(nummer: 4, titel: L("einrichtung.schritt.bildschirmaufnahme.titel"),
                        text: status.bildschirmaufnahme
                            ? L("einrichtung.schritt.bildschirmaufnahme.erteilt")
                            : L("einrichtung.schritt.bildschirmaufnahme.fehlt"),
                        erledigt: status.bildschirmaufnahme) {
                    if !status.bildschirmaufnahme {
                        Button(L("einstellungen.knopf.freigeben")) {
                            Berechtigungen.bildschirmaufnahmeAnfragen()
                            Berechtigungen.bildschirmaufnahmeEinstellungen()
                        }
                    }
                }
                Text(versionsText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 6)
            }
            .padding(24)
        }
    }

    private var versionsText: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "–"
        return "Tile \(v) (\(b))"
    }
}
