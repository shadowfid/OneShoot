import Carbon.HIToolbox
import Foundation

/// Raccourcis clavier globaux. L'API Carbon n'exige aucune autorisation d'accessibilité.
enum HotKeys {
    private static var handlers: [UInt32: () -> Void] = [:]
    private static var installed = false

    /// Renvoie `false` si une autre app a déjà pris le raccourci.
    static func register(id: UInt32, keyCode: Int, modifiers: Int, handler: @escaping () -> Void) -> Bool {
        install()
        handlers[id] = handler
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x4F53_4854), id: id) // « OSHT »
        return RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hotKeyID,
                                   GetApplicationEventTarget(), 0, &ref) == noErr
    }

    private static func install() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let key = id.id
            DispatchQueue.main.async { HotKeys.handlers[key]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
