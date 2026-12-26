import AppKit
import OneShootCore
import SwiftUI

/// Surface d'édition. Une unité de la vue = un point de la capture ; le zoom vient de la NSScrollView.
final class CanvasView: NSView, NSTextViewDelegate {
    private let model: AppModel

    private enum Handle { case start, end, edge(Grip) }
    private enum Drag {
        case create(Annotation)
        case place(Annotation)
        case callout(Annotation)
        case move(Annotation, from: CGPoint)
        case resize(Annotation, Handle)
        case newCrop(from: CGPoint)
        case moveCrop(CGRect, from: CGPoint)
        case resizeCrop(CGRect, Grip)
    }
    private var drag: Drag?
    private var editing: Annotation?
    private var editor: NSTextView?
    private let textUndo = UndoManager()

    init(model: AppModel) {
        self.model = model
        super.init(frame: .zero)
        setAccessibilityLabel("Zone d’édition de la capture")
    }

    required init?(coder: NSCoder) { fatalError("non utilisé") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Partie de la capture visible : tout pendant un recadrage, sinon la zone recadrée.
    var visible: CGRect { model.tool == .crop ? model.fullRect : (model.state.crop ?? model.fullRect) }
    private var mag: CGFloat { max(0.05, enclosingScrollView?.magnification ?? 1) }

    func refresh() {
        if frame.size != visible.size { setFrameSize(visible.size) }
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
    }

    override func resetCursorRects() {
        addCursorRect(visibleRect, cursor: model.tool == .select ? .arrow : model.tool == .text ? .iBeam : .crosshair)
    }

    // MARK: Dessin

    override func draw(_ dirty: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let image = model.image else { return }
        ctx.saveGState()
        ctx.clip(to: bounds)
        ctx.translateBy(x: -visible.minX, y: -visible.minY)
        ctx.interpolationQuality = .high
        var shown = model.state.annotations.filter { $0.id != editing?.id }
        switch drag {
        case .create(let a), .place(let a), .callout(let a): shown.append(a)
        default: break
        }
        // Pendant la saisie, le champ couvre le corps de la bulle ; la pointe reste visible.
        if let a = written, a.kind == .callout { shown.append(a) }
        Renderer.draw(image: image, size: model.fullRect.size, annotations: shown, in: ctx)

        if model.tool == .crop, let c = model.pendingCrop {
            ctx.setFillColor(CGColor(gray: 0, alpha: 0.5))
            ctx.addRect(model.fullRect); ctx.addRect(c)
            ctx.fillPath(using: .evenOdd)
            ctx.setStrokeColor(.white)
            ctx.setLineWidth(1.5 / mag)
            ctx.stroke(c)
            Grip.all.forEach { drawHandle(at: $0.point(in: c), ctx) }
        } else if let a = model.selected, a.id != editing?.id {
            if a.kind != .arrow {
                ctx.setStrokeColor(Theme.navyNS.cgColor)
                ctx.setLineWidth(1 / mag)
                ctx.setLineDash(phase: 0, lengths: [4 / mag, 3 / mag])
                ctx.stroke(a.frame.insetBy(dx: -2 / mag, dy: -2 / mag))
                ctx.setLineDash(phase: 0, lengths: [])
            }
            handles(of: a).forEach { drawHandle(at: $0.1, ctx) }
        }
        ctx.restoreGState()
    }

    private func drawHandle(at p: CGPoint, _ ctx: CGContext) {
        let r = 4.5 / mag
        let box = CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)
        ctx.setFillColor(.white); ctx.fillEllipse(in: box)
        ctx.setStrokeColor(Theme.navyNS.cgColor); ctx.setLineWidth(1.5 / mag); ctx.strokeEllipse(in: box)
    }

    private func handles(of a: Annotation) -> [(Handle, CGPoint)] {
        switch a.kind {
        case .arrow: return [(.start, a.start), (.end, a.end)]
        case .text, .number: return []
        case .callout: return [(.end, a.end)]
        default: return Grip.all.map { (.edge($0), $0.point(in: a.frame)) }
        }
    }

    // MARK: Souris

    private func point(_ e: NSEvent) -> CGPoint {
        let p = convert(e.locationInWindow, from: nil)
        return CGPoint(x: p.x + visible.minX, y: p.y + visible.minY)
    }
    private func clamp(_ p: CGPoint) -> CGPoint {
        let r = model.fullRect
        return CGPoint(x: max(r.minX, min(r.maxX, p.x)), y: max(r.minY, min(r.maxY, p.y)))
    }
    private func near(_ a: CGPoint, _ b: CGPoint) -> Bool { hypot(a.x - b.x, a.y - b.y) <= 9 / mag }
    private func hit(_ p: CGPoint) -> Annotation? {
        model.state.annotations.last { $0.contains(p, tolerance: 5 / mag) }
    }

    override func mouseDown(with e: NSEvent) {
        let p = point(e)
        if editing != nil { endTextEditing(); return }
        window?.makeFirstResponder(self)
        guard model.image != nil else { return }

        if model.tool == .crop, let c = model.pendingCrop {
            if let edge = Grip.all.first(where: { near($0.point(in: c), p) }) { drag = .resizeCrop(c, edge) }
            else if c.contains(p), c != model.fullRect { drag = .moveCrop(c, from: p) }
            else { drag = .newCrop(from: clamp(p)) }
            return
        }
        // Les poignées de la sélection passent avant l'outil actif.
        if let a = model.selected, let h = handles(of: a).first(where: { near($0.1, p) }) {
            drag = .resize(a, h.0)
            return
        }
        switch model.tool {
        case .select:
            let a = hit(p)
            model.selection = a?.id
            if let a, a.kind.isWritten, e.clickCount == 2 { beginTextEditing(a) } else if let a { drag = .move(a, from: p) }
        case .text:
            if let a = hit(p), a.kind == .text { beginTextEditing(a); return }
            model.selection = nil
            let s = model.style(for: .text)
            beginTextEditing(Annotation(kind: .text, start: p, end: p, color: s.color, fontSize: s.fontSize))
        case .callout:
            // On part de ce qu'on veut montrer et on glisse jusqu'à l'endroit de la bulle.
            if let a = hit(p), a.kind == .callout {
                model.selection = a.id
                if e.clickCount == 2 { beginTextEditing(a) } else { drag = .move(a, from: p) }
                return
            }
            model.selection = nil
            let s = model.style(for: .callout), q = clamp(p)
            drag = .callout(Annotation(kind: .callout, start: q, end: q, color: s.color, text: "Texte", fontSize: s.fontSize))
        case .number:
            // Sur une pastille existante, on la déplace ; ailleurs, on pose la suivante.
            if let a = hit(p), a.kind == .number { model.selection = a.id; drag = .move(a, from: p); return }
            model.selection = nil
            let s = model.style(for: .number), q = clamp(p)
            drag = .place(Annotation(kind: .number, start: q, end: q, color: s.color,
                                     text: String(Annotation.nextNumber(in: model.state.annotations)), fontSize: s.fontSize))
            needsDisplay = true
        default:
            guard let kind = model.toolKind else { return }
            model.selection = nil
            let s = model.style(for: kind), q = clamp(p)
            drag = .create(Annotation(kind: kind, start: q, end: q, color: s.color, lineWidth: s.lineWidth, filled: s.filled))
        }
    }

    override func mouseDragged(with e: NSEvent) {
        autoscroll(with: e)
        let p = point(e), shift = e.modifierFlags.contains(.shift)
        switch drag {
        case .create(var a):
            a.end = clamp(shift ? constrained(p, from: a.start, arrow: a.kind == .arrow) : p)
            drag = .create(a)
        case .place(var a):
            a.start = clamp(p); a.end = a.start
            drag = .place(a)
        case .callout(var a):
            a.start = clamp(p)
            drag = .callout(a)
        case .move(let a, let from):
            model.update(a.moved(dx: p.x - from.x, dy: p.y - from.y))
        case .resize(var a, let h):
            switch h {
            case .start: a.start = shift ? constrained(p, from: a.end, arrow: true) : p
            case .end: a.end = shift ? constrained(p, from: a.start, arrow: true) : p
            case .edge(let edge):
                let r = edge.resize(a.frame, to: p)
                a.start = r.origin; a.end = CGPoint(x: r.maxX, y: r.maxY)
            }
            model.update(a)
        case .newCrop(let s):
            let q = clamp(shift ? constrained(p, from: s, arrow: false) : p)
            let r = CGRect(x: min(s.x, q.x), y: min(s.y, q.y), width: abs(q.x - s.x), height: abs(q.y - s.y))
            if r.width >= 4, r.height >= 4 { model.pendingCrop = r }
        case .moveCrop(let c, let from):
            let full = model.fullRect
            model.pendingCrop = CGRect(x: max(0, min(full.maxX - c.width, c.minX + p.x - from.x)),
                                       y: max(0, min(full.maxY - c.height, c.minY + p.y - from.y)),
                                       width: c.width, height: c.height)
        case .resizeCrop(let c, let edge):
            let r = edge.resize(c, to: clamp(p))
            if r.width >= 4, r.height >= 4 { model.pendingCrop = r }
        case nil: return
        }
        needsDisplay = true
    }

    override func mouseUp(with e: NSEvent) {
        defer { drag = nil; needsDisplay = true }
        switch drag {
        case .create(let a):
            // Un simple clic ne crée rien.
            guard hypot(a.end.x - a.start.x, a.end.y - a.start.y) >= 4 else { return }
            add(a)
        case .place(let a): add(a)
        case .callout(var a):
            // Un simple clic pose la bulle en haut à droite du point montré.
            if hypot(a.end.x - a.start.x, a.end.y - a.start.y) < 8 {
                a.start = CGPoint(x: a.end.x + a.fontSize * 4, y: a.end.y - a.fontSize * 3)
            }
            a.text = ""
            beginTextEditing(a)
        case .move: model.commit("Déplacer")
        case .resize: model.commit("Redimensionner")
        default: break
        }
    }

    private func add(_ a: Annotation) {
        model.state.annotations.append(a)
        model.selection = a.id
        model.commit(model.tool.label)
    }

    // MARK: Clavier

    override func keyDown(with e: NSEvent) {
        let step: CGFloat = e.modifierFlags.contains(.shift) ? 10 : 1
        switch e.keyCode {
        case 51, 117: model.deleteSelection()
        case 36, 76: if model.tool == .crop { model.applyCrop() }
        case 53: if model.tool == .crop { model.pick(.select) } else { model.selection = nil }
        case 123: nudge(-step, 0)
        case 124: nudge(step, 0)
        case 125: nudge(0, step)
        case 126: nudge(0, -step)
        default: super.keyDown(with: e)
        }
    }

    private func nudge(_ dx: CGFloat, _ dy: CGFloat) {
        guard let a = model.selected else { return }
        model.update(a.moved(dx: dx, dy: dy))
        model.commit("Déplacer")
    }

    // MARK: Saisie de texte

    private func beginTextEditing(_ a: Annotation) {
        editing = a
        model.selection = nil
        let tv = NSTextView(frame: .zero)
        tv.isRichText = false
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.delegate = self
        tv.font = a.font
        tv.textColor = a.color.readableInk.nsColor
        tv.insertionPointColor = a.color.readableInk.nsColor
        tv.backgroundColor = a.color.nsColor
        tv.textContainerInset = NSSize(width: a.padding.width, height: a.padding.height)
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = false
        tv.textContainer?.size = NSSize(width: 10_000, height: 10_000)
        tv.string = a.text
        addSubview(tv)
        editor = tv
        sizeEditor()
        window?.makeFirstResponder(tv)
        tv.selectAll(nil)
        needsDisplay = true
    }

    /// Annotation en cours de saisie, avec le texte tapé jusqu'ici.
    private var written: Annotation? {
        guard let tv = editor, var a = editing else { return nil }
        a.text = tv.string.isEmpty || tv.string.hasSuffix("\n") ? tv.string + " " : tv.string
        return a.settled(in: visible)
    }

    private func sizeEditor() {
        guard let tv = editor, let f = written?.frame else { return }
        tv.frame = CGRect(x: f.minX - visible.minX, y: f.minY - visible.minY, width: max(f.width + 4, 40), height: f.height)
    }

    func textDidChange(_ n: Notification) { sizeEditor(); needsDisplay = true }
    func undoManager(for view: NSTextView) -> UndoManager? { textUndo }

    func textView(_ tv: NSTextView, doCommandBy sel: Selector) -> Bool {
        guard sel == #selector(cancelOperation(_:)) else { return false }
        endTextEditing()
        return true
    }

    func endTextEditing() {
        guard var a = editing, let tv = editor else { return }
        // D'abord oublier la saisie : retirer la vue peut rappeler cette méthode.
        editing = nil; editor = nil
        a.text = tv.string.trimmingCharacters(in: .whitespacesAndNewlines)
        a = a.settled(in: visible)
        tv.delegate = nil
        tv.removeFromSuperview()
        textUndo.removeAllActions()
        window?.makeFirstResponder(self)
        let exists = model.state.annotations.contains { $0.id == a.id }
        if a.text.isEmpty { model.state.annotations.removeAll { $0.id == a.id } }
        else if exists { model.update(a) }
        else { model.state.annotations.append(a) }
        if !a.text.isEmpty { model.selection = a.id }
        model.commit(a.kind.tool.label)
        needsDisplay = true
    }
}

/// Garde la capture au centre quand elle est plus petite que la fenêtre.
private final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var r = super.constrainBoundsRect(proposed)
        guard let doc = documentView?.frame else { return r }
        if r.width > doc.width { r.origin.x = (doc.width - r.width) / 2 }
        if r.height > doc.height { r.origin.y = (doc.height - r.height) / 2 }
        return r
    }
}

final class CanvasScrollView: NSScrollView {
    /// Vrai tant que l'utilisateur n'a pas zoomé lui-même.
    private var autoFit = true
    private var lastDoc = CGSize.zero

    init(canvas: CanvasView) {
        super.init(frame: .zero)
        let clip = CenteringClipView()
        clip.drawsBackground = true
        clip.backgroundColor = Theme.canvasNS
        contentView = clip
        documentView = canvas
        hasVerticalScroller = true
        hasHorizontalScroller = true
        autohidesScrollers = true
        allowsMagnification = true
        minMagnification = 0.05
        maxMagnification = 8
        NotificationCenter.default.addObserver(self, selector: #selector(userZoomed),
                                               name: NSScrollView.willStartLiveMagnifyNotification, object: self)
    }

    required init?(coder: NSCoder) { fatalError("non utilisé") }

    @objc private func userZoomed() { autoFit = false }

    override func layout() {
        super.layout()
        if autoFit { fit() }
    }

    func documentChanged() {
        guard let doc = documentView?.frame.size, doc != lastDoc else { return }
        lastDoc = doc
        autoFit = true
        fit()
    }

    private func fit() {
        guard let doc = documentView?.frame.size, doc.width > 0, doc.height > 0, frame.width > 60, frame.height > 60 else { return }
        let m = min(1, (frame.width - 48) / doc.width, (frame.height - 48) / doc.height)
        if abs(m - magnification) > 0.001 { magnification = m }
        documentView?.needsDisplay = true
    }

    func zoom(_ action: AppModel.ZoomAction) {
        autoFit = action == .fit
        switch action {
        case .fit: fit()
        case .actual: magnification = 1
        case .zoomIn: magnification = min(maxMagnification, magnification * 1.25)
        case .zoomOut: magnification = max(minMagnification, magnification / 1.25)
        }
        documentView?.needsDisplay = true
    }
}

struct Canvas: NSViewRepresentable {
    @ObservedObject var model: AppModel

    func makeNSView(context: Context) -> CanvasScrollView {
        let canvas = CanvasView(model: model)
        let scroll = CanvasScrollView(canvas: canvas)
        model.endTextEditing = { [weak canvas] in canvas?.endTextEditing() }
        model.zoom = { [weak scroll] in scroll?.zoom($0) }
        return scroll
    }

    func updateNSView(_ scroll: CanvasScrollView, context: Context) {
        (scroll.documentView as? CanvasView)?.refresh()
        scroll.documentChanged()
    }
}
