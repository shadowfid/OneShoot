import OneShootCore
import AppKit

/// Capture épinglée : une petite fenêtre qui reste au-dessus des autres apps.
@MainActor
final class Pin: NSPanel {
    private static var open: [Pin] = []
    private let copyImage: () -> Void

    static func show(_ image: CGImage, scale: CGFloat, title: String, copy: @escaping () -> Void) {
        let p = Pin(image, scale: scale, title: title, copy: copy)
        open.append(p)
        p.orderFrontRegardless()
    }

    /// Taille de départ : celle de l'image, sans dépasser la moitié de l'écran.
    static func startSize(_ size: CGSize, in screen: CGSize) -> CGSize {
        let k = min(1, screen.width / 2 / size.width, screen.height / 2 / size.height)
        return CGSize(width: max(60, size.width * k), height: max(60 * size.height / size.width, size.height * k))
    }

    init(_ image: CGImage, scale: CGFloat, title: String, copy: @escaping () -> Void) {
        copyImage = copy
        let size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        let area = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1200, height: 800)
        let start = Self.startSize(size, in: area.size), step = CGFloat(Self.open.count % 6) * 24
        super.init(contentRect: CGRect(x: area.maxX - start.width - 24 - step, y: area.maxY - start.height - 24 - step, width: start.width, height: start.height),
                   styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        self.title = title
        isReleasedWhenClosed = false
        level = .floating
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isMovableByWindowBackground = true
        contentAspectRatio = size
        contentMinSize = CGSize(width: 60, height: 60 * size.height / size.width)
        backgroundColor = .white
        let v = PinView(image)
        v.menu = NSMenu()
        for (t, s) in [(tr("Copier l’image"), #selector(copyIt)), (tr("Fermer"), #selector(closeIt)), (tr("Fermer toutes les images épinglées"), #selector(closeAll))] {
            let i = NSMenuItem(title: t, action: s, keyEquivalent: "")
            i.target = self
            v.menu?.addItem(i)
        }
        v.toolTip = tr("Glissez pour déplacer, molette pour agrandir, double-clic pour fermer.")
        v.setAccessibilityLabel(tr("Capture épinglée : \(title)"))
        contentView = v
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { closeIt() }
    override func close() { Self.open.removeAll { $0 === self }; super.close() }

    @objc private func copyIt() { copyImage() }
    @objc fileprivate func closeIt() { close() }
    @objc private func closeAll() { Self.open.forEach { $0.close() } }

    /// Agrandit ou réduit autour du centre.
    func resize(by k: CGFloat) {
        let w = max(contentMinSize.width, min(4000, frame.width * k)), h = w * contentAspectRatio.height / contentAspectRatio.width
        setFrame(CGRect(x: frame.midX - w / 2, y: frame.midY - h / 2, width: w, height: h), display: true)
    }
}

private final class PinView: NSView {
    init(_ image: CGImage) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.contents = image
        layer?.contentsGravity = .resizeAspect
        layer?.borderWidth = 1
        layer?.borderColor = Theme.navyNS.withAlphaComponent(0.4).cgColor
    }
    required init?(coder: NSCoder) { fatalError("non utilisé") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) {
        if e.clickCount == 2 { (window as? Pin)?.closeIt() } else { window?.performDrag(with: e) }
    }
    override func scrollWheel(with e: NSEvent) {
        guard let d = e.wheelZoom else { return }
        (window as? Pin)?.resize(by: d)
    }
}

extension NSEvent {
    /// Facteur de zoom d'un cran de molette. Vers l'avant agrandit, quel que soit le sens de défilement réglé dans macOS.
    var wheelZoom: CGFloat? {
        let d = isDirectionInvertedFromDevice ? -scrollingDeltaY : scrollingDeltaY
        guard d != 0 else { return nil }
        return hasPreciseScrollingDeltas ? exp(max(-40, min(40, d)) * 0.01) : pow(1.12, max(-3, min(3, d)))
    }
}
