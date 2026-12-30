import CoreGraphics

/// Feste Plätze: „Diese App immer in diese Zone“. Hier steht alles, was sich ohne
/// Bedienungshilfen entscheiden lässt.
public enum AppPlaetze {

    /// Gespeichert als Bundle-ID → Zonenname. Was nicht passt (von Hand geändert,
    /// Zone aus einer neueren Version), fällt still weg.
    public static func lesen(_ gespeichert: Any?) -> [String: Zone] {
        guard let roh = gespeichert as? [String: Any] else { return [:] }
        var plaetze: [String: Zone] = [:]
        for (id, wert) in roh where !id.isEmpty {
            if let name = wert as? String, let zone = Zone(rawValue: name) { plaetze[id] = zone }
        }
        return plaetze
    }

    public static func speicherform(_ plaetze: [String: Zone]) -> [String: String] {
        plaetze.mapValues(\.rawValue)
    }

    /// Braucht diese App einen Beobachter? Der Ausschluss gewinnt, Tile selbst nie.
    public static func beobachten(_ bundleID: String?, plaetze: [String: Zone],
                                  ausgeschlossen: Set<String>, eigene: String?) -> Bool {
        guard let id = bundleID, id != eigene, !ausgeschlossen.contains(id) else { return false }
        return plaetze[id] != nil
    }

    /// Was zu einem neu aufgetauchten Fenster bekannt ist.
    public struct Neuling {
        public var standardfenster: Bool
        public var minimiert: Bool
        public var vollbild: Bool
        /// Eine Maustaste ist unten oder es wurde eben noch gezogen (Tab herausziehen).
        public var handAmWerk: Bool
        public var rahmen: CGRect
        /// Rahmen der Fenster, die die App schon offen hatte.
        public var vorhandene: [CGRect]

        public init(standardfenster: Bool, minimiert: Bool, vollbild: Bool, handAmWerk: Bool,
                    rahmen: CGRect, vorhandene: [CGRect]) {
            self.standardfenster = standardfenster
            self.minimiert = minimiert
            self.vollbild = vollbild
            self.handAmWerk = handAmWerk
            self.rahmen = rahmen
            self.vorhandene = vorhandene
        }
    }

    /// Ein neuer Tab (macOS-Fenstertabs) meldet sich wie ein neues Fenster, liegt
    /// aber deckungsgleich auf dem bisherigen. Ihn zu setzen, risse die ganze
    /// Tabgruppe weg. Echte neue Fenster versetzen die Apps.
    public static func setzen(_ n: Neuling) -> Bool {
        n.standardfenster && !n.minimiert && !n.vollbild && !n.handAmWerk
            && !n.vorhandene.contains { Geometrie.ungefaehrGleich($0, n.rahmen, toleranz: 1) }
    }

    /// Nach dem Setzen: Hat die App ihren alten Rahmen zurückgeholt? Nur dann –
    /// und nie, wenn der Nutzer inzwischen selbst etwas getan hat.
    public static func nachsetzen(erreicht: CGRect, jetzt: CGRect, nutzerAktiv: Bool) -> Bool {
        !nutzerAktiv && !Geometrie.ungefaehrGleich(erreicht, jetzt, toleranz: 4)
    }
}
