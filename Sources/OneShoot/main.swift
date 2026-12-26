import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate // référence faible : `delegate` vit jusqu'au retour de run()
    app.setActivationPolicy(.regular)
    withExtendedLifetime(delegate) { app.run() }
}
