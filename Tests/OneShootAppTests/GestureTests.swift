import AppKit
import CoreImage
import Carbon.HIToolbox
import OneShootCore
import SwiftUI
import Testing
@testable import OneShoot

/// Vrais événements de souris et de clavier, envoyés à une vue dans une fenêtre jamais affichée.
/// Presse-papiers à part : les essais ne touchent pas à celui de l'utilisateur.
@MainActor private let testBoard = NSPasteboard(name: NSPasteboard.Name("oneshoot-essais-\(ProcessInfo.processInfo.processIdentifier)"))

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
        model = AppModel(store: try CaptureStore(root: root), pasteboard: testBoard)
        model.undo.groupsByEvent = false // pas de boucle d'événements pendant les tests
        canvas = CanvasView(model: model)
        driver = Driver(canvas, size: CGSize(width: 400, height: 300))
        model.endTextEditing = { [weak canvas] in canvas?.endTextEditing() }
        model.restyleWriting = { [weak canvas] in canvas?.restyleWriting($0) }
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
        let o = e.model.workspace.origin // la vue montre aussi la place autour de l'image
        #expect(o.x < 0 && o.y < 0)
        e.driver.drag(CGPoint(x: 100 - o.x, y: 100 - o.y), CGPoint(x: 300 - o.x, y: 200 - o.y))
        #expect(e.model.pendingCrop == CGRect(x: 100, y: 100, width: 200, height: 100))
        e.step { e.driver.key(36) }
        #expect(e.model.state.crop == CGRect(x: 100, y: 100, width: 200, height: 100))
        #expect(e.canvas.frame.size == CGSize(width: 200, height: 100))
        e.model.pick(.shape)
        e.step { e.driver.drag(CGPoint(x: 10, y: 10), CGPoint(x: 60, y: 40)) }
        #expect(e.model.state.annotations.first?.frame == CGRect(x: 110, y: 110, width: 50, height: 30))
    }

    @Test func sheetGrowsAroundTheImage() throws {
        let e = try Editor()
        e.model.pick(.crop)
        e.canvas.refresh()
        let o = e.model.workspace.origin
        // Tirer le bord droit vers l'extérieur ajoute de la place sans toucher à l'image.
        e.driver.drag(CGPoint(x: 400 - o.x, y: 150 - o.y), CGPoint(x: 430 - o.x, y: 150 - o.y))
        #expect(e.model.pendingCrop == CGRect(x: 0, y: 0, width: 430, height: 300))
        e.model.extend(.bottom)
        e.model.setPaper(.yellow)
        e.step { e.model.pick(.shape) } // changer d'outil garde la feuille
        let sheet = CGRect(x: 0, y: 0, width: 430, height: 375)
        #expect(e.model.state.crop == sheet && e.canvas.frame.size == sheet.size)
        // On annote dans la marge, et l'image copiée la contient.
        e.step { e.driver.drag(CGPoint(x: 405, y: 310), CGPoint(x: 425, y: 360)) }
        #expect(e.model.state.annotations.first?.frame == CGRect(x: 405, y: 310, width: 20, height: 50))
        let out = try #require(Renderer.render(image: blank(800, 600), scale: 2, state: e.model.state))
        #expect(out.width == 860 && out.height == 750)
        #expect(e.model.store.load().first?.state == e.model.state)
        e.model.undo.undo(); e.model.undo.undo()
        #expect(e.model.state == EditState())

        e.model.pick(.crop)
        e.model.extend(.all); e.model.setPaper(.blue)
        e.step { e.model.cancelCrop() }
        #expect(e.model.state == EditState() && e.model.tool == .select)
        // Même en insistant, la feuille garde une taille raisonnable.
        e.model.pick(.crop)
        for _ in 0..<40 { e.model.extend(.right) }
        #expect(e.model.pendingCrop!.width <= 801)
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

    @Test func newAnnotationsTakeTheChosenStyle() throws {
        let e = try Editor()
        e.model.pick(.callout)
        var s = e.model.style; s.callout = .thought; e.model.setStyle(s)
        e.driver.drag(CGPoint(x: 60, y: 220), CGPoint(x: 200, y: 100))
        try field(e).insertText("Une remarque assez longue pour passer à la ligne", replacementRange: NSRange(location: NSNotFound, length: 0))
        e.step { e.model.endTextEditing() }
        let a = try #require(e.model.state.annotations.first)
        #expect(a.callout == .thought)
        // Tirer le bord droit change la largeur, sans bouger la pointe ni le bord gauche.
        e.step { e.driver.drag(CGPoint(x: a.frame.maxX, y: a.frame.midY), CGPoint(x: a.frame.maxX - 60, y: a.frame.midY)) }
        let b = try #require(e.model.state.annotations.first)
        #expect(abs(b.frame.width - (a.frame.width - 60)) < 0.01 && abs(b.frame.minX - a.frame.minX) < 0.01 && b.end == a.end)

        e.model.pick(.pixelate)
        s = e.model.style; s.blur = .soft; s.outside = true; e.model.setStyle(s)
        e.step { e.driver.drag(CGPoint(x: 10, y: 10), CGPoint(x: 90, y: 60)) }
        let blur = try #require(e.model.state.annotations.last)
        #expect(blur.blur == .soft && blur.outside && e.model.store.load().first?.state == e.model.state)
    }

    private func press(_ key: Int, _ mods: NSEvent.ModifierFlags) -> Shortcut { Shortcut(key, mods) }
    private func freshDefaults() throws -> (UserDefaults, () -> Void) {
        let name = "oneshoot-\(UUID().uuidString)"
        let d = try #require(UserDefaults(suiteName: name))
        return (d, { d.removePersistentDomain(forName: name) })
    }

    @Test func editedNumberSetsTheNextOnes() throws {
        let e = try Editor()
        e.model.pick(.number)
        let p = CGPoint(x: 50, y: 60)
        e.step { e.driver.click(p) }
        func retype(_ s: String) throws {
            e.driver.click(p, clicks: 2)
            let tv = try field(e)
            #expect(e.model.state.annotations.count >= 1 && tv.delegate?.textView?(tv, shouldChangeTextIn: NSRange(location: 0, length: 1), replacementString: "a") == false)
            tv.selectAll(nil)
            tv.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0))
            e.step { e.model.endTextEditing() }
        }
        try retype("3")
        for x in [120, 190] { e.step { e.driver.click(CGPoint(x: x, y: 60)) } }
        #expect(e.model.state.annotations.map(\.text) == ["3", "4", "5"])
        // Repartir d'un numéro plus petit marche aussi, et un numéro vide ne change rien.
        try retype("1")
        e.step { e.driver.click(CGPoint(x: 260, y: 60)) }
        #expect(e.model.state.annotations.map(\.text) == ["1", "4", "5", "2"])
        try retype("")
        #expect(e.model.state.annotations.first?.text == "1" && e.model.nextNumber == 3)
        e.model.undo.undo()
        #expect(e.model.state.annotations.count >= 3)
        #expect(e.model.store.load().first?.state == e.model.state)
    }

    @Test func toolsAnswerToCommandDigits() throws {
        let e = try Editor()
        let keys = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
        for (i, key) in keys.enumerated() {
            let c = try #require(Command.allCases.first { $0.standard == press(key, .command) })
            #expect(c == .tool(Tool.allCases[i]) && c.standard?.label == "⌘\(i + 1)")
            #expect(e.model.perform(c) && e.model.tool == Tool.allCases[i])
        }
        // Deux actions n'ont jamais le même raccourci d'origine.
        #expect(Set(Command.allCases.map(\.standard)).count == Command.allCases.count)
        // Changer d'outil termine la saisie sans perdre le texte.
        e.model.pick(.text)
        e.driver.click(CGPoint(x: 60, y: 60))
        try field(e).insertText("Gardé", replacementRange: NSRange(location: NSNotFound, length: 0))
        e.step { _ = e.model.perform(.tool(.arrow)) }
        #expect(e.model.state.annotations.first?.text == "Gardé" && e.model.tool == .arrow)
        e.model.tab = .library
        #expect(!e.model.perform(.tool(.text)) && e.model.tool == .arrow)
    }

    @Test func shortcutsCanBeChanged() throws {
        let (d, clean) = try freshDefaults(); defer { clean() }
        let k = Shortcuts(defaults: d)
        k.record(.tool(.arrow))
        k.receive(press(kVK_ANSI_3, []))              // sans modificateur
        #expect(k.recording != nil && k.message != nil)
        k.receive(press(kVK_ANSI_C, .command))        // réservé
        #expect(k.recording != nil && k.label(.tool(.arrow)) == "⌘3")
        k.receive(press(kVK_ANSI_4, .command))        // déjà pris par l'outil Texte
        #expect(k.message?.contains("Texte") == true)
        k.receive(press(kVK_ANSI_3, [.option, .numericPad]))
        #expect(k.recording == nil && k.message == nil && k.label(.tool(.arrow)) == "⌥3")
        k.record(.duplicate); k.receive(press(kVK_Delete, []))
        k.record(.export); k.receive(press(kVK_Escape, []))
        let again = Shortcuts(defaults: d)
        #expect(again.label(.tool(.arrow)) == "⌥3" && again.label(.duplicate) == nil && again.label(.export) == "⌘E")
        #expect(again.command(for: press(kVK_ANSI_3, .option)) == .tool(.arrow) && again.command(for: press(kVK_ANSI_3, .command)) == nil)
        again.reset()
        #expect(Shortcuts(defaults: d).isStandard)
    }

    @Test func refusedCaptureShortcutKeepsTheOldOne() throws {
        let (d, clean) = try freshDefaults(); defer { clean() }
        let k = Shortcuts(defaults: d)
        let taken = press(kVK_F13, [.control, .option])
        var declared: [Command: Shortcut] = [:]
        k.declare = { declared = $0; return Set($0.filter { $0.value == taken }.keys) }
        k.record(.captureScreen)
        #expect(declared.isEmpty) // aucune capture ne part pendant le réglage
        k.receive(taken)
        #expect(k.label(.captureScreen) == "⌃⇧3" && k.message != nil)
        k.stopRecording()
        #expect(declared.count == Command.captures.filter { $0.standard != nil }.count)
        k.record(.captureScreen); k.receive(press(kVK_F14, [.control, .option]))
        #expect(declared[.captureScreen]?.label == "⌃⌥F14")
    }

    @Test func spaceMovesTheViewInsteadOfDrawing() throws {
        let e = try Editor()
        let canvas = CanvasView(model: e.model)
        let scroll = CanvasScrollView(canvas: canvas)
        let d = Driver(scroll, size: CGSize(width: 300, height: 200))
        canvas.refresh(); scroll.documentChanged(); scroll.layoutSubtreeIfNeeded()
        scroll.zoom(.actual)
        let start = scroll.contentView.bounds.origin
        func send(_ t: NSEvent.EventType, _ p: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: 0, windowNumber: d.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        func key(_ t: NSEvent.EventType) -> NSEvent {
            NSEvent.keyEvent(with: t, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: d.window.windowNumber, context: nil,
                             characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)!
        }
        canvas.keyDown(with: key(.keyDown))
        canvas.mouseDown(with: send(.leftMouseDown, CGPoint(x: 150, y: 100)))
        canvas.mouseDragged(with: send(.leftMouseDragged, CGPoint(x: 170, y: 90)))
        canvas.mouseUp(with: send(.leftMouseUp, CGPoint(x: 170, y: 90)))
        canvas.keyUp(with: key(.keyUp))
        let end = scroll.contentView.bounds.origin
        #expect(abs(end.x - start.x + 20) < 0.5 && abs(end.y - start.y + 10) < 0.5, "\(start) → \(end), zoom \(scroll.magnification)")
        #expect(e.model.state.annotations.isEmpty)
        scroll.pan(dx: 5000, dy: 5000)
        #expect(scroll.contentView.bounds.origin.x > -1 && scroll.contentView.bounds.origin.y > -1) // jamais au-delà du bord
        // Espace relâché : on dessine de nouveau.
        canvas.mouseDown(with: send(.leftMouseDown, CGPoint(x: 100, y: 100)))
        canvas.mouseDragged(with: send(.leftMouseDragged, CGPoint(x: 150, y: 60)))
        e.step { canvas.mouseUp(with: send(.leftMouseUp, CGPoint(x: 150, y: 60))) }
        #expect(e.model.state.annotations.count == 1)
    }

    @Test func pinStartsAtAReasonableSize() {
        #expect(Pin.startSize(CGSize(width: 300, height: 200), in: CGSize(width: 1600, height: 1000)) == CGSize(width: 300, height: 200))
        #expect(Pin.startSize(CGSize(width: 1600, height: 1000), in: CGSize(width: 1600, height: 1000)) == CGSize(width: 800, height: 500))
        let p = Pin(blank(400, 200), scale: 2, title: "Essai") {}
        p.resize(by: 2)
        #expect(p.frame.size == CGSize(width: 400, height: 200) && p.level == .floating && !p.hidesOnDeactivate)
        p.resize(by: 0.001)
        #expect(p.frame.width == 60)
    }

    @Test func searchFindsWordsInImages() async throws {
        let e = try Editor()
        let text = Annotation(kind: .text, start: CGPoint(x: 20, y: 20), end: .zero, color: .white, text: "Devis Kouassi 06 12 34 56 78", fontSize: 24)
        let img = try #require(Renderer.render(image: blank(1000, 300), scale: 2, state: EditState(annotations: [text])))
        e.model.add(image: img, scale: 2, title: "Zone")
        await e.model.finishReading()
        #expect(e.model.captures.filter { e.model.matches($0, "kouassi") }.count == 1)
        #expect(e.model.captures.filter { e.model.matches($0, "essai") }.map(\.title) == ["Essai"])
        let id = try #require(e.model.current)
        #expect(e.model.store.reading(id)?.sensitive.count == 1) // gardé à côté de l'image

        e.step { e.model.addBlurs(e.model.store.reading(id)!.sensitive) }
        #expect(e.model.state.annotations.map(\.kind) == [.pixelate] && e.model.notice != nil)
        e.model.addBlurs(e.model.store.reading(id)!.sensitive)
        #expect(e.model.state.annotations.count == 1) // pas deux fois au même endroit
        e.model.undo.undo()
        #expect(e.model.state.annotations.isEmpty)

        e.model.toggleFavorite(id)
        #expect(e.model.store.load().filter(\.isFavorite).map(\.id) == [id])
        e.model.toggleFavorite(id)
        #expect(e.model.store.load().allSatisfy { !$0.isFavorite })
    }

    @Test func backdropKeepsDrawingAccurate() throws {
        let e = try Editor()
        e.step { e.model.setBackdrop(Backdrop(tint: .navy, margin: 40)) }
        #expect(e.canvas.frame.size == CGSize(width: 480, height: 380))
        // Le canevas commence dans la marge : le tracé doit tomber au même endroit de l'image.
        e.step { e.driver.drag(CGPoint(x: 90, y: 80), CGPoint(x: 190, y: 160)) }
        #expect(e.model.state.annotations.first?.frame == CGRect(x: 50, y: 40, width: 100, height: 80))
        e.model.pick(.crop); e.canvas.refresh()
        #expect(e.canvas.visible == e.model.workspace)
        e.model.cancelCrop(); e.canvas.refresh()
        #expect(e.model.state.backdrop?.margin == 40)
        e.model.undo.undo(); e.model.undo.undo(); e.canvas.refresh()
        #expect(e.model.state.backdrop == nil && e.canvas.frame.size == CGSize(width: 400, height: 300))
    }

    @Test func spotlightModeTurnsAround() throws {
        let e = try Editor()
        e.model.pick(.pixelate)
        e.model.setBlur(.shade)
        #expect(e.model.style.outside)
        // Une ombre ne protège rien : le floutage des données prend alors le cache.
        e.step { e.model.addBlurs([CGRect(x: 10, y: 10, width: 50, height: 20)]) }
        #expect(e.model.state.annotations.first?.blur == .solid && e.model.state.annotations.first?.outside == false)
        e.model.setBlur(.soft)
        #expect(!e.model.style.outside)
    }

    @Test func severalCapturesMakeAMontageAndAGuide() throws {
        let e = try Editor()
        e.model.add(image: blank(600, 600), scale: 2, title: "Deux")
        let ids = Set(e.model.captures.map(\.id)), order = e.model.inOrder(ids)
        #expect(order.compactMap { id in e.model.captures.first { $0.id == id }?.title } == ["Essai", "Deux"])
        e.model.setNote(order[0], "  Ouvrez la page.  ")
        #expect(e.model.store.load().first { $0.id == order[0] }?.note == "Ouvrez la page.")
        #expect(e.model.captures.filter { e.model.matches($0, "ouvrez") }.count == 1)
        let pdf = try #require(e.model.guide(title: "", steps: order.map { ($0, "Étape") }))
        #expect(pdf.starts(with: Data("%PDF".utf8)))
        #expect(e.model.guide(title: "", steps: [(UUID(), "")]) == nil)

        e.model.compare(ids)
        #expect(e.model.captures.count == 3 && e.model.record?.title == "Avant / après")
        #expect(e.model.state.annotations.map(\.text) == ["Avant", "Après"])
        e.model.compare([order[0]]) // il en faut deux
        #expect(e.model.captures.count == 3)
    }

    @Test func reticleStaysVisibleAndIsRemembered() throws {
        for style in Reticle.Style.allCases {
            for size in Reticle.Size.allCases {
                let r = Reticle(style: style, size: size), c = r.cursor
                #expect(c.hotSpot == NSPoint(x: c.image.size.width / 2, y: c.image.size.height / 2))
                #expect(c.image.size.width >= 52) // la croix du système fait environ 20 points
                let box = r.path(at: .zero).boundingBox
                #expect(abs(box.midX) < 0.01 && abs(box.midY) < 0.01 && box.width < size.side)
                // Aucun trait ne passe sur le point visé.
                #expect(!r.path(at: .zero).copy(strokingWithWidth: size.line + 4, lineCap: .round, lineJoin: .round, miterLimit: 1).contains(.zero))
            }
        }
        let (d, clean) = try freshDefaults(); defer { clean() }
        #expect(Reticle.saved(d) == Reticle())
        let e = try Editor(), m = AppModel(store: e.model.store, defaults: d, pasteboard: testBoard)
        m.reticle = Reticle(style: .corners, size: .huge, tint: .green, loupe: false)
        #expect(AppModel(store: e.model.store, defaults: d, pasteboard: testBoard).reticle == m.reticle)
    }

    @Test func vignetteLeavesAloneAndCanBeReplaced() async throws {
        let e = try Editor(), screen = try #require(NSScreen.screens.first), rec = try #require(e.model.record)
        let v = Vignette()
        v.delay = .milliseconds(60)
        v.show(rec, model: e.model, on: screen) {} // préparée, jamais affichée pendant les tests
        let first = try #require(v.panel)
        #expect(screen.visibleFrame.contains(first.frame) && !first.canBecomeMain && first.styleMask.contains(.nonactivatingPanel))
        v.show(rec, model: e.model, on: screen) {}
        #expect(v.panel != nil && v.panel !== first)
        try await Task.sleep(for: .milliseconds(400))
        #expect(v.panel == nil)
    }

    @Test func scrollBarTellsWhenTooFast() throws {
        var ended = 0, cancelled = 0
        let b = ScrollBar(finish: { ended += 1 }, cancel: { cancelled += 1 })
        b.show(.moved, height: 1200)
        #expect(b.count.stringValue.contains("1200"))
        b.show(.lost, height: 1200)
        #expect(b.label.stringValue.contains("Trop vite"))
        b.show(.still, height: 1200)
        #expect(b.label.stringValue.contains("Trop vite")) // le message reste tant qu'on n'a pas repris
        b.show(.moved, height: 1300)
        #expect(!b.label.stringValue.contains("Trop vite"))
        for case let x as NSButton in b.subviews { x.performClick(nil) }
        #expect(ended == 1 && cancelled == 1)
        // La barre se place hors de la zone quand il y a la place.
        let area = CGRect(x: 100, y: 200, width: 600, height: 400), p = Countdown.place(beside: area, in: CGRect(x: 0, y: 0, width: 1600, height: 1000), size: ScrollBar.size)
        #expect(!area.intersects(CGRect(origin: p, size: ScrollBar.size)))
    }

    @Test func cursorTellsWhatAClickWillDo() throws {
        let e = try Editor(), m = e.model, c = e.canvas
        m.pick(.callout)
        var a = Annotation(kind: .callout, start: CGPoint(x: 200, y: 120), end: CGPoint(x: 100, y: 250), text: "Bonjour")
        a.textWidth = 160; a.textHeight = 60
        m.state.annotations = [a]; m.selection = a.id
        let f = a.frame
        #expect(c.cursor(at: CGPoint(x: f.maxX, y: f.midY)) === EditCursor.leftRight)
        #expect(c.cursor(at: CGPoint(x: f.midX, y: f.minY)) === EditCursor.upDown)
        #expect(c.cursor(at: CGPoint(x: f.minX, y: f.minY)) === EditCursor.falling)
        #expect(c.cursor(at: CGPoint(x: f.maxX, y: f.minY)) === EditCursor.rising)
        #expect(c.cursor(at: a.end) === EditCursor.anywhere)
        #expect(c.cursor(at: CGPoint(x: f.midX, y: f.midY)) == .openHand)
        #expect(c.cursor(at: CGPoint(x: 380, y: 280)) == .crosshair) // seulement là où l'on dessine
        // Pendant l'écriture aussi.
        e.driver.click(CGPoint(x: f.midX, y: f.midY), clicks: 2)
        #expect(c.cursor(at: CGPoint(x: f.maxX, y: f.midY)) === EditCursor.leftRight)
        #expect(c.cursor(at: CGPoint(x: f.midX, y: f.midY)) == .iBeam)
        e.step { m.pick(.crop) }
        #expect(c.cursor(at: CGPoint(x: 400, y: 300)) === EditCursor.falling)
        e.step { m.cancelCrop() }
    }

    @Test func freshShapeMovesWithoutChangingTool() throws {
        let e = try Editor()
        e.step { e.driver.drag(CGPoint(x: 50, y: 50), CGPoint(x: 150, y: 120)) }
        #expect(e.canvas.cursor(at: CGPoint(x: 80, y: 51)) == .openHand)
        e.step { e.driver.drag(CGPoint(x: 80, y: 51), CGPoint(x: 100, y: 81)) }
        #expect(e.model.state.annotations.map(\.frame) == [CGRect(x: 70, y: 80, width: 100, height: 70)])
        // Au milieu d'une forme vide, on dessine toujours.
        e.step { e.driver.drag(CGPoint(x: 100, y: 100), CGPoint(x: 140, y: 130)) }
        #expect(e.model.state.annotations.count == 2)
    }

    @Test func quickStylesApplyInOneClick() throws {
        let e = try Editor(), m = e.model
        for kind in [AnnotationKind.rectangle, .arrow, .text] {
            let all = QuickStyle.all(for: kind)
            #expect(Set(all.map(\.id)).count == all.count)
            // Chaque style est reconnu une fois appliqué, et aucun autre avec lui.
            for q in all { #expect(all.filter { $0.matches(q.kind, q.applied(to: Style(rounded: true))) }.map(\.id) == [q.id]) }
        }
        var s = m.style; s.color = .blue; s.lineWidth = 7; e.step { m.setStyle(s) }
        e.step { e.driver.drag(CGPoint(x: 50, y: 50), CGPoint(x: 150, y: 120)) }
        let q = try #require(QuickStyle.shapes.first { $0.name == "Ellipse teintée" })
        e.step { m.apply(q) }
        let a = try #require(m.state.annotations.first)
        #expect(a.kind == .ellipse && a.tinted && !a.filled && a.color == .blue && a.lineWidth == 7)
        #expect(m.shape == .ellipse) // la prochaine forme suit
        m.undo.undo()
        #expect(m.state.annotations.first?.kind == .rectangle && m.state.annotations.first?.tinted == false)
        // Un style de texte n'a pas de sens sur une forme.
        e.step { m.apply(QuickStyle.texts[0]) }
        #expect(m.state.annotations.first?.kind == .rectangle)
    }

    @Test func oldSavedStylesSurvive() throws {
        let (d, clean) = try freshDefaults(); defer { clean() }
        let old = #"{"rectangle":[{"color":{"r":0.12,"g":0.48,"b":0.95},"lineWidth":6,"fontSize":20,"filled":true,"callout":"bubble","blur":"mosaic","area":"rectangle","outside":false,"strength":0.4}]}"#
        d.set(Data(old.utf8), forKey: "mesStyles")
        let e = try Editor(), m = AppModel(store: e.model.store, defaults: d, pasteboard: testBoard)
        let s = try #require(m.styles(for: .rectangle).first)
        #expect(s.color == .blue && s.lineWidth == 6 && s.filled && !s.dashed && s.arrow == .classic)
    }

    @Test func everyCaptureGoesToTheClipboard() throws {
        let (d, clean) = try freshDefaults(); defer { clean() }
        let e = try Editor(), m = AppModel(store: e.model.store, defaults: d, pasteboard: testBoard)
        func width() -> Int? { testBoard.data(forType: .png).flatMap { NSBitmapImageRep(data: $0)?.pixelsWide } }
        testBoard.clearContents()
        m.add(image: blank(640, 480), scale: 2, title: "Zone")
        #expect(width() == 640 && testBoard.data(forType: .tiff) != nil)
        m.autoCopy = false
        m.add(image: blank(320, 200), scale: 2, title: "Zone")
        #expect(width() == 640) // éteinte : le presse-papiers ne bouge pas
        // Un très grand écran ne doit pas faire attendre.
        let t = ContinuousClock.now
        m.autoCopy = true
        m.copy(m.captures.first { $0.title == "Zone" }?.id)
        m.add(image: blank(5120, 2880), scale: 2, title: "Zone")
        print("COPIE 5K:", ContinuousClock.now - t)
        #expect(width() == 5120)
    }

    @Test func oneShootCanBeCapturedButNotItsTools() {
        func window(_ id: Int, _ pid: pid_t, _ layer: Int = 0) -> [CFString: Any] {
            [kCGWindowLayer: layer, kCGWindowAlpha: 1.0, kCGWindowOwnerPID: pid, kCGWindowNumber: NSNumber(value: id), kCGWindowOwnerName: "App",
             kCGWindowName: "Titre", kCGWindowBounds: CGRect(x: 0, y: 0, width: 300, height: 200).dictionaryRepresentation]
        }
        let list = [window(1, getpid()), window(2, getpid()), window(3, 1), window(4, 1, 25)]
        func ids(_ mine: Bool) -> [CGWindowID] { ScreenCapture.windows(in: list, includingSelf: mine, helpers: [2]).map(\.id) }
        #expect(ids(false) == [3])
        #expect(ids(true) == [1, 3]) // la fenêtre de OneShoot, jamais son voile ni son décompte
        #expect(Countdown.panel(CGRect(x: 0, y: 0, width: 10, height: 10)).identifier == ScreenCapture.helper)
    }

    /// Vraie prise d'écran, à la demande : ONESHOOT_REEL=1. Rien n'est enregistré.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ONESHOOT_REEL"] != nil && CGPreflightScreenCaptureAccess()))
    func realScreenShowsOneShootOnlyWhenAsked() async throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main), f = screen.visibleFrame
        func show(_ color: NSColor, _ x: CGFloat, tool: Bool) -> NSPanel {
            let p = Countdown.panel(CGRect(x: f.maxX - x, y: f.minY + 20, width: 40, height: 40))
            p.backgroundColor = color
            if !tool { p.identifier = nil }
            p.orderFrontRegardless()
            return p
        }
        let panels = [show(.magenta, 60, tool: false), show(.green, 120, tool: true)]
        defer { panels.forEach { $0.orderOut(nil) } }
        try await Task.sleep(for: .milliseconds(400))
        func seen(_ mine: Bool) async throws -> [Bool] {
            let all = try await ScreenCapture.grabScreens(includingSelf: mine)
            let shot = try #require(all.first { $0.screen == screen })
            return panels.enumerated().map { i, p in
                let c = NSBitmapImageRep(cgImage: shot.image).colorAt(x: Int((p.frame.midX - screen.frame.minX) * shot.scale), y: Int((screen.frame.maxY - p.frame.midY) * shot.scale))
                guard let c else { return false }
                return i == 0 ? c.redComponent > 0.8 && c.greenComponent < 0.35 && c.blueComponent > 0.8 : c.greenComponent > 0.8 && c.redComponent < 0.5 && c.blueComponent < 0.35
            }
        }
        #expect(try await seen(false) == [false, false])
        #expect(try await seen(true) == [true, false])
    }

    @Test func severalItemsMoveAlignAndUndoTogether() throws {
        let e = try Editor(), m = e.model
        func box(_ x: CGFloat, _ y: CGFloat) -> Annotation {
            Annotation(kind: .rectangle, start: CGPoint(x: x, y: y), end: CGPoint(x: x + 40, y: y + 30), filled: true)
        }
        let list = [box(30, 40), box(120, 90), box(250, 200)]
        func xs() -> [CGFloat] { m.state.annotations.map(\.frame.minX) }
        e.step { m.state.annotations = list; m.commit("Essai") }
        e.step { m.pick(.select) }
        // Un cadre tracé dans le vide prend ce qu'il touche.
        e.step { e.driver.drag(CGPoint(x: 10, y: 10), CGPoint(x: 140, y: 110)) }
        #expect(m.group == [list[0].id, list[1].id] && m.selected == nil)
        // Déplacer l'un déplace les deux ; le troisième reste.
        e.step { e.driver.drag(CGPoint(x: 50, y: 55), CGPoint(x: 63, y: 72)) }
        #expect(xs() == [43, 133, 250])
        m.undo.undo()
        #expect(xs() == [30, 120, 250] && m.group.count == 2)
        e.step { m.arrange(.left) }
        #expect(xs() == [30, 30, 250])
        m.undo.undo()
        e.step { m.toggle(list[2].id) }
        #expect(m.group.count == 3)
        e.step { m.colorGroup(.blue) }
        #expect(m.state.annotations.allSatisfy { $0.color == .blue })
        e.step { m.duplicateSelection() }
        #expect(m.state.annotations.count == 6 && m.group.count == 3 && m.group.isDisjoint(with: list.map(\.id)))
        e.step { m.deleteSelection() }
        #expect(m.state.annotations.map(\.id) == list.map(\.id) && m.group.isEmpty)
        // Un simple clic sur un membre ne garde que lui, ⌘A reprend tout, un clic dans le vide lâche tout.
        e.step { e.canvas.selectAll(nil) }
        #expect(m.group.count == 3)
        e.step { e.driver.click(CGPoint(x: 50, y: 55)) }
        #expect(m.selection == list[0].id && m.group.isEmpty)
        e.step { e.driver.click(CGPoint(x: 220, y: 20)) }
        #expect(m.picked.isEmpty)
    }

    /// Jamais avec le vrai outil sur la vraie app : l'accord de la personne serait effacé.
    @Test func repairsThePermission() async throws {
        let e = try Editor(), name = "essai-acces-\(UUID().uuidString)", d = try #require(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name) }
        let m = AppModel(store: e.model.store, defaults: d, pasteboard: testBoard)
        // Une app neuve demande ; une app déjà utilisée a pu garder un ancien accord.
        #expect(!ScreenPermission.askedBefore(d, used: false) && ScreenPermission.askedBefore(d, used: true) && !ScreenPermission.justRepaired(d))
        m.refused()
        #expect(m.needsPermission && ScreenPermission.askedBefore(d, used: false) && !ScreenPermission.justRepaired(d))
        #expect(await ScreenPermission.reset(bundle: "local.oneshoot.essai", tool: "/usr/bin/true"))
        #expect(await !ScreenPermission.reset(bundle: "local.oneshoot.essai", tool: "/usr/bin/false"))
        #expect(await !ScreenPermission.reset(bundle: "local.oneshoot.essai", tool: "/absent"))
        #expect(ScreenPermission.misplaced("/Volumes/OneShoot/OneShoot.app") && !ScreenPermission.misplaced("/Applications/OneShoot.app"))
        #expect(ScreenPermission.misplaced("/private/var/folders/x/AppTranslocation/1/d/OneShoot.app"))
        var reopened = 0
        m.repairPermission({ _ in true }) { reopened += 1 }
        for _ in 0..<100 where reopened == 0 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(reopened == 1 && m.error == nil)
        // Après la réparation, on demande l'accord sans proposer de réparer encore ; à l'ouverture d'après, on le peut de nouveau.
        #expect(ScreenPermission.justRepaired(d) && !ScreenPermission.askedBefore(d, used: true))
        m.refused()
        #expect(!ScreenPermission.justRepaired(d) && ScreenPermission.askedBefore(d, used: true))
        m.repairPermission({ _ in false }) { reopened += 1 }
        for _ in 0..<100 where m.error == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(reopened == 1 && m.error != nil)
    }

    @Test func copiesTheTextOfTheArea() async throws {
        let e = try Editor(), m = e.model
        func text(_ s: String, _ x: CGFloat, _ y: CGFloat) -> Annotation { Annotation(kind: .text, start: CGPoint(x: x, y: y), end: .zero, color: .white, text: s, fontSize: 20) }
        let img = try #require(Renderer.render(image: blank(800, 600), scale: 2, state: EditState(annotations: [
            text("Ville", 20, 30), text("Pays", 220, 30), text("Paris", 20, 90), text("France", 220, 90), text("Abidjan", 20, 150), text("Maroc", 220, 150)])))
        m.add(image: img, scale: 2, title: "Tableau")
        await m.finishReading()
        func wait() async throws { for _ in 0..<200 where m.reading { try await Task.sleep(for: .milliseconds(20)) } }
        m.copyTable(); try await wait()
        #expect(testBoard.string(forType: .string) == "Ville\tPays\nParis\tFrance\nAbidjan\tMaroc")
        e.canvas.refresh(); m.pick(.select)
        e.driver.drag(CGPoint(x: 5, y: 80), CGPoint(x: 180, y: 190))
        #expect(m.zone != nil)
        m.copyText(); try await wait()
        #expect(testBoard.string(forType: .string) == "Paris\nAbidjan")
        m.copyTable(); try await wait() // une seule colonne : rien n'est copié
        #expect(testBoard.string(forType: .string) == "Paris\nAbidjan" && m.notice?.isEmpty == false)
    }

    @Test func highlighterSticksToTheTextRead() async throws {
        let e = try Editor(), m = e.model
        let text = Annotation(kind: .text, start: CGPoint(x: 20, y: 40), end: .zero, color: .white, text: "Total du devis Kouassi", fontSize: 24)
        let img = try #require(Renderer.render(image: blank(800, 600), scale: 2, state: EditState(annotations: [text])))
        m.add(image: img, scale: 2, title: "Texte")
        await m.finishReading()
        let line = try #require(m.textLines().first)
        e.step { m.pick(.highlight) }
        e.step { e.driver.drag(CGPoint(x: line.minX + 20, y: line.midY), CGPoint(x: line.maxX + 40, y: line.midY + 3)) }
        let a = try #require(m.state.annotations.first)
        #expect(a.lines.count == 1 && a.frame.minX == line.minX + 20 && abs(a.frame.maxX - line.maxX - 2) < 0.01 && abs(a.frame.midY - line.midY) < 0.01)
        // Avec ⌘, ou l'option éteinte, le rectangle reste celui qu'on trace.
        e.step { e.driver.drag(CGPoint(x: 30, y: line.midY), CGPoint(x: 90, y: line.midY + 20), flags: .command) }
        #expect(m.state.annotations.last?.lines.isEmpty == true && m.state.annotations.last?.frame.height == 20)
    }

    @Test func arrowBendsByItsMiddle() throws {
        let e = try Editor(), m = e.model
        e.step { m.pick(.arrow) }
        e.step { e.driver.drag(CGPoint(x: 50, y: 150), CGPoint(x: 350, y: 150)) }
        func arrow() -> Annotation { m.state.annotations[0] }
        // Juste tracée, elle se courbe par le milieu, sans changer d'outil.
        e.step { e.driver.drag(CGPoint(x: 200, y: 150), CGPoint(x: 200, y: 80)) }
        #expect(m.state.annotations.count == 1 && arrow().via == [CGPoint(x: 200, y: 80)] && arrow().start == CGPoint(x: 50, y: 150))
        // Un second point apparaît de chaque côté ; on en tire un.
        let spot = arrow().bendSpots[1]
        e.step { e.driver.drag(spot, CGPoint(x: spot.x, y: 220)) }
        #expect(arrow().via == [CGPoint(x: 200, y: 80), CGPoint(x: spot.x, y: 220)])
        // Un point posé se déplace, puis un double-clic le retire.
        e.step { e.driver.drag(CGPoint(x: 200, y: 80), CGPoint(x: 180, y: 60)) }
        #expect(arrow().via.first == CGPoint(x: 180, y: 60) && arrow().via.count == 2)
        e.step { e.driver.click(CGPoint(x: 180, y: 60), clicks: 2) }
        #expect(arrow().via == [CGPoint(x: spot.x, y: 220)])
        e.step { m.straighten() }
        #expect(arrow().via.isEmpty)
        m.undo.undo()
        #expect(arrow().via.count == 1 && m.store.load().first?.state == m.state)
    }

    @Test func stampsArePlacedMovedAndChanged() throws {
        let e = try Editor(), m = e.model
        e.step { m.pick(.stamp) }
        #expect(m.styledKind == .stamp)
        e.step { e.driver.click(CGPoint(x: 200, y: 150)) }
        func one() -> Annotation { m.state.annotations[0] }
        #expect(m.state.annotations.count == 1 && one().stamp == .words("Validé") && one().color == .green)
        #expect(abs(one().frame.midX - 200) < 0.01 && one().frame.width <= 200)
        // Changer le tampon choisi garde son centre et sa surface.
        let side = one().stampSide
        e.step { m.setStamp(.mark(.cross), color: .red) }
        #expect(one().stamp == .mark(.cross) && abs(one().frame.midX - 200) < 0.01 && abs(one().stampSide - side) < 0.01 && one().frame.width == one().frame.height)
        // Un clic dessus le déplace au lieu d'en poser un autre.
        e.step { e.driver.drag(CGPoint(x: 200, y: 150), CGPoint(x: 120, y: 110)) }
        #expect(m.state.annotations.count == 1 && abs(one().frame.midX - 120) < 6)
        // Agrandi par un coin, il donne sa taille au suivant.
        let corner = Grip(1, 1).point(in: one().frame)
        e.step { e.driver.drag(corner, CGPoint(x: corner.x + 30, y: corner.y + 30)) }
        #expect(one().frame.width == one().frame.height && one().stampSide > side + 20)
        e.step { e.driver.click(CGPoint(x: 300, y: 220)) }
        #expect(m.state.annotations.count == 2 && abs(m.state.annotations[1].stampSide - one().stampSide) < 0.01)
        // Un des nouveaux symboles se pose et s'enregistre comme les autres.
        e.step { m.setStamp(.mark(.lock), color: Mark.lock.tint) }
        #expect(m.state.annotations[1].stamp == .mark(.lock) && m.store.load().first?.state == m.state)
        e.step { m.placeInCorner(Grip(1, 1)) }
        #expect(abs(m.state.annotations[1].frame.maxX - 391) < 0.01 && abs(m.state.annotations[1].frame.maxY - 291) < 0.01)
        e.step { m.setWords("  Bon pour accord ") }
        #expect(m.state.annotations[1].stamp == .words("Bon pour accord"))
        e.step { m.setWords("   ") }
        #expect(m.state.annotations[1].stamp == .words("Bon pour accord"))
        #expect(m.store.load().first?.state == m.state)
    }

    @Test func aLogoIsImportedAndSurvivesItsRemoval() throws {
        let e = try Editor(), m = e.model
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("logo-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        try #require(Renderer.pngData(blank(300, 100), scale: 1)).write(to: file)
        e.step { m.pick(.stamp) }
        m.importLogo(file)
        let logo = try #require(m.logos.first)
        #expect(m.style.stamp == .picture(logo.data) && m.error == nil)
        e.step { e.driver.click(CGPoint(x: 200, y: 150)) }
        #expect(abs(m.state.annotations[0].frame.width / m.state.annotations[0].frame.height - 3) < 0.001)
        // La liste revient à l'ouverture suivante ; la capture garde son image même sans la liste.
        #expect(AppModel(store: m.store, pasteboard: testBoard).logos == [logo])
        try FileManager.default.removeItem(at: logo.url)
        #expect(m.store.logos().isEmpty && m.store.load().first?.state.annotations.first?.stamp == .picture(logo.data))
        try Data("rien".utf8).write(to: file)
        m.importLogo(file)
        #expect(m.error != nil && m.logos == [logo])
    }

    @Test func textAreaIsDrawnThenWritten() throws {
        let e = try Editor(), m = e.model
        e.step { m.pick(.text) }
        e.driver.drag(CGPoint(x: 250, y: 200), CGPoint(x: 50, y: 60)) // tracée à l'envers : même zone
        let tv = try field(e)
        tv.insertText("Un texte qui passe à la ligne tout seul dans la zone", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(m.writing?.kind == .text)
        e.step { m.endTextEditing() }
        let a = try #require(m.state.annotations.first)
        #expect(a.frame == CGRect(x: 50, y: 60, width: 200, height: 140) && m.writing == nil)
        // La zone se règle ensuite par ses bords.
        e.step { m.pick(.select); m.selection = a.id }
        e.step { e.driver.drag(CGPoint(x: 250, y: 130), CGPoint(x: 330, y: 130)) }
        #expect(m.state.annotations[0].frame == CGRect(x: 50, y: 60, width: 280, height: 140))
        // Un simple clic laisse le texte prendre la place qu'il lui faut.
        e.step { m.pick(.text) }
        e.driver.click(CGPoint(x: 60, y: 250))
        try field(e).insertText("Court", replacementRange: NSRange(location: NSNotFound, length: 0))
        e.step { m.endTextEditing() }
        #expect(m.state.annotations[1].textWidth == nil && m.state.annotations[1].start == CGPoint(x: 60, y: 250))
    }

    @Test func textIsStyledWhileWriting() throws {
        let e = try Editor(), m = e.model
        e.step { m.pick(.text) }
        e.driver.click(CGPoint(x: 60, y: 60))
        let tv = try field(e)
        tv.insertText("Bonjour", replacementRange: NSRange(location: NSNotFound, length: 0))
        // ⌘B, ⌘I, une police, une taille : la saisie continue avec la nouvelle allure.
        #expect(m.perform(.bold) && m.perform(.italic))
        var s = m.style; s.family = "Georgia"; s.align = .center; s.opacity = 0.5; m.setStyle(s)
        m.stepTextSize(up: true)
        #expect(try field(e) === tv && tv.string == "Bonjour")
        let f = try #require(tv.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        #expect(f.familyName == "Georgia" && f.pointSize == 24 && f.fontDescriptor.symbolicTraits.contains(.italic) && !f.fontDescriptor.symbolicTraits.contains(.bold))
        tv.insertText(" !", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect((tv.textStorage?.attribute(.font, at: 8, effectiveRange: nil) as? NSFont) == f)
        #expect(tv.frame.width < 200) // le champ centré suit son texte
        e.step { m.endTextEditing() }
        let a = try #require(m.state.annotations.first)
        #expect(a.text == "Bonjour !" && a.family == "Georgia" && a.italic && !a.bold && a.align == .center && a.opacity == 0.5 && a.fontSize == 24)
        #expect(m.store.load().first?.state == m.state)
        // Tout tient dans une seule étape d'annulation.
        m.undo.undo()
        #expect(m.state.annotations.isEmpty)
        // Sans texte concerné, ⌘B ne fait rien.
        e.step { m.pick(.arrow) }
        #expect(!m.perform(.bold))
    }

    @Test func opacityAppliesToSeveral() throws {
        let e = try Editor(), m = e.model
        let a = Annotation(kind: .rectangle, start: CGPoint(x: 20, y: 20), end: CGPoint(x: 60, y: 60)), b = Annotation(kind: .pixelate, start: CGPoint(x: 80, y: 20), end: CGPoint(x: 120, y: 60))
        e.step { m.state.annotations = [a, b]; m.commit("Essai"); m.chooseAll() }
        e.step { m.setGroupOpacity(0.4); m.commit("Modifier l’opacité") }
        #expect(m.state.annotations.map(\.opacity) == [0.4, 1] && m.groupOpacity == 0.4)
    }

    @Test func eyedropperColoursWhatIsChosen() throws {
        let e = try Editor(), m = e.model
        let a = Annotation(kind: .rectangle, start: CGPoint(x: 20, y: 20), end: CGPoint(x: 80, y: 80), color: .green, filled: true)
        let b = Annotation(kind: .rectangle, start: CGPoint(x: 120, y: 20), end: CGPoint(x: 180, y: 80), color: .red, filled: true)
        e.step { m.state.annotations = [a, b]; m.commit("Essai"); m.pick(.select); m.selection = b.id }
        #expect(m.perform(.pickColor) && m.picking && m.selection == b.id)
        e.step { e.driver.click(CGPoint(x: 50, y: 50)) }
        #expect(!m.picking && m.pickedColor?.hex == RGBA.green.hex && m.state.annotations[1].color.hex == RGBA.green.hex && m.selection == b.id)
        m.undo.undo()
        #expect(m.state.annotations[1].color == .red)
        // Échap range la pipette ; changer d'outil aussi.
        m.togglePicking(); e.driver.key(53)
        #expect(!m.picking)
        m.togglePicking()
        e.step { m.pick(.arrow) }
        #expect(!m.picking)
        // Sans élément choisi, l'outil prend la couleur.
        m.togglePicking()
        e.step { e.driver.click(CGPoint(x: 50, y: 50)) }
        #expect(m.style.color.hex == RGBA.green.hex && m.state.annotations.count == 2)
    }

    @Test func eyedropperKeepsTheWriting() throws {
        let e = try Editor(), m = e.model
        e.step { m.state.annotations = [Annotation(kind: .rectangle, start: CGPoint(x: 200, y: 200), end: CGPoint(x: 260, y: 260), color: .green, filled: true)]; m.commit("Essai"); m.pick(.text) }
        e.driver.click(CGPoint(x: 40, y: 40))
        let tv = try field(e)
        tv.insertText("Bonjour", replacementRange: NSRange(location: NSNotFound, length: 0))
        m.togglePicking()
        e.driver.click(CGPoint(x: 230, y: 230))
        #expect(try field(e) === tv && m.writing?.color.hex == RGBA.green.hex)
        e.step { m.endTextEditing() }
        #expect(m.state.annotations.last?.text == "Bonjour" && m.state.annotations.last?.color.hex == RGBA.green.hex)
    }

    @Test func codesAreShownForTheOpenCapture() async throws {
        let e = try Editor(), m = e.model
        let f = try #require(CIFilter(name: "CIQRCodeGenerator", parameters: ["inputMessage": Data("Table 4".utf8)]))
        let code = try #require(f.outputImage).transformed(by: CGAffineTransform(scaleX: 8, y: 8)), page = CIImage(color: .white).cropped(to: code.extent.insetBy(dx: -60, dy: -60))
        let first = m.current
        m.add(image: try #require(CIContext().createCGImage(code.composited(over: page), from: page.extent)), scale: 2, title: "Code")
        e.canvas.refresh()
        m.pick(.arrow)
        m.readCodes()
        await m.finishCodes()
        #expect(m.codes == [ReadCode("Table 4")] && m.tool == .select && m.notice == nil)
        if let first { m.open(first) }
        #expect(m.codes.isEmpty)
        m.readCodes()
        await m.finishCodes()
        #expect(m.codes.isEmpty && m.notice != nil)
    }

    @Test func capturesAreFiledInFolders() throws {
        let e = try Editor(), m = e.model
        m.add(image: blank(200, 200), scale: 2, title: "Deux")
        m.add(image: blank(200, 200), scale: 2, title: "Trois")
        let ids = m.captures.map(\.id)
        #expect(m.folders.isEmpty)
        m.file([ids[0], ids[1]], in: "  Hôtel   Ivoire ")
        m.file([ids[2]], in: "banque")
        #expect(m.folders == ["banque", "Hôtel Ivoire"] && m.store.load().compactMap(\.project).count == 3)
        // Le même nom, écrit autrement, rejoint le dossier existant ; un nom vide ne fait rien.
        m.file([ids[2]], in: "hotel ivoire")
        m.file([ids[2]], in: "  ")
        #expect(m.folders == ["Hôtel Ivoire"] && m.matches(m.captures[2], "ivoire"))
        m.renameFolder("Hôtel Ivoire", to: "HÔTEL IVOIRE")
        #expect(m.folders == ["HÔTEL IVOIRE"])
        // Retirer un dossier garde ses captures.
        m.renameFolder("HÔTEL IVOIRE", to: nil)
        #expect(m.folders.isEmpty && m.store.load().count == 3 && m.store.load().allSatisfy { $0.project == nil })
        // Un montage de deux captures du même dossier y reste.
        m.file([ids[0], ids[1]], in: "Banque")
        m.compare([ids[0], ids[1]])
        #expect(m.captures.count == 4 && m.captures[0].project == "Banque")
        // Ouvrir ou modifier une capture ne la sort pas de son dossier.
        m.open(ids[0]); e.canvas.refresh()
        e.step { m.pick(.shape) }
        e.step { e.driver.drag(CGPoint(x: 10, y: 10), CGPoint(x: 60, y: 60)) }
        #expect(m.store.load().first { $0.id == ids[0] }?.project == "Banque")
    }

    @Test func penDrawsFreely() throws {
        let e = try Editor(), m = e.model
        e.step { m.pick(.pen) }
        e.step { e.driver.drag(CGPoint(x: 40, y: 40), CGPoint(x: 140, y: 90)) }
        // Rien ne reste choisi : le trait suivant part d'où l'on veut.
        e.step { e.driver.drag(CGPoint(x: 90, y: 65), CGPoint(x: 90, y: 150)) }
        #expect(m.state.annotations.map(\.kind) == [.pen, .pen] && m.selection == nil && m.tool == .pen)
        #expect(m.state.annotations[0].points.first == CGPoint(x: 40, y: 40) && m.state.annotations[0].points.last == CGPoint(x: 140, y: 90))
        // Maj : trait droit, ici horizontal.
        e.step { e.driver.drag(CGPoint(x: 40, y: 200), CGPoint(x: 200, y: 206), flags: .shift) }
        let line = try #require(m.state.annotations.last)
        #expect(line.points.count == 2 && line.points.allSatisfy { $0.y == 200 })
        e.step { e.driver.click(CGPoint(x: 300, y: 200)) }
        #expect(m.state.annotations.count == 3)
        // Un trait se choisit, change d'épaisseur et se déplace.
        e.step { m.pick(.select); e.driver.click(CGPoint(x: 90, y: 140)) }
        #expect(m.selected?.kind == .pen && m.styledKind == .pen)
        var s = m.style; s.lineWidth = 12
        e.step { m.setStyle(s) }
        #expect(m.state.annotations[1].lineWidth == 12 && m.state.annotations[1].points.count > 1)
        #expect(m.store.load().first?.state == m.state)
    }

    @Test func loupeIsPlacedFromItsTarget() throws {
        let e = try Editor(), m = e.model
        e.step { m.pick(.loupe) }
        e.step { e.driver.drag(CGPoint(x: 60, y: 60), CGPoint(x: 260, y: 160)) }
        let a = try #require(m.state.annotations.first)
        #expect(a.kind == .loupe && a.end == CGPoint(x: 60, y: 60) && a.start == CGPoint(x: 260, y: 160) && m.selection == a.id)
        // Le point central du détail se déplace ; la loupe reste.
        e.step { e.driver.drag(CGPoint(x: 60, y: 60), CGPoint(x: 90, y: 200)) }
        #expect(m.state.annotations[0].end == CGPoint(x: 90, y: 200) && m.state.annotations[0].start == a.start)
        // Tirer un coin agrandit, et la suivante reprend cette taille.
        let f = m.state.annotations[0].frame
        e.step { e.driver.drag(CGPoint(x: f.maxX, y: f.maxY), CGPoint(x: f.maxX + 20, y: f.maxY + 20)) }
        #expect(m.state.annotations[0].loupeSide == f.width + 20)
        e.step { m.selection = nil; e.driver.click(CGPoint(x: 30, y: 270)) }
        let b = try #require(m.state.annotations.last)
        #expect(m.state.annotations.count == 2 && b.loupeSide == f.width + 20 && m.sheet.contains(b.frame))
        // Grossissement, pour l'élément choisi.
        var s = m.style; s.zoom = 3
        e.step { m.setStyle(s) }
        #expect(m.state.annotations.last?.zoom == 3 && m.state.annotations.first?.zoom == 2)
        #expect(m.store.load().first?.state == m.state)
    }

    @Test func erasingTheOriginalCannotBeUndone() async throws {
        let e = try Editor(), m = e.model
        let id = try #require(m.current)
        m.askErase(id)
        #expect(m.erasing == nil) // rien n'est caché
        var hide = Annotation(kind: .pixelate, start: CGPoint(x: 50, y: 50), end: CGPoint(x: 150, y: 100), color: .blue)
        hide.blur = .solid
        let mark = Annotation(kind: .rectangle, start: CGPoint(x: 200, y: 50), end: CGPoint(x: 260, y: 100))
        e.step { m.state.annotations = [hide, mark]; m.commit("Essai") }
        m.askErase(id)
        #expect(m.erasing == id)
        await m.eraseOriginal(id)
        e.canvas.refresh()
        #expect(m.state.annotations == [mark] && !m.undo.canUndo && m.current == id && m.error == nil && m.notice != nil)
        #expect(m.sample(at: CGPoint(x: 100, y: 75), side: 1)?.color?.hex == RGBA.blue.hex)
        #expect(m.store.load().first?.state == m.state)
        // On continue de travailler sur la même capture.
        e.step { m.pick(.shape) }
        e.step { e.driver.drag(CGPoint(x: 20, y: 200), CGPoint(x: 80, y: 260)) }
        #expect(m.state.annotations.count == 2 && m.store.load().first?.state == m.state)
        await m.finishReading()
        #expect(m.store.reading(id) != nil)
    }

    @Test func oldCapturesLeaveOnlyWhenAsked() throws {
        let e = try Editor(), name = "oneshoot-essai-\(UUID().uuidString)", d = try #require(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name) }
        let old = try e.model.store.add(image: blank(20, 20), scale: 1, title: "Vieille", date: Date().addingTimeInterval(-100 * 86_400))
        let m = AppModel(store: e.model.store, defaults: d, pasteboard: testBoard)
        var gone: [UUID] = []
        m.bin = { gone.append($0) }
        #expect(m.keepDays == 0 && m.captures.count == 2)
        m.cleanUp()
        m.setKeepDays(365) // rien d'assez vieux : pas de question
        #expect(m.keepDays == 365 && m.askedDays == nil && gone.isEmpty)
        m.setKeepDays(90)
        #expect(m.keepDays == 365 && m.askedDays == 90 && gone.isEmpty)
        m.confirmKeepDays(90)
        #expect(gone == [old.id] && m.captures.count == 1)
        #expect(AppModel(store: m.store, defaults: d, pasteboard: testBoard).keepDays == 90)
        // La capture ouverte reste, quel que soit son âge.
        let again = AppModel(store: m.store, defaults: d, pasteboard: testBoard)
        again.bin = { gone.append($0) }
        again.open(old.id)
        again.cleanUp()
        #expect(gone.count == 1)
    }

    @Test func styleGoesFromOneItemToOthers() throws {
        let e = try Editor(), m = e.model
        func item(_ k: AnnotationKind, _ x: CGFloat) -> Annotation { Annotation(kind: k, start: CGPoint(x: x, y: 20), end: CGPoint(x: x + 40, y: 60), text: k.isWritten ? "Mot" : "") }
        var model = item(.rectangle, 10), stamp = item(.stamp, 210), brush = item(.pixelate, 260)
        model.color = .blue; model.lineWidth = 9; model.dashed = true; model.opacity = 0.5
        stamp.stamp = .words("Urgent"); brush.points = [brush.start, brush.end]; brush.lineWidth = 32
        let other = item(.ellipse, 60), arrow = item(.arrow, 110), text = item(.text, 160)
        e.step { m.state.annotations = [model, other, arrow, text, stamp, brush]; m.commit("Essai") }
        #expect(!m.canPasteStyle && !m.perform(.pasteStyle))
        e.step { m.selection = model.id; #expect(m.perform(.copyStyle)) }
        e.step { m.selection = other.id; #expect(m.perform(.pasteStyle)) }
        let a = m.state.annotations
        #expect(a[1].kind == .ellipse && Style(a[1]) == Style(model) && a[1].frame == other.frame)
        e.step { m.choose([arrow.id, text.id, stamp.id, brush.id]); m.pasteStyle() }
        let b = m.state.annotations
        #expect(b.dropFirst().allSatisfy { $0.color == .blue })
        #expect(b[2].lineWidth == 9 && b[2].opacity == 0.5 && b[2].arrow == arrow.arrow)
        #expect(b[3].fontSize == text.fontSize && b[3].text == "Mot")
        #expect(b[4].stamp == .words("Urgent"))
        #expect(b[5].points == brush.points && b[5].lineWidth == 32 && b[5].opacity == 1) // un floutage reste opaque
        m.undo.undo()
        #expect(m.state.annotations == a)
        // Entre deux tampons, les mots restent.
        var second = item(.stamp, 10)
        second.stamp = .words("Payé"); second.color = .green
        #expect(Style(second).pasted(on: stamp, from: .stamp).stamp == .words("Urgent") && Style(second).pasted(on: stamp, from: .stamp).color == .green)
    }

    @Test func pointerIsAnItemOfTheCapture() throws {
        let p = try #require(Pointer.now())
        #expect(p.frame.width > 4 && p.frame.height > 4 && NSImage(data: p.png) != nil)
        // Image prise en (1000, 200) sur le bureau : le pointeur s'y retrouve à sa place, ou pas du tout.
        let q = Pointer(png: p.png, frame: CGRect(x: 1030, y: 240, width: 17, height: 23))
        let a = try #require(q.annotation(in: CGRect(x: 1000, y: 200, width: 200, height: 100)))
        #expect(a.frame == CGRect(x: 30, y: 40, width: 17, height: 23) && a.kind == .stamp)
        #expect(q.annotation(in: CGRect(x: 0, y: 0, width: 500, height: 500)) == nil)

        let e = try Editor(), m = e.model
        #expect(!m.showPointer) // éteint au départ
        m.autoCopy = true
        testBoard.clearContents()
        m.add(image: blank(200, 100), scale: 1, title: "Zone", pointer: a)
        #expect(m.state.annotations.count == 1 && testBoard.canReadObject(forClasses: [NSImage.self])) // copiée comme toute prise
        e.canvas.refresh()
        e.step { m.pick(.select); e.driver.drag(CGPoint(x: 38, y: 50), CGPoint(x: 98, y: 60)) }
        #expect(m.state.annotations[0].start.x > 80)
        e.step { m.deleteSelection() }
        #expect(m.state.annotations.isEmpty)
    }

    @Test func capturesAreGatheredOnOnePage() async throws {
        let e = try Editor(), m = e.model
        m.add(image: blank(400, 200), scale: 2, title: "Autre")
        let two = Set(m.captures.map(\.id))
        m.gather([two.first!]) // une seule ne suffit pas
        #expect(m.captures.count == 2)
        m.gather(two)
        e.canvas.refresh()
        #expect(m.captures.count == 3 && m.record?.title == "Plan de travail" && m.tool == .select && m.error == nil)
        #expect(m.state.pictures.map(\.frame) == [CGRect(x: 32, y: 32, width: 400, height: 300), CGRect(x: 464, y: 32, width: 200, height: 100)])
        let first = m.state.pictures[0], second = m.state.pictures[1]
        // Une capture se déplace et s'annule.
        e.step { e.driver.drag(CGPoint(x: 560, y: 80), CGPoint(x: 580, y: 260)) }
        #expect(m.state.pictures[1].frame == second.frame.offsetBy(dx: 20, dy: 180))
        m.undo.undo()
        #expect(m.state.pictures[1].frame == second.frame)
        // Une forme se trace par-dessus, et se choisit avant la capture qui est dessous.
        e.step { m.pick(.shape); e.driver.drag(CGPoint(x: 60, y: 60), CGPoint(x: 160, y: 160)) }
        #expect(m.state.annotations.count == 3 && m.state.pictures[0].frame == first.frame)
        e.step { m.pick(.select); m.reorder(front: true); e.driver.click(CGPoint(x: 60, y: 100)) }
        #expect(m.selected?.kind == .rectangle)
        e.step { e.driver.click(CGPoint(x: 300, y: 250)) }
        #expect(m.selected?.id == first.id && m.styledKind == .picture)
        // Un coin change la taille sans déformer.
        e.step { e.driver.drag(CGPoint(x: 432, y: 332), CGPoint(x: 232, y: 182)) }
        #expect(m.state.pictures[0].frame == CGRect(x: 32, y: 32, width: 200, height: 150))
        #expect(m.store.load().first?.state == m.state)
        await m.finishReading()
    }

    @Test func aCaptureIsPlacedOnTheOpenOne() throws {
        let e = try Editor(), m = e.model, small = try #require(m.current)
        m.add(image: blank(400, 200), scale: 2, title: "Petite")
        let id = try #require(m.current)
        #expect(!m.canPlace(id))
        m.open(small)
        e.canvas.refresh()
        e.step { m.place(id) }
        let a = try #require(m.state.pictures.first)
        #expect(a.frame == CGRect(x: 100, y: 100, width: 200, height: 100) && m.selection == a.id && m.current == small)
        m.undo.undo()
        #expect(m.state.annotations.isEmpty)
        m.undo.redo()
        #expect(m.state.pictures.count == 1) // son fichier est encore là
    }

    @Test func imagesAreDroppedOnTheOpenOne() throws {
        let e = try Editor(), m = e.model
        let b = NSPasteboard(name: .init("oneshoot-\(UUID().uuidString)")); defer { b.releaseGlobally() }
        let files = try (0..<2).map { n -> URL in
            let u = e.root.appendingPathComponent("image \(n).png")
            try #require(Renderer.pngData(blank(80, 40), scale: 2)).write(to: u)
            return u
        }
        b.clearContents(); b.writeObjects(files as [NSURL])
        e.step { #expect(e.canvas.drop(b, at: CGPoint(x: 100, y: 100))) }
        // Une capture Retina garde sa taille, centrée sous le pointeur ; la suivante est décalée.
        #expect(m.state.pictures.map(\.frame) == [CGRect(x: 80, y: 90, width: 40, height: 20), CGRect(x: 104, y: 114, width: 40, height: 20)])
        #expect(m.selection == m.state.pictures.last?.id && m.store.load().first?.state == m.state)
        m.undo.undo()
        #expect(m.state.pictures.isEmpty)
        b.clearContents(); b.setData(try Data(contentsOf: files[0]), forType: .png)
        e.step { #expect(e.canvas.drop(b, at: CGPoint(x: 100, y: 100))) }
        #expect(m.state.pictures.count == 1)
        // Un fichier qui n'est pas une image ne pose rien.
        let text = e.root.appendingPathComponent("note.txt"); try Data("rien".utf8).write(to: text)
        b.clearContents(); b.writeObjects([text as NSURL])
        #expect(!e.canvas.drop(b, at: .zero) && m.state.pictures.count == 1)
    }

    @Test func aCopiedCapturePastesIntoAnother() throws {
        let e = try Editor(), m = e.model
        m.add(image: blank(80, 40), scale: 2, title: "Première")
        let first = try #require(m.current)
        m.add(image: blank(800, 400), scale: 2, title: "Seconde")
        let second = try #require(m.current)
        // Ouvrir la première, la copier, ouvrir la seconde, coller.
        m.open(first); m.copy()
        m.open(second)
        #expect(m.canPaste)
        e.step { m.paste() }
        #expect(m.current == second && m.state.pictures.map(\.frame) == [CGRect(x: 180, y: 90, width: 40, height: 20)])
        #expect(m.selection == m.state.pictures[0].id && m.store.load().first { $0.id == second }?.state == m.state)
        e.step { m.paste() }
        #expect(m.state.pictures.last?.frame.origin == CGPoint(x: 204, y: 114))
        m.undo.undo()
        #expect(m.state.pictures.count == 1)
        // Du texte copié ne se colle pas comme image, et rien ne se colle depuis la bibliothèque.
        m.copyText("bonjour")
        #expect(!m.canPaste)
        m.copy(first); m.tab = .library
        #expect(!m.canPaste)
        // La commande du menu est bien servie en bout de chaîne.
        #expect(AppDelegate.instancesRespond(to: #selector(NSText.paste(_:))))
    }

    @Test func rightClickCopiesAndPastes() throws {
        let e = try Editor(), m = e.model
        let home = try #require(m.current)
        func menu(_ p: CGPoint) throws -> NSMenu {
            let at = e.canvas.convert(CGPoint(x: p.x - e.canvas.visible.minX, y: p.y - e.canvas.visible.minY), to: nil)
            let click = try #require(NSEvent.mouseEvent(with: .rightMouseDown, location: at, modifierFlags: [], timestamp: 0, windowNumber: e.driver.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            return try #require(e.canvas.menu(for: click))
        }
        func press(_ m: NSMenu, _ title: String) throws {
            let i = try #require(m.items.first { $0.title == title })
            #expect(i.isEnabled)
            e.step { _ = NSApplication.shared.sendAction(i.action!, to: i.target, from: i) }
        }
        m.add(image: blank(80, 40), scale: 2, title: "Petite")
        try press(try menu(CGPoint(x: 5, y: 5)), "Copier l’image")
        m.open(home); e.canvas.refresh()
        let first = try menu(CGPoint(x: 100, y: 120))
        #expect(first.items.map(\.title) == ["Copier l’image", "Coller ici"] && first.items.map(\.keyEquivalent) == ["c", "v"])
        try press(first, "Coller ici")
        #expect(m.state.pictures.map(\.frame) == [CGRect(x: 80, y: 110, width: 40, height: 20)]) // sous le pointeur
        // Sur l'élément posé : il devient la sélection, avec ses propres commandes.
        m.selection = nil
        let second = try menu(CGPoint(x: 100, y: 120))
        #expect(m.selection == m.state.pictures[0].id && second.items.contains { $0.title == "Dupliquer" })
        try press(second, "Supprimer")
        #expect(m.state.pictures.isEmpty)
        m.copyText("bonjour")
        #expect(try menu(CGPoint(x: 100, y: 120)).items[1].isEnabled == false)
        // Une zone tracée survit au clic droit, qui propose de la copier.
        m.pick(.select)
        e.driver.drag(CGPoint(x: 40, y: 40), CGPoint(x: 140, y: 90))
        let third = try menu(CGPoint(x: 80, y: 60))
        #expect(third.items.first?.title == "Copier la zone" && third.items.first?.keyEquivalent == "c" && m.zone != nil)
        try press(third, "Copier la zone")
        #expect(testBoard.data(forType: .png).flatMap(NSBitmapImageRep.init(data:))?.pixelsWide == 200)
        try press(third, "Copier toute l’image")
        #expect(testBoard.data(forType: .png).flatMap(NSBitmapImageRep.init(data:))?.pixelsWide == 800)
        #expect(AppDelegate.instancesRespond(to: #selector(NSText.copy(_:)))) // ⌘C, comme le bouton, appelle copy()
    }

    @Test func aTracedZoneStaysAndIsCopied() throws {
        let e = try Editor(), m = e.model
        // Moitié gauche rouge, moitié droite bleue, sur 400 × 300 points.
        let ctx = CGContext(data: nil, width: 800, height: 600, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 600))
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 400, y: 0, width: 400, height: 600))
        m.add(image: ctx.makeImage()!, scale: 2, title: "Deux couleurs"); e.canvas.refresh()
        func copied() throws -> NSBitmapImageRep { m.copy(); return try #require(testBoard.data(forType: .png).flatMap(NSBitmapImageRep.init(data:))) }
        func colour(_ r: NSBitmapImageRep, _ x: Int, _ y: Int) throws -> [Int] {
            let c = try #require(r.colorAt(x: x, y: y)); return [c.redComponent, c.greenComponent, c.blueComponent].map { Int(($0 * 255).rounded()) }
        }
        m.pick(.select)
        e.driver.drag(CGPoint(x: 180, y: 50), CGPoint(x: 260, y: 110))
        #expect(m.zone == CGRect(x: 180, y: 50, width: 80, height: 60)) // encore là, souris relâchée
        let a = try copied()
        #expect(a.pixelsWide == 160 && a.pixelsHigh == 120)
        #expect(try colour(a, 20, 60)[0] > 200 && colour(a, 60, 60)[2] > 200) // rouge puis bleu, la limite à 40 pixels
        // Collée dans une autre capture, à sa taille.
        let other = try #require(m.captures.first { $0.id != m.current }).id
        m.open(other)
        #expect(m.zone == nil)
        e.step { m.paste() }
        #expect(m.state.pictures.first?.frame.size == CGSize(width: 80, height: 60))
        // Un clic ailleurs, Échap ou un autre outil l'efface ; « Copier » reprend alors toute l'image.
        m.undo.undo(); e.canvas.refresh()
        e.driver.drag(CGPoint(x: 20, y: 20), CGPoint(x: 100, y: 90)); #expect(m.zone != nil)
        e.driver.click(CGPoint(x: 200, y: 200)); #expect(m.zone == nil)
        #expect(try copied().pixelsWide == 800)
        e.driver.drag(CGPoint(x: 100, y: 90), CGPoint(x: 20, y: 20)); #expect(m.zone == CGRect(x: 20, y: 20, width: 80, height: 70))
        m.pick(.arrow); #expect(m.zone == nil)
        // Recadrer à la zone, puis copier une zone de l'image recadrée.
        m.pick(.select)
        e.driver.drag(CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 200))
        e.step { m.cropToZone() }
        #expect(m.sheet == CGRect(x: 100, y: 100, width: 200, height: 100) && m.zone == nil)
        m.setZone(CGRect(x: 280, y: 150, width: 200, height: 200)) // ramenée dans la feuille
        let b = try copied()
        #expect(b.pixelsWide == 40 && b.pixelsHigh == 100)
        m.undo.undo()
        #expect(m.sheet == m.fullRect)
    }

    @Test func theZoneMovesResizesAndMarks() throws {
        let e = try Editor(), m = e.model
        m.pick(.select)
        e.driver.drag(CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 160))
        e.driver.drag(CGPoint(x: 150, y: 130), CGPoint(x: 180, y: 150))
        #expect(m.zone == CGRect(x: 130, y: 120, width: 100, height: 60))
        e.driver.drag(CGPoint(x: 230, y: 180), CGPoint(x: 250, y: 200)) // la poignée du coin
        #expect(m.zone == CGRect(x: 130, y: 120, width: 120, height: 80))
        e.driver.drag(CGPoint(x: 190, y: 160), CGPoint(x: 395, y: 160)) // arrêtée au bord de l'image
        #expect(m.zone == CGRect(x: 280, y: 120, width: 120, height: 80))
        e.driver.click(CGPoint(x: 340, y: 160))
        #expect(m.zone == nil)
        e.driver.drag(CGPoint(x: 40, y: 40), CGPoint(x: 140, y: 90))
        e.step { m.markZone(.pixelate) }
        #expect(m.zone == nil && m.selected?.kind == .pixelate && m.selected?.frame == CGRect(x: 40, y: 40, width: 100, height: 50) && m.selected?.outside == false)
        m.undo.undo()
        #expect(m.state.annotations.isEmpty)
        m.setZone(CGRect(x: 40, y: 40, width: 100, height: 50))
        e.step { m.markZone(.rectangle) }
        #expect(m.selected?.kind == .rectangle && m.selected?.frame == CGRect(x: 40, y: 40, width: 100, height: 50))
    }

    @Test func elementsTravelBetweenCaptures() throws {
        let e = try Editor(), m = e.model, home = try #require(m.current)
        m.add(image: blank(800, 600), scale: 2, title: "Autre")
        let other = try #require(m.current)
        m.open(home); e.canvas.refresh()
        var arrow = Annotation(kind: .callout, start: CGPoint(x: 200, y: 50), end: CGPoint(x: 150, y: 120), text: "Ici")
        arrow.textWidth = 60
        let box = Annotation(kind: .rectangle, start: CGPoint(x: 20, y: 20), end: CGPoint(x: 80, y: 60))
        let ctxImage = blank(80, 40)
        e.step { m.state.annotations = [arrow, box]; m.commit("Essai") }
        e.step { m.put([(ctxImage, 2)], at: CGPoint(x: 300, y: 200)) }
        let picture = try #require(m.state.pictures.first)
        m.pick(.select)
        #expect(!m.canCopyItems || m.selection != nil)
        m.choose([arrow.id, box.id, picture.id])
        #expect(m.perform(.copyItem))
        // Dans l'autre capture : à la même place, sous de nouveaux noms, image comprise.
        m.open(other); e.canvas.refresh()
        #expect(m.canPaste)
        e.step { m.paste() }
        #expect(m.state.annotations.count == 3 && m.picked.count == 3)
        let c = try #require(m.state.annotations.first { $0.kind == .callout }), p = try #require(m.state.pictures.first)
        #expect(c.start == arrow.start && c.end == arrow.end && c.id != arrow.id && p.frame == picture.frame && p.file != picture.file)
        #expect(p.file.flatMap { m.store.pictureData($0, of: other) } != nil)
        // Collés une seconde fois : décalés, pointe de la bulle comprise.
        e.step { m.paste() }
        let d = try #require(m.state.annotations.last { $0.kind == .callout })
        #expect(d.start == CGPoint(x: 216, y: 66) && d.end == CGPoint(x: 166, y: 136))
        m.undo.undo()
        #expect(m.state.annotations.count == 3)
        // Couper, puis coller sous le pointeur.
        let r = try #require(m.state.annotations.first { $0.kind == .rectangle })
        m.choose([r.id])
        e.step { m.cutItems() }
        #expect(!m.state.annotations.contains { $0.kind == .rectangle })
        e.step { m.paste(at: CGPoint(x: 200, y: 200)) }
        #expect(m.state.annotations.last?.frame == CGRect(x: 170, y: 180, width: 60, height: 40))
        #expect(m.store.load().first { $0.id == other }?.state == m.state)
        // ⌘C copie toujours toute la capture.
        m.copy()
        #expect(testBoard.data(forType: .png).flatMap(NSBitmapImageRep.init(data:))?.pixelsWide == 800)
        #expect(AppDelegate.instancesRespond(to: #selector(NSText.cut(_:))))
    }

    @Test func boardTitlesCanBeChanged() async throws {
        let e = try Editor(), m = e.model
        m.add(image: blank(400, 200), scale: 2, title: "Autre")
        let names = m.inOrder(Set(m.captures.map(\.id))).compactMap { id in m.captures.first { $0.id == id }?.title }
        m.gather(Set(m.captures.map(\.id)))
        #expect(m.state.pictures.map(\.text) == names)
        let id = m.state.pictures[0].id
        e.step { m.setTitle("  Avant ", of: id) }
        #expect(m.state.pictures[0].text == "Avant" && m.store.load().first?.state == m.state)
        e.step { m.removeTitles() }
        #expect(m.state.pictures.allSatisfy { $0.text.isEmpty })
        m.undo.undo()
        #expect(m.state.pictures[0].text == "Avant")
        await m.finishReading()
    }

    @Test func severalImagesArePickedLikeInTheFinder() {
        let order = (0..<6).map { _ in UUID() }
        var p = Picking()
        #expect(!p.click(order[1], [], order: order) && p.ids == nil) // un simple clic ouvre l'image
        #expect(p.click(order[1], .command, order: order) && p.ids == [order[1]])
        #expect(p.click(order[4], .shift, order: order) && p.ids == Set(order[1...4]))
        #expect(p.click(order[2], .command, order: order) && p.ids == [order[1], order[3], order[4]])
        #expect(p.click(order[0], .shift, order: order) && p.ids == Set(order[0...4])) // dans l'autre sens
        #expect(p.click(order[5], [], order: order) && p.ids?.count == 6) // en mode sélection, un clic suffit
        // Une recherche ou un dossier qui cache des images les retire du choix.
        p.keep([order[0], order[5]])
        #expect(p.ids == [order[0], order[5]])
        p.keep([order[0]])
        #expect(p.click(order[3], .shift, order: order) && p.ids == [order[0], order[3]]) // plus de point de départ
        p.stop()
        #expect(p == Picking())
    }

    @Test func aBandPicksWhatItTouches() {
        let a = UUID(), b = UUID(), c = UUID()
        var p = Picking()
        p.band([], done: false)
        #expect(p.ids == nil)
        p.band([a, b], done: false); p.band([a], done: false)
        #expect(p.ids == [a]) // le cadre a rétréci
        p.band([a], done: true); p.band([c], done: false); p.band([c], done: true)
        #expect(p.ids == [a, c]) // un deuxième cadre s'ajoute au premier
        var q = Picking()
        q.band([a], done: false); q.band([], done: true)
        #expect(q == Picking())
    }

    @Test func draggingInTheLibraryPicksSeveralImages() async throws {
        let e = try Editor(), m = e.model
        for n in 1...5 { m.add(image: blank(100, 80), scale: 1, title: "Image \(n)") }
        m.tab = .library
        let host = NSHostingView(rootView: LibraryView(model: m, capture: { _ in }))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 990, height: 700), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = host
        #expect(window.windowNumber > 0 && !window.isVisible)
        host.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(300)); host.layoutSubtreeIfNeeded()
        func find(_ v: NSView) -> BandArea.Area? { v as? BandArea.Area ?? v.subviews.lazy.compactMap(find).first }
        let area = try #require(find(host)), order = m.captures.map(\.id)
        func send(_ t: NSEvent.EventType, _ p: CGPoint) throws -> Bool {
            area.handle(try #require(NSEvent.mouseEvent(with: t, location: area.convert(p, to: nil), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        func settle() async throws { try await Task.sleep(for: .milliseconds(150)); host.layoutSubtreeIfNeeded() }
        let set = try #require(area.set), all = set.places.touched(by: area.bounds, layout: set.layout)
        #expect(all == Set(order))
        func middle(_ id: UUID) -> CGPoint {
            var q = CGPoint.zero
            for x in stride(from: 5.0, to: area.bounds.width, by: 10) { for y in stride(from: 5.0, to: area.bounds.height, by: 10) where set.places.under(CGPoint(x: x, y: y), layout: set.layout) == id { q = CGPoint(x: x, y: y) } }
            return q
        }
        // Sur une image, hors du mode sélection, le geste reste à l'image : elle s'ouvre ou part vers une autre app.
        #expect(try !send(.leftMouseDown, middle(order[0])))
        #expect(area.set?.picked == nil)
        // Depuis le bord, un cadre prend les images touchées, pas les autres.
        let end = middle(order[1])
        #expect(try send(.leftMouseDown, CGPoint(x: 3, y: 3)) && send(.leftMouseDragged, end) && send(.leftMouseUp, end))
        try await settle()
        #expect(area.set?.picked == Set(order.prefix(2)))
        // En mode sélection, il part aussi d'une image, et un clic la choisit au lieu de l'ouvrir.
        #expect(try send(.leftMouseDown, middle(order[0])) && send(.leftMouseUp, middle(order[0])))
        try await settle()
        #expect(m.tab == .library && area.set?.picked == [order[1]])
        #expect(try send(.leftMouseDown, middle(order[1])) && send(.leftMouseDragged, middle(order[3])) && send(.leftMouseUp, middle(order[3])))
        try await settle()
        #expect(area.set?.picked == Set(order[1...3]))
        // La barre du bas et le haut de la page gardent leurs clics.
        for p in [CGPoint(x: 860, y: 26), CGPoint(x: 900, y: 667)] {
            let e = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: p, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            #expect(!area.handle(e))
        }
        window.contentView = nil
    }

    @Test func severalImagesAreExportedAndCopiedTogether() async throws {
        let e = try Editor(), m = e.model, fm = FileManager.default
        for _ in 1...3 { m.add(image: blank(200, 100), scale: 2, title: "Même titre") }
        let open = try #require(m.current), ids = Set(m.captures.filter { $0.title == "Même titre" }.map(\.id))
        let dir = e.root.appendingPathComponent("sortie")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        func files() throws -> [URL] { try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) }
        // Même titre et même seconde : trois fichiers tout de même, et rien n'est remplacé au deuxième export.
        m.export(ids, to: dir, ExportChoice())
        #expect(m.work != nil)
        await m.finishWork()
        #expect(try files().count == 3 && m.work == nil && m.error == nil)
        m.export(ids, to: dir, ExportChoice(format: .jpeg, reduced: true))
        await m.finishWork()
        m.export(ids, to: dir, ExportChoice())
        await m.finishWork()
        let all = try files(), jpeg = all.filter { $0.pathExtension == "jpeg" }
        #expect(all.count == 9 && jpeg.count == 3)
        #expect(try NSBitmapImageRep(data: Data(contentsOf: #require(jpeg.first)))?.pixelsWide == 100)

        // Dans la bibliothèque, ⌘C prend les images choisies ; dans l'éditeur, celle qui est ouverte.
        m.chosen = ids
        #expect(m.targets.isEmpty)
        m.tab = .library
        #expect(m.targets == ids)
        m.copy()
        await m.finishWork()
        func pasted() -> [URL] { testBoard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [] }
        let first = pasted()
        #expect(first.count == 3 && first.allSatisfy { fm.fileExists(atPath: $0.path) } && m.notice?.hasPrefix("3 images") == true)
        m.copy()
        await m.finishWork()
        let second = pasted()
        #expect(second.count == 3 && second.allSatisfy { fm.fileExists(atPath: $0.path) } && !first.contains { fm.fileExists(atPath: $0.path) })
        m.chosen = [open]
        m.copy()
        #expect(testBoard.data(forType: .png) != nil && pasted().isEmpty)
        try? fm.removeItem(at: second[0].deletingLastPathComponent())

        // Une image illisible n'empêche pas les autres, et on le dit.
        let bad = try #require(ids.first { $0 != open })
        try fm.removeItem(at: m.store.originalURL(bad))
        m.export(ids, to: dir, ExportChoice())
        await m.finishWork()
        #expect(try files().count == 11 && m.error?.hasPrefix("1 image sur 3 n’a") == true)

        m.toggleFavorite(open)
        m.toggleFavorites(ids)
        #expect(m.allFavorites(ids))
        m.toggleFavorites(ids)
        #expect(!m.captures.contains { $0.isFavorite })
    }

    @Test func severalImagesAreDeletedTogether() throws {
        let e = try Editor(), m = e.model
        for n in 1...4 { m.add(image: blank(100, 80), scale: 1, title: "Image \(n)") }
        var gone: [UUID] = []
        m.bin = { gone.append($0) }
        m.tab = .library
        let open = try #require(m.current), kept = m.captures.filter { $0.title == "Image 1" || $0.title == "Image 2" }.map(\.id)
        let ids = Set(m.captures.map(\.id)).subtracting(kept)
        #expect(ids.contains(open) && ids.count == 3)
        m.delete(ids)
        #expect(Set(gone) == ids && Set(m.captures.map(\.id)) == Set(kept) && m.current == nil && m.tab == .library && m.error == nil)
        // Si l'une ne peut pas partir, elle reste dans la liste, et les autres partent.
        struct Refused: Error {}
        m.bin = { if $0 == kept[0] { throw Refused() } }
        m.delete(Set(kept))
        #expect(m.captures.map(\.id) == [kept[0]] && m.error != nil)
        #expect(LibraryView.question(favorites: 2).contains("2 d’entre elles"))
    }

    @Test func aboutNamesTheLicence() {
        let c = AppDelegate.credits
        var links: [String] = []
        c.enumerateAttribute(.link, in: NSRange(location: 0, length: c.length)) { v, _, _ in if let u = v as? URL { links.append(u.absoluteString) } }
        #expect(c.string.contains("licence MIT") && links == ["https://github.com/shadowfid/OneShoot/blob/main/LICENSE", "https://github.com/shadowfid/OneShoot"])
    }

    @Test func bandIsCutIntoANewCapture() throws {
        let e = try Editor(), m = e.model, first = try #require(m.current)
        testBoard.clearContents()
        let low = Annotation(kind: .rectangle, start: CGPoint(x: 50, y: 200), end: CGPoint(x: 90, y: 240))
        e.step { m.state.annotations = [low]; m.commit("Essai") }
        e.step { m.pick(.crop) }
        // La feuille se dessine avec de la place autour : on vise en tenant compte de ce décalage.
        let off = m.workspace.origin
        func at(_ y: CGFloat) -> CGPoint { CGPoint(x: 100 - off.x, y: y - off.y) }
        e.step { m.startCut() }
        e.step { e.driver.drag(at(150), at(50)) }
        #expect(m.band == 50...150)
        m.cutBand() // ouvre une autre capture, donc vide l'historique : hors d'une étape d'annulation
        #expect(m.captures.count == 2 && m.current != first && !m.cutting && m.tool == .select)
        #expect(m.record?.size == CGSize(width: 400, height: 200) && m.state.annotations.first?.frame.minY == 100)
        #expect(m.store.load().first { $0.id == m.current }?.state == m.state)
        let kept = try #require(m.captures.first { $0.id == first })
        #expect(kept.size.height == 300 && kept.state.annotations == [low])
        #expect(testBoard.pasteboardItems?.isEmpty != false) // pas une nouvelle prise : le presse-papiers ne change pas
        // Échap quitte le choix de la bande sans quitter l'outil.
        e.step { m.pick(.crop); m.startCut() }
        e.driver.key(53)
        #expect(!m.cutting && m.tool == .crop)
    }

    @Test func movingSnapsToNeighbours() throws {
        let e = try Editor(), m = e.model
        let a = Annotation(kind: .rectangle, start: CGPoint(x: 100, y: 30), end: CGPoint(x: 160, y: 60), filled: true)
        let b = Annotation(kind: .rectangle, start: CGPoint(x: 220, y: 200), end: CGPoint(x: 290, y: 240), filled: true)
        e.step { m.state.annotations = [a, b]; m.commit("Essai") }
        e.step { m.pick(.select) }
        // Lâchée à 3 points du bord gauche de l'autre : elle s'y cale.
        e.step { e.driver.drag(CGPoint(x: 250, y: 220), CGPoint(x: 133, y: 193)) }
        #expect(m.state.annotations[1].frame.minX == 100 && m.state.annotations[1].frame.minY == 173)
    }

    @Test func thePotFillsAndCanBeAdjusted() async throws {
        let e = try Editor(), m = e.model
        func settle(_ body: () -> Void) async { m.undo.beginUndoGrouping(); body(); await m.finishFill(); m.undo.endUndoGrouping() }
        let box = Annotation(kind: .rectangle, start: CGPoint(x: 50, y: 50), end: CGPoint(x: 150, y: 120), color: .black, lineWidth: 4)
        e.step { m.state.annotations = [box]; m.commit("Essai") }
        e.step { m.pick(.fill) }
        await settle { e.driver.click(CGPoint(x: 100, y: 80)) }
        #expect(m.state.annotations.count == 2 && m.selected?.kind == .fill && m.selected?.frame.width ?? 0 < 101)
        #expect(m.store.load().first?.state == m.state)
        // « Dans toute l'image » reprend le même point, et garde un seul remplissage.
        await settle { var s = m.style; s.outside = true; m.setStyle(s, final: false); m.refill() }
        #expect(m.state.annotations.count == 2 && m.selected?.frame.width ?? 0 > 390)
        e.step { var s = m.style; s.color = .blue; m.setStyle(s) }
        #expect(m.selected?.color == .blue && m.selected?.frame.width ?? 0 > 390)
        m.undo.undo(); m.undo.undo()
        #expect(m.state.annotations.last?.frame.width ?? 999 < 101)
        // Deux clics de suite donnent deux remplissages.
        e.step { m.state.annotations = [box]; m.commit("Essai") }
        await settle { e.driver.click(CGPoint(x: 100, y: 80)); e.driver.click(CGPoint(x: 10, y: 10)) }
        #expect(m.state.annotations.filter { $0.kind == .fill }.count == 2)
        // Il ne se déplace ni ne se duplique ; ce qu'il entoure reste facile à choisir.
        e.step { m.pick(.select); e.driver.click(CGPoint(x: 20, y: 200)) }
        let fill = try #require(m.selected)
        #expect(fill.kind == .fill)
        e.step { e.driver.drag(CGPoint(x: 20, y: 200), CGPoint(x: 60, y: 260)); m.selection = fill.id; e.driver.key(124); m.duplicateSelection() }
        #expect(m.state.annotations.count == 3 && m.state.annotations.first { $0.id == fill.id }?.frame == fill.frame)
        e.step { e.driver.click(CGPoint(x: 50, y: 85)) }
        #expect(m.selected?.kind == .rectangle)
    }

    @Test func aHiddenAreaIsNotFilled() throws {
        // Un clic sur une zone floutée ne remplit rien, et le dit.
        let e = try Editor(), m = e.model
        var cover = Annotation(kind: .pixelate, start: CGPoint(x: 50, y: 50), end: CGPoint(x: 150, y: 120)); cover.blur = .solid
        e.step { m.state.annotations = [cover]; m.commit("Essai") }
        e.step { m.pick(.fill) }
        e.driver.click(CGPoint(x: 100, y: 80))
        #expect(m.state.annotations.count == 1 && m.notice != nil)
    }

    @Test func presetsKeepSettingsAndShortcuts() throws {
        let (d, clean) = try freshDefaults(); defer { clean() }
        let e = try Editor()
        func load() -> AppModel { AppModel(store: e.model.store, defaults: d, pasteboard: testBoard) }
        let m = load()
        #expect(m.presets == Preset.starters && m.recipe == Recipe())
        m.mode = .scrolling; m.copies = .text; m.effect = .navy; m.timer = CaptureTimer(on: true, seconds: 3); m.useVignette = true; m.showPointer = true
        let p = try #require(m.addPreset())
        #expect(p.recipe == Recipe(mode: .scrolling, vignette: true, pointer: true, copies: .text, timer: CaptureTimer(on: true, seconds: 3), backdrop: .navy) && load().recipe == p.recipe)
        m.renamePreset(p.id, to: "  Pages du client "); m.renamePreset(p.id, to: "  ")
        #expect(load().presets.last?.name == "Pages du client")
        // Son raccourci est déclaré à macOS, gardé, puis libéré avec lui.
        var declared: [Command: Shortcut] = [:]
        let k = m.shortcuts, key = press(kVK_F15, [.control, .option])
        k.declare = { declared = $0; return [] }
        k.record(.preset(p.id)); k.receive(key)
        #expect(declared[.preset(p.id)] == key && load().shortcuts.map[.preset(p.id)] == key && k.command(for: key) == .preset(p.id))
        k.record(.captureScreen); k.receive(key)
        #expect(k.recording != nil) // déjà pris
        k.stopRecording(); k.reset()
        #expect(k.map[.preset(p.id)] == key && k.isStandard)
        m.recipe = Recipe(copies: .none)
        #expect(!m.autoCopy && !m.copiesText && m.copies == .none)
        m.replacePreset(p.id)
        #expect(m.presets.last?.recipe == Recipe(copies: .none) && m.presets.last?.name == "Pages du client")
        m.removePreset(p.id)
        #expect(declared[.preset(p.id)] == nil && load().shortcuts.map[.preset(p.id)] == nil && load().presets == Preset.starters)
    }

    @Test func aCaptureFollowsItsRecipe() async throws {
        let e = try Editor(), m = e.model
        testBoard.clearContents()
        m.add(image: blank(400, 300), scale: 2, title: "Zone", recipe: Recipe(copies: .none, backdrop: .red))
        #expect(m.state.backdrop == Backdrop(tint: .red) && m.store.load().first?.state.backdrop?.tint == .red && testBoard.data(forType: .png) == nil)
        m.add(image: blank(400, 300), scale: 2, title: "Zone", recipe: Recipe(copies: .image, backdrop: .red))
        let png = try #require(testBoard.data(forType: .png)), rep = try #require(NSBitmapImageRep(data: png))
        #expect(rep.pixelsWide == 400 + 2 * 96) // la copie a déjà son fond
        m.add(image: blank(400, 300), scale: 2, title: "Zone", recipe: Recipe())
        #expect(m.state.backdrop == nil)
    }

    @Test func thePanelStaysOnScreenAndCloses() throws {
        let (d, clean) = try freshDefaults(); defer { clean() }
        let e = try Editor(), m = AppModel(store: e.model.store, defaults: d, pasteboard: testBoard)
        var got: Recipe?
        let actions = CapturePanelView.Actions(capture: { got = $0 }, open: {}, quit: {})
        var closed = false
        actions.closing { closed = true }.capture(m.recipe)
        #expect(closed && got == Recipe())
        let frame = CapturePanel.place(under: CGRect(x: 1400, y: 880, width: 30, height: 24), on: CGRect(x: 0, y: 0, width: 1440, height: 900))
        #expect(frame.maxX == 1432 && frame.maxY == 874 && frame.size == CapturePanel.size)
    }

    @Test func theWidgetKeepsItsPlace() throws {
        let (d, clean) = try freshDefaults(); defer { clean() }
        let e = try Editor(), m = AppModel(store: e.model.store, defaults: d, pasteboard: testBoard)
        let screen = try #require(NSScreen.main).visibleFrame, icon = CGRect(x: screen.midX, y: screen.maxY, width: 30, height: 24)
        var shown: [Bool] = []
        func open() -> CapturePanel {
            let w = CapturePanel(defaults: d)
            w.reveal = { shown.append($1) } // rien ne s'affiche pendant l'essai
            w.toggle(model: m, under: icon, on: screen, actions: .init(capture: { _ in }, open: {}, quit: {}))
            return w
        }
        let w = open(), gone = Notification(name: NSWindow.didResignKeyNotification)
        #expect(!w.free && w.panel?.frame == CapturePanel.place(under: icon, on: screen) && shown == [true])
        // Déplacé, il reste ouvert quand on clique ailleurs, et revient sans prendre la main après une capture.
        let spot = CGPoint(x: screen.minX + 40, y: screen.minY + 30)
        w.panel?.setFrameOrigin(spot); w.dropped()
        w.windowDidResignKey(gone); w.closeIfAttached()
        #expect(w.free && w.panel?.frame.origin == spot && w.panel?.level == .floating)
        m.shortcuts.record(.captureScreen)
        w.suspend()
        #expect(w.panel != nil && m.shortcuts.recording == nil) // les raccourcis de capture remarchent
        w.resume()
        #expect(shown == [true, false])
        w.close()
        w.resume()
        #expect(w.panel == nil && shown.count == 2)
        // Il se rouvre là où on l'a laissé, puis peut reprendre sa place sous l'icône.
        let again = open()
        #expect(again.free && again.panel?.frame.origin == spot)
        again.attach()
        #expect(!again.free && again.panel?.frame == CapturePanel.place(under: icon, on: screen))
        again.suspend()
        #expect(again.panel == nil && !CapturePanel(defaults: d).free)
    }

    @Test func theWindowOpensTheWidget() throws {
        let (d, clean) = try freshDefaults(); defer { clean() }
        let e = try Editor(), m = AppModel(store: e.model.store, defaults: d, pasteboard: testBoard)
        let screen = try #require(NSScreen.main).visibleFrame, icon = CGRect(x: screen.midX, y: screen.maxY, width: 30, height: 24)
        let window = CGRect(x: screen.minX + 60, y: screen.minY + 10, width: 990, height: 700), w = CapturePanel(defaults: d)
        w.reveal = { _, _ in }
        func press() { w.launch(model: m, over: window, under: icon, on: screen, actions: .init(capture: { _ in }, open: {}, quit: {})) }
        #expect(!m.widgetOpen)
        press()
        // Il reste ouvert quand on revient à la fenêtre ; le même bouton le ferme.
        w.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        let f = try #require(w.panel).frame
        #expect(m.widgetOpen && w.free && screen.contains(f))
        let spot = CGPoint(x: screen.minX + 25, y: screen.minY + 35)
        w.panel?.setFrameOrigin(spot); w.dropped()
        w.suspend()
        #expect(m.widgetOpen) // seulement effacé le temps d'une capture
        w.resume(); press()
        #expect(!m.widgetOpen && w.panel == nil)
        press()
        #expect(m.widgetOpen && w.panel?.frame.origin == spot)
        w.close()
        #expect(!m.widgetOpen)
    }

    @Test func theWidgetNeverLeavesTheScreens() {
        let one = CGRect(x: 0, y: 0, width: 1440, height: 875), two = CGRect(x: 1440, y: 0, width: 1920, height: 1055), s = CapturePanel.size
        func put(_ x: CGFloat, _ y: CGFloat, _ list: [CGRect]) -> CGPoint { CapturePanel.inside(CGRect(origin: CGPoint(x: x, y: y), size: s), screens: list).origin }
        #expect(put(100, 100, [one, two]) == CGPoint(x: 100, y: 100))
        #expect(put(-300, -200, [one, two]) == .zero)
        #expect(put(1400, 100, [one, two]) == CGPoint(x: 1440, y: 100))
        #expect(put(2500, 900, [one]) == CGPoint(x: 1440 - s.width, y: 875 - s.height)) // deuxième écran débranché
    }

    @Test func importedStampsAreUsed() async throws {
        let e = try Editor(), m = e.model, dir = e.root.appendingPathComponent("Panneaux")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try #require(Renderer.pngData(blank(60, 30), scale: 1)).write(to: dir.appendingPathComponent("stop.png"))
        m.importStamps([dir]); await m.finishImport()
        let one = try #require(m.stampFiles.first)
        #expect(m.notice == "1 tampon importé." && m.stampCategories == ["Panneaux"] && one.name == "stop")
        e.step { m.pick(.stamp); m.use(one) }
        e.step { e.driver.click(CGPoint(x: 200, y: 150)) }
        #expect(abs((m.selected?.frame.width ?? 0) / (m.selected?.frame.height ?? 1) - 2) < 0.01)
        e.step { m.setStamp(.mark(.hand), color: .red); var s = m.style; s.badge = .octagon; m.setStyle(s) }
        #expect(m.selected?.badge == .octagon && m.store.load().first?.state == m.state)
        #expect(AppModel.report(.init()).contains(".zip"))
    }

    @Test func optionsAreRemembered() throws {
        let (d, clean) = try freshDefaults(); defer { clean() }
        let e = try Editor()
        let m = AppModel(store: e.model.store, defaults: d, pasteboard: testBoard)
        #expect(m.autoCopy && !m.useVignette && !m.includeSelf)
        m.includeSelf = true
        #expect(AppModel(store: e.model.store, defaults: d, pasteboard: testBoard).includeSelf)
        m.autoCopy = false
        m.useVignette = true
        #expect(AppModel(store: e.model.store, defaults: d, pasteboard: testBoard).useVignette)
        ExportChoice(format: .jpeg, reduced: true).save(d)
        #expect(AppModel(store: e.model.store, defaults: d, pasteboard: testBoard).autoCopy == false && ExportChoice.saved(d) == ExportChoice(format: .jpeg, reduced: true))
    }

    @Test func controlWheelZoomsUnderThePointer() throws {
        let e = try Editor()
        let canvas = CanvasView(model: e.model)
        let scroll = CanvasScrollView(canvas: canvas)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 500, height: 400), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = scroll
        canvas.refresh(); scroll.documentChanged(); scroll.layoutSubtreeIfNeeded()
        let before = scroll.magnification
        func wheel(_ lines: Int32, _ flags: CGEventFlags) throws {
            let cg = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0))
            cg.flags = flags
            scroll.scrollWheel(with: try #require(NSEvent(cgEvent: cg)))
        }
        try wheel(2, .maskControl)
        let zoomed = scroll.magnification
        #expect(zoomed != before)
        try wheel(-2, .maskControl)
        #expect(abs(scroll.magnification - before) < 0.001)
        try wheel(2, [])
        #expect(abs(scroll.magnification - before) < 0.001) // molette seule : pas de zoom
        for _ in 0..<60 { try wheel(3, .maskCommand); try wheel(3, .maskCommand) }
        #expect(scroll.magnification <= scroll.maxMagnification && scroll.magnification >= scroll.minMagnification)
    }

    @Test func newCalloutIsLargeEnoughToWriteIn() throws {
        let e = try Editor()
        e.model.pick(.callout)
        e.driver.drag(CGPoint(x: 60, y: 280), CGPoint(x: 200, y: 100))
        let tv = try field(e)
        tv.insertText("Ici", replacementRange: NSRange(location: NSNotFound, length: 0))
        e.step { e.model.endTextEditing() }
        let a = try #require(e.model.state.annotations.first)
        #expect(a.frame.width >= 195 && a.frame.height >= 90 && a.frame.width <= 201)
        // Le texte est centré en hauteur, et le reste quand on l'écrit de nouveau.
        #expect(a.textTop > a.padding.height)
        e.driver.click(a.start, clicks: 2)
        #expect(try field(e).textContainerInset.height == a.textTop)
        e.step { e.model.endTextEditing() }
        // Une taille de texte choisie à la main est respectée.
        e.model.selection = nil
        var s = e.model.style; s.fontSize = 24; e.model.setStyle(s)
        #expect(e.model.sizeChosen == [.callout])
    }

    @Test func calloutGrowsWithTheMouse() throws {
        let e = try Editor()
        e.model.pick(.callout)
        let tip = CGPoint(x: 40, y: 270)
        e.driver.drag(tip, CGPoint(x: 150, y: 100))
        try field(e).insertText("Ici", replacementRange: NSRange(location: NSNotFound, length: 0))
        // Pendant la saisie, le coin se tire alors que le champ de texte est posé dessus.
        let tv = try field(e)
        let corner = CGPoint(x: tv.frame.minX, y: tv.frame.minY)
        #expect(e.canvas.hitTest(e.canvas.convert(CGPoint(x: corner.x + 3, y: corner.y + 3), to: e.canvas.superview)) === e.canvas)
        #expect(e.canvas.hitTest(e.canvas.convert(CGPoint(x: 150, y: 100), to: e.canvas.superview)) === tv)
        e.driver.drag(corner, CGPoint(x: 60, y: 30))
        #expect(try field(e) === tv && e.driver.window.firstResponder === tv)
        tv.insertText(" et là", replacementRange: NSRange(location: NSNotFound, length: 0))
        e.step { e.model.endTextEditing() }
        let a = try #require(e.model.state.annotations.first)
        #expect(a.text == "Ici et là" && a.end == tip)
        #expect(abs(a.frame.minX - 60) < 0.01 && abs(a.frame.minY - 30) < 0.01)

        // Une fois posée : le bas descend, le haut et la largeur ne bougent pas.
        e.step { e.driver.drag(CGPoint(x: a.frame.midX, y: a.frame.maxY), CGPoint(x: a.frame.midX, y: a.frame.maxY + 40)) }
        let b = try #require(e.model.state.annotations.first)
        #expect(abs(b.frame.height - a.frame.height - 40) < 0.01 && abs(b.frame.minY - a.frame.minY) < 0.01 && b.frame.width == a.frame.width)
        #expect(e.model.store.load().first?.state == e.model.state)
        // Trop rétrécie, elle s'arrête à son texte.
        e.step { e.driver.drag(CGPoint(x: b.frame.maxX, y: b.frame.maxY), CGPoint(x: b.frame.minX + 5, y: b.frame.minY + 5)) }
        let c = try #require(e.model.state.annotations.first)
        #expect(c.textHeight == nil && c.frame.width >= c.fontSize * 3 && c.frame.height > c.fontSize)
        e.step { e.driver.drag(c.start, CGPoint(x: c.start.x + 30, y: c.start.y + 20)) }
        #expect(e.model.state.annotations.first?.start == CGPoint(x: c.start.x + 30, y: c.start.y + 20)) // toujours déplaçable
    }

    /// Image de la saisie d'une bulle agrandie : ONESHOOT_SAISIE=image.png
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ONESHOOT_SAISIE"] != nil))
    func writeCalloutBeingTyped() throws {
        let e = try Editor()
        e.model.pick(.callout)
        e.driver.drag(CGPoint(x: 60, y: 260), CGPoint(x: 200, y: 110))
        let tv = try field(e)
        tv.insertText("À vérifier avant l’envoi au client", replacementRange: NSRange(location: NSNotFound, length: 0))
        e.driver.drag(CGPoint(x: tv.frame.maxX - 4, y: tv.frame.maxY), CGPoint(x: 330, y: 200))
        let rep = try #require(e.canvas.bitmapImageRepForCachingDisplay(in: e.canvas.bounds))
        e.canvas.cacheDisplay(in: e.canvas.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: ProcessInfo.processInfo.environment["ONESHOOT_SAISIE"]!))
    }

    /// Image de la loupe de la pipette : ONESHOOT_LOUPE=image.png
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ONESHOOT_LOUPE"] != nil))
    func writeLens() throws {
        let e = try Editor()
        e.step { e.model.state.annotations = [
            Annotation(kind: .ellipse, start: CGPoint(x: 60, y: 100), end: CGPoint(x: 220, y: 240), color: .orange, filled: true),
            Annotation(kind: .text, start: CGPoint(x: 90, y: 150), end: .zero, color: .blue, text: "Bonjour", fontSize: 28)] }
        e.model.togglePicking()
        e.canvas.lens = CGPoint(x: 87, y: 151)
        let rep = try #require(e.canvas.bitmapImageRepForCachingDisplay(in: e.canvas.bounds))
        e.canvas.cacheDisplay(in: e.canvas.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: ProcessInfo.processInfo.environment["ONESHOOT_LOUPE"]!))
    }

    @Test func brushFollowsTheMouse() throws {
        let e = try Editor()
        e.model.pick(.pixelate)
        var s = e.model.style; s.area = .brush; s.lineWidth = 20; e.model.setStyle(s)
        e.step { e.driver.drag(CGPoint(x: 50, y: 50), CGPoint(x: 150, y: 50)) }
        let a = try #require(e.model.state.annotations.first)
        #expect(a.points.first == CGPoint(x: 50, y: 50) && a.points.last == CGPoint(x: 150, y: 50))
        #expect(a.frame == CGRect(x: 40, y: 40, width: 120, height: 20))
        e.step { e.driver.click(CGPoint(x: 200, y: 200)) }
        #expect(e.model.state.annotations.count == 1) // un simple clic ne peint rien
        e.model.pick(.select)
        e.step { e.driver.drag(CGPoint(x: 100, y: 50), CGPoint(x: 100, y: 90)) }
        #expect(e.model.state.annotations.first?.frame == CGRect(x: 40, y: 80, width: 120, height: 20))
        #expect(e.model.store.load().first?.state == e.model.state)
    }

    @Test func duplicateKeepsTheOriginal() throws {
        let e = try Editor()
        e.model.pick(.number)
        e.step { e.driver.click(CGPoint(x: 50, y: 60)) }
        e.step { e.model.duplicateSelection() }
        #expect(e.model.state.annotations.map(\.text) == ["1", "2"])
        #expect(e.model.state.annotations[1].start == CGPoint(x: 66, y: 76) && e.model.selection == e.model.state.annotations[1].id)
        e.model.undo.undo()
        #expect(e.model.state.annotations.map(\.text) == ["1"])
        // Une bulle emmène sa pointe.
        let c = Annotation(kind: .callout, start: CGPoint(x: 100, y: 50), end: CGPoint(x: 40, y: 90), text: "Ici")
        let d = c.duplicated(in: [c])
        #expect(d.start == CGPoint(x: 116, y: 66) && d.end == CGPoint(x: 56, y: 106) && d.id != c.id)
    }

    @Test func frontAndBack() throws {
        let e = try Editor()
        for x in [20, 120, 220] { e.step { e.driver.drag(CGPoint(x: x, y: 40), CGPoint(x: x + 50, y: 90)) } }
        let ids = e.model.state.annotations.map(\.id)
        #expect(!e.model.canReorder(front: true) && e.model.canReorder(front: false))
        e.step { e.model.reorder(front: false) }
        #expect(e.model.state.annotations.map(\.id) == [ids[2], ids[0], ids[1]] && e.model.selection == ids[2])
        e.step { e.model.reorder(front: true) }
        #expect(e.model.state.annotations.map(\.id) == ids)
        // Seul floutage de l'image : il n'a personne devant qui passer.
        e.model.pick(.pixelate)
        e.step { e.driver.drag(CGPoint(x: 20, y: 150), CGPoint(x: 90, y: 200)) }
        #expect(!e.model.canReorder(front: true) && !e.model.canReorder(front: false))
    }

    @Test func myStylesAreSavedPerTool() throws {
        let name = "oneshoot-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let e = try Editor()
        let m = AppModel(store: e.model.store, defaults: defaults, pasteboard: testBoard)
        m.pick(.arrow)
        let mine = Style(color: .green, lineWidth: 9)
        m.setStyle(mine)
        m.saveStyle()
        #expect(!m.canSaveStyle) // déjà gardé
        m.setStyle(Style(color: .black))
        let again = AppModel(store: e.model.store, defaults: defaults, pasteboard: testBoard)
        #expect(again.styles(for: .arrow) == [mine] && again.styles(for: .text).isEmpty)
        again.pick(.arrow)
        again.apply(mine)
        #expect(again.style == mine)
        again.removeStyle(mine, for: .arrow)
        #expect(AppModel(store: e.model.store, defaults: defaults, pasteboard: testBoard).styles(for: .arrow).isEmpty)
    }

    @Test func seesThatTheAppWasReplaced() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("oneshoot-\(UUID().uuidString)")
        let next = file.appendingPathExtension("neuf")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("a".utf8).write(to: file)
        try Data("a".utf8).write(to: next)
        let app = LaunchedFile(path: file.path)
        #expect(!app.replaced)
        _ = try FileManager.default.replaceItemAt(file, withItemAt: next)
        #expect(app.replaced)
    }

    @Test func timerIsRemembered() throws {
        let name = "oneshoot-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let e = try Editor()
        let m = AppModel(store: e.model.store, defaults: defaults, pasteboard: testBoard)
        #expect(m.timer == CaptureTimer(on: false, seconds: 5))
        m.timer.on = true
        m.timer.seconds = 10
        #expect(AppModel(store: e.model.store, defaults: defaults, pasteboard: testBoard).timer == CaptureTimer(on: true, seconds: 10))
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

    @Test func arrowsAndMAdjustTheReticle() throws {
        let screen = try #require(NSScreen.screens.first)
        var got: CGRect?, chosen: [Reticle.Style] = [], warps: [CGPoint] = []
        let d = overlay(screen, []) { if case .region(_, let r) = $0 { got = r } }
        let view = try #require(d.view as? OverlayView)
        view.warp = { warps.append($0) } // surtout ne pas bouger la vraie souris
        view.changeReticle = { chosen.append($0.style) }
        let h = screen.frame.height
        d.press(CGPoint(x: 100, y: h - 100), dragTo: CGPoint(x: 200, y: h - 180))
        d.key(124); d.key(124); d.key(125) // deux à droite, un en bas
        #expect(warps.last == CGPoint(x: 1202, y: 381)) // l'écran d'essai commence à (1000, 200)
        view.mouseUp(with: NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: d.window.windowNumber,
                                              context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!)
        #expect(got == CGRect(x: 100, y: 100, width: 102, height: 81))
        let m = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: d.window.windowNumber,
                                 context: nil, characters: "m", charactersIgnoringModifiers: "m", isARepeat: false, keyCode: 41)!
        for _ in 0..<4 { view.keyDown(with: m) }
        #expect(chosen == [.target, .cross, .corners, .lines]) // on revient au premier
    }

    @Test func loupeCentersThePixelUnderThePointer() throws {
        let screen = try #require(NSScreen.screens.first)
        let size = screen.frame.size, w = Int(size.width), h = Int(size.height)
        // Au milieu, puis dans deux coins, où une partie de la loupe sort de l'image.
        for (target, zoomed) in zip([(w / 2, h / 3), (0, 0), (w - 1, h - 1)], Reticle.Size.allCases) {
            let shot = ScreenShot(screen: screen, image: checker(w, h, blue: target), scale: 1, bounds: CGRect(origin: .zero, size: size))
            let view = OverlayView(shot: shot, windows: [], reticle: Reticle(size: zoomed), pickScreen: {}, finish: { _ in })
            view.pointerMoved(to: CGPoint(x: CGFloat(target.0) + 0.5, y: size.height - CGFloat(target.1) - 0.5))
            let loupe = try #require(view.layer?.sublayers?.last)
            #expect(!loupe.isHidden)
            #expect(view.bounds.contains(loupe.frame))
            let picture = try #require(loupe.sublayers?.first)
            let image = picture.contents as! CGImage
            let zoom = zoomed.loupeZoom, middle = loupe.bounds.midX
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
        let view = CountdownView(frame: CGRect(origin: .zero, size: Countdown.size)) { cancelled = true }
        let d = Driver(view, size: view.frame.size)
        view.show(5)
        for label in [view.number, view.hint] { #expect(label.intrinsicContentSize.width <= label.frame.width) }
        view.show(10)
        #expect(view.number.stringValue == "10" && view.number.intrinsicContentSize.width <= view.number.frame.width)
        d.click(CGPoint(x: 100, y: 20))
        #expect(cancelled)
    }

    @Test func countdownSitsBesideTheRegion() throws {
        let area = CGRect(x: 100, y: 50, width: 1000, height: 700)
        for r in [CGRect(x: 300, y: 300, width: 200, height: 100), CGRect(x: 300, y: 600, width: 200, height: 150), CGRect(x: 1050, y: 60, width: 50, height: 50),
                  CGRect(x: 100, y: 50, width: 600, height: 700), CGRect(x: 500, y: 50, width: 600, height: 700)] {
            let badge = CGRect(origin: Countdown.place(beside: r, in: area), size: Countdown.size)
            #expect(area.contains(badge) && !badge.intersects(r), "\(r)")
        }
        // Zone qui remplit l'écran : le décompte va dedans, mais reste visible.
        #expect(area.contains(CGRect(origin: Countdown.place(beside: area, in: area), size: Countdown.size)))

        // Zone en haut à gauche de l'écran : même endroit une fois convertie.
        let screen = try #require(NSScreen.screens.first)
        let shot = ScreenShot(screen: screen, image: blank(20, 20), scale: 2, bounds: CGRect(origin: CGPoint(x: 1000, y: 200), size: screen.frame.size))
        let expected = CGRect(x: screen.frame.minX + 10, y: screen.frame.maxY - 20 - 40, width: 30, height: 40)
        #expect(Selection.region(shot, CGRect(x: 10, y: 20, width: 30, height: 40)).area == expected)
        let w = WindowInfo(id: 1, app: "", title: "", frame: CGRect(x: 1010, y: 220, width: 30, height: 40))
        #expect(Selection.window(shot, w).area == expected)
        #expect(Selection.screen(shot).area == nil)
    }

    /// Aperçu à regarder : ONESHOOT_APERCU=image.png:sortie.png
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ONESHOOT_APERCU"] != nil)) func writeOverlayPreview() async throws {
        let began = Date()
        #expect(await Countdown().run(seconds: 1, around: CGRect(x: 300, y: 300, width: 300, height: 200), on: try #require(NSScreen.screens.first)))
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

    @Test func oneShootItselfIsAChoice() throws {
        #expect(CaptureMode.allCases.contains(.itself) && CaptureMode.itself.command == .captureSelf && Command.captureSelf.isGlobal && Command.captureSelf.standard == nil)
        let r = Recipe(mode: .itself, copies: .none), back = try JSONDecoder().decode(Recipe.self, from: JSONEncoder().encode(r))
        #expect(back == r)
        // Un mode d'une version plus récente : le reste du préréglage est gardé.
        let odd = try JSONDecoder().decode(Recipe.self, from: Data(#"{"mode":"plus tard","copies":"text"}"#.utf8))
        #expect(odd.mode == .interactive && odd.copies == .text)
    }

    /// Écrans de l'app à regarder : ONESHOOT_VUES=bibliothèque:dossier
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ONESHOOT_VUES"] != nil)) func writeScreens() async throws {
        let paths = try #require(ProcessInfo.processInfo.environment["ONESHOOT_VUES"]).split(separator: ":").map(String.init)
        let english = ProcessInfo.processInfo.environment["ONESHOOT_LANGUE"] == "en", suite = "oneshoot-vues" + (english ? "-en" : "")
        if english { Language.current = .en } // à lancer seul : la langue vaut pour tous les essais
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = AppModel(store: try CaptureStore(root: URL(fileURLWithPath: paths[0])), defaults: defaults, pasteboard: testBoard)
        func shoot(_ name: String, _ view: some View, _ size: CGSize) async throws {
            let host = NSHostingView(rootView: view)
            host.appearance = NSAppearance(named: .aqua)
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.contentView = host
            host.frame = CGRect(origin: .zero, size: size)
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(500)) // vignettes
            host.layoutSubtreeIfNeeded()
            let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try #require(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: paths[1]).appendingPathComponent("\(name).png"))
        }
        let size = CGSize(width: 1240, height: 820)
        if let first = model.captures.first, !first.isFavorite { model.toggleFavorite(first.id) }
        try await shoot("options-general", CaptureOptions(model: model, keys: model.shortcuts, page: .general) { _ in }.background(Color.white), CGSize(width: 420, height: 520))
        try await shoot("bibliotheque", RootView(model: model) { _ in }, size)
        if let c = model.captures.first {
            model.open(c.id); model.pick(.select)
            let f = model.sheet
            model.setZone(CGRect(x: f.minX + f.width * 0.2, y: f.minY + f.height * 0.25, width: f.width * 0.4, height: f.height * 0.35))
            try await shoot("zone", RootView(model: model) { _ in }, size)
            model.setZone(nil); model.tab = .library
        }
        model.timer.on = true
        try await shoot("options", CaptureOptions(model: model, keys: model.shortcuts) { _ in }.background(Color.white), CGSize(width: 320, height: 560))
        model.recipe = Recipe(timer: CaptureTimer(on: true, seconds: 5))
        let holderName = "oneshoot-\(UUID().uuidString)", holderDefaults = try #require(UserDefaults(suiteName: holderName))
        defer { holderDefaults.removePersistentDomain(forName: holderName) }
        model.shortcuts.record(.preset(model.presets[1].id)); model.shortcuts.receive(Shortcut(kVK_ANSI_7, [.control, .shift]))
        try await shoot("panneau", CapturePanelView(model: model, keys: model.shortcuts, holder: CapturePanel(defaults: holderDefaults), actions: .init(capture: { _ in }, open: {}, quit: {})), CapturePanel.size)
        model.mode = .itself
        try await shoot("panneau-app", CapturePanelView(model: model, keys: model.shortcuts, holder: CapturePanel(defaults: holderDefaults), actions: .init(capture: { _ in }, open: {}, quit: {})), CapturePanel.size)
        model.mode = .interactive
        holderDefaults.set("{10, 10}", forKey: "placeWidget")
        try await shoot("panneau-nom", CapturePanelView(model: model, keys: model.shortcuts, holder: CapturePanel(defaults: holderDefaults), actions: .init(capture: { _ in }, open: {}, quit: {}), renaming: model.presets[0].id), CapturePanel.size)
        try await shoot("mire", CaptureOptions(model: model, keys: model.shortcuts, page: .reticle) { _ in }.background(Color.white), CGSize(width: 320, height: 580))
        // L'écran de capture avec chaque mire, sur une image réelle agrandie à la taille de l'écran.
        if let screen = NSScreen.screens.first, let rec = model.captures.first, let img = model.store.original(rec.id) {
            let size = screen.frame.size, full = CGRect(origin: .zero, size: size)
            func canvas() -> CGContext { CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                                   space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)! }
            let bg = canvas(); bg.draw(img, in: full)
            let shot = ScreenShot(screen: screen, image: bg.makeImage()!, scale: 1, bounds: full)
            for style in Reticle.Style.allCases {
                let r = Reticle(style: style)
                let d = Driver(OverlayView(shot: shot, windows: [], reticle: r, pickScreen: {}, finish: { _ in }), size: size)
                let p = CGPoint(x: size.width * 0.55, y: size.height * 0.45)
                d.press(CGPoint(x: size.width * 0.25, y: size.height * 0.8), dragTo: p)
                let ctx = canvas()
                d.view.layer?.render(in: ctx)
                r.draw(at: p, in: ctx) // le pointeur, que le système dessine à part
                try #require(NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:]))
                    .write(to: URL(fileURLWithPath: paths[1]).appendingPathComponent("capture-\(style.rawValue).png"))
            }
        }
        model.shortcuts.record(.tool(.text))
        try await shoot("raccourcis", CaptureOptions(model: model, keys: model.shortcuts, page: .shortcuts) { _ in }.background(Color.white), CGSize(width: 320, height: 540))
        model.shortcuts.stopRecording()
        for rec in model.captures {
            model.open(rec.id)
            model.pick(rec.title == "Zone" ? .callout : .pixelate)
            let start = model.style
            for (i, c) in [RGBA.red, .blue, .green, .yellow, .black].enumerated() {
                var s = start
                s.color = c
                s.callout = CalloutStyle.allCases[i % 4]
                s.blur = BlurMode.allCases[i % 3]
                s.area = [.brush, .rectangle, .oval, .brush, .brush][i]
                model.setStyle(s)
                model.saveStyle()
            }
            if rec.title != "Plein écran" { model.selection = model.state.annotations.last?.id }
            model.hinted = rec.title == "Plein écran" ? .select : .arrow
            try await shoot("editeur-\(rec.title)", RootView(model: model) { _ in }, rec.title == "Plein écran" ? CGSize(width: 990, height: 600) : size)
        }
        if let rec = model.captures.first(where: { $0.title == "Zone" }) {
            model.open(rec.id); model.hinted = nil
            model.pick(.crop); model.extend(.right); model.extend(.bottom)
            try await shoot("feuille", RootView(model: model) { _ in }, size)
            model.resetCrop(); model.startCut()
            model.band = model.fullRect.height * 0.4...model.fullRect.height * 0.6
            try await shoot("bande", RootView(model: model) { _ in }, size)
            model.stopCut()
            model.cancelCrop()
            // Projecteur sur fond marine, sans rien enregistrer dans la bibliothèque d'essai.
            var spot = Annotation(kind: .pixelate, start: CGPoint(x: 130, y: 20), end: CGPoint(x: 330, y: 190))
            spot.blur = .shade; spot.outside = true
            let kept = model.state
            model.state.annotations.append(spot)
            model.state.backdrop = Backdrop()
            try await shoot("fond", RootView(model: model) { _ in }, size)
            await model.finishReading()
            model.state.annotations = [Annotation(kind: .highlight, start: CGPoint(x: 20, y: 640), end: CGPoint(x: 700, y: 740), color: .yellow).following(model.textLines())]
            var bent = Annotation(kind: .arrow, start: CGPoint(x: 120, y: 120), end: CGPoint(x: 820, y: 300), color: .red, lineWidth: 6)
            bent.via = [CGPoint(x: 330, y: 330), CGPoint(x: 590, y: 110)]
            var tapered = bent.moved(dx: 0, dy: 230); tapered.arrow = .taper; tapered.color = .blue
            let marked = model.state.annotations
            model.state.annotations = [tapered, bent]; model.pick(.select); model.selection = bent.id
            try await shoot("fleche", RootView(model: model) { _ in }, size)
            func put(_ s: Stamp, _ c: RGBA, _ x: CGFloat, _ y: CGFloat, _ side: CGFloat) -> Annotation {
                var a = Annotation(kind: .stamp, start: .zero, end: .zero, color: c); a.stamp = s
                return a.stamped(at: CGPoint(x: x, y: y), side: side)
            }
            if let logo = Stamp.picture(from: URL(fileURLWithPath: "Resources/olorun-logo.png")) {
                var list = [put(.words("Validé"), .green, 250, 200, 150), put(.words("Confidentiel"), .red, 600, 330, 170), put(.words("À revoir"), .yellow, 250, 420, 130), put(.picture(logo), .black, 780, 690, 150)]
                for (i, k) in Mark.rows[0].enumerated() { list.append(put(.mark(k), k.tint, 420 + CGFloat(i) * 80, 160, 64)) }
                model.state.annotations = list
                model.pick(.stamp)
                try await shoot("tampons", RootView(model: model) { _ in }, size)
                model.selection = list[0].id
                try await shoot("tampon-choisi", RootView(model: model) { _ in }, CGSize(width: 1240, height: 1240))
                model.state.annotations = Mark.rows.enumerated().flatMap { y, row in row.enumerated().map { x, k in put(.mark(k), k.tint, 150 + CGFloat(x) * 140, 60 + CGFloat(y) * 100, 88) } }
                model.selection = nil; model.setStamp(.mark(.check), color: .green); model.allMarks = true
                try await shoot("symboles", RootView(model: model) { _ in }, CGSize(width: 1240, height: 1240))
                model.allMarks = false; model.setStamp(.mark(.cart), color: .blue)
                try await shoot("symboles-repli", RootView(model: model) { _ in }, CGSize(width: 1240, height: 1000))
                // Tous les fonds, puis les dessins ajoutés, puis des tampons importés.
                let sample: [Mark] = [.warning, .hand, .check, .cross, .trophy, .lock]
                model.state.annotations = Badge.allCases.enumerated().flatMap { y, b in sample.enumerated().map { x, k in
                    var a = put(.mark(k), k.tint, 60 + CGFloat(x) * 80, 45 + CGFloat(y) * 84, 72); a.badge = b; return a } }
                    + Mark.rows[8...].joined().enumerated().map { i, k in put(.mark(k), k.tint, 620 + CGFloat(i % 4) * 100, 80 + CGFloat(i / 4) * 110, 92) }
                let pack = FileManager.default.temporaryDirectory.appendingPathComponent("icones-\(UUID().uuidString)/Panneaux")
                try FileManager.default.createDirectory(at: pack, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: pack.deletingLastPathComponent()) }
                for (k, b) in [(Mark.warning, Badge.triangle), (.hand, .octagon), (.trophy, .bare), (.check, .seal), (.sync, .ring), (.skull, .square)] {
                    let i = Swatch.stamp(.mark(k), k.tint, CGSize(width: 200, height: 200), badge: b)
                    try #require(i.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:])).write(to: pack.appendingPathComponent("\(k.rawValue).png"))
                }
                model.importStamps([pack]); await model.finishImport(); model.notice = nil
                model.setStamp(.mark(.hand), color: .red); var octagon = model.style; octagon.badge = .octagon; model.setStyle(octagon)
                try await shoot("fonds", RootView(model: model) { _ in }, CGSize(width: 1240, height: 1300))
                try await shoot("tampons-990", RootView(model: model) { _ in }, CGSize(width: 990, height: 700))
                octagon.badge = .disc; model.setStyle(octagon)
                // Pot de peinture sur une vraie capture.
                model.state.annotations = []; model.pick(.fill)
                model.fill(at: CGPoint(x: 160, y: 470)); await model.finishFill()
                model.fill(at: CGPoint(x: 700, y: 400)); await model.finishFill()
                try await shoot("remplir", RootView(model: model) { _ in }, CGSize(width: 990, height: 820))
                model.selection = nil; model.pick(.stamp)
            }
            var pen = Annotation(kind: .pen, start: .zero, end: .zero, color: .red, lineWidth: 6)
            pen.points = (0...60).map { i in let t = CGFloat(i) / 60 * 2.1 * .pi; return CGPoint(x: 330 + 92 * cos(t - 2) + CGFloat(i) * 0.15, y: 452 + 34 * sin(t - 2)) }
            var under = pen; under.id = UUID(); under.color = .blue; under.dashed = true
            under.points = (0...50).map { i in CGPoint(x: 130 + CGFloat(i) * 5, y: 640 + 6 * sin(CGFloat(i) / 3)) }
            var glass = Annotation(kind: .loupe, start: CGPoint(x: 560, y: 270), end: CGPoint(x: 640, y: 455), color: .red, lineWidth: 3)
            glass.loupeSide = 210
            var square = glass; square.id = UUID(); square.start = CGPoint(x: 250, y: 260); square.end = CGPoint(x: 210, y: 92); square.rounded = true; square.zoom = 3; square.color = .blue; square.loupeSide = 170
            model.state.annotations = [pen, under, glass, square]
            model.pick(.select); model.selection = glass.id
            model.copyStyle()
            try await shoot("loupe-choisie", RootView(model: model) { _ in }, CGSize(width: 990, height: 900))
            model.pick(.pen)
            try await shoot("crayon", RootView(model: model) { _ in }, CGSize(width: 1240, height: 1000))
            let beforeHiding = model.state
            var secret = Annotation(kind: .pixelate, start: CGPoint(x: 230, y: 480), end: CGPoint(x: 420, y: 540), color: .black)
            secret.blur = .solid
            model.state.annotations = [secret]
            model.pick(.pixelate)
            try await shoot("effacer", RootView(model: model) { _ in }, CGSize(width: 1240, height: 1000))
            model.state = beforeHiding
            var zone = Annotation(kind: .text, start: CGPoint(x: 120, y: 150), end: .zero, color: .blue, text: "Une zone d’écriture tracée à la souris : le texte passe seul à la ligne.", fontSize: 26)
            zone.textWidth = 330; zone.look = .box; zone.align = .center; zone.italic = true
            var pale = Annotation(kind: .text, start: CGPoint(x: 560, y: 180), end: .zero, color: .red, text: "Opacité 50 %", fontSize: 34)
            pale.opacity = 0.5; pale.underline = true
            var georgia = Annotation(kind: .text, start: CGPoint(x: 560, y: 280), end: .zero, color: .black, text: "Georgia, maigre", fontSize: 34)
            georgia.family = "Georgia"; georgia.bold = false; georgia.look = .plain
            var disc = Annotation(kind: .ellipse, start: CGPoint(x: 560, y: 380), end: CGPoint(x: 800, y: 480), color: .green, filled: true)
            disc.opacity = 0.4
            model.state.annotations = [zone, pale, georgia, disc]
            model.pick(.select); model.selection = zone.id
            try await shoot("texte", RootView(model: model) { _ in }, CGSize(width: 1240, height: 1100))
            try await shoot("polices", FontList(current: Style(georgia)) { _, _ in }.background(Color.white), CGSize(width: 270, height: 380))
            georgia.color = RGBA(0.45, 0.2, 0.75)
            model.state.annotations[2] = georgia
            model.selection = georgia.id
            try await shoot("pipette", RootView(model: model) { _ in }, CGSize(width: 1240, height: 1100))
            let qr = try #require(CIFilter(name: "CIQRCodeGenerator", parameters: ["inputMessage": Data("https://exemple.test/menu?table=4".utf8)])?.outputImage).transformed(by: CGAffineTransform(scaleX: 14, y: 14))
            let sheet = CIImage(color: .white).cropped(to: qr.extent.insetBy(dx: -300, dy: -160)), own = FileManager.default.temporaryDirectory.appendingPathComponent("oneshoot-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: own) }
            let reader = AppModel(store: try CaptureStore(root: own), defaults: defaults, pasteboard: testBoard)
            reader.add(image: try #require(CIContext().createCGImage(qr.composited(over: sheet), from: sheet.extent)), scale: 2, title: "Carte du restaurant")
            reader.readCodes()
            await reader.finishCodes()
            try await shoot("code", RootView(model: reader) { _ in }, CGSize(width: 1240, height: 1000))
            model.pick(.pixelate)
            try await shoot("floutage", RootView(model: model) { _ in }, CGSize(width: 1240, height: 1000))
            model.state.annotations = marked
            model.pick(.highlight)
            try await shoot("surligneur", RootView(model: model) { _ in }, size)
            model.state.annotations = kept.annotations + [spot]
            model.pick(.pixelate); model.setBlur(.shade)
            try await shoot("ombre", RootView(model: model) { _ in }, size)
            model.setBlur(.mosaic); model.state = kept
        }
        if let rec = model.captures.first(where: { $0.title == "Zone" }) {
            model.open(rec.id)
            let kept = model.state
            var list: [Annotation] = []
            for (i, q) in QuickStyle.arrows.enumerated() {
                var a = Annotation(kind: .arrow, start: CGPoint(x: 30 + CGFloat(i % 4) * 110, y: 80 + CGFloat(i / 4) * 80), end: CGPoint(x: 110 + CGFloat(i % 4) * 110, y: 30 + CGFloat(i / 4) * 80))
                a = q.applied(to: Style()).applied(to: a); list.append(a)
            }
            for (i, q) in QuickStyle.texts.enumerated() {
                let a = Annotation(kind: .text, start: CGPoint(x: 20 + CGFloat(i % 3) * 160, y: 190 + CGFloat(i / 3) * 50), end: .zero, text: q.name)
                list.append(q.applied(to: Style()).applied(to: a))
            }
            model.state = EditState(annotations: list)
            model.pick(.select)
            model.choose(Set(list[8...10].map(\.id)))
            try await shoot("groupe", RootView(model: model) { _ in }, size)
            model.selection = nil
            for (name, tool) in [("formes", Tool.shape), ("fleches", .arrow), ("textes", .text)] {
                model.pick(tool)
                if tool == .arrow { model.selection = list[4].id }
                try await shoot("galerie-\(name)", RootView(model: model) { _ in }, size)
            }
            model.state = kept
            try await shoot("vignette", VignetteView(model: model, rec: rec, close: {}, edit: {}) { _ in }, Vignette.size)
        }
        let bar = ScrollBar(finish: {}, cancel: {})
        bar.show(.moved, height: 3480)
        let picture = try #require(bar.bitmapImageRepForCachingDisplay(in: bar.bounds))
        bar.layoutSubtreeIfNeeded(); bar.cacheDisplay(in: bar.bounds, to: picture)
        try #require(picture.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: paths[1]).appendingPathComponent("defilement.png"))
        let all = model.inOrder(Set(model.captures.map(\.id)))
        try await shoot("choix", LibraryView(model: model, capture: { _ in }, picked: Set(all.prefix(2))).background(Color.white), CGSize(width: 990, height: 600))
        model.gather(Set(all))
        model.selection = model.state.pictures.last?.id
        try await shoot("plan", RootView(model: model) { _ in }, CGSize(width: 1240, height: 900))
        if let made = model.current { model.bin = { try FileManager.default.removeItem(at: model.store.folder($0)) }; model.delete(made) }
        let before = model.captures
        model.file(Set(all.prefix(2)), in: "Hôtel Ivoire")
        model.file(Set(all.suffix(1)), in: "Banque Atlantique")
        try await shoot("dossiers", LibraryView(model: model, capture: { _ in }, picked: Set(all.prefix(1)), place: .folder("Hôtel Ivoire")).background(Color.white), CGSize(width: 990, height: 600))
        for r in before { model.file([r.id], in: r.project) }
        try await shoot("guide", GuideSheet(model: model, steps: all) {}, CGSize(width: 640, height: 560))
        let texts = ["Ouvrez l’onglet Éditeur, puis choisissez un outil dans la barre.", "Placez une bulle à côté du montant à vérifier.", "Contrôlez que les données sensibles sont bien cachées."]
        let logoFile = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/olorun-logo.png")
        let logo = try #require(NSImage(contentsOf: logoFile)?.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let steps = zip(all, texts).compactMap { id, t in
            model.captures.first { $0.id == id }.flatMap { r in model.store.rendered(r).flatMap { Guide.Step(image: $0, scale: r.scale, text: t) } }
        }
        try #require(Guide.pdf(title: "Annoter une capture", steps: steps, logo: logo)).write(to: URL(fileURLWithPath: paths[1]).appendingPathComponent("guide.pdf"))
    }
}
