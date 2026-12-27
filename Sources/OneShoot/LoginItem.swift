import OneShootCore
import AppKit
import ServiceManagement

/// Ouverture de OneShoot au démarrage du Mac. macOS garde le réglage : il se voit aussi dans Réglages > Général > Ouverture.
@MainActor
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    /// Renvoie un message si le réglage n'a pas pu être changé.
    static func set(_ on: Bool) -> String? {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { return tr("L’ouverture au démarrage n’a pas pu être changée. \(error.localizedDescription)") }
        if on, SMAppService.mainApp.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
            return tr("Autorisez OneShoot dans Réglages Système > Général > Ouverture.")
        }
        return nil
    }

    /// Vrai si macOS vient d'ouvrir l'app au démarrage : elle reste alors dans la barre des menus.
    static var openedAtLogin: Bool {
        let e = NSAppleEventManager.shared().currentAppleEvent
        return e?.eventID == AEEventID(kAEOpenApplication)
            && e?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }
}
