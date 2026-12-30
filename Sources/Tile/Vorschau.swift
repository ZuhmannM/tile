import AppKit
import QuartzCore

/// Die Glasfläche, die beim Ziehen zeigt, wohin das Fenster einrastet. Sie liegt
/// direkt *unter* dem gezogenen Fenster – über allen anderen – wie unter Windows.
@MainActor
final class Vorschau {
    private let panel: NSPanel
    private let flaeche = VorschauFlaeche(frame: .zero)
    private(set) var sichtbar = false
    private var generation = 0

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
        panel.contentView = flaeche
    }

    /// Fensternummer der Vorschau (für den Selbsttest).
    var fensterNummer: Int { panel.windowNumber }

    /// `rechteck` im Oben-links-Raum, `unter` ist das gezogene Fenster.
    func zeigen(_ rechteck: CGRect, unter fensterID: CGWindowID?) {
        generation += 1
        let ziel = Bildschirme.appKit(rechteck)
        if !sichtbar {
            sichtbar = true
            flaeche.farbenAuffrischen()
            // Aus etwas kleiner und durchsichtig aufziehen.
            panel.setFrame(ziel.insetBy(dx: ziel.width * 0.035, dy: ziel.height * 0.035), display: false)
            panel.alphaValue = 0
            einordnen(unter: fensterID)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
                panel.animator().setFrame(ziel, display: true)
                panel.animator().alphaValue = 1
            }
        } else {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
                panel.animator().setFrame(ziel, display: true)
                panel.animator().alphaValue = 1
            }
        }
    }

    func verbergen(sofort: Bool = false) {
        guard sichtbar else { return }
        sichtbar = false
        generation += 1
        let g = generation
        if sofort {
            panel.orderOut(nil)
            return
        }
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

    private func einordnen(unter fensterID: CGWindowID?) {
        if let fensterID {
            panel.level = .normal
            panel.order(.below, relativeTo: Int(fensterID))
            if panel.isVisible { return }
        }
        // Ohne Fensternummer (oder wenn das Einordnen scheitert): schwebend obenauf.
        panel.level = .floating
        panel.orderFrontRegardless()
    }
}

/// Glas mit Akzentfarbe, leicht eingerückt, damit die runden Ecken wirken.
private final class VorschauFlaeche: NSView {
    private let einzug: CGFloat = 6
    private let radius: CGFloat = 16
    private let glas: NSView
    private let ton = NSView()
    private let kante = NSView()

    override init(frame: NSRect) {
        if #available(macOS 26.0, *) {
            let g = NSGlassEffectView()
            g.style = .regular
            g.cornerRadius = 16
            glas = g
        } else {
            let v = NSVisualEffectView()
            v.material = .hudWindow
            v.blendingMode = .behindWindow
            v.state = .active
            v.wantsLayer = true
            v.layer?.cornerRadius = 16
            v.layer?.cornerCurve = .continuous
            v.layer?.masksToBounds = true
            glas = v
        }
        super.init(frame: frame)
        wantsLayer = true
        addSubview(glas)
        ton.wantsLayer = true
        ton.layer?.cornerRadius = radius
        ton.layer?.cornerCurve = .continuous
        addSubview(ton)
        kante.wantsLayer = true
        kante.layer?.cornerRadius = radius
        kante.layer?.cornerCurve = .continuous
        kante.layer?.borderWidth = 2
        addSubview(kante)
        farbenAuffrischen()
    }

    required init?(coder: NSCoder) { fatalError("nicht benutzt") }

    /// Die Akzentfarbe kann sich zur Laufzeit ändern – bei jedem Einblenden neu holen.
    func farbenAuffrischen() {
        let akzent = NSColor.controlAccentColor
        if #available(macOS 26.0, *), let g = glas as? NSGlassEffectView {
            g.tintColor = akzent.withAlphaComponent(0.35)
            ton.layer?.backgroundColor = akzent.withAlphaComponent(0.10).cgColor
        } else {
            ton.layer?.backgroundColor = akzent.withAlphaComponent(0.22).cgColor
        }
        kante.layer?.borderColor = akzent.withAlphaComponent(0.85).cgColor
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        let innen = bounds.insetBy(dx: einzug, dy: einzug)
        glas.frame = innen
        ton.frame = innen
        kante.frame = innen
    }
}
