import OneShootCore
import AppKit

/// Entoure la zone choisie et affiche le décompte juste à côté, le temps de préparer l'écran.
/// Ces fenêtres n'apparaissent pas dans l'image : la capture exclut tout ce qui vient de OneShoot.
@MainActor
final class Countdown {
    private var cancelled = false
    nonisolated static let size = CGSize(width: 206, height: 52)

    /// `rect` : zone en coordonnées AppKit globales, ou `nil` pour l'écran entier. Renvoie `false` si on a cliqué pour annuler.
    func run(seconds: Int, around rect: CGRect?, on screen: NSScreen) async -> Bool {
        let area = screen.visibleFrame
        let place = rect.map { Self.place(beside: $0, in: area) } ?? CGPoint(x: area.midX - Self.size.width / 2, y: area.maxY - Self.size.height - 12)
        let badge = Self.panel(CGRect(origin: place, size: Self.size))
        let view = CountdownView(frame: CGRect(origin: .zero, size: Self.size)) { [weak self] in self?.cancelled = true }
        badge.contentView = view
        var panels = [badge]
        if let rect {
            panels.insert(Self.outline(rect), at: 0)
        }
        defer { panels.forEach { $0.orderOut(nil) } }
        let end = Date().addingTimeInterval(Double(seconds))
        while !cancelled {
            let left = end.timeIntervalSinceNow
            guard left > 0 else { return true }
            view.show(Int(left.rounded(.up)))
            panels.forEach { $0.orderFrontRegardless() }
            try? await Task.sleep(for: .seconds(min(0.1, left)))
        }
        return false
    }

    /// Au-dessus de la zone, sinon dessous, sinon à droite, à gauche, et en dernier recours dedans.
    static func place(beside r: CGRect, in area: CGRect, size: CGSize = Countdown.size) -> CGPoint {
        let gap: CGFloat = 10
        let x = max(area.minX + 4, min(r.minX, area.maxX - size.width - 4))
        let y = max(area.minY + 4, min(r.maxY - size.height, area.maxY - size.height - 4))
        if r.maxY + gap + size.height <= area.maxY { return CGPoint(x: x, y: r.maxY + gap) }
        if r.minY - gap - size.height >= area.minY { return CGPoint(x: x, y: r.minY - gap - size.height) }
        if r.maxX + gap + size.width <= area.maxX { return CGPoint(x: r.maxX + gap, y: y) }
        if r.minX - gap - size.width >= area.minX { return CGPoint(x: r.minX - gap - size.width, y: y) }
        return CGPoint(x: x + gap, y: y - gap)
    }

    /// Cadre autour de la zone. On peut cliquer et défiler au travers, par exemple pour ouvrir un menu.
    static func outline(_ rect: CGRect) -> NSPanel {
        let p = panel(rect.insetBy(dx: -3, dy: -3)), v = NSView()
        p.ignoresMouseEvents = true
        v.wantsLayer = true
        v.layer?.borderColor = Theme.redNS.cgColor
        v.layer?.borderWidth = 3
        p.contentView = v
        return p
    }

    /// Sans activation : l'app que l'on prépare garde le clavier et ses menus ouverts.
    static func panel(_ frame: CGRect) -> NSPanel {
        let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.identifier = ScreenCapture.helper
        p.level = .screenSaver
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.canHide = false // reste visible quand la fenêtre de OneShoot s'efface
        p.isReleasedWhenClosed = false
        return p
    }
}

final class CountdownView: NSView {
    let number = NSTextField(labelWithString: ""), hint = NSTextField(labelWithString: tr("Cliquer pour annuler"))
    private let cancel: () -> Void

    init(frame: CGRect, cancel: @escaping () -> Void) {
        self.cancel = cancel
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = Theme.navyNS.cgColor
        layer?.cornerRadius = 10
        number.font = .monospacedDigitSystemFont(ofSize: 30, weight: .bold)
        number.textColor = .white
        number.alignment = .center
        number.frame = CGRect(x: 8, y: 7, width: 46, height: 38)
        hint.font = .systemFont(ofSize: 13, weight: .medium)
        hint.textColor = .white
        hint.frame = CGRect(x: 60, y: 17, width: 142, height: 18)
        addSubview(number)
        addSubview(hint)
    }

    required init?(coder: NSCoder) { fatalError("non utilisé") }

    func show(_ seconds: Int) {
        number.stringValue = "\(seconds)"
        number.setAccessibilityLabel(tr("Capture dans \(seconds) secondes"))
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func mouseDown(with e: NSEvent) { cancel() }
}
