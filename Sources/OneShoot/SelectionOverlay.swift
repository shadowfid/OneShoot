import AppKit

enum Selection {
    /// Zone en points, origine en haut à gauche de l'écran.
    case region(ScreenShot, CGRect)
    case window(ScreenShot, WindowInfo)
    case screen(ScreenShot)
    /// Emplacement d'une fenêtre, découpé dans l'écran.
    case framed(ScreenShot, WindowInfo)

    var shot: ScreenShot {
        switch self { case .region(let s, _), .window(let s, _), .screen(let s), .framed(let s, _): return s }
    }

    /// Zone choisie en coordonnées AppKit globales (origine en bas à gauche), ou `nil` pour l'écran entier.
    var area: CGRect? {
        let r: CGRect
        switch self {
        case .screen: return nil
        case .region(_, let rect): r = rect
        case .window(let s, let w), .framed(let s, let w): r = w.frame.offsetBy(dx: -s.bounds.minX, dy: -s.bounds.minY)
        }
        let f = shot.screen.frame
        return CGRect(x: f.minX + r.minX, y: f.maxY - r.maxY, width: r.width, height: r.height)
    }
}

private final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Voile affiché sur chaque écran pour choisir une zone, une fenêtre ou l'écran entier.
@MainActor
final class SelectionOverlay {
    private var panels: [NSPanel] = []
    private var continuation: CheckedContinuation<Selection?, Never>?
    private var shots: [ScreenShot] = []

    func run(shots: [ScreenShot], windows: [WindowInfo]) async -> Selection? {
        self.shots = shots
        return await withCheckedContinuation { c in
            continuation = c
            for shot in shots {
                let panel = OverlayPanel(contentRect: shot.screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                         backing: .buffered, defer: false)
                panel.level = .screenSaver
                panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
                panel.hasShadow = false
                panel.hidesOnDeactivate = false
                panel.animationBehavior = .none
                panel.acceptsMouseMovedEvents = true
                panel.isReleasedWhenClosed = false
                let view = OverlayView(shot: shot, windows: windows, pickScreen: { self.finishWithScreenUnderPointer() },
                                       finish: { self.finish($0) })
                panel.contentView = view
                panel.setFrame(shot.screen.frame, display: true)
                panel.orderFrontRegardless()
                panels.append(panel)
                if shot.screen.frame.contains(NSEvent.mouseLocation) {
                    panel.makeKey()
                    panel.makeFirstResponder(view)
                }
                view.pointerMoved(to: view.convert(panel.mouseLocationOutsideOfEventStream, from: nil))
            }
            if !panels.contains(where: \.isKeyWindow), let first = panels.first {
                first.makeKey()
                first.makeFirstResponder(first.contentView)
            }
        }
    }

    private func finish(_ selection: Selection?) {
        guard let c = continuation else { return }
        continuation = nil
        panels.forEach { $0.orderOut(nil) }
        panels = []
        c.resume(returning: selection)
    }

    private func finishWithScreenUnderPointer() {
        let p = NSEvent.mouseLocation
        finish((shots.first { $0.screen.frame.contains(p) } ?? shots.first).map(Selection.screen))
    }
}

/// Coordonnées internes : points, origine en bas à gauche (vue non retournée).
final class OverlayView: NSView {
    private let shot: ScreenShot
    private let windows: [(info: WindowInfo, rect: CGRect)]
    private let finish: (Selection?) -> Void
    private let pickScreen: () -> Void
    private let dim = CAShapeLayer(), border = CAShapeLayer()
    private let badge = CALayer(), badgeText = CATextLayer()
    private let loupe = CALayer(), loupeImage = CALayer(), loupeCenter = CALayer()
    private var pointer: CGPoint?
    private var dragStart: CGPoint?
    private var region: CGRect?
    private var hovered: (info: WindowInfo, rect: CGRect)?

    init(shot: ScreenShot, windows: [WindowInfo], pickScreen: @escaping () -> Void, finish: @escaping (Selection?) -> Void) {
        self.shot = shot
        self.pickScreen = pickScreen
        self.finish = finish
        let size = shot.screen.frame.size
        let full = CGRect(origin: .zero, size: size)
        self.windows = windows.compactMap { w in
            let r = CGRect(x: w.frame.minX - shot.bounds.minX,
                           y: size.height - (w.frame.maxY - shot.bounds.minY),
                           width: w.frame.width, height: w.frame.height).intersection(full)
            return r.isNull || r.isEmpty ? nil : (w, r)
        }
        super.init(frame: full)
        wantsLayer = true
        let base = CALayer()
        base.frame = full
        base.contents = shot.image
        layer?.addSublayer(base)
        dim.fillRule = .evenOdd
        dim.fillColor = NSColor.black.withAlphaComponent(0.45).cgColor
        layer?.addSublayer(dim)
        border.fillColor = nil
        border.strokeColor = Theme.redNS.cgColor
        border.lineWidth = 2
        layer?.addSublayer(border)
        badge.backgroundColor = Theme.navyNS.cgColor
        badge.cornerRadius = 4
        badgeText.contentsScale = shot.screen.backingScaleFactor
        badge.addSublayer(badgeText)
        layer?.addSublayer(badge)
        addHint()
        addLoupe()
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("non utilisé") }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    private static func text(_ s: String) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium),
                                                   .foregroundColor: NSColor.white])
    }

    private func addHint() {
        let s = Self.text("Glisser : zone   ·   Cliquer : fenêtre   ·   Espace : plein écran   ·   Échap : annuler")
        let size = s.size()
        let box = CALayer()
        box.backgroundColor = Theme.navyNS.cgColor
        box.cornerRadius = 6
        box.frame = CGRect(x: (bounds.width - size.width - 28) / 2, y: 36, width: size.width + 28, height: size.height + 14).integral
        let t = CATextLayer()
        t.contentsScale = shot.screen.backingScaleFactor
        t.string = s
        t.frame = CGRect(x: 14, y: 7, width: ceil(size.width) + 2, height: ceil(size.height))
        box.addSublayer(t)
        layer?.addSublayer(box)
    }

    // MARK: Loupe

    /// Côté de la loupe en pixels de l'image (impair : un pixel est au centre), et taille d'un pixel à l'écran.
    static let loupePixels = 17, loupeZoom: CGFloat = 8

    private func addLoupe() {
        let side = CGFloat(Self.loupePixels) * Self.loupeZoom
        loupe.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        loupe.anchorPoint = .zero
        loupe.backgroundColor = Theme.navyNS.cgColor
        loupe.borderColor = Theme.redNS.cgColor // visible sur fond clair comme sur fond sombre
        loupe.borderWidth = 2
        loupe.cornerRadius = 8
        loupe.masksToBounds = true
        loupeImage.magnificationFilter = .nearest
        loupeImage.zPosition = -1
        loupe.addSublayer(loupeImage)
        loupeCenter.frame = CGRect(x: (side - Self.loupeZoom) / 2, y: (side - Self.loupeZoom) / 2, width: Self.loupeZoom, height: Self.loupeZoom)
            .insetBy(dx: -1.5, dy: -1.5)
        loupeCenter.borderColor = Theme.redNS.cgColor
        loupeCenter.borderWidth = 1.5
        loupe.addSublayer(loupeCenter)
        layer?.addSublayer(loupe)
    }

    private func refreshLoupe() {
        guard let p = pointer else { loupe.isHidden = true; return }
        let n = CGFloat(Self.loupePixels), side = n * Self.loupeZoom, half = (n - 1) / 2
        let image = CGRect(x: 0, y: 0, width: shot.image.width, height: shot.image.height)
        // Pixel sous le pointeur, compté depuis le haut comme dans l'image.
        let x = min(image.width - 1, max(0, floor(p.x * shot.scale)))
        let y = min(image.height - 1, max(0, floor((bounds.height - p.y) * shot.scale)))
        let wanted = CGRect(x: x - half, y: y - half, width: n, height: n)
        let part = wanted.intersection(image) // plus petit au bord de l'écran
        loupeImage.contents = shot.image.cropping(to: part)
        loupeImage.frame = CGRect(x: (part.minX - wanted.minX) * Self.loupeZoom, y: (wanted.maxY - part.maxY) * Self.loupeZoom,
                                  width: part.width * Self.loupeZoom, height: part.height * Self.loupeZoom)
        // En bas à droite du pointeur, de l'autre côté quand la place manque.
        let gap: CGFloat = 22
        loupe.position = CGPoint(x: p.x + gap + side <= bounds.width ? p.x + gap : p.x - gap - side,
                                 y: p.y - gap - side >= 0 ? p.y - gap - side : p.y + gap)
        loupe.isHidden = false
    }

    private func refresh() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        refreshLoupe()
        let target = region ?? hovered?.rect
        let path = CGMutablePath()
        path.addRect(bounds)
        if let r = target { path.addRect(r) }
        dim.path = path
        border.path = target.map { CGPath(rect: $0.insetBy(dx: -1, dy: -1), transform: nil) }

        guard let r = target else { badge.isHidden = true; return }
        let px = "\(Int((r.width * shot.scale).rounded())) × \(Int((r.height * shot.scale).rounded()))"
        var name = region == nil ? hovered?.info.app : nil
        if let n = name, n.count > 40 { name = n.prefix(39) + "…" }
        let s = Self.text([name, px].compactMap { $0 }.joined(separator: "  ·  "))
        let size = s.size()
        badgeText.string = s
        badgeText.frame = CGRect(x: 8, y: 4, width: ceil(size.width) + 2, height: ceil(size.height))
        let w = ceil(size.width) + 18, h = ceil(size.height) + 8
        // Au-dessus de la sélection, ou dedans si elle touche le haut de l'écran.
        let y = r.maxY + 6 + h <= bounds.height ? r.maxY + 6 : r.maxY - h - 6
        badge.frame = CGRect(x: max(4, min(r.minX, bounds.width - w - 4)), y: y, width: w, height: h).integral
        badge.isHidden = false
    }

    func pointerMoved(to p: CGPoint) {
        guard dragStart == nil else { return }
        pointer = bounds.contains(p) ? p : nil
        hovered = bounds.contains(p) ? windows.first { $0.rect.contains(p) } : nil
        refresh()
    }

    override func mouseMoved(with e: NSEvent) { pointerMoved(to: convert(e.locationInWindow, from: nil)) }
    override func mouseEntered(with e: NSEvent) { window?.makeKey(); window?.makeFirstResponder(self) }
    override func mouseExited(with e: NSEvent) {
        guard dragStart == nil else { return }
        hovered = nil; pointer = nil
        refresh()
    }

    override func mouseDown(with e: NSEvent) { dragStart = convert(e.locationInWindow, from: nil) }

    override func mouseDragged(with e: NSEvent) {
        guard let s = dragStart else { return }
        var p = convert(e.locationInWindow, from: nil)
        p.x = max(0, min(bounds.width, p.x)); p.y = max(0, min(bounds.height, p.y))
        pointer = p
        guard region != nil || hypot(p.x - s.x, p.y - s.y) > 4 else { return }
        region = CGRect(x: min(s.x, p.x), y: min(s.y, p.y), width: abs(p.x - s.x), height: abs(p.y - s.y))
        refresh()
    }

    override func mouseUp(with e: NSEvent) {
        defer { dragStart = nil; region = nil }
        if let r = region {
            guard r.width >= 3, r.height >= 3 else { refresh(); return }
            finish(.region(shot, CGRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height)))
        } else if let w = hovered {
            finish(.window(shot, w.info))
        } else {
            finish(.screen(shot))
        }
    }

    override func rightMouseDown(with e: NSEvent) { finish(nil) }

    override func keyDown(with e: NSEvent) {
        switch e.keyCode {
        case 53: finish(nil)
        case 49: pickScreen()
        default: break
        }
    }
}
