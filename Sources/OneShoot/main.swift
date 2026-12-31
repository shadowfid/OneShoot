import AppKit

// Lancé par un assistant : ni fenêtre ni icône, seulement la liaison avec l'app.
if CommandLine.arguments.dropFirst().first == "--mcp" { AssistantHelper.run() }

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate // référence faible : `delegate` vit jusqu'au retour de run()
    app.setActivationPolicy(.regular)
    withExtendedLifetime(delegate) { app.run() }
}
