import AppKit
import OneShootCore
import Testing
@testable import OneShoot

/// Vrais événements de souris et de clavier, envoyés à une vue dans une fenêtre jamais affichée.
@MainActor
private struct Driver {
    let window: NSWindow
    let view: NSView

    init(_ view: NSView, size: CGSize) {
        window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        view.frame = CGRect(origin: .zero, size: size)
        window.contentView?.addSubview(view)
        self.view = view
    }

    private func event(_ type: NSEvent.EventType, _ p: CGPoint, clicks: Int, _ flags: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: view.convert(p, to: nil), modifierFlags: flags, timestamp: 0,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
    }
    func drag(_ a: CGPoint, _ b: CGPoint, flags: NSEvent.ModifierFlags = []) {
        view.mouseDown(with: event(.leftMouseDown, a, clicks: 1, flags))
        view.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), clicks: 1, flags))
        view.mouseDragged(with: event(.leftMouseDragged, b, clicks: 1, flags))
        view.mouseUp(with: event(.leftMouseUp, b, clicks: 1, flags))
    }
    /// Garde le bouton enfoncé.
    func press(_ a: CGPoint, dragTo b: CGPoint) {
        view.mouseDown(with: event(.leftMouseDown, a, clicks: 1, []))
        view.mouseDragged(with: event(.leftMouseDragged, b, clicks: 1, []))
    }
    func click(_ p: CGPoint, clicks: Int = 1) {
        view.mouseDown(with: event(.leftMouseDown, p, clicks: clicks, []))
        view.mouseUp(with: event(.leftMouseUp, p, clicks: clicks, []))
    }
    func key(_ code: UInt16) {
        view.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                            context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!)
    }
}

private func blank(_ w: Int, _ h: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(.white)
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    return ctx.makeImage()!
}

/// Éditeur ouvert sur une capture Retina de 400 × 300 points, dans une bibliothèque temporaire.
@MainActor
private final class Editor {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("oneshoot-\(UUID().uuidString)")
    let model: AppModel
    let canvas: CanvasView
    let driver: Driver

    init() throws {
        model = AppModel(store: try CaptureStore(root: root))
        model.undo.groupsByEvent = false // pas de boucle d'événements pendant les tests
        canvas = CanvasView(model: model)
        driver = Driver(canvas, size: CGSize(width: 400, height: 300))
        model.endTextEditing = { [weak canvas] in canvas?.endTextEditing() }
        model.add(image: blank(800, 600), scale: 2, title: "Essai")
        canvas.refresh()
    }
    deinit { try? FileManager.default.removeItem(at: root) }

    /// Une action de l'utilisateur, donc une étape d'annulation.
    func step(_ body: () -> Void) {
        model.undo.beginUndoGrouping()
        body()
        model.undo.endUndoGrouping()
        canvas.refresh()
    }
}

@MainActor
@Suite(.serialized)
struct GestureTests {
    @Test func drawUndoRedoAndSave() throws {
        let e = try Editor()
        e.step { e.driver.drag(CGPoint(x: 50, y: 40), CGPoint(x: 150, y: 90)) }
        #expect(e.model.state.annotations.first?.frame == CGRect(x: 50, y: 40, width: 100, height: 50))
        #expect(e.model.selection != nil)
        e.model.undo.undo()
        #expect(e.model.state.annotations.isEmpty)
        #expect(e.model.selection == nil)
        e.model.undo.redo()
        #expect(e.model.state.annotations.count == 1)
        #expect(e.model.store.load().first?.state == e.model.state)
    }

    @Test func clickAloneDrawsNothing() throws {
        let e = try Editor()
        e.step { e.driver.click(CGPoint(x: 50, y: 40)) }
        #expect(e.model.state.annotations.isEmpty)
    }

    @Test func shiftDrawsASquare() throws {
        let e = try Editor()
        e.step { e.driver.drag(CGPoint(x: 50, y: 40), CGPoint(x: 150, y: 90), flags: .shift) }
        #expect(e.model.state.annotations.first?.frame.size == CGSize(width: 100, height: 100))
    }

    @Test func moveResizeAndDelete() throws {
        let e = try Editor()
        e.step { e.driver.drag(CGPoint(x: 50, y: 40), CGPoint(x: 150, y: 90)) }
        e.model.pick(.select)
        e.step { e.driver.drag(CGPoint(x: 80, y: 41), CGPoint(x: 90, y: 61)) }
        #expect(e.model.state.annotations.first?.frame == CGRect(x: 60, y: 60, width: 100, height: 50))
        e.step { e.driver.drag(CGPoint(x: 160, y: 110), CGPoint(x: 200, y: 150)) }
        #expect(e.model.state.annotations.first?.frame == CGRect(x: 60, y: 60, width: 140, height: 90))
        e.step { e.driver.key(51) }
        #expect(e.model.state.annotations.isEmpty)
    }

    @Test func typeEditAndClearText() throws {
        let e = try Editor()
        e.model.pick(.text)
        e.driver.click(CGPoint(x: 60, y: 60))
        let field = try #require(e.canvas.subviews.compactMap { $0 as? NSTextView }.first)
        field.insertText("Été à Abidjan", replacementRange: NSRange(location: NSNotFound, length: 0))
        e.step { e.driver.click(CGPoint(x: 300, y: 250)) }
        #expect(e.model.state.annotations.map(\.text) == ["Été à Abidjan"])
        #expect(e.canvas.subviews.isEmpty)

        e.model.pick(.select)
        e.driver.click(CGPoint(x: 70, y: 70), clicks: 2)
        let again = try #require(e.canvas.subviews.compactMap { $0 as? NSTextView }.first)
        #expect(again.string == "Été à Abidjan")
        again.string = "  "
        e.step { e.model.endTextEditing() }
        #expect(e.model.state.annotations.isEmpty)
    }

    @Test func cropThenDrawStaysInImageCoordinates() throws {
        let e = try Editor()
        e.model.pick(.crop)
        e.canvas.refresh()
        e.driver.drag(CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 200))
        #expect(e.model.pendingCrop == CGRect(x: 100, y: 100, width: 200, height: 100))
        e.step { e.driver.key(36) }
        #expect(e.model.state.crop == CGRect(x: 100, y: 100, width: 200, height: 100))
        #expect(e.canvas.frame.size == CGSize(width: 200, height: 100))
        e.model.pick(.shape)
        e.step { e.driver.drag(CGPoint(x: 10, y: 10), CGPoint(x: 60, y: 40)) }
        #expect(e.model.state.annotations.first?.frame == CGRect(x: 110, y: 110, width: 50, height: 30))
    }

    private func field(_ e: Editor) throws -> NSTextView {
        try #require(e.canvas.subviews.compactMap { $0 as? NSTextView }.first)
    }

    @Test func calloutPointsWhereTheDragStarted() throws {
        let e = try Editor()
        e.model.pick(.callout)
        let tip = CGPoint(x: 60, y: 220)
        e.driver.drag(tip, CGPoint(x: 200, y: 100))
        try field(e).insertText("Ici", replacementRange: NSRange(location: NSNotFound, length: 0))
        e.step { e.driver.click(CGPoint(x: 380, y: 280)) }
        var a = try #require(e.model.state.annotations.first)
        #expect(a.kind == .callout && a.text == "Ici" && a.end == tip && a.start == CGPoint(x: 200, y: 100))

        // Déplacer la bulle laisse la pointe en place ; tirer la pointe laisse la bulle en place.
        e.step { e.driver.drag(a.start, CGPoint(x: 220, y: 120)) }
        a = try #require(e.model.state.annotations.first)
        #expect(a.end == tip && a.start == CGPoint(x: 220, y: 120))
        e.step { e.driver.drag(tip, CGPoint(x: 90, y: 260)) }
        a = try #require(e.model.state.annotations.first)
        #expect(a.end == CGPoint(x: 90, y: 260) && a.start == CGPoint(x: 220, y: 120))
        #expect(e.model.state.annotations.count == 1)

        e.driver.click(a.start, clicks: 2)
        #expect(try field(e).string == "Ici")
        try field(e).string = ""
        e.step { e.model.endTextEditing() }
        #expect(e.model.state.annotations.isEmpty)
        e.model.undo.undo()
        #expect(e.model.state.annotations.first?.text == "Ici")
    }

    @Test func calloutFromASimpleClick() throws {
        let e = try Editor()
        e.model.pick(.callout)
        // Près du coin haut droit : la bulle doit rester dans l'image sans cacher le point montré.
        e.driver.click(CGPoint(x: 390, y: 10))
        try field(e).insertText("Un texte assez long", replacementRange: NSRange(location: NSNotFound, length: 0))
        e.step { e.model.endTextEditing() }
        let a = try #require(e.model.state.annotations.first)
        #expect(e.model.fullRect.contains(a.frame))
        #expect(!a.frame.contains(a.end))
        // Sans texte, rien n'est créé.
        e.driver.click(CGPoint(x: 100, y: 250))
        e.step { e.model.endTextEditing() }
        #expect(e.model.state.annotations.count == 1)
    }

    @Test func numbersCountUpAndCanBeMoved() throws {
        let e = try Editor()
        e.model.pick(.number)
        for x in [50, 120, 190] { e.step { e.driver.click(CGPoint(x: x, y: 60)) } }
        #expect(e.model.state.annotations.map(\.text) == ["1", "2", "3"])
        // Un geste sur une pastille la déplace au lieu d'en ajouter une.
        e.step { e.driver.drag(CGPoint(x: 120, y: 60), CGPoint(x: 120, y: 160)) }
        #expect(e.model.state.annotations.count == 3)
        #expect(e.model.state.annotations[1].start == CGPoint(x: 120, y: 160))
        e.step { e.model.setNumber(7) }
        e.step { e.driver.click(CGPoint(x: 300, y: 200)) }
        #expect(e.model.state.annotations.map(\.text) == ["1", "7", "3", "8"])
        e.model.undo.undo()
        #expect(e.model.state.annotations.count == 3)
    }

    @Test func shapesKeepTheirFillAndCanChangeKind() throws {
        let e = try Editor()
        e.model.setShape(.triangle)
        var s = e.model.style; s.filled = true; e.model.setStyle(s)
        e.step { e.driver.drag(CGPoint(x: 50, y: 40), CGPoint(x: 150, y: 90)) }
        #expect(e.model.state.annotations.first?.kind == .triangle)
        #expect(e.model.state.annotations.first?.filled == true)
        e.step { e.model.setShape(.ellipse) }
        #expect(e.model.state.annotations.first?.kind == .ellipse)
        e.model.undo.undo()
        #expect(e.model.state.annotations.first?.kind == .triangle)
    }

    @Test func sliderMakesOneUndoStep() throws {
        let e = try Editor()
        e.step { e.driver.drag(CGPoint(x: 50, y: 40), CGPoint(x: 150, y: 90)) }
        e.step {
            for w in 5...9 { var s = e.model.style; s.lineWidth = CGFloat(w); e.model.setStyle(s, final: false) }
            e.model.commit("Modifier le style")
        }
        #expect(e.model.state.annotations.first?.lineWidth == 9)
        e.model.undo.undo()
        #expect(e.model.state.annotations.first?.lineWidth == 4)
    }
}

@MainActor
@Suite(.serialized)
struct SelectionTests {
    private func overlay(_ screen: NSScreen, _ windows: [WindowInfo], _ done: @escaping (Selection?) -> Void) -> Driver {
        let size = screen.frame.size
        // L'écran est placé à (1000, 200) dans l'espace global, comme un second moniteur.
        let shot = ScreenShot(screen: screen, image: blank(20, 20), scale: 2, bounds: CGRect(origin: CGPoint(x: 1000, y: 200), size: size))
        return Driver(OverlayView(shot: shot, windows: windows, pickScreen: {}, finish: done), size: size)
    }

    @Test func dragGivesARegionFromTheTopLeft() throws {
        let screen = try #require(NSScreen.screens.first)
        var got: CGRect?
        let d = overlay(screen, []) { if case .region(_, let r) = $0 { got = r } }
        let h = screen.frame.height
        d.drag(CGPoint(x: 100, y: h - 50), CGPoint(x: 300, y: h - 150))
        #expect(got == CGRect(x: 100, y: 50, width: 200, height: 100))
    }

    @Test func clickPicksTheFrontWindowUnderThePointer() throws {
        let screen = try #require(NSScreen.screens.first)
        let front = WindowInfo(id: 1, app: "Devant", title: "", frame: CGRect(x: 1100, y: 300, width: 200, height: 200))
        let back = WindowInfo(id: 2, app: "Derrière", title: "", frame: CGRect(x: 1050, y: 250, width: 500, height: 400))
        var got: [CGWindowID] = []
        let h = screen.frame.height
        for p in [CGPoint(x: 150, y: h - 150), CGPoint(x: 400, y: h - 300)] {
            let d = overlay(screen, [front, back]) { if case .window(_, let w) = $0 { got.append(w.id) } }
            (d.view as! OverlayView).pointerMoved(to: p)
            d.click(p)
        }
        #expect(got == [1, 2])
    }

    @Test func escapeCancels() throws {
        let screen = try #require(NSScreen.screens.first)
        var cancelled = false
        let d = overlay(screen, []) { if $0 == nil { cancelled = true } }
        d.key(53)
        #expect(cancelled)
    }

    /// Image de la taille de l'écran : damier d'un pixel, un seul pixel bleu.
    private func checker(_ w: Int, _ h: Int, blue: (Int, Int)) -> CGImage {
        var px = [UInt32](repeating: 0xFFFF_FFFF, count: w * h)
        for y in 0..<h { for x in 0..<w where (x + y) % 2 == 0 { px[y * w + x] = 0xFF00_0000 } }
        px[blue.1 * w + blue.0] = 0xFFFF_0000 // ABGR
        return px.withUnsafeMutableBytes { b in
            CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
        }
    }

    @Test func loupeCentersThePixelUnderThePointer() throws {
        let screen = try #require(NSScreen.screens.first)
        let size = screen.frame.size, w = Int(size.width), h = Int(size.height)
        // Au milieu, puis dans deux coins, où une partie de la loupe sort de l'image.
        for target in [(w / 2, h / 3), (0, 0), (w - 1, h - 1)] {
            let shot = ScreenShot(screen: screen, image: checker(w, h, blue: target), scale: 1, bounds: CGRect(origin: .zero, size: size))
            let view = OverlayView(shot: shot, windows: [], pickScreen: {}, finish: { _ in })
            view.pointerMoved(to: CGPoint(x: CGFloat(target.0) + 0.5, y: size.height - CGFloat(target.1) - 0.5))
            let loupe = try #require(view.layer?.sublayers?.last)
            #expect(!loupe.isHidden)
            #expect(view.bounds.contains(loupe.frame))
            let picture = try #require(loupe.sublayers?.first)
            let image = picture.contents as! CGImage
            let zoom = OverlayView.loupeZoom, middle = loupe.bounds.midX
            // Case de la loupe au centre, ramenée en pixel de l'extrait.
            let px = Int((middle - picture.frame.minX) / zoom), py = Int((picture.frame.maxY - middle) / zoom)
            let one = try #require(image.cropping(to: CGRect(x: px, y: py, width: 1, height: 1)))
            var c = [UInt8](repeating: 0, count: 4)
            CGContext(data: &c, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            #expect(c[2] > 200 && c[0] < 50, "\(target)")
        }
    }

    @Test func lastRegionIsRememberedPerScreen() throws {
        let name = "oneshoot-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(LastRegion.load(defaults) == nil)
        let screen = try #require(NSScreen.screens.first)
        let shot = ScreenShot(screen: screen, image: blank(20, 20), scale: 2, bounds: screen.frame)
        let rect = CGRect(x: 10, y: 20, width: 300, height: 200)
        LastRegion(display: shot.display, rect: rect).save(defaults)
        var got: CGRect?
        if case .region(_, let r) = LastRegion.load(defaults)?.selection(in: [shot]) { got = r }
        #expect(got == rect)
        // Écran débranché, ou zone hors de l'écran : rien à reprendre.
        #expect(LastRegion(display: shot.display &+ 999, rect: rect).selection(in: [shot]) == nil)
        #expect(LastRegion(display: shot.display, rect: rect.offsetBy(dx: 50_000, dy: 0)).selection(in: [shot]) == nil)
    }

    @Test func clickCancelsTheCountdown() async throws {
        var cancelled = false
        let view = CountdownView(frame: CGRect(x: 0, y: 0, width: 290, height: 40)) { cancelled = true }
        let d = Driver(view, size: view.frame.size)
        view.show(5)
        let label = try #require(view.subviews.first as? NSTextField)
        #expect(label.stringValue.hasPrefix("Capture dans 5 s"))
        #expect(label.intrinsicContentSize.width <= label.frame.width) // le texte n'est pas coupé
        d.click(CGPoint(x: 100, y: 20))
        #expect(cancelled)
    }

    /// Aperçu à regarder : ONESHOOT_APERCU=image.png:sortie.png
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ONESHOOT_APERCU"] != nil)) func writeOverlayPreview() async throws {
        let began = Date()
        #expect(await Countdown().run(seconds: 1))
        #expect(abs(Date().timeIntervalSince(began) - 1) < 0.3)
        let paths = try #require(ProcessInfo.processInfo.environment["ONESHOOT_APERCU"]).split(separator: ":").map(String.init)
        let screen = try #require(NSScreen.screens.first)
        let size = screen.frame.size
        let picture = try #require(NSImage(contentsOfFile: paths[0])?.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(picture, in: CGRect(origin: .zero, size: size))
        let shot = ScreenShot(screen: screen, image: ctx.makeImage()!, scale: 1, bounds: CGRect(origin: .zero, size: size))
        let d = Driver(OverlayView(shot: shot, windows: [], pickScreen: {}, finish: { _ in }), size: size)
        d.press(CGPoint(x: size.width * 0.3, y: size.height * 0.75), dragTo: CGPoint(x: size.width * 0.484, y: size.height * 0.459))
        d.view.layer!.render(in: ctx)
        try #require(Renderer.pngData(ctx.makeImage()!, scale: 1)).write(to: URL(fileURLWithPath: paths[1]))
    }
}
