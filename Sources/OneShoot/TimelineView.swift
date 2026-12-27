import AppKit
import OneShootCore
import SwiftUI

/// La frise : les passages mis bout à bout, et dessous les annotations.
final class TimelineStrip: NSView {
    private let videos: VideoModel, playback: Playback
    /// Agrandissement choisi ; à 1, tout le montage tient dans la largeur.
    var zoom = 1.0 { didSet { if zoom != oldValue { fit() } } }
    static let ruler: CGFloat = 20, film: CGFloat = 54, row: CGFloat = 24, side: CGFloat = 14
    private enum Drag { case head, trim(Clip, left: Bool, CGFloat), clip(UUID, CGFloat), note(Note, Part, CGFloat, speed: Double) }
    enum Part { case left, body, right }
    private var drag: Drag?
    /// Rang où tombera le passage déplacé.
    private(set) var target: Int?

    init(_ v: VideoModel, _ p: Playback) {
        videos = v; playback = p
        super.init(frame: CGRect(x: 0, y: 0, width: 600, height: 120))
        setAccessibilityLabel("Frise du montage")
    }
    required init?(coder: NSCoder) { fatalError("non utilisé") }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Échelle gardée pendant un geste : sinon la frise se réajusterait sous la souris.
    private var held: CGFloat?
    /// Points par seconde.
    var pace: CGFloat { held ?? max(1, bounds.width - 2 * Self.side) / CGFloat(max(0.1, videos.state.length)) }
    func x(_ t: Double) -> CGFloat { Self.side + CGFloat(t) * pace }
    func time(_ x: CGFloat) -> Double { Double((x - Self.side) / pace) }

    /// Largeur selon l'agrandissement, hauteur selon les annotations.
    func fit() {
        guard let room = enclosingScrollView?.contentSize else { return }
        let h = max(room.height, Self.ruler + Self.film + 8 + CGFloat(videos.state.notes.count) * Self.row + 4)
        let size = CGSize(width: max(room.width, room.width * zoom), height: h)
        if frame.size != size { setFrameSize(size) }
        needsDisplay = true
    }
    /// Garde la tête de lecture à l'écran pendant la lecture.
    func follow() {
        needsDisplay = true
        guard playback.head.playing, let s = enclosingScrollView, zoom > 1 else { return }
        let at = x(playback.head.time), v = s.documentVisibleRect
        if at > v.maxX - 20 || at < v.minX { scroll(CGPoint(x: max(0, at - 40), y: v.minY)) }
    }

    func clipFrame(_ i: Int) -> CGRect { CGRect(x: x(videos.state.offset(i)), y: Self.ruler, width: CGFloat(videos.state.clips[i].length) * pace, height: Self.film) }
    /// Barres d'une annotation, une par moment où elle se voit.
    func bars(_ i: Int) -> [CGRect] {
        videos.state.spans(videos.state.notes[i]).map { CGRect(x: x($0.lowerBound), y: Self.ruler + Self.film + 8 + CGFloat(i) * Self.row, width: max(6, CGFloat($0.upperBound - $0.lowerBound) * pace), height: Self.row - 4) }
    }

    // MARK: Dessin

    override func draw(_ dirty: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        Theme.canvasNS.setFill(); bounds.fill()
        let s = videos.state
        // Une graduation tous les 70 points au moins.
        let step = [0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600].first { CGFloat($0) * pace >= 70 } ?? 1200
        let ink: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular), .foregroundColor: Theme.navyNS.withAlphaComponent(0.75)]
        for t in stride(from: 0, through: s.length, by: step) {
            Theme.navyNS.withAlphaComponent(0.3).setFill(); CGRect(x: x(t), y: 13, width: 1, height: 7).fill()
            clock(t, tenths: step < 1).draw(at: CGPoint(x: x(t) + 3, y: 2), withAttributes: ink)
        }
        for (i, c) in s.clips.enumerated() {
            let f = clipFrame(i).insetBy(dx: 1, dy: 0), shape = NSBezierPath(roundedRect: f, xRadius: 5, yRadius: 5), on = videos.pick == .clip(c.id)
            guard f.intersects(dirty) else { continue }
            ctx.saveGState()
            shape.addClip()
            Theme.navyNS.setFill(); f.fill()
            let strip = playback.strips[c.media] ?? []
            if let first = strip.first {
                let w = f.height * CGFloat(first.image.width) / CGFloat(first.image.height)
                for px in stride(from: f.minX, to: f.maxX, by: w) where CGRect(x: px, y: f.minY, width: w, height: f.height).intersects(dirty) {
                    let t = c.start + Double((px + w / 2 - f.minX) / pace) * c.speed
                    let near = strip.min { abs($0.time - t) < abs($1.time - t) }!
                    NSImage(cgImage: near.image, size: .zero).draw(in: CGRect(x: px, y: f.minY, width: w, height: f.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                }
            }
            let tags = (c.speed == 1 ? [] : ["\(c.speed.formatted(.number.locale(Locale(identifier: "fr_FR"))))×"]) + (c.volume == 0 ? ["muet"] : [])
            if !tags.isEmpty {
                let t = NSAttributedString(string: tags.joined(separator: " · "), attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .bold), .foregroundColor: NSColor.white])
                let r = CGRect(x: f.minX + 5, y: f.maxY - 20, width: t.size().width + 10, height: 16)
                Theme.navyNS.setFill(); NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4).fill()
                t.draw(at: CGPoint(x: r.minX + 5, y: r.minY + 1))
            }
            ctx.restoreGState()
            (on ? Theme.redNS : Theme.navyNS.withAlphaComponent(0.35)).setStroke()
            shape.lineWidth = on ? 3 : 1
            shape.stroke()
            if on { for e in [f.minX, f.maxX - 6] { Theme.redNS.setFill(); CGRect(x: e, y: f.minY + 4, width: 6, height: f.height - 8).fill(); NSColor.white.setFill(); CGRect(x: e + 2.5, y: f.midY - 8, width: 1, height: 16).fill() } }
        }
        for (i, n) in s.notes.enumerated() {
            let on = videos.pick == .note(n.id), t = VideoTool(n.annotation)
            let name = n.annotation.kind.isWritten || n.annotation.kind == .number ? "\(t.label) : \(n.annotation.text.replacingOccurrences(of: "\n", with: " "))" : t.label
            for r in bars(i) where r.intersects(dirty) {
                let b = NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4)
                (n.hides ? Theme.navyNS : NSColor.white).setFill(); b.fill()
                (on ? Theme.redNS : Theme.navyNS.withAlphaComponent(0.4)).setStroke(); b.lineWidth = on ? 2.5 : 1; b.stroke()
                ctx.saveGState(); b.addClip()
                name.draw(at: CGPoint(x: r.minX + 7, y: r.minY + 3), withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: n.hides ? NSColor.white : Theme.navyNS])
                ctx.restoreGState()
            }
        }
        if let target {
            Theme.redNS.setFill(); CGRect(x: x(s.offset(target)) - 2, y: Self.ruler - 4, width: 4, height: Self.film + 8).fill()
        }
        let at = x(playback.head.time)
        Theme.redNS.setFill()
        CGRect(x: at - 1, y: 0, width: 2, height: bounds.height).fill()
        NSBezierPath(roundedRect: CGRect(x: at - 6, y: 0, width: 12, height: 12), xRadius: 3, yRadius: 3).fill()
    }

    // MARK: Souris et clavier

    override func keyDown(with e: NSEvent) { if !studioKey(e, videos, playback) { super.keyDown(with: e) } }
    override func resetCursorRects() {
        for i in videos.state.clips.indices { let f = clipFrame(i); for e in [f.minX, f.maxX - 7] { addCursorRect(CGRect(x: e, y: f.minY, width: 7, height: f.height), cursor: .resizeLeftRight) } }
        for i in videos.state.notes.indices { for f in bars(i) { for e in [f.minX, f.maxX - 6] { addCursorRect(CGRect(x: e, y: f.minY, width: 6, height: f.height), cursor: .resizeLeftRight) } } }
    }

    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self)
        playback.pause()
        let p = convert(e.locationInWindow, from: nil), s = videos.state
        held = nil
        held = pace
        drag = nil
        if p.y >= Self.ruler, p.y < Self.ruler + Self.film, let i = s.clips.indices.first(where: { clipFrame($0).contains(p) }) {
            let f = clipFrame(i), c = s.clips[i], edge = min(7, f.width / 4)
            videos.pick = .clip(c.id)
            if p.x < f.minX + edge { drag = .trim(c, left: true, p.x) } else if p.x > f.maxX - edge { drag = .trim(c, left: false, p.x) } else {
                drag = .clip(c.id, p.x)
                playback.seek(time(p.x))
            }
        } else if let i = s.notes.indices.reversed().first(where: { bars($0).contains { $0.insetBy(dx: -2, dy: -1).contains(p) } }) {
            let n = s.notes[i], f = bars(i).first { $0.insetBy(dx: -2, dy: -1).contains(p) }!, edge = min(7, f.width / 4)
            videos.pick = .note(n.id)
            let speed = s.locate(time(p.x)).map { s.clips[$0.index].speed } ?? 1
            drag = .note(n, p.x < f.minX + edge ? .left : p.x > f.maxX - edge ? .right : .body, p.x, speed: speed)
            // On doit voir ce qu'on vient de choisir.
            if !s.spans(n).contains(where: { $0.lowerBound <= playback.head.time && playback.head.time < $0.upperBound }) { playback.seek(max(0, time(f.minX)) + 0.02) }
        } else {
            if p.y >= Self.ruler { videos.pick = nil }
            drag = .head
            playback.seek(time(p.x))
        }
        needsDisplay = true
    }

    override func mouseDragged(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        switch drag {
        case .head: playback.seek(time(p.x))
        case .trim(let c, let left, let from):
            let d = Double((p.x - from) / pace) * c.speed, limit = videos.record?.media(c.media)?.duration ?? c.end
            if left { videos.state.trim(c.id, start: c.start + d, limit: limit) } else { videos.state.trim(c.id, end: c.end + d, limit: limit) }
        case .clip(let id, let from):
            guard target != nil || abs(p.x - from) > 5 else { return }
            // Avant le premier passage dont le milieu est à droite de la souris.
            let i = videos.state.clips.indices.first { clipFrame($0).midX > p.x } ?? videos.state.clips.count
            target = videos.state.clips.count > 1 ? i : nil
            _ = id
        case .note(var n, let part, let from, let speed):
            let d = Double((p.x - from) / pace) * speed, limit = videos.record?.media(n.media)?.duration ?? n.end, long = n.end - n.start
            switch part {
            case .left: n.start = max(0, min(n.end - VideoEdit.least, n.start + d))
            case .right: n.end = min(limit, max(n.start + VideoEdit.least, n.end + d))
            case .body: n.start = max(0, min(limit - long, n.start + d)); n.end = n.start + long
            }
            videos.update(n)
        case nil: break
        }
        if drag != nil { autoscroll(with: e) }
        needsDisplay = true
    }

    override func mouseUp(with e: NSEvent) {
        defer { drag = nil; target = nil; held = nil; fit(); window?.invalidateCursorRects(for: self) }
        switch drag {
        case .trim: videos.commit("Raccourcir")
        case .note: videos.commit("Changer le moment")
        case .clip(let id, _):
            guard let target, let i = videos.state.clips.firstIndex(where: { $0.id == id }) else { return }
            videos.state.moveClip(id, to: target > i ? target - 1 : target)
            videos.commit("Déplacer le passage")
        case .head, nil: break
        }
    }
}

struct TimelineBox: NSViewRepresentable {
    @ObservedObject var videos: VideoModel
    @ObservedObject var playback: Playback
    @ObservedObject var head: Playhead
    var zoom: Double

    /// Refait la largeur quand la fenêtre change.
    final class Scroll: NSScrollView {
        override func layout() { super.layout(); (documentView as? TimelineStrip)?.fit() }
    }
    func makeNSView(context: Context) -> Scroll {
        let s = Scroll()
        s.documentView = TimelineStrip(videos, playback)
        s.hasHorizontalScroller = true; s.hasVerticalScroller = true; s.autohidesScrollers = true
        s.backgroundColor = Theme.canvasNS
        return s
    }
    func updateNSView(_ s: Scroll, context: Context) {
        guard let t = s.documentView as? TimelineStrip else { return }
        t.zoom = zoom
        t.fit()
        t.follow()
        s.window?.invalidateCursorRects(for: t)
    }
}
