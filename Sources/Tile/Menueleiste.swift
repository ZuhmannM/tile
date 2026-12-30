import AppKit
import TileKern

/// Das Symbol oben in der Menüleiste. Das Menü wird bei jedem Öffnen neu gebaut,
/// damit Häkchen und Freigabe-Hinweise immer stimmen.
@MainActor
final class Menueleiste: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let einstellungen: Einstellungen
    private let kuerzel: Tastenkuerzel

    var aktion: ((Fensteraktion) -> Void)?
    var einstellungenOeffnen: (() -> Void)?
    var einrichtungOeffnen: (() -> Void)?
    var kuerzelOeffnen: (() -> Void)?

    init(einstellungen: Einstellungen, kuerzel: Tastenkuerzel) {
        self.einstellungen = einstellungen
        self.kuerzel = kuerzel
        super.init()
        item.button?.image = Self.symbol()
        item.button?.toolTip = "Tile"
        let menue = NSMenu()
        menue.delegate = self
        menue.autoenablesItems = false
        item.menu = menue
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        var hatWarnung = false
        if !Berechtigungen.bedienungshilfen {
            let warnung = Eintrag(L("menue.warnung.zugriffFehlt")) { [weak self] in self?.einrichtungOeffnen?() }
            menu.addItem(warnung)
            hatWarnung = true
        }

        if einstellungen.kuerzelAktiv && !kuerzel.belegtVonAnderen.isEmpty {
            let n = kuerzel.belegtVonAnderen.count
            let titel = n == 1
                ? L("menue.warnung.kuerzelKonflikt.eins")
                : L("menue.warnung.kuerzelKonflikt.mehrere", Int64(n))
            let eintrag = Eintrag(titel) { [weak self] in self?.kuerzelOeffnen?() }
            eintrag.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: L("menue.warnung.konflikt.accessibility"))
            menu.addItem(eintrag)
            hatWarnung = true
        }

        if hatWarnung {
            menu.addItem(.separator())
        }

        for z in [Zone.linkeHaelfte, .rechteHaelfte, .obereHaelfte, .untereHaelfte, .maximieren] {
            menu.addItem(aktionsEintrag(.einrasten(z)))
        }
        menu.addItem(untermenue(L("menue.untermenue.viertel"), [.obenLinks, .obenRechts, .untenLinks, .untenRechts].map { .einrasten($0) }))
        menu.addItem(untermenue(L("menue.untermenue.drittel"), [.linkesDrittel, .mittleresDrittel, .rechtesDrittel, .linkeZweiDrittel, .rechteZweiDrittel].map { .einrasten($0) }))
        menu.addItem(untermenue(L("menue.untermenue.bildschirm"), [.naechsterBildschirm, .vorherigerBildschirm]))
        menu.addItem(.separator())
        menu.addItem(aktionsEintrag(.zentrieren))
        menu.addItem(aktionsEintrag(.wiederherstellen))
        menu.addItem(.separator())

        let fugen = Eintrag(L("menue.fugenMitziehen")) { [weak self] in self?.einstellungen.fugenMitziehen.toggle() }
        fugen.state = einstellungen.fugenMitziehen ? .on : .off
        menu.addItem(fugen)
        menu.addItem(.separator())
        menu.addItem(Eintrag(L("menue.einstellungen"), taste: ",", mods: .command) { [weak self] in self?.einstellungenOeffnen?() })
        menu.addItem(Eintrag(L("menue.beenden"), taste: "q", mods: .command) { NSApp.terminate(nil) })
    }

    private func aktionsEintrag(_ a: Fensteraktion) -> NSMenuItem {
        let menueTaste = einstellungen.kuerzelAktiv ? kuerzel.menueKombination(fuer: a)?.menueTaste : nil
        let e = Eintrag(a.name, taste: menueTaste?.key ?? "", mods: menueTaste?.modifiers ?? []) { [weak self] in
            self?.aktion?(a)
        }
        e.image = Self.zonenSymbol(a)
        return e
    }

    private func untermenue(_ titel: String, _ aktionen: [Fensteraktion]) -> NSMenuItem {
        let m = NSMenu()
        m.autoenablesItems = false
        aktionen.forEach { m.addItem(aktionsEintrag($0)) }
        let e = NSMenuItem(title: titel, action: nil, keyEquivalent: "")
        e.submenu = m
        e.image = aktionen.first.flatMap(Self.zonenSymbol)
        return e
    }

    // MARK: Symbole

    /// Menüleistensymbol: Bildschirm mit gefüllter linker Hälfte, rechts zwei Viertel.
    static func symbol() -> NSImage {
        let bild = NSImage(size: NSSize(width: 19, height: 15), flipped: false) { r in
            let rahmen = r.insetBy(dx: 1.5, dy: 1.5)
            let pfad = NSBezierPath(roundedRect: rahmen, xRadius: 3.2, yRadius: 3.2)
            pfad.lineWidth = 1.4
            NSColor.black.set()
            pfad.stroke()
            NSGraphicsContext.saveGraphicsState()
            pfad.addClip()
            NSRect(x: rahmen.minX, y: rahmen.minY, width: rahmen.width / 2 - 0.6, height: rahmen.height).fill()
            NSGraphicsContext.restoreGraphicsState()
            let quer = NSBezierPath()
            quer.move(to: NSPoint(x: rahmen.midX, y: rahmen.midY))
            quer.line(to: NSPoint(x: rahmen.maxX, y: rahmen.midY))
            quer.lineWidth = 1.2
            quer.stroke()
            return true
        }
        bild.isTemplate = true
        return bild
    }

    /// Kleines Zonenbild für jeden Menüpunkt – zeigt, welcher Teil gefüllt wird.
    static func zonenSymbol(_ a: Fensteraktion) -> NSImage? {
        let zone: Zone?
        switch a {
        case .einrasten(let z): zone = z
        default: zone = nil
        }
        let bild = NSImage(size: NSSize(width: 16, height: 12), flipped: true) { r in
            let rahmen = r.insetBy(dx: 1, dy: 1)
            let pfad = NSBezierPath(roundedRect: rahmen, xRadius: 2, yRadius: 2)
            pfad.lineWidth = 1
            NSColor.black.set()
            pfad.stroke()
            NSGraphicsContext.saveGraphicsState()
            pfad.addClip()
            if let zone {
                // Zone im Oben-links-Raum eines Mini-Bildschirms; Bild ist gespiegelt (flipped).
                Layout.rechteck(fuer: zone, in: rahmen.integral).insetBy(dx: 0.5, dy: 0.5).fill()
            } else {
                switch a {
                case .zentrieren:
                    NSRect(x: rahmen.midX - 3.5, y: rahmen.midY - 2.5, width: 7, height: 5).fill()
                case .wiederherstellen:
                    NSRect(x: rahmen.minX + 2, y: rahmen.minY + 2, width: 6, height: 4).fill()
                case .naechsterBildschirm, .vorherigerBildschirm:
                    let p = NSBezierPath()
                    let rechts = a == .naechsterBildschirm
                    p.move(to: NSPoint(x: rechts ? rahmen.midX - 2 : rahmen.midX + 2, y: rahmen.midY - 3))
                    p.line(to: NSPoint(x: rechts ? rahmen.midX + 2 : rahmen.midX - 2, y: rahmen.midY))
                    p.line(to: NSPoint(x: rechts ? rahmen.midX - 2 : rahmen.midX + 2, y: rahmen.midY + 3))
                    p.lineWidth = 1.3
                    p.stroke()
                default: break
                }
            }
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        bild.isTemplate = true
        return bild
    }
}

/// Menüpunkt mit Closure statt Selektor.
final class Eintrag: NSMenuItem {
    private let handler: () -> Void

    init(_ titel: String, taste: String = "", mods: NSEvent.ModifierFlags = [], handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: titel, action: #selector(ausfuehren), keyEquivalent: taste)
        keyEquivalentModifierMask = mods
        target = self
    }

    required init(coder: NSCoder) { fatalError("nicht benutzt") }

    @objc private func ausfuehren() { handler() }
}
