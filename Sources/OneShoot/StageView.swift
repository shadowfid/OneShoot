import AVFoundation
import AppKit
import OneShootCore
import SwiftUI

/// Touches communes à la scène et à la frise.
@MainActor
func studioKey(_ e: NSEvent, _ v: VideoModel, _ p: Playback) -> Bool {
    guard e.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return false }
    switch e.keyCode {
    case 49: p.toggle()
    case 51, 117: v.removePicked()
    case 53: v.pick = nil; v.tool = .select
    case 123, 124:
        p.pause()
        p.seek(p.head.time + (e.keyCode == 123 ? -1 : 1) * (e.modifierFlags.contains(.shift) ? 1 : 1 / 30))
    default: return false
    }
    return true
}

/// L'image de la vidéo, et les annotations qu'on y pose à la souris.
final class StageView: NSView {
    private let videos: VideoModel, playback: Playback
    private let film = AVPlayerLayer()
    private let front = CALayer()
    private enum Drag { case new(CGPoint), move(Note, CGPoint), pull(Note, Annotation.Handle) }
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
        setAccessibilityLabel("Image de la vidéo")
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
    private var now: (media: Media, time: Double, box: CGRect, zoom: CGFloat)? {
        guard let (i, t) = videos.state.locate(playback.head.time), let m = videos.record?.media(videos.state.clips[i].media) else { return nil }
        let box = Self.fit(CGSize(width: m.width, height: m.height), in: canvas)
        return (m, t, box, box.width / m.size.width)
    }
    private var visible: [Note] { now.map { n in videos.state.notes(of: n.media.id, at: n.time) } ?? [] }

    func point(_ e: NSEvent) -> CGPoint? {
        let p = convert(e.locationInWindow, from: nil)
        return now.map { CGPoint(x: (p.x - $0.box.minX) / $0.zoom, y: (p.y - $0.box.minY) / $0.zoom) }
    }

    // MARK: Dessin

    fileprivate func paint(_ ctx: CGContext) {
        guard let n = now else { return }
        ctx.saveGState()
        ctx.clip(to: n.box)
        ctx.translateBy(x: n.box.minX, y: n.box.minY); ctx.scaleBy(x: n.zoom, y: n.zoom)
        for v in visible where !v.hides { Renderer.draw(v.annotation, in: ctx) }
        if let draft {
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
            let r = CGRect(x: out(h).x - 5, y: out(h).y - 5, width: 10, height: 10)
            ctx.setFillColor(.white); ctx.fillEllipse(in: r)
            ctx.setStrokeColor(Theme.redNS.cgColor); ctx.setLineWidth(2); ctx.strokeEllipse(in: r)
        }
    }

    // MARK: Souris et clavier

    override func resetCursorRects() { addCursorRect(bounds, cursor: videos.tool == .select ? .arrow : .crosshair) }
    override func keyDown(with e: NSEvent) { if !studioKey(e, videos, playback) { super.keyDown(with: e) } }

    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self) // termine aussi une saisie dans le panneau
        playback.pause()
        guard let p = point(e), let n = now else { return }
        let near = 9 / n.zoom
        if videos.tool != .select {
            guard CGRect(origin: .zero, size: n.media.size).contains(p) else { return }
            drag = .new(p)
            return
        }
        if let s = videos.pickedNote, visible.contains(where: { $0.id == s.id }),
           let h = s.annotation.videoHandles.first(where: { hypot($0.1.x - p.x, $0.1.y - p.y) <= near }) { drag = .pull(s, h.0); return }
        // Le dernier posé est au-dessus ; un floutage est toujours dessous.
        let order = visible.filter { !$0.hides }.reversed() + visible.filter(\.hides).reversed()
        if let hit = order.first(where: { $0.annotation.contains(p, tolerance: 6 / n.zoom) }) {
            videos.pick = .note(hit.id)
            drag = .move(hit, p)
        } else { videos.pick = nil }
        refresh()
    }

    override func mouseDragged(with e: NSEvent) {
        guard let p = point(e), let n = now, let drag else { return }
        let inside = CGPoint(x: min(n.media.size.width, max(0, p.x)), y: min(n.media.size.height, max(0, p.y)))
        switch drag {
        case .new(let a): draft = make(a, inside, e, n.media)
        case .move(var s, let from): s.annotation = s.annotation.moved(dx: p.x - from.x, dy: p.y - from.y); videos.update(s)
        case .pull(var s, let h): s.annotation = s.annotation.pulled(h, to: inside); videos.update(s)
        }
        refresh()
    }

    override func mouseUp(with e: NSEvent) {
        defer { drag = nil; draft = nil; refresh() }
        guard let drag else { return }
        if case .new(let a) = drag, let n = now, let p = point(e) {
            let inside = CGPoint(x: min(n.media.size.width, max(0, p.x)), y: min(n.media.size.height, max(0, p.y)))
            if let made = make(a, inside, e, n.media) { videos.add(made, at: playback.head.time); window?.invalidateCursorRects(for: self) }
        } else { videos.commit("Déplacer") }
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
