import AppKit

/// Compte à rebours en haut de l'écran : le temps d'ouvrir un menu avant que l'image soit figée.
@MainActor
final class Countdown {
    private var cancelled = false

    /// Renvoie `false` si l'utilisateur a cliqué pour annuler.
    func run(seconds: Int) async -> Bool {
        let p = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(p) }) ?? NSScreen.main else { return true }
        let size = NSSize(width: 290, height: 40)
        let area = screen.visibleFrame
        // Sans activation : le menu ou la fenêtre de l'autre app garde le clavier.
        let panel = NSPanel(contentRect: CGRect(x: area.midX - size.width / 2, y: area.maxY - size.height - 12, width: size.width, height: size.height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        let view = CountdownView(frame: CGRect(origin: .zero, size: size)) { [weak self] in self?.cancelled = true }
        panel.contentView = view
        defer { panel.orderOut(nil) }
        let end = Date().addingTimeInterval(Double(seconds))
        while !cancelled {
            let left = end.timeIntervalSinceNow
            guard left > 0 else { return true }
            view.show(Int(left.rounded(.up)))
            panel.orderFrontRegardless()
            try? await Task.sleep(for: .seconds(min(0.1, left)))
        }
        return false
    }
}

final class CountdownView: NSView {
    private let label = NSTextField(labelWithString: "")
    private let cancel: () -> Void

    init(frame: CGRect, cancel: @escaping () -> Void) {
        self.cancel = cancel
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = Theme.navyNS.cgColor
        layer?.cornerRadius = 8
        label.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        label.textColor = .white
        label.alignment = .center
        label.frame = CGRect(x: 8, y: 11, width: frame.width - 16, height: 18)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("non utilisé") }

    func show(_ seconds: Int) { label.stringValue = "Capture dans \(seconds) s   ·   Cliquer pour annuler" }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func mouseDown(with e: NSEvent) { cancel() }
}
