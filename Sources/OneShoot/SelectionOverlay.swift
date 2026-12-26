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

    /// `changed` est appelé quand la mire change pendant la capture, avec la touche M.
    func run(shots: [ScreenShot], windows: [WindowInfo], reticle: Reticle, scrolling: Bool = false, changed: @escaping (Reticle) -> Void) async -> Selection? {
        self.shots = shots
        return await withCheckedContinuation { c in
            continuation = c
            for shot in shots {
                let panel = OverlayPanel(contentRect: shot.screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                         backing: .buffered, defer: false)
                panel.identifier = ScreenCapture.helper
                panel.level = .screenSaver
                panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
                panel.hasShadow = false
                panel.hidesOnDeactivate = false
                panel.animationBehavior = .none
                panel.acceptsMouseMovedEvents = true
                panel.isReleasedWhenClosed = false
                let view = OverlayView(shot: shot, windows: windows, reticle: reticle, scrolling: scrolling, pickScreen: { self.finishWithScreenUnderPointer() },
                                       finish: { self.finish($0) })
                view.changeReticle = { [weak self] r in
                    self?.panels.forEach { ($0.contentView as? OverlayView)?.reticle = r }
                    changed(r)
                }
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
    private let loupe = CALayer(), loupeImage = CALayer(), loupeCross = CAShapeLayer(), loupeRing = CAShapeLayer()
    private let lineHalo = CAShapeLayer(), line = CAShapeLayer()
    var reticle: Reticle { didSet { if reticle != oldValue { styleReticle(); refresh(); window?.invalidateCursorRects(for: self) } } }
    var changeReticle: (Reticle) -> Void = { _ in }
    /// Déplace le vrai pointeur, en coordonnées globales de Quartz.
    var warp: (CGPoint) -> Void = { p in
        CGWarpMouseCursorPosition(p)
        CGAssociateMouseAndMouseCursorPosition(1) // sinon la souris reste sans effet un court instant
    }
    private var pointer: CGPoint?
    private var dragStart: CGPoint?
    private var region: CGRect?
    private var hovered: (info: WindowInfo, rect: CGRect)?

    init(shot: ScreenShot, windows: [WindowInfo], reticle: Reticle = Reticle(), scrolling: Bool = false, pickScreen: @escaping () -> Void, finish: @escaping (Selection?) -> Void) {
        self.shot = shot
        self.reticle = reticle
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
        for l in [lineHalo, line] { l.fillColor = nil; layer?.addSublayer(l) }
        addHint(scrolling)
        addLoupe()
        styleReticle()
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("non utilisé") }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: reticle.cursor) }

    private static func text(_ s: String) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium),
                                                   .foregroundColor: NSColor.white])
    }

    private func addHint(_ scrolling: Bool) {
        let s = Self.text(scrolling ? "Glissez autour de la partie qui défile, ou cliquez sur une fenêtre   ·   Échap : annuler" : "Glisser : zone   ·   Cliquer : fenêtre   ·   Espace : plein écran   ·   Flèches : ajuster   ·   M : autre mire   ·   Échap : annuler")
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

    /// Côté de la loupe en pixels de l'image. Impair : un pixel est au centre.
    static let loupePixels = 17

    private func addLoupe() {
        loupe.anchorPoint = .zero
        loupe.backgroundColor = Theme.navyNS.cgColor
        loupe.masksToBounds = true
        loupeImage.magnificationFilter = .nearest
        loupeImage.zPosition = -1
        loupe.addSublayer(loupeImage)
        for l in [loupeCross, loupeRing] { l.fillColor = nil; loupe.addSublayer(l) }
        layer?.addSublayer(loupe)
    }

    /// Couleurs et tailles, à la création puis à chaque changement de mire.
    private func styleReticle() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let z = reticle.size.loupeZoom, side = CGFloat(Self.loupePixels) * z, all = CGRect(x: 0, y: 0, width: side, height: side)
        loupe.bounds = all
        loupe.cornerRadius = side / 2
        loupe.borderWidth = 4
        loupe.borderColor = reticle.tint.color
        loupeRing.path = CGPath(ellipseIn: all.insetBy(dx: 4.5, dy: 4.5), transform: nil)
        loupeRing.strokeColor = CGColor(gray: 1, alpha: 0.9)
        loupeRing.lineWidth = 1.5
        // Une croix qui s'arrête autour du pixel visé, encadré au centre.
        let pixel = CGRect(x: (side - z) / 2, y: (side - z) / 2, width: z, height: z).insetBy(dx: -1.5, dy: -1.5)
        let cross = CGMutablePath(), m = side / 2
        cross.addRect(pixel)
        for (a, b) in [(CGPoint(x: 0, y: m), CGPoint(x: pixel.minX, y: m)), (CGPoint(x: pixel.maxX, y: m), CGPoint(x: side, y: m)),
                       (CGPoint(x: m, y: 0), CGPoint(x: m, y: pixel.minY)), (CGPoint(x: m, y: pixel.maxY), CGPoint(x: m, y: side))] {
            cross.move(to: a); cross.addLine(to: b)
        }
        loupeCross.path = cross
        loupeCross.strokeColor = reticle.tint.color
        loupeCross.lineWidth = 1.5
        lineHalo.strokeColor = CGColor(gray: reticle.tint == .white ? 0 : 1, alpha: 0.6)
        lineHalo.lineWidth = 3.5
        line.strokeColor = reticle.tint.color
        line.lineWidth = 1.5
        border.strokeColor = reticle.tint.color
    }

    private func refreshLoupe() {
        let lines = pointer.flatMap { reticle.lines(at: $0, in: bounds) }
        lineHalo.path = lines
        line.path = lines
        guard let p = pointer, reticle.loupe else { loupe.isHidden = true; return }
        let n = CGFloat(Self.loupePixels), z = reticle.size.loupeZoom, side = n * z, half = (n - 1) / 2
        let image = CGRect(x: 0, y: 0, width: shot.image.width, height: shot.image.height)
        // Pixel sous le pointeur, compté depuis le haut comme dans l'image.
        let x = min(image.width - 1, max(0, floor(p.x * shot.scale)))
        let y = min(image.height - 1, max(0, floor((bounds.height - p.y) * shot.scale)))
        let wanted = CGRect(x: x - half, y: y - half, width: n, height: n)
        let part = wanted.intersection(image) // plus petit au bord de l'écran
        loupeImage.contents = shot.image.cropping(to: part)
        loupeImage.frame = CGRect(x: (part.minX - wanted.minX) * z, y: (wanted.maxY - part.maxY) * z,
                                  width: part.width * z, height: part.height * z)
        // En bas à droite du pointeur, de l'autre côté quand la place manque.
        let gap = reticle.reach + 10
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
        dragged(to: convert(e.locationInWindow, from: nil))
    }

    private func dragged(to point: CGPoint) {
        guard let s = dragStart else { return }
        var p = point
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

    /// Un point par appui, dix avec Maj. Marche aussi pendant qu'on trace la zone.
    private func nudge(_ dx: CGFloat, _ dy: CGFloat, _ e: NSEvent) {
        guard let from = pointer else { return }
        let k: CGFloat = e.modifierFlags.contains(.shift) ? 10 : 1
        let p = CGPoint(x: max(0, min(bounds.width - 1, from.x + dx * k)), y: max(1, min(bounds.height, from.y + dy * k)))
        warp(CGPoint(x: shot.bounds.minX + p.x, y: shot.bounds.minY + bounds.height - p.y))
        if dragStart == nil { pointerMoved(to: p) } else { dragged(to: p) }
    }

    override func rightMouseDown(with e: NSEvent) { finish(nil) }

    override func keyDown(with e: NSEvent) {
        switch e.keyCode {
        case 53: finish(nil)
        case 49: pickScreen()
        case 123: nudge(-1, 0, e)
        case 124: nudge(1, 0, e)
        case 125: nudge(0, -1, e)
        case 126: nudge(0, 1, e)
        case _ where e.charactersIgnoringModifiers?.lowercased() == "m":
            reticle = reticle.next
            changeReticle(reticle)
        default: break
        }
    }
}
