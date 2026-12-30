import AppKit
import Carbon.HIToolbox
import Combine
import TileKern

/// Eine Tastenkombination aus Carbon-Tastencode und Modifikatoren.
struct Tastenkombination: Codable, Equatable, Hashable, Sendable {
    static let erlaubteModifikatoren: UInt32 = UInt32(controlKey | optionKey | shiftKey | cmdKey)

    /// Carbon Virtual Key Code (z. B. `UInt32(kVK_LeftArrow)`).
    let taste: UInt32
    /// Carbon Modifier Flags (`controlKey`, `optionKey`, `shiftKey`, `cmdKey`).
    let modifikatoren: UInt32

    init(taste: UInt32, modifikatoren: UInt32) {
        self.taste = taste
        self.modifikatoren = modifikatoren & Self.erlaubteModifikatoren
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let taste = try container.decode(UInt32.self, forKey: .taste)
        let mods = try container.decode(UInt32.self, forKey: .modifikatoren)
        self.init(taste: taste, modifikatoren: mods)
    }

    /// macOS-Symbolanzeige in Standardreihenfolge (⌃⌥⇧⌘ + Taste).
    var anzeige: String {
        var s = ""
        if modifikatoren & UInt32(controlKey) != 0 { s += "⌃" }
        if modifikatoren & UInt32(optionKey) != 0 { s += "⌥" }
        if modifikatoren & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifikatoren & UInt32(cmdKey) != 0 { s += "⌘" }
        s += Self.tastenName(fuer: taste)
        return s
    }

    /// Tastenäquivalent und Modifikatoren für `NSMenuItem`.
    var menueTaste: (key: String, modifiers: NSEvent.ModifierFlags)? {
        guard let key = Self.menueZeichen(fuer: taste) else { return nil }
        var mods: NSEvent.ModifierFlags = []
        if modifikatoren & UInt32(controlKey) != 0 { mods.insert(.control) }
        if modifikatoren & UInt32(optionKey) != 0 { mods.insert(.option) }
        if modifikatoren & UInt32(shiftKey) != 0 { mods.insert(.shift) }
        if modifikatoren & UInt32(cmdKey) != 0 { mods.insert(.command) }
        return (key, mods)
    }

    /// Wandelt ein `keyDown`-Ereignis in eine `Tastenkombination` um.
    /// Verlangt mindestens ⌃, ⌥ oder ⌘; ignoriert reine Modifikator-Tasten und `Escape` ohne Modifikatoren.
    static func aus(_ event: NSEvent) -> Tastenkombination? {
        guard event.type == .keyDown else { return nil }
        let code = Int(event.keyCode)
        if istModifikatorTaste(code) { return nil }

        let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
        // Mindestens ⌃, ⌥ oder ⌘ erforderlich (damit normale Eingaben und Shift+Buchstabe nicht geschluckt werden).
        guard !flags.intersection([.control, .option, .command]).isEmpty else { return nil }

        var carbonMods: UInt32 = 0
        if flags.contains(.control) { carbonMods |= UInt32(controlKey) }
        if flags.contains(.option) { carbonMods |= UInt32(optionKey) }
        if flags.contains(.shift) { carbonMods |= UInt32(shiftKey) }
        if flags.contains(.command) { carbonMods |= UInt32(cmdKey) }
        return Tastenkombination(taste: UInt32(code), modifikatoren: carbonMods)
    }

    private static func istModifikatorTaste(_ code: Int) -> Bool {
        switch code {
        case kVK_Command, kVK_RightCommand,
             kVK_Shift, kVK_RightShift,
             kVK_Option, kVK_RightOption,
             kVK_Control, kVK_RightControl,
             kVK_CapsLock, kVK_Function:
            return true
        default:
            return false
        }
    }

    static func tastenName(fuer taste: UInt32) -> String {
        switch Int(taste) {
        case kVK_LeftArrow: "←"
        case kVK_RightArrow: "→"
        case kVK_UpArrow: "↑"
        case kVK_DownArrow: "↓"
        case kVK_Return: "↩"
        case kVK_ANSI_KeypadEnter: "⌤"
        case kVK_Tab: "⇥"
        case kVK_Space: "␣"
        case kVK_Delete: "⌫"
        case kVK_ForwardDelete: "⌦"
        case kVK_Escape: "⎋"
        case kVK_Home: "↖"
        case kVK_End: "↘"
        case kVK_PageUp: "⇞"
        case kVK_PageDown: "⇟"
        case kVK_F1: "F1"
        case kVK_F2: "F2"
        case kVK_F3: "F3"
        case kVK_F4: "F4"
        case kVK_F5: "F5"
        case kVK_F6: "F6"
        case kVK_F7: "F7"
        case kVK_F8: "F8"
        case kVK_F9: "F9"
        case kVK_F10: "F10"
        case kVK_F11: "F11"
        case kVK_F12: "F12"
        case kVK_ANSI_A: "A"
        case kVK_ANSI_B: "B"
        case kVK_ANSI_C: "C"
        case kVK_ANSI_D: "D"
        case kVK_ANSI_E: "E"
        case kVK_ANSI_F: "F"
        case kVK_ANSI_G: "G"
        case kVK_ANSI_H: "H"
        case kVK_ANSI_I: "I"
        case kVK_ANSI_J: "J"
        case kVK_ANSI_K: "K"
        case kVK_ANSI_L: "L"
        case kVK_ANSI_M: "M"
        case kVK_ANSI_N: "N"
        case kVK_ANSI_O: "O"
        case kVK_ANSI_P: "P"
        case kVK_ANSI_Q: "Q"
        case kVK_ANSI_R: "R"
        case kVK_ANSI_S: "S"
        case kVK_ANSI_T: "T"
        case kVK_ANSI_U: "U"
        case kVK_ANSI_V: "V"
        case kVK_ANSI_W: "W"
        case kVK_ANSI_X: "X"
        case kVK_ANSI_Y: "Y"
        case kVK_ANSI_Z: "Z"
        case kVK_ANSI_0: "0"
        case kVK_ANSI_1: "1"
        case kVK_ANSI_2: "2"
        case kVK_ANSI_3: "3"
        case kVK_ANSI_4: "4"
        case kVK_ANSI_5: "5"
        case kVK_ANSI_6: "6"
        case kVK_ANSI_7: "7"
        case kVK_ANSI_8: "8"
        case kVK_ANSI_9: "9"
        case kVK_ANSI_Minus: "-"
        case kVK_ANSI_Equal: "="
        case kVK_ANSI_LeftBracket: "["
        case kVK_ANSI_RightBracket: "]"
        case kVK_ANSI_Backslash: "\\"
        case kVK_ANSI_Semicolon: ";"
        case kVK_ANSI_Quote: "'"
        case kVK_ANSI_Comma: ","
        case kVK_ANSI_Period: "."
        case kVK_ANSI_Slash: "/"
        case kVK_ANSI_Grave: "`"
        case kVK_ISO_Section: "§"
        case kVK_ANSI_Keypad0: "Num0"
        case kVK_ANSI_Keypad1: "Num1"
        case kVK_ANSI_Keypad2: "Num2"
        case kVK_ANSI_Keypad3: "Num3"
        case kVK_ANSI_Keypad4: "Num4"
        case kVK_ANSI_Keypad5: "Num5"
        case kVK_ANSI_Keypad6: "Num6"
        case kVK_ANSI_Keypad7: "Num7"
        case kVK_ANSI_Keypad8: "Num8"
        case kVK_ANSI_Keypad9: "Num9"
        case kVK_ANSI_KeypadPlus: "Num+"
        case kVK_ANSI_KeypadMinus: "Num-"
        case kVK_ANSI_KeypadMultiply: "Num*"
        case kVK_ANSI_KeypadDivide: "Num/"
        case kVK_ANSI_KeypadDecimal: "Num."
        case kVK_ANSI_KeypadEquals: "Num="
        case kVK_ANSI_KeypadClear: "⌧"
        default: "#\(taste)"
        }
    }

    private static func menueZeichen(fuer taste: UInt32) -> String? {
        func funktion(_ f: Int) -> String { String(Character(UnicodeScalar(UInt16(f))!)) }
        switch Int(taste) {
        case kVK_LeftArrow: return funktion(NSLeftArrowFunctionKey)
        case kVK_RightArrow: return funktion(NSRightArrowFunctionKey)
        case kVK_UpArrow: return funktion(NSUpArrowFunctionKey)
        case kVK_DownArrow: return funktion(NSDownArrowFunctionKey)
        case kVK_Return, kVK_ANSI_KeypadEnter: return "\r"
        case kVK_Tab: return "\t"
        case kVK_Space: return " "
        case kVK_Delete: return String(Character(UnicodeScalar(NSBackspaceCharacter)!))
        case kVK_ForwardDelete: return funktion(NSDeleteFunctionKey)
        case kVK_Escape: return "\u{1B}"
        case kVK_Home: return funktion(NSHomeFunctionKey)
        case kVK_End: return funktion(NSEndFunctionKey)
        case kVK_PageUp: return funktion(NSPageUpFunctionKey)
        case kVK_PageDown: return funktion(NSPageDownFunctionKey)
        case kVK_F1: return funktion(NSF1FunctionKey)
        case kVK_F2: return funktion(NSF2FunctionKey)
        case kVK_F3: return funktion(NSF3FunctionKey)
        case kVK_F4: return funktion(NSF4FunctionKey)
        case kVK_F5: return funktion(NSF5FunctionKey)
        case kVK_F6: return funktion(NSF6FunctionKey)
        case kVK_F7: return funktion(NSF7FunctionKey)
        case kVK_F8: return funktion(NSF8FunctionKey)
        case kVK_F9: return funktion(NSF9FunctionKey)
        case kVK_F10: return funktion(NSF10FunctionKey)
        case kVK_F11: return funktion(NSF11FunctionKey)
        case kVK_F12: return funktion(NSF12FunctionKey)
        case kVK_ANSI_A: return "a"
        case kVK_ANSI_B: return "b"
        case kVK_ANSI_C: return "c"
        case kVK_ANSI_D: return "d"
        case kVK_ANSI_E: return "e"
        case kVK_ANSI_F: return "f"
        case kVK_ANSI_G: return "g"
        case kVK_ANSI_H: return "h"
        case kVK_ANSI_I: return "i"
        case kVK_ANSI_J: return "j"
        case kVK_ANSI_K: return "k"
        case kVK_ANSI_L: return "l"
        case kVK_ANSI_M: return "m"
        case kVK_ANSI_N: return "n"
        case kVK_ANSI_O: return "o"
        case kVK_ANSI_P: return "p"
        case kVK_ANSI_Q: return "q"
        case kVK_ANSI_R: return "r"
        case kVK_ANSI_S: return "s"
        case kVK_ANSI_T: return "t"
        case kVK_ANSI_U: return "u"
        case kVK_ANSI_V: return "v"
        case kVK_ANSI_W: return "w"
        case kVK_ANSI_X: return "x"
        case kVK_ANSI_Y: return "y"
        case kVK_ANSI_Z: return "z"
        case kVK_ANSI_0, kVK_ANSI_Keypad0: return "0"
        case kVK_ANSI_1, kVK_ANSI_Keypad1: return "1"
        case kVK_ANSI_2, kVK_ANSI_Keypad2: return "2"
        case kVK_ANSI_3, kVK_ANSI_Keypad3: return "3"
        case kVK_ANSI_4, kVK_ANSI_Keypad4: return "4"
        case kVK_ANSI_5, kVK_ANSI_Keypad5: return "5"
        case kVK_ANSI_6, kVK_ANSI_Keypad6: return "6"
        case kVK_ANSI_7, kVK_ANSI_Keypad7: return "7"
        case kVK_ANSI_8, kVK_ANSI_Keypad8: return "8"
        case kVK_ANSI_9, kVK_ANSI_Keypad9: return "9"
        case kVK_ANSI_Minus, kVK_ANSI_KeypadMinus: return "-"
        case kVK_ANSI_Equal, kVK_ANSI_KeypadEquals: return "="
        case kVK_ANSI_LeftBracket: return "["
        case kVK_ANSI_RightBracket: return "]"
        case kVK_ANSI_Backslash: return "\\"
        case kVK_ANSI_Semicolon: return ";"
        case kVK_ANSI_Quote: return "'"
        case kVK_ANSI_Comma: return ","
        case kVK_ANSI_Period, kVK_ANSI_KeypadDecimal: return "."
        case kVK_ANSI_Slash, kVK_ANSI_KeypadDivide: return "/"
        case kVK_ANSI_Grave: return "`"
        case kVK_ISO_Section: return "§"
        case kVK_ANSI_KeypadPlus: return "+"
        case kVK_ANSI_KeypadMultiply: return "*"
        default: return nil
        }
    }
}

extension Fensteraktion {
    /// Stabiler Schlüssel zum Speichern eigener Tastenkürzel in `UserDefaults`.
    var speicherSchluessel: String {
        switch self {
        case .pfeil(.links): "pfeil.links"
        case .pfeil(.rechts): "pfeil.rechts"
        case .pfeil(.hoch): "pfeil.hoch"
        case .pfeil(.runter): "pfeil.runter"
        case .einrasten(let zone): "einrasten.\(zone.rawValue)"
        case .zentrieren: "zentrieren"
        case .wiederherstellen: "wiederherstellen"
        case .naechsterBildschirm: "naechsterBildschirm"
        case .vorherigerBildschirm: "vorherigerBildschirm"
        }
    }

    /// Kurzer Name für kompakte Hinweise (z. B. Konfliktmeldung bei der Kürzelaufnahme).
    var kurzName: String {
        switch self {
        case .pfeil(.links): L("aktion.kurz.pfeil.links")
        case .pfeil(.rechts): L("aktion.kurz.pfeil.rechts")
        case .pfeil(.hoch): L("aktion.kurz.pfeil.hoch")
        case .pfeil(.runter): L("aktion.kurz.pfeil.runter")
        case .einrasten(let z): z.name
        case .zentrieren: L("aktion.zentrieren")
        case .wiederherstellen: L("aktion.wiederherstellen")
        case .naechsterBildschirm: L("aktion.naechsterBildschirm")
        case .vorherigerBildschirm: L("aktion.vorherigerBildschirm")
        }
    }
}

/// Systemweite Tastenkürzel über Carbon `RegisterEventHotKey` – braucht keine
/// Freigabe und schluckt die Taste, sodass die vordere App sie nicht sieht.
/// Standardbelegung wie bei Magnet: ⌃⌥ + Taste, ⌃⌥⌘ für Bildschirmwechsel.
@MainActor
final class Tastenkuerzel: ObservableObject {
    struct Eintrag: Equatable, Hashable, Sendable {
        let aktion: Fensteraktion
        let kombi: Tastenkombination
    }

    /// Die 18 Werkseinstellungen in Anzeigereihenfolge.
    static let standard: [Eintrag] = {
        let basis = UInt32(controlKey | optionKey)
        let mitBefehl = UInt32(controlKey | optionKey | cmdKey)
        func e(_ a: Fensteraktion, _ code: Int, _ mods: UInt32 = basis) -> Eintrag {
            Eintrag(aktion: a, kombi: Tastenkombination(taste: UInt32(code), modifikatoren: mods))
        }
        return [
            e(.pfeil(.links), kVK_LeftArrow),
            e(.pfeil(.rechts), kVK_RightArrow),
            e(.pfeil(.hoch), kVK_UpArrow),
            e(.pfeil(.runter), kVK_DownArrow),
            e(.einrasten(.maximieren), kVK_Return),
            e(.einrasten(.obenLinks), kVK_ANSI_U),
            e(.einrasten(.obenRechts), kVK_ANSI_I),
            e(.einrasten(.untenLinks), kVK_ANSI_J),
            e(.einrasten(.untenRechts), kVK_ANSI_K),
            e(.einrasten(.linkesDrittel), kVK_ANSI_D),
            e(.einrasten(.mittleresDrittel), kVK_ANSI_F),
            e(.einrasten(.rechtesDrittel), kVK_ANSI_G),
            e(.einrasten(.linkeZweiDrittel), kVK_ANSI_E),
            e(.einrasten(.rechteZweiDrittel), kVK_ANSI_T),
            e(.zentrieren, kVK_ANSI_C),
            e(.wiederherstellen, kVK_Delete),
            e(.naechsterBildschirm, kVK_RightArrow, mitBefehl),
            e(.vorherigerBildschirm, kVK_LeftArrow, mitBefehl),
        ]
    }()

    /// Alias für alle konfigurierbaren Einträge in Anzeigereihenfolge.
    static let alle: [Eintrag] = standard

    private static let standardNachAktion: [Fensteraktion: Tastenkombination] = {
        Dictionary(uniqueKeysWithValues: standard.map { ($0.aktion, $0.kombi) })
    }()

    private static let speicherKey = "eigeneKuerzel"

    // MARK: Zustand

    var ausloesen: ((Fensteraktion) -> Void)?

    /// Aktuell wirksame Tastenkombination je Aktion (eigene Belegung oder Standard).
    @Published private(set) var kombinationen: [Fensteraktion: Tastenkombination]
    /// Kürzel, die schon eine andere App belegt hat.
    @Published private(set) var belegtVonAnderen: [Fensteraktion] = []
    /// Aktion, für die gerade ein neues Kürzel aufgenommen wird (`nil`, wenn keine Aufnahme läuft).
    @Published private(set) var aufnahmeAktion: Fensteraktion?

    private let defaults: UserDefaults
    private var eigene: [String: Tastenkombination]
    private var istAktiv = false
    private var aktiveAktionen: [Fensteraktion] = []

    private nonisolated(unsafe) var refs: [EventHotKeyRef] = []
    private nonisolated(unsafe) var handler: EventHandlerRef?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let geladen = Self.laden(aus: defaults)
        self.eigene = geladen
        self.kombinationen = Self.aufloesen(eigene: geladen)
    }

    deinit {
        refs.forEach { UnregisterEventHotKey($0) }
        if let handler { RemoveEventHandler(handler) }
    }

    // MARK: Abfrage & Anpassung

    func kombination(fuer aktion: Fensteraktion) -> Tastenkombination {
        kombinationen[aktion]
            ?? Self.standardNachAktion[aktion]
            ?? Tastenkombination(taste: 0, modifikatoren: 0)
    }

    /// Kombination für einen Menüpunkt (linke/rechte Hälfte nutzen das Pfeil-Kürzel).
    func menueKombination(fuer aktion: Fensteraktion) -> Tastenkombination? {
        switch aktion {
        case .einrasten(.linkeHaelfte): return kombinationen[.pfeil(.links)]
        case .einrasten(.rechteHaelfte): return kombinationen[.pfeil(.rechts)]
        default: return kombinationen[aktion]
        }
    }

    func istAngepasst(_ aktion: Fensteraktion) -> Bool {
        eigene[aktion.speicherSchluessel] != nil
    }

    var hatAnpassungen: Bool {
        !eigene.isEmpty
    }

    /// Setzt eine neue Kombination für `aktion`.
    /// Gibt die blockierende `Fensteraktion` zurück, falls die Kombination bereits vergeben ist, sonst `nil`.
    @discardableResult
    func setzen(_ kombi: Tastenkombination, fuer aktion: Fensteraktion) -> Fensteraktion? {
        if let konflikt = Self.standard.first(where: { $0.aktion != aktion && kombination(fuer: $0.aktion) == kombi })?.aktion {
            return konflikt
        }
        if Self.standardNachAktion[aktion] == kombi {
            eigene.removeValue(forKey: aktion.speicherSchluessel)
        } else {
            eigene[aktion.speicherSchluessel] = kombi
        }
        speichernUndAktualisieren()
        return nil
    }

    func zuruecksetzen(fuer aktion: Fensteraktion) {
        let alteKombi = kombination(fuer: aktion)
        eigene.removeValue(forKey: aktion.speicherSchluessel)
        if let standardKombi = Self.standardNachAktion[aktion],
           let konflikt = Self.standard.first(where: { $0.aktion != aktion && kombination(fuer: $0.aktion) == standardKombi })?.aktion {
            // Falls eine andere Aktion genau den Standard übernommen hatte, weicht sie auf das vorherige Kürzel aus.
            if Self.standardNachAktion[konflikt] == alteKombi {
                eigene.removeValue(forKey: konflikt.speicherSchluessel)
            } else {
                eigene[konflikt.speicherSchluessel] = alteKombi
            }
        }
        speichernUndAktualisieren()
    }

    func alleZuruecksetzen() {
        guard !eigene.isEmpty else { return }
        eigene.removeAll()
        speichernUndAktualisieren()
    }

    // MARK: Aufnahme-Steuerung

    /// Pausiert globale Hotkeys, während ein neues Kürzel aufgenommen wird.
    func aufnahmeStarten(fuer aktion: Fensteraktion) {
        aufnahmeAktion = aktion
        carbonAbmelden()
    }

    /// Beendet die Aufnahme für `aktion` und aktiviert die Hotkeys wieder, falls sie aktiv waren.
    func aufnahmeBeenden(fuer aktion: Fensteraktion? = nil) {
        if let aktion, aufnahmeAktion != aktion { return }
        guard aufnahmeAktion != nil else { return }
        aufnahmeAktion = nil
        if istAktiv {
            carbonRegistrieren()
        }
    }

    // MARK: Carbon-Registrierung

    func registrieren() {
        istAktiv = true
        guard aufnahmeAktion == nil else { return }
        carbonAbmelden()
        carbonRegistrieren()
    }

    func abmelden() {
        istAktiv = false
        aufnahmeAktion = nil
        carbonAbmelden()
        belegtVonAnderen = []
    }

    private func speichernUndAktualisieren() {
        speichern()
        kombinationen = Self.aufloesen(eigene: eigene)
        if istAktiv && aufnahmeAktion == nil {
            carbonAbmelden()
            carbonRegistrieren()
        }
    }

    private func carbonRegistrieren() {
        if handler == nil {
            var typ = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, ereignis, nutzer in
                guard let ereignis, let nutzer else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                let status = GetEventParameter(ereignis, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                               nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                guard status == noErr else { return status }
                let kuerzel = Unmanaged<Tastenkuerzel>.fromOpaque(nutzer).takeUnretainedValue()
                let index = Int(id.id)
                Task { @MainActor [weak kuerzel] in
                    kuerzel?.gedrueckt(index)
                }
                return noErr
            }, 1, &typ, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        belegtVonAnderen = []
        aktiveAktionen = []
        for (i, eintrag) in Self.standard.enumerated() {
            let kombi = kombination(fuer: eintrag.aktion)
            aktiveAktionen.append(eintrag.aktion)
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x5449_4C45), id: UInt32(i)) // 'TILE'
            let status = RegisterEventHotKey(kombi.taste, kombi.modifikatoren, id, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                refs.append(ref)
            } else {
                belegtVonAnderen.append(eintrag.aktion)
                Log.allgemein.notice("Kürzel \(kombi.anzeige, privacy: .public) schon belegt")
            }
        }
    }

    private func carbonAbmelden() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        aktiveAktionen = []
    }

    private func gedrueckt(_ i: Int) {
        guard aufnahmeAktion == nil, aktiveAktionen.indices.contains(i) else { return }
        ausloesen?(aktiveAktionen[i])
    }

    // MARK: Persistenz

    private static func laden(aus defaults: UserDefaults) -> [String: Tastenkombination] {
        guard let daten = defaults.data(forKey: speicherKey),
              let dekodiert = try? JSONDecoder().decode([String: Tastenkombination].self, from: daten) else {
            return [:]
        }
        return dekodiert
    }

    private func speichern() {
        if eigene.isEmpty {
            defaults.removeObject(forKey: Self.speicherKey)
        } else if let daten = try? JSONEncoder().encode(eigene) {
            defaults.set(daten, forKey: Self.speicherKey)
        }
    }

    private static func aufloesen(eigene: [String: Tastenkombination]) -> [Fensteraktion: Tastenkombination] {
        var ergebnis: [Fensteraktion: Tastenkombination] = [:]
        for eintrag in standard {
            ergebnis[eintrag.aktion] = eigene[eintrag.aktion.speicherSchluessel] ?? eintrag.kombi
        }
        return ergebnis
    }
}
