import AVFoundation
import AppKit
import OneShootCore
import SwiftUI

/// Touches communes à la scène et à la frise.
@MainActor
func studioKey(_ e: NSEvent, _ v: VideoModel, _ p: Playback) -> Bool {
    // Comme dans Audacity : ⌘B étiquette la plage choisie.
    if e.modifierFlags.intersection([.command, .control, .option, .shift]) == .command, e.charactersIgnoringModifiers?.lowercased() == "b" { v.label(at: p.head.time, name: !p.head.playing); return true }
    guard e.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return false }
    // D'après la lettre : la touche M n'est pas au même endroit sur tous les claviers.
    if e.charactersIgnoringModifiers?.lowercased() == "m" { v.label(at: p.head.time, name: !p.head.playing); return true }
    // Comme dans les logiciels de montage : I pour l'entrée, O pour la sortie.
    if let k = ["i": Marker.Kind.start, "o": .end][e.charactersIgnoringModifiers?.lowercased() ?? ""] { v.addMarker(at: p.head.time, k, name: !p.head.playing); return true }
    // 1 à 8 : un repère de cette couleur. D'après la place de la touche : sur un clavier français, les chiffres demandent Maj.
    if let i = [18, 19, 20, 21, 23, 22, 26, 28].firstIndex(of: e.keyCode) ?? [83, 84, 85, 86, 87, 88, 89, 91].firstIndex(of: e.keyCode) {
        v.addMarker(at: p.head.time, ink: Marker.palette[i], name: !p.head.playing)
        return true
    }
    switch e.keyCode {
    case 49: v.play(p)
    case 51, 117: v.removePicked()
    case 53: if v.range != nil { v.range = nil; return true }; v.pick = nil; v.tool = .select
    case 123, 124:
        p.pause()
        p.seek(p.head.time + (e.keyCode == 123 ? -1 : 1) * (e.modifierFlags.contains(.shift) ? 1 : 1 / 30))
    case 125, 126: return v.goToMarker(p, forward: e.keyCode == 125)
    default: return false
    }
    return true
}

/// L'image de la vidéo, et les annotations qu'on y pose à la souris.
final class StageView: NSView {
    private let videos: VideoModel, playback: Playback
    private let film = AVPlayerLayer()
    private let front = CALayer()
    private enum Drag { case new(CGPoint), move(Note, CGPoint), pull(Note, Annotation.Handle), slide(Piece, CGRect, CGPoint), grow(Piece, CGRect, Grip), pan(Zoom, CGPoint), frame(Zoom, Grip) }
    private var drag: Drag?
    /// Élément en train d'être tracé.
    private var draft: Annotation?

    init(_ v: VideoModel, _ p: Playback) {
        videos = v; playback = p
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = CGColor(srgbRed: 0.16, green: 0.19, blue: 0.21, alpha: 1)
        film.player = p.player
        film.videoGravity = .resizeAspect
        layer?.addSublayer(film)
        let top = NotesLayer(self)
        top.frame = bounds
        top.autoresizingMask = [.width, .height]
        addSubview(top)
        setAccessibilityLabel(tr("Image de la vidéo"))
    }
    required init?(coder: NSCoder) { fatalError("non utilisé") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        film.frame = canvas
        CATransaction.commit()
        refresh()
    }
    func refresh() { subviews.first?.needsDisplay = true }
    override func hitTest(_ p: NSPoint) -> NSView? { frame.contains(p) ? self : nil }

    /// Place du montage dans la vue.
    var canvas: CGRect {
        guard let r = videos.record else { return bounds }
        return Self.fit(CGSize(width: r.width, height: r.height), in: bounds.insetBy(dx: 16, dy: 16))
    }
    static func fit(_ s: CGSize, in r: CGRect) -> CGRect {
        let k = max(0.001, min(r.width / s.width, r.height / s.height)), w = s.width * k, h = s.height * k
        return CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h)
    }
    /// Fichier montré en ce moment, son temps, sa place à l'écran, et l'agrandissement.
    private var now: (media: Media, time: Double, box: CGRect, zoom: CGFloat, seen: CGRect)? {
        guard playback.head.time < videos.state.filmLength + 0.001, let (i, t) = videos.state.locate(playback.head.time), let m = videos.record?.media(videos.state.clips[i].media) else { return nil }
        let seen = Self.fit(CGSize(width: m.width, height: m.height), in: videos.state.frameTint == nil || m.slide != nil ? canvas : inner)
        // Zoomée, l'image déborde de sa place ; ce qu'on y pose suit.
        let v = videos.pickedZoom == nil ? videos.state.view(of: m.id, at: t, speed: videos.state.clips[i].speed) : CGRect(x: 0, y: 0, width: 1, height: 1)
        let w = seen.width / v.width, h = seen.height / v.height, box = CGRect(x: seen.minX - v.minX * w, y: seen.minY - v.minY * h, width: w, height: h)
        return (m, t, box, box.width / m.size.width, seen)
    }
    /// Place de la vidéo principale dans son cadre.
    private var inner: CGRect { let c = canvas, f = VideoEdit.framed; return CGRect(x: c.minX + f.minX * c.width, y: c.minY + f.minY * c.height, width: f.width * c.width, height: f.height * c.height) }
    private var visible: [Note] { videos.state.isMoving(at: playback.head.time) ? [] : now.map { n in videos.state.notes(of: n.media.id, at: n.time) } ?? [] }

    /// Vidéos posées par-dessus en ce moment, et leur place à l'écran.
    private var overlays: [(piece: Piece, frame: CGRect)] {
        videos.state.overlays(at: playback.head.time).compactMap { p in videos.record?.media(p.media).map { (p, overlay(p, $0)) } }
    }
    private func overlay(_ p: Piece, _ m: Media) -> CGRect {
        let c = canvas
        return Self.fit(CGSize(width: m.width, height: m.height), in: CGRect(x: c.minX + p.box.minX * c.width, y: c.minY + p.box.minY * c.height, width: p.box.width * c.width, height: p.box.height * c.height))
    }
    private func box(_ r: CGRect) -> CGRect { let c = canvas; return CGRect(x: (r.minX - c.minX) / c.width, y: (r.minY - c.minY) / c.height, width: r.width / c.width, height: r.height / c.height) }
    private static let corners = Grip.all.filter { $0.dx != 0 && $0.dy != 0 }

    func point(_ e: NSEvent) -> CGPoint? {
        let p = convert(e.locationInWindow, from: nil)
        return now.map { CGPoint(x: (p.x - $0.box.minX) / $0.zoom, y: (p.y - $0.box.minY) / $0.zoom) }
    }

    // MARK: Dessin

    private func knob(_ p: CGPoint, _ ctx: CGContext) {
        let r = CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)
        ctx.setFillColor(.white); ctx.fillEllipse(in: r)
        ctx.setStrokeColor(Theme.redNS.cgColor); ctx.setLineWidth(2); ctx.strokeEllipse(in: r)
    }

    /// Cadre du zoom choisi, à l'écran.
    private func zoomFrame(_ z: Zoom) -> CGRect? {
        guard let n = now, n.media.id == z.media else { return nil }
        return CGRect(x: n.seen.minX + z.area.minX * n.seen.width, y: n.seen.minY + z.area.minY * n.seen.height, width: z.area.width * n.seen.width, height: z.area.height * n.seen.height)
    }
    private func area(_ r: CGRect, _ seen: CGRect) -> CGRect { CGRect(x: (r.minX - seen.minX) / seen.width, y: (r.minY - seen.minY) / seen.height, width: r.width / seen.width, height: r.height / seen.height) }

    /// Tout ce que le zoom laisse dehors est assombri.
    private func paintZoom(_ f: CGRect, _ seen: CGRect, knobs: Bool, _ ctx: CGContext) {
        ctx.setFillColor(CGColor(gray: 0, alpha: 0.45)); ctx.addRect(seen); ctx.addRect(f); ctx.fillPath(using: .evenOdd)
        ctx.setStrokeColor(Theme.redNS.cgColor); ctx.setLineWidth(2); ctx.stroke(f)
        if knobs { for g in Self.corners { knob(g.point(in: f), ctx) } }
    }

    fileprivate func paint(_ ctx: CGContext) {
        paintNotes(ctx)
        // Dessiné ici, pas dans la vidéo : on le voit changer pendant qu'on l'écrit.
        if let c = videos.state.caption(at: playback.head.time) { videos.state.captionLook.draw(c.text, in: canvas, ctx) }
        if let z = videos.pickedZoom, let f = zoomFrame(z), let n = now { paintZoom(f, n.seen, knobs: true, ctx) }
        if videos.tool == .zoom, let draft, let n = now {
            let d = Zoom.tidy(area(CGRect(x: n.box.minX + draft.frame.minX * n.zoom, y: n.box.minY + draft.frame.minY * n.zoom, width: draft.frame.width * n.zoom, height: draft.frame.height * n.zoom), n.seen))
            paintZoom(CGRect(x: n.seen.minX + d.minX * n.seen.width, y: n.seen.minY + d.minY * n.seen.height, width: d.width * n.seen.width, height: d.height * n.seen.height), n.seen, knobs: false, ctx)
        }
        guard let o = overlays.first(where: { videos.pick == .piece($0.piece.id) }) else { return }
        // Pendant le geste, l'image n'est pas encore refaite à sa nouvelle place : on la montre.
        if drag != nil { ctx.setFillColor(CGColor(gray: 0, alpha: 0.35)); ctx.fill(o.frame) }
        ctx.setStrokeColor(Theme.redNS.cgColor); ctx.setLineWidth(2); ctx.stroke(o.frame)
        for g in Self.corners { knob(g.point(in: o.frame), ctx) }
    }
    private func paintNotes(_ ctx: CGContext) {
        guard let n = now else { return }
        ctx.saveGState()
        ctx.clip(to: n.seen)
        ctx.translateBy(x: n.box.minX, y: n.box.minY); ctx.scaleBy(x: n.zoom, y: n.zoom)
        let speed = videos.state.locate(playback.head.time).map { videos.state.clips[$0.index].speed } ?? 1
        for v in visible where !v.hides {
            // Celle qu'on règle se montre entière.
            let p = videos.pickedNote?.id == v.id && !playback.head.playing ? .still : v.pose(at: n.time, speed: speed), f = v.annotation.frame
            guard p != .still else { Renderer.draw(v.annotation, in: ctx); continue }
            ctx.saveGState()
            ctx.translateBy(x: f.midX + CGFloat(p.dx) * n.media.size.width, y: f.midY + CGFloat(p.dy) * n.media.size.height); ctx.scaleBy(x: CGFloat(p.scale), y: CGFloat(p.scale)); ctx.translateBy(x: -f.midX, y: -f.midY)
            ctx.setAlpha(CGFloat(p.alpha)); ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            Renderer.draw(v.annotation, in: ctx)
            ctx.endTransparencyLayer()
            ctx.restoreGState()
        }
        if let draft, videos.tool != .zoom {
            if draft.kind == .pixelate { ctx.setFillColor(CGColor(gray: 0, alpha: 0.45)); ctx.fill(draft.frame) } else { Renderer.draw(draft, in: ctx) }
        }
        ctx.restoreGState()
        guard let p = videos.pickedNote, visible.contains(where: { $0.id == p.id }) else { return }
        func out(_ q: CGPoint) -> CGPoint { CGPoint(x: n.box.minX + q.x * n.zoom, y: n.box.minY + q.y * n.zoom) }
        let f = p.annotation.frame
        if p.annotation.kind != .arrow {
            ctx.setStrokeColor(Theme.redNS.cgColor); ctx.setLineWidth(1); ctx.setLineDash(phase: 0, lengths: p.hides ? [5, 4] : [])
            ctx.stroke(CGRect(origin: out(f.origin), size: CGSize(width: f.width * n.zoom, height: f.height * n.zoom)))
            ctx.setLineDash(phase: 0, lengths: [])
        }
        // Pendant qu'on le déplace, un floutage n'est pas encore refait à sa nouvelle place : on la montre.
        if p.hides, drag != nil { ctx.setFillColor(CGColor(gray: 0, alpha: 0.45)); ctx.fill(CGRect(origin: out(f.origin), size: CGSize(width: f.width * n.zoom, height: f.height * n.zoom))) }
        for (_, h) in p.annotation.videoHandles {
            knob(out(h), ctx)
        }
    }

    // MARK: Souris et clavier

    override func resetCursorRects() { addCursorRect(bounds, cursor: videos.tool == .select ? .arrow : .crosshair) }
    override func keyDown(with e: NSEvent) { if !studioKey(e, videos, playback) { super.keyDown(with: e) } }

    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self) // termine aussi une saisie dans le panneau
        playback.pause()
        let spot = convert(e.locationInWindow, from: nil)
        if videos.tool == .select, let o = overlays.first(where: { videos.pick == .piece($0.piece.id) }),
           let g = Self.corners.first(where: { let q = $0.point(in: o.frame); return hypot(q.x - spot.x, q.y - spot.y) <= 9 }) { drag = .grow(o.piece, o.frame, g); return }
        if videos.tool == .select, let z = videos.pickedZoom, let f = zoomFrame(z) {
            if let g = Self.corners.first(where: { let q = $0.point(in: f); return hypot(q.x - spot.x, q.y - spot.y) <= 9 }) { drag = .frame(z, g); return }
            if f.contains(spot) { drag = .pan(z, spot); return }
        }
        /// Une vidéo posée par-dessus, si aucune annotation n'est devant elle.
        func overlayHit() -> Bool {
            guard videos.tool == .select, let o = overlays.last(where: { $0.frame.contains(spot) }) else { return false }
            videos.pick = .piece(o.piece.id)
            drag = .slide(o.piece, o.frame, spot)
            refresh()
            return true
        }
        guard let p = point(e), let n = now else { if !overlayHit() { videos.pick = nil; refresh() }; return }
        let near = 9 / n.zoom
        if videos.tool != .select {
            guard CGRect(origin: .zero, size: n.media.size).contains(p) else { return }
            drag = .new(p)
            return
        }
        if let s = videos.pickedNote, visible.contains(where: { $0.id == s.id }),
           let h = s.annotation.videoHandles.first(where: { hypot($0.1.x - p.x, $0.1.y - p.y) <= near }) { drag = .pull(s, h.0); return }
        // Le dernier posé est au-dessus ; un floutage est toujours dessous.
        let touched = visible.reversed().filter { $0.annotation.contains(p, tolerance: 6 / n.zoom) }
        if !touched.contains(where: { !$0.hides }), overlayHit() { return }
        if let hit = touched.first(where: { !$0.hides }) ?? touched.first {
            videos.pick = .note(hit.id)
            drag = .move(hit, p)
        } else { videos.pick = nil }
        refresh()
    }

    override func mouseDragged(with e: NSEvent) {
        let spot = convert(e.locationInWindow, from: nil), c = canvas
        switch drag {
        case .slide(var o, let f, let from): // au moins un bout reste sur l'image, pour pouvoir la reprendre
            let x = min(c.maxX - 24, max(c.minX - f.width + 24, f.minX + spot.x - from.x)), y = min(c.maxY - 24, max(c.minY - f.height + 24, f.minY + spot.y - from.y))
            o.box = box(CGRect(origin: CGPoint(x: x, y: y), size: f.size)); videos.update(o); refresh(); return
        case .grow(var o, let f, let g): // toujours aux bonnes proportions, le coin opposé ne bouge pas
            let far = Grip(-g.dx, -g.dy).point(in: f), w = min(c.width * 2, max(40, max(CGFloat(g.dx) * (spot.x - far.x), CGFloat(g.dy) * (spot.y - far.y) * f.width / f.height))), h = w * f.height / f.width
            o.box = box(CGRect(x: g.dx > 0 ? far.x : far.x - w, y: g.dy > 0 ? far.y : far.y - h, width: w, height: h)); videos.update(o); refresh(); return
        case .pan(var z, let from):
            guard let n = now else { return }
            z.area = Zoom.tidy(z.area.offsetBy(dx: (spot.x - from.x) / n.seen.width, dy: (spot.y - from.y) / n.seen.height)); videos.update(z); refresh(); return
        case .frame(var z, let g): // le coin opposé ne bouge pas, et l'image garde ses proportions
            guard let n = now else { return }
            let far = Grip(-g.dx, -g.dy).point(in: z.area), x = (spot.x - n.seen.minX) / n.seen.width, y = (spot.y - n.seen.minY) / n.seen.height
            let room = min(g.dx > 0 ? 1 - far.x : far.x, g.dy > 0 ? 1 - far.y : far.y)
            let s = max(Zoom.least, min(room, max(CGFloat(g.dx) * (x - far.x), CGFloat(g.dy) * (y - far.y))))
            z.area = Zoom.tidy(CGRect(x: g.dx > 0 ? far.x : far.x - s, y: g.dy > 0 ? far.y : far.y - s, width: s, height: s)); videos.update(z); refresh(); return
        default: break
        }
        guard let p = point(e), let n = now, let drag else { return }
        let inside = CGPoint(x: min(n.media.size.width, max(0, p.x)), y: min(n.media.size.height, max(0, p.y)))
        switch drag {
        case .new(let a): draft = videos.tool == .zoom ? Annotation(kind: .rectangle, start: a, end: inside) : make(a, inside, e, n.media)
        case .move(var s, let from): s.annotation = s.annotation.moved(dx: p.x - from.x, dy: p.y - from.y); videos.update(s)
        case .pull(var s, let h): s.annotation = s.annotation.pulled(h, to: inside); videos.update(s)
        case .slide, .grow, .pan, .frame: break
        }
        refresh()
    }

    override func mouseUp(with e: NSEvent) {
        defer { drag = nil; draft = nil; refresh() }
        guard let drag else { return }
        if case .new(let a) = drag, let n = now, let p = point(e) {
            let inside = CGPoint(x: min(n.media.size.width, max(0, p.x)), y: min(n.media.size.height, max(0, p.y)))
            if videos.tool == .zoom {
                guard hypot(inside.x - a.x, inside.y - a.y) >= 6 else { return }
                let r = CGRect(x: min(a.x, inside.x), y: min(a.y, inside.y), width: abs(a.x - inside.x), height: abs(a.y - inside.y)), s = n.media.size
                videos.zoom(CGRect(x: r.minX / s.width, y: r.minY / s.height, width: r.width / s.width, height: r.height / s.height), at: playback.head.time)
                window?.invalidateCursorRects(for: self)
            } else if let made = make(a, inside, e, n.media) { videos.add(made, at: playback.head.time); window?.invalidateCursorRects(for: self) }
        } else { videos.commit(tr("Déplacer")) }
    }
    private func make(_ a: CGPoint, _ b: CGPoint, _ e: NSEvent, _ m: Media) -> Annotation? {
        let t = videos.tool, end = e.modifierFlags.contains(.shift) && t != .text && t != .callout ? constrained(b, from: a, arrow: t == .arrow) : b
        return t.made(videos.look(t), from: a, to: end, number: Annotation.nextNumber(in: videos.state.notes.filter { $0.media == m.id }.map(\.annotation)), in: m.size)
    }
}

/// Vue transparente au-dessus du film.
private final class NotesLayer: NSView {
    private weak var stage: StageView?
    init(_ s: StageView) { stage = s; super.init(frame: .zero); wantsLayer = true; layer?.zPosition = 1 }
    required init?(coder: NSCoder) { fatalError("non utilisé") }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func draw(_ r: NSRect) { if let c = NSGraphicsContext.current?.cgContext { stage?.paint(c) } }
}

struct StageBox: NSViewRepresentable {
    @ObservedObject var videos: VideoModel
    @ObservedObject var head: Playhead
    let playback: Playback
    func makeNSView(context: Context) -> StageView {
        let v = StageView(videos, playback)
        DispatchQueue.main.async { v.window?.makeFirstResponder(v) } // Espace lance la lecture sans avoir cliqué
        return v
    }
    func updateNSView(_ v: StageView, context: Context) { v.refresh(); v.window?.invalidateCursorRects(for: v) }
}
