import UniformTypeIdentifiers
import AppKit
import OneShootCore
import SwiftUI

/// Surface d'édition. Une unité de la vue = un point de la capture ; le zoom vient de la NSScrollView.
final class CanvasView: NSView, NSTextViewDelegate {
    private let model: AppModel

    private enum Handle {
        case start, end, edge(Grip)
        /// Point de courbure d'une flèche, et endroit à tirer pour en ajouter un.
        case via(Int), bend(Int)
    }
    private enum Drag {
        case create(Annotation)
        case place(Annotation)
        case callout(Annotation)
        case move([Annotation], from: CGPoint)
        /// Cadre tracé dans le vide pour choisir ce qu'il touche, en plus de ce qui l'était déjà.
        case choose(from: CGPoint, to: CGPoint, with: Set<UUID>)
        case band(from: CGFloat)
        case moveZone(CGRect, from: CGPoint), resizeZone(CGRect, Grip)
        /// Zone d'écriture qu'on trace ; un simple clic laisse le texte prendre la place qu'il lui faut.
        case write(from: CGPoint, to: CGPoint)
        case resize(Annotation, Handle)
        case resizeWriting(Annotation, Handle)
        case newCrop(from: CGPoint)
        case moveCrop(CGRect, from: CGPoint)
        case resizeCrop(CGRect, Grip)
    }
    private var drag: Drag?
    private var snap: Snap?
    /// Élément d'un groupe sur lequel on a appuyé : sans déplacement, le clic ne garde que lui.
    private var pressed: UUID?
    private var editing: Annotation?
    private var editor: NSTextView?
    /// Bulle réglée à la souris pendant la saisie : elle reste où l'utilisateur l'a mise.
    private var placedByHand = false
    private let textUndo = UndoManager()
    /// Endroit visé par la pipette, sous sa loupe.
    var lens: CGPoint?
    /// Espace enfoncé : la souris déplace la vue au lieu de dessiner.
    private var handHeld = false { didSet { if handHeld != oldValue { updateCursor() } } }
    private var panFrom: CGPoint?

    init(model: AppModel) {
        self.model = model
        super.init(frame: .zero)
        setAccessibilityLabel(tr("Zone d’édition de la capture"))
        registerForDraggedTypes([.fileURL, .png, .tiff])
    }

    // MARK: Images déposées

    /// Une image glissée survole la feuille.
    private var hovered = false { didSet { if hovered != oldValue { needsDisplay = true } } }

    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation {
        let b = s.draggingPasteboard
        hovered = model.image != nil && AppModel.holdsImages(b)
        return hovered ? .copy : []
    }
    override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation { hovered ? .copy : [] }
    override func draggingExited(_ s: NSDraggingInfo?) { hovered = false }
    override func draggingEnded(_ s: NSDraggingInfo) { hovered = false }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        let p = convert(s.draggingLocation, from: nil)
        return drop(s.draggingPasteboard, at: CGPoint(x: p.x + visible.minX, y: p.y + visible.minY))
    }
    /// Pose les images du presse-papiers de glissement, centrées sur `p`.
    func drop(_ b: NSPasteboard, at p: CGPoint) -> Bool {
        let found = AppModel.images(in: b)
        guard !found.isEmpty else { model.error = tr("Cette image n’a pas pu être ouverte."); return false }
        guard model.put(found, at: p) else { return false }
        window?.makeFirstResponder(self)
        refresh()
        return true
    }

    required init?(coder: NSCoder) { fatalError("non utilisé") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Partie visible : la feuille, ou tout l'espace autour pendant qu'on la règle.
    var visible: CGRect { model.tool == .crop ? model.workspace : model.outer }
    private var mag: CGFloat { max(0.05, enclosingScrollView?.magnification ?? 1) }

    func refresh() {
        if frame.size != visible.size { setFrameSize(visible.size) }
        needsDisplay = true
        updateCursor()
    }

    /// Rond de la taille du pinceau.
    private func brushCursor(_ width: CGFloat) -> NSCursor {
        let d = max(8, min(200, width * mag)), size = NSSize(width: d + 4, height: d + 4)
        let image = NSImage(size: size, flipped: false) { r in
            let ring = NSBezierPath(ovalIn: r.insetBy(dx: 2, dy: 2))
            NSColor.white.setStroke(); ring.lineWidth = 3; ring.stroke()
            Theme.navyNS.setStroke(); ring.lineWidth = 1.5; ring.stroke()
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: size.width / 2, y: size.height / 2))
    }

    // MARK: Pointeur

    /// Pointeur à montrer au point `p` : il annonce ce que ferait un clic.
    func cursor(at p: CGPoint) -> NSCursor {
        if handHeld { return panFrom == nil ? .openHand : .closedHand }
        func of(_ h: Handle) -> NSCursor { if case .edge(let g) = h { return EditCursor.resize(g) } else { return EditCursor.anywhere } }
        if model.picking || model.cutting { return .crosshair }
        if model.tool == .crop, let c = model.pendingCrop {
            if let g = Grip.all.first(where: { near($0.point(in: c), p) }) { return EditCursor.resize(g) }
            return c.contains(p) && !c.contains(model.fullRect) ? .openHand : .crosshair
        }
        if let a = written {
            if let (_, h) = writingHandle(at: p) { return of(h) }
            return a.frame.contains(p) ? .iBeam : .arrow
        }
        if let z = model.zone {
            if let g = zoneGrip(z, at: p) { return EditCursor.resize(g) }
            if z.contains(p) { return .openHand }
        }
        if let a = model.selected, let h = handle(of: a, at: p) { return of(h) }
        if movesSelection(at: p) { return .openHand }
        let blur = model.style(for: .pixelate)
        switch model.tool {
        case .select: return hit(p) == nil ? .arrow : .openHand
        case .text: return .iBeam
        case .callout: return hit(p)?.kind == .callout ? .openHand : .crosshair
        case .number: return hit(p)?.kind == .number ? .openHand : .crosshair
        case .stamp: return hit(p)?.kind == .stamp ? .openHand : .crosshair
        case .pixelate where blur.area == .brush: return brushCursor(blur.lineWidth)
        case .pen: return brushCursor(model.style(for: .pen).lineWidth)
        case .loupe: return hit(p)?.kind == .loupe ? .openHand : .crosshair
        default: return .crosshair
        }
    }

    private func zoneGrip(_ z: CGRect, at p: CGPoint) -> Grip? { Grip.all.first { near($0.point(in: z), p) } }

    /// Avec l'outil Formes ou Flèche, l'élément qu'on vient de tracer se déplace sans changer d'outil.
    private func movesSelection(at p: CGPoint) -> Bool {
        guard model.tool == .shape || model.tool == .arrow, let a = model.selected, a.kind.isShape || a.kind == .arrow else { return false }
        return a.contains(p, tolerance: 5 / mag)
    }

    fileprivate func updateCursor() {
        guard let w = window, w.isKeyWindow, model.image != nil else { return }
        let q = convert(w.mouseLocationOutsideOfEventStream, from: nil)
        guard visibleRect.contains(q) else { return }
        if model.picking {
            lens = CGPoint(x: q.x + visible.minX, y: q.y + visible.minY)
            needsDisplay = true
        }
        switch drag {
        case .move, .moveCrop, .moveZone: NSCursor.closedHand.set()
        case nil: cursor(at: CGPoint(x: q.x + visible.minX, y: q.y + visible.minY)).set()
        default: break // pendant un tirage, le pointeur de départ reste
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard trackingAreas.isEmpty else { return }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with e: NSEvent) { updateCursor() }
    override func mouseEntered(with e: NSEvent) { updateCursor() }
    override func cursorUpdate(with e: NSEvent) { updateCursor() }
    override func mouseExited(with e: NSEvent) {
        if lens != nil { lens = nil; needsDisplay = true }
        if drag == nil { NSCursor.arrow.set() }
    }

    /// Loupe de la pipette : les pixels agrandis, celui du centre encadré, et le code de sa couleur.
    private func drawLens(at p: CGPoint, _ ctx: CGContext) {
        let side = 11, d = 110 / mag, gap = 18 / mag
        guard let s = model.sample(at: p, side: side) else { return }
        // À droite et au-dessus du pointeur ; de l'autre côté près d'un bord.
        let seen = visibleRect.offsetBy(dx: visible.minX, dy: visible.minY)
        let r = CGRect(x: p.x + gap + d > seen.maxX ? p.x - gap - d : p.x + gap, y: p.y - gap - d < seen.minY ? p.y + gap : p.y - gap - d, width: d, height: d)
        ctx.saveGState()
        ctx.saveGState()
        ctx.addEllipse(in: r); ctx.clip()
        ctx.setFillColor(CGColor(gray: 0.9, alpha: 1)); ctx.fill(r)
        ctx.interpolationQuality = .none
        ctx.translateBy(x: r.minX, y: r.maxY); ctx.scaleBy(x: 1, y: -1)
        ctx.draw(s.image, in: CGRect(origin: .zero, size: r.size))
        ctx.restoreGState()
        for (c, w) in [(NSColor.white, 5.0), (Theme.navyNS, 2.0)] { ctx.setStrokeColor(c.cgColor); ctx.setLineWidth(w / mag); ctx.strokeEllipse(in: r) }
        let cell = d / CGFloat(side), centre = CGRect(x: r.midX - cell / 2, y: r.midY - cell / 2, width: cell, height: cell)
        for (c, w) in [(NSColor.white, 3.0), (Theme.navyNS, 1.0)] { ctx.setStrokeColor(c.cgColor); ctx.setLineWidth(w / mag); ctx.stroke(centre) }
        if let c = s.color {
            let label = NSAttributedString(string: c.hex, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 12 / mag, weight: .semibold), .foregroundColor: c.readableInk.nsColor])
            let size = label.size(), box = CGRect(x: r.midX - size.width / 2 - 8 / mag, y: r.maxY - size.height - 10 / mag, width: size.width + 16 / mag, height: size.height + 6 / mag)
            ctx.addPath(CGPath(roundedRect: box, cornerWidth: box.height / 2, cornerHeight: box.height / 2, transform: nil))
            ctx.setFillColor(c.cgColor()); ctx.setStrokeColor(.white); ctx.setLineWidth(1.5 / mag)
            ctx.drawPath(using: .fillStroke)
            label.draw(at: CGPoint(x: box.minX + 8 / mag, y: box.minY + 3 / mag))
        }
        ctx.restoreGState()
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
        var state = model.state
        state.annotations = shown
        if model.tool == .crop { state.crop = nil; state.backdrop = nil } // le fond revient une fois la feuille réglée
        if model.tool == .crop { Renderer.drawPaper(state.paper, sheet: model.pendingCrop ?? model.sheet, size: model.fullRect.size, in: ctx) }
        Renderer.drawSheet(image: image, size: model.fullRect.size, state: state, in: ctx)
        if hovered {
            ctx.setStrokeColor(RGBA.blue.cgColor()); ctx.setLineWidth(4 / mag)
            ctx.stroke(visible.insetBy(dx: 2 / mag, dy: 2 / mag))
        }
        // Pendant la saisie, le champ transparent est posé sur la bulle dessinée sans son texte.
        if let a = written {
            ctx.saveGState()
            ctx.setAlpha(a.opacity)
            if a.kind == .callout { Renderer.drawCallout(a, ctx) }
            if a.kind == .text, a.hasPaper { Renderer.drawLabel(a, ctx) }
            if a.kind == .number { Renderer.drawBadge(a, ctx) }
            ctx.restoreGState()
        }

        if model.tool == .crop, let c = model.pendingCrop {
            ctx.setFillColor(CGColor(gray: 0, alpha: 0.5))
            ctx.addRect(visible); ctx.addRect(c)
            ctx.fillPath(using: .evenOdd)
            ctx.setStrokeColor(.white)
            ctx.setLineWidth(1.5 / mag)
            ctx.stroke(c)
            if model.cutting {
                if let b = model.band {
                    let r = CGRect(x: model.fullRect.minX, y: b.lowerBound, width: model.fullRect.width, height: b.upperBound - b.lowerBound)
                    ctx.setFillColor(Theme.redNS.withAlphaComponent(0.35).cgColor); ctx.fill(r)
                    ctx.setStrokeColor(Theme.redNS.cgColor); ctx.setLineWidth(2 / mag)
                    for y in [r.minY, r.maxY] { ctx.move(to: CGPoint(x: r.minX, y: y)); ctx.addLine(to: CGPoint(x: r.maxX, y: y)) }
                    ctx.strokePath()
                }
            } else { Grip.all.forEach { drawHandle(at: $0.point(in: c), ctx) } }
        } else if let a = editing == nil ? model.selected : written.flatMap({ $0.kind.isWritten ? $0 : nil }) {
            if a.kind != .arrow {
                ctx.setStrokeColor(Theme.navyNS.cgColor)
                ctx.setLineWidth(1 / mag)
                ctx.setLineDash(phase: 0, lengths: [4 / mag, 3 / mag])
                ctx.stroke(a.frame.insetBy(dx: -2 / mag, dy: -2 / mag))
                ctx.setLineDash(phase: 0, lengths: [])
            }
            handles(of: a).forEach { h, p in if case .bend = h { drawBendSpot(at: p, ctx) } else { drawHandle(at: p, ctx) } }
        } else if editing == nil {
            ctx.setStrokeColor(Theme.navyNS.cgColor)
            ctx.setLineWidth(1.5 / mag)
            ctx.setLineDash(phase: 0, lengths: [4 / mag, 3 / mag])
            for a in model.picked { ctx.stroke(a.frame.insetBy(dx: -3 / mag, dy: -3 / mag)) }
            ctx.setLineDash(phase: 0, lengths: [])
        }
        if model.picking, let lens { drawLens(at: lens, ctx) }
        if case .write(let a, let b) = drag {
            ctx.setStrokeColor(Theme.navyNS.cgColor); ctx.setLineWidth(1.5 / mag); ctx.setLineDash(phase: 0, lengths: [4 / mag, 3 / mag])
            ctx.stroke(CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y)))
            ctx.setLineDash(phase: 0, lengths: [])
        }
        if case .choose(let a, let b, _) = drag {
            drawZone(CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y)), ctx)
        } else if let z = model.zone { drawZone(z, ctx); Grip.all.forEach { drawHandle(at: $0.point(in: z), ctx) } }
        if let snap {
            ctx.setStrokeColor(Theme.redNS.cgColor); ctx.setLineWidth(1 / mag)
            for x in snap.xs { ctx.move(to: CGPoint(x: x, y: visible.minY)); ctx.addLine(to: CGPoint(x: x, y: visible.maxY)) }
            for y in snap.ys { ctx.move(to: CGPoint(x: visible.minX, y: y)); ctx.addLine(to: CGPoint(x: visible.maxX, y: y)) }
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private func drawHandle(at p: CGPoint, _ ctx: CGContext) {
        let r = 4.5 / mag
        let box = CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)
        ctx.setFillColor(.white); ctx.fillEllipse(in: box)
        ctx.setStrokeColor(Theme.navyNS.cgColor); ctx.setLineWidth(1.5 / mag); ctx.strokeEllipse(in: box)
    }

    /// Plus discret qu'une poignée : rien n'est encore courbé à cet endroit.
    private func drawBendSpot(at p: CGPoint, _ ctx: CGContext) {
        let r = 4 / mag
        ctx.setFillColor(Theme.navyNS.cgColor); ctx.setStrokeColor(.white); ctx.setLineWidth(1.5 / mag)
        ctx.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)); ctx.drawPath(using: .fillStroke)
    }

    private func handles(of a: Annotation) -> [(Handle, CGPoint)] {
        switch a.kind {
        case .arrow:
            var all: [(Handle, CGPoint)] = [(.start, a.start), (.end, a.end)] + a.via.enumerated().map { (.via($0), $1) }
            guard a.via.count < Annotation.maxBends else { return all }
            // Pas de point à ajouter là où il collerait à une autre poignée.
            for (i, p) in a.bendSpots.enumerated() where !all.contains(where: { hypot($0.1.x - p.x, $0.1.y - p.y) * mag < 20 }) { all.append((.bend(i), p)) }
            return all
        case .number, .pen, .fill: return []
        // Par les coins seulement : tampon, capture posée et loupe gardent leurs proportions.
        case .stamp, .picture, .loupe: return (a.kind == .loupe ? [(.end, a.end)] : []) + Grip.all.filter { $0.dx != 0 && $0.dy != 0 }.map { (.edge($0), $0.point(in: a.frame)) }
        case .callout, .text:
            // Sur un petit cadre, on garde les coins : le milieu doit rester libre pour le déplacer.
            let f = a.frame, tall = f.height * mag >= 36, wide = f.width * mag >= 36
            return (a.kind == .callout ? [(.end, a.end)] : []) + Grip.all.filter { ($0.dx != 0 || tall) && ($0.dy != 0 || wide) }.map { (.edge($0), $0.point(in: f)) }
        case .pixelate where !a.points.isEmpty: return []
        case .highlight where !a.lines.isEmpty: return []
        default: return Grip.all.map { (.edge($0), $0.point(in: a.frame)) }
        }
    }

    // MARK: Souris

    /// Le reste de l'image est assombri ; blanc et bleu nuit alternés se voient sur tous les fonds.
    private func drawZone(_ z: CGRect, _ ctx: CGContext) {
        guard z.width > 0, z.height > 0 else { return }
        ctx.setFillColor(CGColor(gray: 0, alpha: 0.3)); ctx.addRect(visible); ctx.addRect(z); ctx.fillPath(using: .evenOdd)
        ctx.setLineWidth(2 / mag)
        ctx.setStrokeColor(.white); ctx.stroke(z)
        ctx.setStrokeColor(Theme.navyNS.cgColor); ctx.setLineDash(phase: 0, lengths: [6 / mag, 6 / mag]); ctx.stroke(z)
        ctx.setLineDash(phase: 0, lengths: [])
    }

    private func point(_ e: NSEvent) -> CGPoint {
        let p = convert(e.locationInWindow, from: nil)
        return CGPoint(x: p.x + visible.minX, y: p.y + visible.minY)
    }
    private func clamp(_ p: CGPoint) -> CGPoint {
        let r = model.tool == .crop ? model.workspace : model.fullRect.union(model.sheet)
        return CGPoint(x: max(r.minX, min(r.maxX, p.x)), y: max(r.minY, min(r.maxY, p.y)))
    }
    /// Une bande se choisit dans la partie visible de l'image.
    private func heightInImage(_ p: CGPoint) -> CGFloat {
        let r = model.fullRect.intersection(model.pendingCrop ?? model.sheet)
        return max(r.minY, min(r.maxY, p.y))
    }
    private func near(_ a: CGPoint, _ b: CGPoint) -> Bool { hypot(a.x - b.x, a.y - b.y) <= 9 / mag }
    /// Poignée la plus proche de `p`, s'il y en a une à portée.
    private func handle(of a: Annotation, at p: CGPoint) -> Handle? {
        func far(_ q: CGPoint) -> CGFloat { hypot(q.x - p.x, q.y - p.y) }
        return handles(of: a).filter { near($0.1, p) }.min { far($0.1) < far($1.1) }?.0
    }
    /// Poignée du texte ou de la bulle en cours de saisie.
    private func writingHandle(at p: CGPoint) -> (Annotation, Handle)? {
        guard let a = written, a.kind.isWritten, let h = handle(of: a, at: p) else { return nil }
        return (a, h)
    }
    /// Le champ de saisie couvre la bulle : ses poignées passent avant lui.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let q = superview.map { convert(point, from: $0) } ?? point
        if model.picking, super.hitTest(point) != nil { return self }
        if editing != nil, writingHandle(at: CGPoint(x: q.x + visible.minX, y: q.y + visible.minY)) != nil { return self }
        return super.hitTest(point)
    }
    private func hit(_ p: CGPoint) -> Annotation? {
        // Une capture posée est sous tout le reste.
        let under = model.state.annotations.filter { $0.contains(p, tolerance: 5 / mag) }
        // Un remplissage peut couvrir tout un fond : les autres éléments se choisissent avant lui.
        return under.last { $0.kind != .picture && $0.kind != .fill } ?? under.last { $0.kind == .fill } ?? under.last
    }

    private func pan(_ e: NSEvent) {
        guard let from = panFrom else { return }
        let p = e.locationInWindow
        (enclosingScrollView as? CanvasScrollView)?.pan(dx: p.x - from.x, dy: from.y - p.y)
        panFrom = p
    }
    // Le bouton du milieu déplace aussi la vue.
    override func otherMouseDown(with e: NSEvent) { panFrom = e.locationInWindow }
    override func otherMouseDragged(with e: NSEvent) { pan(e) }
    override func otherMouseUp(with e: NSEvent) { panFrom = nil }
    override func keyUp(with e: NSEvent) { if e.keyCode == 49 { handHeld = false } else { super.keyUp(with: e) } }
    override func resignFirstResponder() -> Bool { handHeld = false; return super.resignFirstResponder() }

    override func mouseDown(with e: NSEvent) {
        if handHeld { panFrom = e.locationInWindow; return }
        let p = point(e)
        if model.picking {
            model.pickColor(at: p)
            lens = nil
            needsDisplay = true
            return
        }
        if editing != nil {
            if let (a, h) = writingHandle(at: p) { drag = .resizeWriting(a, h) } else { endTextEditing() }
            return
        }
        window?.makeFirstResponder(self)
        guard model.image != nil else { return }

        if model.cutting {
            model.band = nil
            drag = .band(from: heightInImage(p))
            needsDisplay = true
            return
        }
        if model.tool == .crop, let c = model.pendingCrop {
            if let edge = Grip.all.first(where: { near($0.point(in: c), p) }) { drag = .resizeCrop(c, edge) }
            else if c.contains(p), !c.contains(model.fullRect) { drag = .moveCrop(c, from: p) }
            else { drag = .newCrop(from: clamp(p)) }
            return
        }
        // La zone tracée se règle et se déplace ; un simple clic la retire. Un élément choisi qu'elle entoure se saisit à sa place.
        if let z = model.zone, e.modifierFlags.isDisjoint(with: [.shift, .command]) {
            if let g = zoneGrip(z, at: p) { drag = .resizeZone(z, g); return }
            let inside = hit(p).map { a in !a.isFixed && z.contains(a.frame) && model.picked.contains { $0.id == a.id } } ?? false
            if z.contains(p), !inside, e.clickCount == 1 { drag = .moveZone(z, from: p); updateCursor(); return }
        }
        // Les poignées de la sélection passent avant l'outil actif.
        if let a = model.selected, let h = handle(of: a, at: p) {
            if case .via(let i) = h, e.clickCount == 2 {
                var b = a
                b.via.remove(at: i)
                model.update(b)
                model.commit(tr("Retirer un point"))
                needsDisplay = true
                return
            }
            drag = .resize(a, h)
            return
        }
        switch model.tool {
        case .select:
            let a = hit(p)
            model.setZone(nil)
            if e.modifierFlags.contains(.shift) || e.modifierFlags.contains(.command) {
                if let a { model.toggle(a.id) } else { drag = .choose(from: p, to: p, with: Set(model.picked.map(\.id))) }
                needsDisplay = true
                return
            }
            if let a, model.group.contains(a.id), e.clickCount == 1 {
                pressed = a.id
                drag = .move(model.picked.filter { !$0.isFixed }, from: p)
                updateCursor()
                return
            }
            model.selection = a?.id
            if a?.isFixed != false { drag = .choose(from: p, to: p, with: []); return }
            if let a, a.kind.isWritten || a.kind == .number, e.clickCount == 2 { beginTextEditing(a) } else if let a { drag = .move([a], from: p); updateCursor() }
        case .text:
            if let a = hit(p), a.kind == .text { beginTextEditing(a); return }
            model.selection = nil
            drag = .write(from: clamp(p), to: clamp(p))
        case .callout:
            // On part de ce qu'on veut montrer et on glisse jusqu'à l'endroit de la bulle.
            if let a = hit(p), a.kind == .callout {
                model.selection = a.id
                if e.clickCount == 2 { beginTextEditing(a) } else { drag = .move([a], from: p) }
                return
            }
            model.selection = nil
            drag = .callout(freshCallout(at: clamp(p)))
        case .number:
            // Sur une pastille existante, on la déplace ; ailleurs, on pose la suivante.
            if let a = hit(p), a.kind == .number {
                model.selection = a.id
                if e.clickCount == 2 { beginTextEditing(a) } else { drag = .move([a], from: p) }
                return
            }
            model.selection = nil
            drag = .place(fresh(.number, at: clamp(p), text: String(model.nextNumber)))
            needsDisplay = true
        case .stamp:
            if let a = hit(p), a.kind == .stamp {
                model.selection = a.id
                drag = .move([a], from: p)
                updateCursor()
                return
            }
            model.selection = nil
            drag = .place(freshStamp(at: clamp(p)))
            needsDisplay = true
        case .fill: model.fill(at: p)
        case .loupe:
            // On part du détail à agrandir et on glisse jusqu'à l'endroit de la loupe.
            if let a = hit(p), a.kind == .loupe {
                model.selection = a.id
                drag = .move([a], from: p)
                updateCursor()
                return
            }
            model.selection = nil
            var a = fresh(.loupe, at: clamp(p))
            a.loupeSide = model.loupeSide ?? max(90, min(320, min(model.sheet.width, model.sheet.height) * 0.32))
            drag = .callout(a)
        default:
            if movesSelection(at: p), let a = model.selected { drag = .move([a], from: p); updateCursor(); return }
            guard let kind = model.toolKind else { return }
            model.selection = nil
            var a = fresh(kind, at: clamp(p))
            if kind == .pen || kind == .pixelate && model.style(for: kind).area == .brush { a.points = [a.start] }
            drag = .create(a)
        }
    }

    /// Nouvelle annotation, avec les derniers réglages de son outil.
    private func fresh(_ kind: AnnotationKind, at p: CGPoint, text: String = "") -> Annotation {
        model.style(for: kind).applied(to: Annotation(kind: kind, start: p, end: p, text: text))
    }

    /// Nouveau tampon, à la taille du dernier réglé, sinon selon la feuille. Il ne dépasse pas la moitié d'elle.
    private func freshStamp(at p: CGPoint) -> Annotation {
        let a = fresh(.stamp, at: p), sheet = model.sheet
        var part: CGFloat = 0.13
        if case .mark? = a.stamp { part = 0.07 }
        let out = a.stamped(at: p, side: model.stampSide ?? max(24, sqrt(sheet.width * sheet.height) * part))
        let k = min(1, sheet.width / 2 / out.frame.width, sheet.height / 2 / out.frame.height)
        return k < 1 ? a.stamped(at: p, side: out.stampSide * k) : out
    }

    /// Nouvelle bulle, assez grande pour écrire tout de suite, quel que soit le zoom de la capture.
    private func freshCallout(at p: CGPoint) -> Annotation {
        var a = fresh(.callout, at: p, text: tr("Texte"))
        if !model.sizeChosen.contains(.callout) { a.fontSize = max(a.fontSize, min(48, (16 / mag).rounded())) }
        let pad = CGSize(width: a.padding.width * 2, height: a.padding.height * 2)
        a.textWidth = max(a.fontSize * 3, min(max(a.fontSize * 14, 224 / mag), model.sheet.width / 2 - pad.width))
        a.textHeight = max(a.fontSize * 1.3, min(max(a.fontSize * 5, 80 / mag), model.sheet.height / 3 - pad.height))
        return a
    }

    override func mouseDragged(with e: NSEvent) {
        if panFrom != nil { pan(e); return }
        autoscroll(with: e)
        let p = point(e), shift = e.modifierFlags.contains(.shift)
        switch drag {
        case .create(var a) where !a.points.isEmpty:
            let q = clamp(p)
            if a.kind == .pen, shift { a.points = [a.start, clamp(constrained(p, from: a.start, arrow: true))] } // Maj : trait droit
            else if let l = a.points.last, hypot(q.x - l.x, q.y - l.y) >= min(2, 2 / mag) { a.points.append(q) }
            drag = .create(a)
        case .create(var a):
            a.end = clamp(shift ? constrained(p, from: a.start, arrow: a.kind == .arrow) : p)
            // ⌘ enfoncée : simple rectangle, comme pour l'aimant.
            if a.kind == .highlight { a = model.followText && !e.modifierFlags.contains(.command) ? a.following(model.textLines()) : a.following([]) }
            drag = .create(a)
        case .place(var a):
            if a.kind == .stamp { a = a.stamped(at: clamp(p), side: a.stampSide) } else { a.start = clamp(p); a.end = a.start }
            drag = .place(a)
        case .callout(var a):
            a.start = clamp(p)
            drag = .callout(a)
        case .move(let list, let from):
            pressed = nil
            var d = CGVector(dx: p.x - from.x, dy: p.y - from.y)
            snap = nil
            // ⌘ enfoncée : déplacement libre, sans aimant.
            if !e.modifierFlags.contains(.command), let first = list.first {
                let box = list.dropFirst().reduce(first.frame) { $0.union($1.frame) }.offsetBy(dx: d.dx, dy: d.dy)
                let ids = Set(list.map(\.id))
                let others = model.state.annotations.filter { !ids.contains($0.id) && $0.points.isEmpty }.map(\.frame) + [model.sheet]
                let s = Snap(box, to: others, within: 5 / mag)
                d.dx += s.offset.dx; d.dy += s.offset.dy
                snap = s
            }
            for a in list { model.update(a.moved(dx: d.dx, dy: d.dy)) }
        case .choose(let from, _, let with):
            let q = clamp(p), box = CGRect(x: min(from.x, q.x), y: min(from.y, q.y), width: abs(q.x - from.x), height: abs(q.y - from.y))
            drag = .choose(from: from, to: q, with: with)
            // Une forme qui entoure tout le cadre n'est pas touchée par lui.
            model.choose(with.union(model.state.annotations.filter { $0.frame.intersects(box) && !$0.frame.contains(box) }.map(\.id)))
        case .moveZone(let z, let from):
            let o = model.outer
            model.setZone(CGRect(x: max(o.minX, min(o.maxX - z.width, z.minX + p.x - from.x)), y: max(o.minY, min(o.maxY - z.height, z.minY + p.y - from.y)), width: z.width, height: z.height))
        case .resizeZone(let z, let g):
            let r = g.resize(z, to: p).intersection(model.outer)
            if r.width >= 4, r.height >= 4 { model.setZone(r) }
        case .resize(let a, let h):
            model.update(resized(a, h, to: p, shift))
        case .resizeWriting(let a, let h):
            editing = resized(a, h, to: p, shift)
            placedByHand = true
            sizeEditor()
        case .write(let from, _): drag = .write(from: from, to: clamp(p))
        case .band(let from):
            let q = heightInImage(p)
            model.band = abs(q - from) < 2 ? nil : min(from, q)...max(from, q)
        case .newCrop(let s):
            let q = clamp(shift ? constrained(p, from: s, arrow: false) : p)
            let r = CGRect(x: min(s.x, q.x), y: min(s.y, q.y), width: abs(q.x - s.x), height: abs(q.y - s.y))
            if r.width >= 4, r.height >= 4 { model.pendingCrop = r }
        case .moveCrop(let c, let from):
            let full = model.workspace
            model.pendingCrop = CGRect(x: max(full.minX, min(full.maxX - c.width, c.minX + p.x - from.x)),
                                       y: max(full.minY, min(full.maxY - c.height, c.minY + p.y - from.y)),
                                       width: c.width, height: c.height)
        case .resizeCrop(let c, let edge):
            let r = edge.resize(c, to: clamp(p))
            if r.width >= 4, r.height >= 4 { model.pendingCrop = r }
        case nil: return
        }
        needsDisplay = true
    }

    private func resized(_ a: Annotation, _ h: Handle, to p: CGPoint, _ shift: Bool) -> Annotation {
        var a = a
        switch h {
        case .start: a.start = shift ? constrained(p, from: a.end, arrow: true) : p
        case .end: a.end = shift ? constrained(p, from: a.start, arrow: true) : p
        case .via(let i): a.via[i] = p
        case .bend(let i): a = a.bending(at: i, to: p)
        case .edge(let edge) where a.kind.isWritten: a = a.resized(edge, to: p)
        case .edge(let edge) where a.kind == .loupe: a = a.resizedLoupe(edge, to: p)
        case .edge(let edge) where a.kind == .stamp || a.kind == .picture: a = a.resizedStamp(edge, to: p)
        case .edge(let edge):
            let r = edge.resize(a.frame, to: p)
            a.start = r.origin; a.end = CGPoint(x: r.maxX, y: r.maxY)
        }
        return a
    }

    override func mouseUp(with e: NSEvent) {
        if panFrom != nil { panFrom = nil; return }
        defer { drag = nil; snap = nil; pressed = nil; needsDisplay = true; updateCursor() }
        if let pressed { model.selection = pressed }
        switch drag {
        case .create(let a):
            // Un simple clic ne crée rien.
            guard a.points.count > 1 || hypot(a.end.x - a.start.x, a.end.y - a.start.y) >= 4 else { return }
            add(a)
        case .place(let a): add(a)
        case .callout(let a) where a.kind == .loupe:
            // Un simple clic pose la loupe à côté du détail.
            add(hypot(a.end.x - a.start.x, a.end.y - a.start.y) * mag < 8 ? a.beside(in: model.sheet) : a)
        case .callout(var a):
            // Un simple clic pose la bulle en haut à droite du point montré.
            if hypot(a.end.x - a.start.x, a.end.y - a.start.y) < 8 {
                a.start = CGPoint(x: a.end.x + a.fontSize * 4, y: a.end.y - a.fontSize * 3)
            }
            a.text = ""
            beginTextEditing(a)
        case .write(let from, let to):
            var a = fresh(.text, at: from)
            let w = abs(to.x - from.x), h = abs(to.y - from.y)
            if w * mag >= 8 {
                a.start = CGPoint(x: min(from.x, to.x), y: min(from.y, to.y))
                a.textWidth = max(a.fontSize * 1.5, w - a.padding.width * 2)
                let inside = h - a.padding.height * 2
                if inside > a.fontSize * 1.5 { a.textHeight = inside }
            }
            beginTextEditing(a)
        case .move: model.commit(tr("Déplacer"))
        case .resize(_, .via), .resize(_, .bend): model.commit(tr("Courber"))
        case .resize:
            if let a = model.selected, a.kind == .stamp { model.stampSide = a.stampSide }
            if let a = model.selected, a.kind == .loupe { model.loupeSide = a.loupeSide }
            model.commit(tr("Redimensionner"))
        case .choose(let a, let b, _): model.setZone(CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y)))
        case .moveZone(let z, let from):
            guard hypot(point(e).x - from.x, point(e).y - from.y) * mag < 3 else { return }
            if model.zone != z { model.setZone(z) }
            model.setZone(nil); model.selection = hit(from)?.id
        case .newCrop, .moveCrop, .resizeCrop: if let c = model.pendingCrop { model.makeRoom(around: c) }
        case .resizeWriting: window?.makeFirstResponder(editor) // on continue d'écrire
        default: break
        }
    }

    private func add(_ a: Annotation) {
        model.state.annotations.append(a)
        // Au crayon, on trace souvent plusieurs traits de suite : aucun ne reste choisi.
        model.selection = a.kind == .pen ? nil : a.id
        if a.kind == .number { model.lastNumber = a.id }
        model.commit(model.tool.label)
    }

    // MARK: Clavier

    override func keyDown(with e: NSEvent) {
        let step: CGFloat = e.modifierFlags.contains(.shift) ? 10 : 1
        switch e.keyCode {
        case 49: handHeld = true
        case 51, 117: model.deleteSelection()
        case 36, 76: if model.tool == .crop { model.applyCrop() }
        case 53: if model.picking { model.stopPicking() } else if model.cutting { model.stopCut() } else if model.tool == .crop { model.cancelCrop() } else { model.setZone(nil); model.selection = nil }
        case 123: nudge(-step, 0)
        case 124: nudge(step, 0)
        case 125: nudge(0, step)
        case 126: nudge(0, -step)
        default: super.keyDown(with: e)
        }
    }

    /// ⌘A, sauf pendant la saisie d'un texte, où le champ répond avant.
    // MARK: Clic droit

    @objc private func copyWords() { model.copyText() }
    @objc private func copyCells() { model.copyTable() }
    override func menu(for e: NSEvent) -> NSMenu? {
        guard model.image != nil, model.current != nil, model.tool != .crop, !model.picking, !model.cutting else { return nil }
        endTextEditing()
        window?.makeFirstResponder(self)
        let p = point(e)
        // L'élément sous le pointeur devient la sélection, sauf s'il en fait déjà partie.
        if let a = hit(p) { if !model.picked.contains(where: { $0.id == a.id }) { model.selection = a.id } } else { model.choose([]) }
        needsDisplay = true
        let m = NSMenu(), keys = model.shortcuts
        m.autoenablesItems = false
        func add(_ t: String, _ s: Selector, _ k: String = "", _ mods: NSEvent.ModifierFlags = .command, on: Bool = true) {
            let i = NSMenuItem(title: t, action: s, keyEquivalent: k)
            i.keyEquivalentModifierMask = mods; i.target = self; i.isEnabled = on; i.representedObject = NSValue(point: p)
            m.addItem(i)
        }
        if model.zone != nil {
            add(tr("Copier la zone"), #selector(copyImage), "c")
            add(tr("Copier toute l’image"), #selector(copyWhole))
            add(tr("Copier le texte de la zone"), #selector(copyWords), on: !model.reading)
            add(tr("Copier la zone en tableau"), #selector(copyCells), on: !model.reading)
            add(tr("Recadrer à la zone"), #selector(cropToZone))
            add(tr("Flouter la zone"), #selector(blurZone))
            add(tr("Encadrer la zone"), #selector(boxZone))
        } else { add(tr("Copier l’image"), #selector(copyImage), "c") }
        if !model.picked.isEmpty {
            let k = keys.map[.copyItem], s = model.picked.count > 1 ? tr("les éléments") : tr("l’élément")
            add(tr("Copier \(s)"), #selector(copyPicked), k?.menuKey ?? "", k?.modifiers ?? [], on: model.canCopyItems)
            add(tr("Couper \(s)"), #selector(cutPicked), "x", on: model.canCopyItems)
        }
        add(tr("Coller ici"), #selector(pasteHere(_:)), "v", on: model.canPaste)
        if !model.picked.isEmpty {
            m.addItem(.separator())
            add(tr("Dupliquer"), #selector(duplicatePicked), keys.map[.duplicate]?.menuKey ?? "", keys.map[.duplicate]?.modifiers ?? [], on: model.picked.contains { !$0.isFixed })
            if model.selected != nil {
                add(tr("Mettre au premier plan"), #selector(raise), on: model.canReorder(front: true))
                add(tr("Mettre à l’arrière-plan"), #selector(lower), on: model.canReorder(front: false))
            }
            add(tr("Supprimer"), #selector(deletePicked), "\u{8}", [])
        }
        return m
    }
    @objc private func copyImage() { model.copy() }
    @objc private func copyPicked() { model.copyItems() }
    @objc private func cutPicked() { model.cutItems(); refresh() }
    @objc private func copyWhole() { model.copy(model.current) }
    @objc private func blurZone() { model.markZone(.pixelate); refresh() }
    @objc private func boxZone() { model.markZone(.rectangle); refresh() }
    @objc private func cropToZone() { model.cropToZone(); refresh() }
    @objc private func pasteHere(_ i: NSMenuItem) { model.paste(at: (i.representedObject as? NSValue)?.pointValue); refresh() }
    @objc private func duplicatePicked() { model.duplicateSelection(); refresh() }
    @objc private func raise() { model.reorder(front: true); refresh() }
    @objc private func lower() { model.reorder(front: false); refresh() }
    @objc private func deletePicked() { model.deleteSelection(); refresh() }

    override func selectAll(_ sender: Any?) { model.chooseAll() }

    private func nudge(_ dx: CGFloat, _ dy: CGFloat) {
        for a in model.picked where !a.isFixed { model.update(a.moved(dx: dx, dy: dy)) }
        model.commit(tr("Déplacer"))
    }

    // MARK: Saisie de texte

    private func beginTextEditing(_ a: Annotation) {
        editing = a
        placedByHand = false
        model.selection = nil
        let tv = WritingField(frame: .zero)
        tv.canvas = self
        tv.isRichText = false
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.delegate = self
        tv.drawsBackground = false // le fond est dessiné dessous, comme dans l'image finale
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = false
        tv.string = a.text
        addSubview(tv)
        editor = tv
        model.writing = a
        dress(tv, a)
        sizeEditor()
        window?.makeFirstResponder(tv)
        tv.selectAll(nil)
        needsDisplay = true
    }

    /// Donne au champ de saisie l'allure du texte dans l'image finale.
    private func dress(_ tv: NSTextView, _ a: Annotation) {
        var look = a.textAttributes
        if a.kind == .number, let p = (look[.paragraphStyle] as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle { p.alignment = .center; look[.paragraphStyle] = p }
        tv.textStorage?.setAttributes(look, range: NSRange(location: 0, length: (tv.string as NSString).length))
        tv.typingAttributes = look
        tv.insertionPointColor = a.ink.nsColor
        tv.backgroundColor = a.paper.nsColor
        tv.alphaValue = a.opacity
    }

    /// Nouvelle allure pendant la saisie : le curseur et le texte tapé restent là.
    func restyleWriting(_ s: Style) -> Annotation? {
        guard let a = editing.map(s.applied(to:)), let tv = editor else { return nil }
        editing = a
        dress(tv, a)
        sizeEditor()
        window?.makeFirstResponder(tv)
        needsDisplay = true
        return a
    }

    /// Annotation en cours de saisie, avec le texte tapé jusqu'ici.
    private var written: Annotation? {
        guard let tv = editor, var a = editing else { return nil }
        a.text = tv.string.isEmpty || tv.string.hasSuffix("\n") ? tv.string + " " : tv.string
        return placedByHand ? a : a.settled(in: model.sheet)
    }

    private func sizeEditor() {
        guard let tv = editor, let a = written else { return }
        let f = a.frame
        if a.kind == .number { // champ posé exactement sur la pastille
            tv.textContainer?.size = NSSize(width: f.width, height: 10_000)
            tv.textContainerInset = NSSize(width: 0, height: max(0, (f.height - a.attributedText.size().height) / 2))
            tv.frame = f.offsetBy(dx: -visible.minX, dy: -visible.minY)
            return
        }
        // Sans largeur réglée, le champ suit son texte ; deux points de marge évitent un retour à la ligne de trop.
        let w = a.isShifted && a.textWidth == nil ? min(a.textLimit, a.textSize.width + 2) : min(10_000, a.textLimit)
        tv.textContainer?.size = NSSize(width: w, height: 10_000)
        tv.textContainerInset = NSSize(width: a.padding.width, height: a.textTop)
        tv.frame = CGRect(x: f.minX - visible.minX, y: f.minY - visible.minY, width: max(f.width + 4, 40), height: f.height)
    }

    func textDidChange(_ n: Notification) {
        // Un champ vidé oublie son allure.
        if let tv = editor, tv.string.isEmpty, let a = editing { dress(tv, a) }
        sizeEditor()
        needsDisplay = true
    }
    func undoManager(for view: NSTextView) -> UndoManager? { textUndo }

    /// Une pastille ne prend que des chiffres, trois au plus.
    func textView(_ tv: NSTextView, shouldChangeTextIn r: NSRange, replacementString s: String?) -> Bool {
        guard editing?.kind == .number, let s else { return true }
        return s.allSatisfy { ("0"..."9").contains($0) } && (tv.string as NSString).length - r.length + s.count <= 3
    }

    func textView(_ tv: NSTextView, doCommandBy sel: Selector) -> Bool {
        // Entrée valide un numéro ; dans un texte, elle passe à la ligne.
        if model.picking, sel == #selector(cancelOperation(_:)) { model.stopPicking(); return true }
        guard sel == #selector(cancelOperation(_:)) || (editing?.kind == .number && sel == #selector(insertNewline(_:))) else { return false }
        endTextEditing()
        return true
    }

    func endTextEditing() {
        guard var a = editing, let tv = editor else { return }
        // D'abord oublier la saisie : retirer la vue peut rappeler cette méthode.
        editing = nil; editor = nil
        model.writing = nil
        let old = a.text
        a.text = tv.string.trimmingCharacters(in: .whitespacesAndNewlines)
        if a.kind == .number { // vide ou zéro : on garde l'ancien numéro
            a.text = Int(a.text).flatMap { $0 > 0 ? String($0) : nil } ?? old
            if a.text != old { model.lastNumber = a.id }
        }
        if !placedByHand { a = a.settled(in: model.sheet) }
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

/// Champ de saisie posé sur une bulle : près d'une poignée, c'est le pointeur de la poignée qui s'affiche.
private final class WritingField: NSTextView {
    weak var canvas: CanvasView?
    override func mouseMoved(with e: NSEvent) { if let canvas { canvas.updateCursor() } else { super.mouseMoved(with: e) } }
    override func cursorUpdate(with e: NSEvent) { if let canvas { canvas.updateCursor() } else { super.cursorUpdate(with: e) } }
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

    /// ⌃ ou ⌘ avec la molette : zoome sur ce qui est sous le pointeur. Molette seule : fait défiler.
    override func scrollWheel(with e: NSEvent) {
        guard !e.modifierFlags.isDisjoint(with: [.control, .command]) else { super.scrollWheel(with: e); return }
        guard let factor = e.wheelZoom else { return }
        autoFit = false
        setMagnification(max(minMagnification, min(maxMagnification, magnification * factor)),
                         centeredAt: contentView.convert(e.locationInWindow, from: nil))
        documentView?.needsDisplay = true
    }

    /// Fait glisser l'image sous le pointeur, sans dépasser ses bords.
    func pan(dx: CGFloat, dy: CGFloat) {
        var b = contentView.bounds
        b.origin.x -= dx / magnification
        b.origin.y -= dy / magnification
        contentView.scroll(to: contentView.constrainBoundsRect(b).origin)
        reflectScrolledClipView(contentView)
    }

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
        model.restyleWriting = { [weak canvas] in canvas?.restyleWriting($0) }
        model.zoom = { [weak scroll] in scroll?.zoom($0) }
        return scroll
    }

    func updateNSView(_ scroll: CanvasScrollView, context: Context) {
        (scroll.documentView as? CanvasView)?.refresh()
        scroll.documentChanged()
    }
}
