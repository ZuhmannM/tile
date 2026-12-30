import AppKit
import ApplicationServices

/// Fensternummer zu einem Bedienungshilfen-Element. Nicht öffentlich, aber seit
/// Jahren stabil und von allen Fenstermanagern genutzt – ohne sie lässt sich ein
/// AX-Fenster nicht zuverlässig dem Fenster in CGWindowList/ScreenCaptureKit zuordnen.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

// Auf welchem Schreibtisch (Space) liegt ein Fenster? Ebenfalls nicht öffentlich,
// nur lesend. Gebraucht wird es für genau eine Frage: Ist der Wechsel ins oder
// aus dem Vollbild wirklich fertig? Die Bedienungshilfen melden das zu früh.
@_silgen_name("CGSMainConnectionID")
private func CGSMainConnectionID() -> Int32
@_silgen_name("CGSCopySpacesForWindows")
private func CGSCopySpacesForWindows(_ verbindung: Int32, _ maske: Int32, _ fenster: CFArray) -> CFArray?
@_silgen_name("CGSSpaceGetType")
private func CGSSpaceGetType(_ verbindung: Int32, _ schreibtisch: UInt64) -> Int32

/// Ein Fenster einer anderen App, angesprochen über die Bedienungshilfen.
/// Alle Rahmen im Oben-links-Raum.
final class AXFenster {
    let element: AXUIElement
    let pid: pid_t

    init(element: AXUIElement) {
        self.element = element
        var p: pid_t = 0
        AXUIElementGetPid(element, &p)
        pid = p
    }

    // MARK: Lesen

    private func wert(_ attribut: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribut as CFString, &v) == .success ? v : nil
    }

    private func wahrheit(_ attribut: String) -> Bool? {
        (wert(attribut) as? NSNumber)?.boolValue
    }

    var fensterID: CGWindowID? {
        var id: CGWindowID = 0
        return _AXUIElementGetWindow(element, &id) == .success && id != 0 ? id : nil
    }

    var position: CGPoint? {
        guard let v = wert(kAXPositionAttribute), CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero
        return AXValueGetValue(v as! AXValue, .cgPoint, &p) ? p : nil
    }

    var groesse: CGSize? {
        guard let v = wert(kAXSizeAttribute), CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var s = CGSize.zero
        return AXValueGetValue(v as! AXValue, .cgSize, &s) ? s : nil
    }

    var rahmen: CGRect? {
        guard let p = position, let s = groesse else { return nil }
        return CGRect(origin: p, size: s)
    }

    var titel: String? { wert(kAXTitleAttribute) as? String }
    var rolle: String? { wert(kAXRoleAttribute) as? String }
    var unterrolle: String? { wert(kAXSubroleAttribute) as? String }

    /// Nur normale Dokument-/App-Fenster rasten ein – keine Dialoge, Paletten, Popover.
    var istStandardfenster: Bool {
        guard let u = unterrolle else { return false }
        if u == kAXStandardWindowSubrole { return true }
        // Qt-, Java- und Tk-Apps (z. B. Anki) melden ihr Hauptfenster als AXDialog.
        // Als Fenster gilt es, wenn es sich wie eins benimmt: nicht modal, mit
        // bedienbarem Zoom-Knopf, Größe setzbar. Echte Dialoge erfüllen das nicht.
        guard u == kAXDialogSubrole, wahrheit("AXModal") != true else { return false }
        guard let zoom = wert(kAXZoomButtonAttribute), CFGetTypeID(zoom) == AXUIElementGetTypeID() else { return false }
        var aktiv: CFTypeRef?
        guard AXUIElementCopyAttributeValue(zoom as! AXUIElement, kAXEnabledAttribute as CFString, &aktiv) == .success,
              (aktiv as? NSNumber)?.boolValue == true else { return false }
        var aenderbar: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(element, kAXSizeAttribute as CFString, &aenderbar) == .success && aenderbar.boolValue
    }
    var istMinimiert: Bool { wahrheit(kAXMinimizedAttribute) ?? false }
    var istVollbild: Bool { wahrheit("AXFullScreen") ?? false }

    enum Schreibtisch { case normal, vollbild }

    /// Der Schreibtisch, auf dem das Fenster gerade liegt. `nil`, solange macOS
    /// es zwischen zwei Schreibtischen bewegt (Vollbild-Animation) – oder wenn
    /// sich das Fenster nicht zuordnen lässt.
    var schreibtisch: Schreibtisch? {
        guard let id = fensterID else { return nil }
        let verbindung = CGSMainConnectionID()
        // 7 = alle Schreibtische, nicht nur der sichtbare.
        guard let liste = CGSCopySpacesForWindows(verbindung, 7, [NSNumber(value: id)] as CFArray) as? [NSNumber],
              let erster = liste.first else { return nil }
        // Art 4 = Vollbild-Schreibtisch, 0 = normaler Schreibtisch.
        return CGSSpaceGetType(verbindung, erster.uint64Value) == 4 ? .vollbild : .normal
    }

    /// Rahmen aller Fenster einer App beim Fensterserver – auch minimierte, die auf
    /// anderen Schreibtischen und weggeblendete Tabs (`fenster(von:)` nennt nicht alle).
    static func rahmenAller(von pid: pid_t) -> [CGWindowID: CGRect] {
        let liste = (CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        var ergebnis: [CGWindowID: CGRect] = [:]
        for w in liste {
            guard (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  (w[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let id = (w[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let grenzen = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: grenzen) else { continue }
            ergebnis[id] = r
        }
        return ergebnis
    }

    /// Die offenen davon. Geschlossene, die die App nur aufhebt, liegen auf keinem
    /// Schreibtisch – öffnet sie eines wieder, ist es für den Nutzer ein neues.
    static func offene(von pid: pid_t) -> Set<CGWindowID> {
        let verbindung = CGSMainConnectionID()
        return Set(rahmenAller(von: pid).keys.filter { id in
            let s = CGSCopySpacesForWindows(verbindung, 7, [NSNumber(value: id)] as CFArray) as? [NSNumber]
            return s?.isEmpty == false
        })
    }

    // MARK: Schreiben

    @discardableResult
    func setzePosition(_ p: CGPoint) -> Bool {
        var p = p
        guard let v = AXValueCreate(.cgPoint, &p) else { return false }
        return AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, v) == .success
    }

    @discardableResult
    func setzeGroesse(_ s: CGSize) -> Bool {
        var s = s
        guard let v = AXValueCreate(.cgSize, &s) else { return false }
        return AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, v) == .success
    }

    func setzeMinimiert(_ an: Bool) {
        AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, (an ? kCFBooleanTrue : kCFBooleanFalse) as CFTypeRef)
    }

    /// macOS-Vollbild an oder aus – dasselbe wie der grüne Knopf. Erst über das
    /// Attribut; kennt die App das nicht, wird der grüne Knopf selbst gedrückt.
    @discardableResult
    func setzeVollbild(_ an: Bool) -> Bool {
        guard istVollbild != an else { return true }
        var setzbar: DarwinBoolean = false
        if AXUIElementIsAttributeSettable(element, "AXFullScreen" as CFString, &setzbar) == .success, setzbar.boolValue,
           AXUIElementSetAttributeValue(element, "AXFullScreen" as CFString, (an ? kCFBooleanTrue : kCFBooleanFalse) as CFTypeRef) == .success {
            return true
        }
        guard let knopf = wert("AXFullScreenButton"), CFGetTypeID(knopf) == AXUIElementGetTypeID() else { return false }
        return AXUIElementPerformAction(knopf as! AXUIElement, kAXPressAction as CFString) == .success
    }

    func nachVorne() {
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
    }

    /// App nach vorne holen und dieses Fenster zum Hauptfenster machen. Über die
    /// Bedienungshilfen, weil macOS 14+ das Aktivieren fremder Apps aus einer
    /// nicht aktiven App heraus sonst oft ignoriert.
    func fokussieren() {
        let app = NSRunningApplication(processIdentifier: pid)
        if app?.isHidden == true { app?.unhide() }
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetAttributeValue(appElement, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
        nachVorne()
        app?.activate(options: [])
    }

    // MARK: Finden

    /// Das Fenster mit dem Tastaturfokus in der vordersten App. Ist Tile selbst
    /// vorn (Einrichtung oder Einstellungen eben geschlossen), gilt das oberste
    /// normale Fenster einer anderen App – sonst piepte jedes Kürzel.
    static func fokussiertes() -> AXFenster? {
        guard let pid = vordersteFremdePID() else { return nil }
        let appElement = AXUIElementCreateApplication(pid)
        for attribut in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            var v: CFTypeRef?
            if AXUIElementCopyAttributeValue(appElement, attribut as CFString, &v) == .success, let v,
               CFGetTypeID(v) == AXUIElementGetTypeID() {
                return AXFenster(element: v as! AXUIElement)
            }
        }
        return fenster(von: pid).first { $0.istStandardfenster && !$0.istMinimiert }
    }

    private static func vordersteFremdePID() -> pid_t? {
        if let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() {
            return app.processIdentifier
        }
        // Fensterliste vom Fensterserver: von vorn nach hinten, Ebene 0 = normale Fenster.
        let liste = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        for w in liste {
            guard (w[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let pid = (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, pid != getpid(),
                  NSRunningApplication(processIdentifier: pid)?.activationPolicy == .regular else { continue }
            return pid
        }
        return nil
    }

    /// Das Fenster unter einem Punkt (Oben-links-Raum).
    static func unter(_ p: CGPoint) -> AXFenster? {
        var gefunden: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &gefunden) == .success,
              var aktuell = gefunden else { return nil }
        for _ in 0..<32 {
            var rolle: CFTypeRef?
            AXUIElementCopyAttributeValue(aktuell, kAXRoleAttribute as CFString, &rolle)
            if (rolle as? String) == kAXWindowRole { return AXFenster(element: aktuell) }
            var fenster: CFTypeRef?
            if AXUIElementCopyAttributeValue(aktuell, kAXWindowAttribute as CFString, &fenster) == .success,
               let f = fenster, CFGetTypeID(f) == AXUIElementGetTypeID() {
                return AXFenster(element: f as! AXUIElement)
            }
            var eltern: CFTypeRef?
            guard AXUIElementCopyAttributeValue(aktuell, kAXParentAttribute as CFString, &eltern) == .success,
                  let e = eltern, CFGetTypeID(e) == AXUIElementGetTypeID() else { return nil }
            aktuell = e as! AXUIElement
        }
        return nil
    }

    /// Alle Fenster einer App. `zeitlimit` begrenzt, wie lange eine hängende App
    /// uns aufhalten darf.
    static func fenster(von pid: pid_t, zeitlimit: Float = 0.5) -> [AXFenster] {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, zeitlimit)
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &v) == .success,
              let liste = v as? [AXUIElement] else { return [] }
        return liste.map(AXFenster.init)
    }
}
