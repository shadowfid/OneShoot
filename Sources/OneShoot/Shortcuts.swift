import OneShootCore
import AppKit
import Carbon.HIToolbox

/// Touche et modificateurs. La touche est repérée par sa position : ⌘1 marche donc aussi sur un clavier français.
struct Shortcut: Codable, Hashable {
    var key: Int
    private var flags: UInt

    static let allowed: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
    var modifiers: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: flags) }

    init(_ key: Int, _ modifiers: NSEvent.ModifierFlags) {
        self.key = key
        flags = modifiers.intersection(Self.allowed).rawValue
    }
    init(_ e: NSEvent) { self.init(Int(e.keyCode), e.modifierFlags) }

    var carbonModifiers: Int {
        [(NSEvent.ModifierFlags.command, cmdKey), (.option, optionKey), (.control, controlKey), (.shift, shiftKey)]
            .reduce(0) { modifiers.contains($1.0) ? $0 | $1.1 : $0 }
    }

    /// Écrit comme dans les menus : ⌃⌥⇧⌘ puis la touche.
    var label: String {
        [(NSEvent.ModifierFlags.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
            .reduce("") { modifiers.contains($1.0) ? $0 + $1.1 : $0 } + keyLabel
    }

    static let digits = [kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3", kVK_ANSI_4: "4",
                         kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8", kVK_ANSI_9: "9"]
    private static let functions = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                                    kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]
    private static var named: [Int: String] { [kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_Space: tr("Espace"),
                                kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Tab: "⇥", kVK_Escape: "⎋", kVK_Delete: "⌫",
                                kVK_ForwardDelete: "⌦", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟"] }
    var isFunctionKey: Bool { Self.functions.contains(key) }
    var keyLabel: String {
        if let i = Self.functions.firstIndex(of: key) { return "F\(i + 1)" }
        return Self.digits[key] ?? Self.named[key] ?? Self.character(key)?.uppercased() ?? tr("Touche \(key)")
    }

    /// Pour l'affichage dans un menu.
    var menuKey: String {
        func scalar(_ v: Int) -> String { String(UnicodeScalar(UInt32(v))!) }
        if let i = Self.functions.firstIndex(of: key) { return scalar(NSF1FunctionKey + i) }
        switch key {
        case kVK_UpArrow: return scalar(NSUpArrowFunctionKey)
        case kVK_DownArrow: return scalar(NSDownArrowFunctionKey)
        case kVK_LeftArrow: return scalar(NSLeftArrowFunctionKey)
        case kVK_RightArrow: return scalar(NSRightArrowFunctionKey)
        case kVK_Space: return " "
        default: return Self.digits[key] ?? (Self.named[key] == nil ? Self.character(key)?.lowercased() : nil) ?? ""
        }
    }

    /// Caractère de la touche sur le clavier choisi dans macOS.
    private static func character(_ key: Int) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var dead: UInt32 = 0, count = 0, out = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes {
            UCKeyTranslate($0.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(key), UInt16(kUCKeyActionDisplay), 0,
                           UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &count, &out)
        }
        let s = String(utf16CodeUnits: out, count: count).trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
        return status == noErr && !s.isEmpty ? s : nil
    }

    /// Raccourcis de base de tous les logiciels Mac, qu'on ne laisse pas remplacer.
    var isReserved: Bool {
        if modifiers == .command { return ["C", "V", "X", "Z", "A", "Q", "W", "H", "M", "⇥", tr("Espace"), "⌫", "+", "-"].contains(keyLabel) }
        return modifiers == [.command, .shift] && keyLabel == "Z"
    }

    /// Pris par macOS (captures du système, Mission Control…) : la touche n'arriverait jamais à OneShoot.
    var isTakenBySystem: Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let all = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        return all.contains {
            $0[kHISymbolicHotKeyEnabled as String] as? Bool == true && $0[kHISymbolicHotKeyCode as String] as? Int == key
                && ($0[kHISymbolicHotKeyModifiers as String] as? Int).map { $0 & (cmdKey | optionKey | controlKey | shiftKey) } == carbonModifiers
        }
    }
}

/// Actions qui ont un raccourci réglable.
enum Command: Hashable, CaseIterable {
    case captureRegion, captureScreen, captureAgain, captureScroll, captureSelf, record
    case tool(Tool)
    /// Lance un préréglage de capture. Leur nombre varie : ils ne sont pas dans `allCases`.
    case preset(UUID)
    case duplicate, copyItem, copyStyle, pasteStyle, front, back, bold, italic, underline, pickColor, export, copyText, readCodes, pin, fit, actual

    static let captures: [Command] = [.captureRegion, .captureScreen, .captureAgain, .captureScroll, .captureSelf, .record]
    static let tools = Tool.allCases.map(Command.tool)
    static let edits: [Command] = [.duplicate, .copyItem, .copyStyle, .pasteStyle, .front, .back, .bold, .italic, .underline, .pickColor, .export, .copyText, .readCodes, .pin, .fit, .actual]
    static let allCases = captures + tools + edits

    /// Marche même quand une autre app est devant.
    var isGlobal: Bool { if case .preset = self { return true } else { return Self.captures.contains(self) } }
    var isPreset: Bool { if case .preset = self { return true } else { return false } }

    var id: String {
        if case .tool(let t) = self { return "outil-\(t.rawValue)" }
        if case .preset(let id) = self { return "preset-\(id.uuidString)" }
        return String(describing: self)
    }
    var label: String {
        switch self {
        case .captureRegion: return tr("Zone ou fenêtre")
        case .captureScreen: return tr("Plein écran")
        case .captureAgain: return tr("Même zone")
        case .captureScroll: return tr("Page longue")
        case .captureSelf: return tr("L’app OneShoot")
        case .record: return tr("Enregistrer une vidéo")
        case .tool(let t): return t.label
        case .preset: return tr("Un préréglage de capture")
        case .duplicate: return tr("Dupliquer")
        case .copyItem: return tr("Copier l’élément")
        case .copyStyle: return tr("Copier le style")
        case .pasteStyle: return tr("Coller le style")
        case .front: return tr("Mettre devant")
        case .back: return tr("Mettre derrière")
        case .bold: return tr("Gras")
        case .italic: return tr("Italique")
        case .underline: return tr("Souligné")
        case .pickColor: return tr("Relever une couleur")
        case .readCodes: return tr("Lire un QR code")
        case .export: return tr("Exporter")
        case .copyText: return tr("Copier le texte de l’image")
        case .pin: return tr("Épingler à l’écran")
        case .fit: return tr("Ajuster à la fenêtre")
        case .actual: return tr("Taille réelle")
        }
    }
    var standard: Shortcut? {
        switch self {
        case .preset, .captureSelf: return nil
        case .captureRegion: return Shortcut(kVK_ANSI_4, [.control, .shift])
        case .captureScreen: return Shortcut(kVK_ANSI_3, [.control, .shift])
        case .captureAgain: return Shortcut(kVK_ANSI_5, [.control, .shift])
        case .captureScroll: return Shortcut(kVK_ANSI_6, [.control, .shift])
        case .record: return Shortcut(kVK_ANSI_7, [.control, .shift])
        case .tool(.stamp): return Shortcut(kVK_ANSI_T, [.command, .option]) // les neuf chiffres sont déjà pris
        case .tool(.pen): return Shortcut(kVK_ANSI_R, [.command, .option])
        case .tool(.fill): return Shortcut(kVK_ANSI_F, [.command, .option])
        case .tool(.loupe): return Shortcut(kVK_ANSI_L, [.command, .option])
        case .tool(let t):
            let keys = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
            return Shortcut(keys[Tool.allCases.firstIndex(of: t)!], .command)
        case .duplicate: return Shortcut(kVK_ANSI_D, .command)
        case .copyItem: return Shortcut(kVK_ANSI_E, [.command, .option])
        case .copyStyle: return Shortcut(kVK_ANSI_S, [.command, .option])
        case .pasteStyle: return Shortcut(kVK_ANSI_V, [.command, .option])
        case .front: return Shortcut(kVK_UpArrow, [.command, .option])
        case .back: return Shortcut(kVK_DownArrow, [.command, .option])
        case .bold: return Shortcut(kVK_ANSI_B, .command)
        case .italic: return Shortcut(kVK_ANSI_I, .command)
        case .underline: return Shortcut(kVK_ANSI_U, .command)
        case .pickColor: return Shortcut(kVK_ANSI_C, [.command, .option])
        case .readCodes: return Shortcut(kVK_ANSI_K, [.command, .option])
        case .export: return Shortcut(kVK_ANSI_E, .command)
        case .copyText: return Shortcut(kVK_ANSI_C, [.command, .shift])
        case .pin: return Shortcut(kVK_ANSI_P, [.command, .option])
        case .fit: return Shortcut(kVK_ANSI_0, .command)
        case .actual: return Shortcut(kVK_ANSI_0, [.command, .option])
        }
    }
}

/// Raccourcis en vigueur, gardés d'une ouverture à l'autre.
@MainActor
final class Shortcuts: ObservableObject {
    @Published private(set) var map: [Command: Shortcut]
    /// Action dont on attend la nouvelle touche, dans les Options.
    @Published private(set) var recording: Command?
    @Published private(set) var message: String?
    /// Déclare à macOS les raccourcis globaux, et renvoie ceux qu'il refuse. Un dictionnaire vide les retire tous.
    var declare: ([Command: Shortcut]) -> Set<Command> = { _ in [] }

    private let defaults: UserDefaults
    private static let key = "raccourcis"

    init(defaults: UserDefaults) {
        self.defaults = defaults
        // Une valeur vide veut dire « aucun raccourci » ; une action absente garde celui d'origine.
        let saved = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([String: Shortcut?].self, from: $0) } ?? [:]
        map = [:]
        // Une action ajoutée par une mise à jour ne prend pas une touche que l'utilisateur a déjà donnée à autre chose.
        let taken = Set(saved.values.compactMap { $0 })
        for c in Command.allCases { map[c] = saved[c.id] ?? c.standard.flatMap { taken.contains($0) ? nil : $0 } }
        for (k, s) in saved { if k.hasPrefix("preset-"), let id = UUID(uuidString: String(k.dropFirst(7))) { map[.preset(id)] = s } }
    }

    func label(_ c: Command) -> String? { map[c]?.label }
    /// Pour une infobulle : « Plein écran (⌃⇧3) ».
    func hint(_ text: String, _ c: Command) -> String { label(c).map { "\(text) (\($0))" } ?? text }
    var isStandard: Bool { Command.allCases.allSatisfy { map[$0] == $0.standard } }

    func command(for s: Shortcut) -> Command? { Command.allCases.first { map[$0] == s } ?? map.first { $0.value == s }?.key }

    @discardableResult func declareGlobals() -> Set<Command> { declare(map.filter { $0.key.isGlobal }) }

    // MARK: Réglage

    func record(_ c: Command) {
        message = nil
        recording = c
        _ = declare([:]) // sinon la touche déjà attribuée lancerait une capture
    }
    func stopRecording() {
        guard recording != nil else { return }
        recording = nil
        declareGlobals()
    }

    /// Touche appuyée pendant l'attente. Échap annule, Effacer retire le raccourci.
    func receive(_ s: Shortcut) {
        guard let c = recording else { return }
        if s.modifiers.isEmpty, s.key == kVK_Escape { stopRecording(); return }
        if s.modifiers.isEmpty, s.key == kVK_Delete || s.key == kVK_ForwardDelete { assign(nil, to: c); return }
        if s.modifiers.subtracting(.shift).isEmpty, !s.isFunctionKey { message = tr("Ajoutez ⌘, ⌥ ou ⌃ à la touche."); return }
        if s.isReserved { message = tr("\(s.label) sert déjà dans tous les logiciels Mac."); return }
        if let other = command(for: s), other != c { message = tr("\(s.label) sert déjà à « \(other.label) »."); return }
        if s.isTakenBySystem { message = tr("\(s.label) est pris par macOS."); return }
        assign(s, to: c)
    }

    private func assign(_ s: Shortcut?, to c: Command) {
        let old = map[c]
        map[c] = s
        if c.isGlobal, declareGlobals().contains(c) {
            map[c] = old
            message = tr("\(s?.label ?? "") est déjà pris par une autre app.")
            _ = declare([:])
            return
        }
        message = nil
        stopRecording()
        save()
    }

    /// Un préréglage supprimé libère son raccourci.
    func forget(_ c: Command) {
        if recording == c { recording = nil }
        guard map[c] != nil else { return }
        map[c] = nil
        declareGlobals()
        save()
    }

    /// Les raccourcis des préréglages restent, sauf s'ils ont pris la place d'un raccourci d'origine.
    func reset() {
        recording = nil; message = nil
        let first = Set(Command.allCases.compactMap(\.standard))
        map = map.filter { $0.key.isPreset && !first.contains($0.value) }
        for c in Command.allCases { map[c] = c.standard }
        declareGlobals()
        save()
    }

    private func save() {
        var changed: [String: Shortcut?] = [:]
        for c in Command.allCases where map[c] != c.standard { changed.updateValue(map[c], forKey: c.id) }
        for (c, s) in map where c.isPreset { changed.updateValue(s, forKey: c.id) }
        defaults.set(try? JSONEncoder().encode(changed), forKey: Self.key)
    }
}
