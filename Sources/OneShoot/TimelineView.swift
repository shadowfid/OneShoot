import AppKit
import OneShootCore
import SwiftUI

/// Rangées de la frise, de haut en bas. Partagé par la frise et les noms des pistes à sa gauche.
struct Lanes {
    enum Row { case markers(MarkerTrack), film, sound, caption, zoom(Int), track(Track), note(Int) }
    static let ruler: CGFloat = 20, film: CGFloat = 54, sound: CGFloat = 34, video: CGFloat = 46, note: CGFloat = 24, label: CGFloat = 22, gap: CGFloat = 4
    let rows: [(row: Row, y: CGFloat, height: CGFloat)]
    let height: CGFloat

    init(_ e: VideoEdit) {
        var out: [(Row, CGFloat, CGFloat)] = [], y = Self.ruler
        func add(_ r: Row, _ h: CGFloat) { out.append((r, y, h)); y += h + Self.gap }
        for t in e.markerTracks { add(.markers(t), Self.note + CGFloat(e.lines(on: t.id).max() ?? 0) * Self.label) } // en haut : leurs traits descendent sur toutes les autres
        // Comme sur l'image : la piste du dessus passe devant les autres, et toutes devant la vidéo principale.
        for t in e.screens { add(.track(t), Self.video) }
        add(.film, Self.film); add(.sound, Self.sound)
        for t in e.voices { add(.track(t), Self.sound) }
        if e.captions.contains(where: { !e.spans($0).isEmpty }) { add(.caption, Self.note) }
        for (i, z) in e.zooms.enumerated() where !e.spans(z).isEmpty { out.append((.zoom(i), y, Self.note - 4)); y += Self.note }
        for (i, n) in e.notes.enumerated() where !e.spans(n).isEmpty { out.append((.note(i), y, Self.note - 4)); y += Self.note }
        rows = out; height = y + 4
    }
    func track(_ id: UUID) -> (y: CGFloat, height: CGFloat)? { rows.first { if case .track(let t) = $0.row { t.id == id } else { false } }.map { ($0.y, $0.height) } }
    func note(_ i: Int) -> (y: CGFloat, height: CGFloat)? { rows.first { if case .note(let k) = $0.row { k == i } else { false } }.map { ($0.y, $0.height) } }
    func zoom(_ i: Int) -> (y: CGFloat, height: CGFloat)? { rows.first { if case .zoom(let k) = $0.row { k == i } else { false } }.map { ($0.y, $0.height) } }
    var caption: (y: CGFloat, height: CGFloat)? { rows.first { if case .caption = $0.row { true } else { false } }.map { ($0.y, $0.height) } }
    /// Haut de la vidéo principale, sous les pistes de repères.
    var top: CGFloat { rows.first { if case .film = $0.row { true } else { false } }?.y ?? Self.ruler }
    func markers(_ id: UUID) -> (y: CGFloat, height: CGFloat)? { rows.first { if case .markers(let t) = $0.row { t.id == id } else { false } }.map { ($0.y, $0.height) } }
    /// Piste de repères sous cette hauteur.
    func markers(at y: CGFloat) -> UUID? {
        for r in rows where y >= r.y && y < r.y + r.height + Self.gap { if case .markers(let t) = r.row { return t.id } }
        return nil
    }
    /// Piste sous cette hauteur ; `VideoEdit.main` pour le son de la vidéo.
    func track(at y: CGFloat) -> UUID? {
        guard let r = rows.first(where: { y >= $0.y && y < $0.y + $0.height + Self.gap }) else { return nil }
        switch r.row { case .track(let t): return t.id; case .sound: return VideoEdit.main; default: return nil }
    }
}

/// La frise : la vidéo principale et son son, les pistes ajoutées, puis les annotations.
final class TimelineStrip: NSView {
    private let videos: VideoModel, playback: Playback
    /// Agrandissement choisi ; à 1, tout le montage tient dans la largeur.
    var zoom = 1.0 { didSet { if zoom != oldValue { fit() } } }
    static let side: CGFloat = 14
    private enum Drag { case head, trim(Clip, left: Bool, CGFloat), clip(UUID, CGFloat), note(Note, Part, CGFloat, speed: Double), piece(Piece, Part, CGFloat), zoom(Zoom, Part, CGFloat, speed: Double), caption(Caption, Part, CGFloat, speed: Double), marker(Flag, Hold, CGFloat, mate: Flag?), range(Double, CGFloat) }
    enum Part { case left, body, right }
    private var drag: Drag?
    /// L'étiquette saisie a bougé.
    private var shifted = false
    /// Rang où tombera le passage déplacé.
    private(set) var target: Int?

    init(_ v: VideoModel, _ p: Playback) {
        videos = v; playback = p
        super.init(frame: CGRect(x: 0, y: 0, width: 600, height: 120))
        setAccessibilityLabel(tr("Frise du montage"))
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
    private var lanes: Lanes { Lanes(videos.state) }

    /// Largeur selon l'agrandissement, hauteur selon les rangées.
    func fit() {
        guard let room = enclosingScrollView?.contentSize else { return }
        let size = CGSize(width: max(room.width, room.width * zoom), height: max(room.height, lanes.height))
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

    func clipFrame(_ i: Int) -> CGRect { CGRect(x: x(videos.state.offset(i)), y: lanes.top, width: CGFloat(videos.state.clips[i].length) * pace, height: Lanes.film) }
    func pieceFrame(_ p: Piece) -> CGRect {
        guard let l = lanes.track(p.track) else { return .null }
        return CGRect(x: x(p.at), y: l.y, width: max(4, CGFloat(p.length) * pace), height: l.height)
    }
    /// Barres d'une annotation, une par moment où elle se voit.
    func bars(_ i: Int) -> [CGRect] {
        guard let l = lanes.note(i) else { return [] }
        return videos.state.spans(videos.state.notes[i]).map { CGRect(x: x($0.lowerBound), y: l.y, width: max(6, CGFloat($0.upperBound - $0.lowerBound) * pace), height: l.height) }
    }

    func zoomBars(_ i: Int) -> [CGRect] {
        guard let l = lanes.zoom(i) else { return [] }
        return videos.state.spans(videos.state.zooms[i]).map { CGRect(x: x($0.lowerBound), y: l.y, width: max(6, CGFloat($0.upperBound - $0.lowerBound) * pace), height: l.height) }
    }

    /// Tous les sous-titres sont sur la même rangée.
    func captionBars(_ i: Int) -> [CGRect] {
        guard let l = lanes.caption else { return [] }
        return videos.state.spans(videos.state.captions[i]).map { CGRect(x: x($0.lowerBound), y: l.y, width: max(6, CGFloat($0.upperBound - $0.lowerBound) * pace), height: l.height) }
    }

    /// Un repère tel qu'on le voit : son étiquette, et ses poignées à `at` et `to`.
    struct Flag {
        let marker: Marker, at: Double, to: Double, frame: CGRect
        var hasHandles: Bool { [.point, .region].contains(marker.kind) }
    }
    /// Ce qu'on saisit : toute l'étiquette, son début ou sa fin.
    enum Hold { case all, start, end }
    /// Demi-largeur des poignées « < o > ».
    static let grip: CGFloat = 11

    /// Étiquettes des repères. Un début s'étend à droite de son trait, une fin à gauche : elles entourent leur passage.
    func flags() -> [Flag] {
        let s = videos.state, lanes = lanes
        return s.markerTracks.flatMap { t -> [Flag] in
            guard let l = lanes.markers(t.id) else { return [] }
            let spots = s.spots(on: t.id), lines = s.lines(on: t.id)
            func pad(_ i: Int) -> CGFloat { [.point, .region].contains(spots[i].marker.kind) ? Self.grip : 0 }
            let wide = spots.map { m in min(200, (m.marker.label as NSString).size(withAttributes: [.font: Self.flagFont]).width.rounded(.up) + ([.point, .region].contains(m.marker.kind) ? 13 : 25)) }
            /// Place de l'étiquette `i` entre deux traits, partagée si les deux s'y étendent.
            func room(_ i: Int, left: Bool) -> CGFloat {
                guard let j = left ? spots.indices.last(where: { $0 < i && lines[$0] == lines[i] }) : spots.indices.first(where: { $0 > i && lines[$0] == lines[i] }) else { return left ? x(spots[i].at) : .infinity }
                let gap = abs(x(left ? spots[j].to : spots[j].at) - x(spots[i].at)) - 2 - pad(i) - pad(j), shares = left ? ![.end, .region].contains(spots[j].marker.kind) : spots[j].marker.kind == .end
                return shares ? max(gap / 2, gap - wide[j] - 2) : gap
            }
            return spots.enumerated().map { i, m in
                let y = l.y + 2 + CGFloat(lines[i]) * Lanes.label, high = Lanes.note - 4
                if m.marker.kind == .region { // au milieu de sa ligne
                    let a = x(m.at) + 6, b = x(m.to) - 6, w = max(0, min(wide[i], b - a))
                    return Flag(marker: m.marker, at: m.at, to: m.to, frame: CGRect(x: (a + b - w) / 2, y: y, width: w, height: high))
                }
                let left = m.marker.kind == .end, w = max(8, min(wide[i], room(i, left: left)))
                return Flag(marker: m.marker, at: m.at, to: m.at, frame: CGRect(x: left ? x(m.at) - w : x(m.at) + pad(i), y: y, width: w, height: high))
            }
        }
    }
    private static let flagFont = NSFont.systemFont(ofSize: 11, weight: .semibold)
    /// Étiquette sous ce point ; la dernière posée d'abord, si elles se touchent.
    private func flag(at p: CGPoint) -> Flag? { hold(at: p)?.flag }
    /// Ce qui se trouve sous ce point. Le rond d'une frontière commune tient les deux régions ; un chevron, seulement la sienne.
    func hold(at p: CGPoint) -> (flag: Flag, part: Hold, mate: Flag?)? {
        let all = flags(), near = all.filter { abs(p.y - $0.frame.midY) <= $0.frame.height / 2 + 2 }
        for f in near.reversed() where f.hasHandles {
            let a = p.x - x(f.at), b = p.x - x(f.to)
            if f.marker.kind == .point {
                if abs(a) <= 4 { return (f, .all, nil) }
                if abs(a) <= Self.grip { return (f, a < 0 ? .start : .end, nil) }
                continue
            }
            let left = a >= -Self.grip && a <= 4, right = b >= -4 && b <= Self.grip
            guard left || right else { continue }
            let part: Hold = left && right ? (abs(a) < abs(b) ? .start : .end) : left ? .start : .end, d = part == .start ? a : b
            let other = near.first { $0.marker.id != f.marker.id && $0.marker.kind == .region && $0.marker.track == f.marker.track && abs(part == .start ? $0.to - f.at : $0.at - f.to) < 0.03 }
            // Hors du rond, d'une frontière commune, chaque chevron est à celle qu'il montre.
            if let other, abs(d) > 4, part == .start ? d > 0 : d < 0 { return (other, part == .start ? .end : .start, nil) }
            return (f, part, abs(d) <= 4 ? other : nil)
        }
        if let f = near.last(where: { $0.frame.contains(p) }) ?? near.last(where: { $0.marker.kind == .region && p.x > x($0.at) && p.x < x($0.to) }) ?? near.last(where: { $0.frame.insetBy(dx: -2, dy: 0).contains(p) }) { return (f, .all, nil) }
        return nil
    }

    private func draw(_ flags: [Flag], _ dirty: NSRect, _ ctx: CGContext) {
        let s = videos.state, lanes = lanes
        // Le passage entre un début et sa fin : une bande sur sa piste, et un voile léger sur les autres.
        for t in s.markerTracks {
            guard let l = lanes.markers(t.id) else { continue }
            for r in s.stretches(on: t.id) {
                let a = x(r.from), w = x(r.to) - a, color = r.start.color.nsColor
                if r.start.id != r.end.id { color.withAlphaComponent(0.32).setFill(); CGRect(x: a, y: l.y + 2, width: w, height: Lanes.note - 4).fill(using: .sourceOver) }
                if t.on { color.withAlphaComponent(0.09).setFill(); CGRect(x: a, y: l.y + l.height, width: w, height: bounds.height).fill(using: .sourceOver) }
            }
        }
        for f in flags {
            let on = videos.pick == .marker(f.marker.id), shown = s.markerTracks.first { $0.id == f.marker.track }?.on == true, kind = f.marker.kind
            let color = f.marker.color.nsColor, wide: CGFloat = on ? 3 : f.hasHandles ? 1.5 : 2.5
            for at in kind == .region ? [x(f.at), x(f.to)] : [x(f.at)] where shown || on { // liseré clair : le trait se voit aussi sur une image de sa couleur
                let line = CGRect(x: at - wide / 2, y: f.frame.minY, width: wide, height: bounds.height - f.frame.minY)
                (f.marker.color == .white ? Theme.navyNS : NSColor.white).withAlphaComponent(0.6).setFill(); line.insetBy(dx: -1, dy: 0).fill(using: .sourceOver)
                color.setFill()
                if kind == .end { for y in stride(from: line.minY, to: line.maxY, by: 9) { CGRect(x: line.minX, y: y, width: wide, height: 6).fill() } } else { line.fill() } // une fin est en pointillé
            }
            if f.hasHandles { handles(f, on: on, dirty) }
            guard f.frame.width > 0, f.frame.insetBy(dx: -4, dy: -4).intersects(dirty) else { continue }
            let b = NSBezierPath(roundedRect: f.frame.insetBy(dx: kind == .end ? 1 : 0, dy: kind == .end ? 1 : 0), xRadius: 4, yRadius: 4)
            (kind == .end ? NSColor.white : color).setFill(); b.fill()
            // Début : fond plein. Fin : fond blanc et contour de couleur.
            (on ? Theme.navyNS : kind == .end ? (f.marker.color == .white ? Theme.navyNS : color) : Theme.navyNS.withAlphaComponent(0.3)).setStroke(); b.lineWidth = on || kind == .end ? 2 : 1; b.stroke()
            guard f.frame.width > 16 else { continue }
            let ink = kind == .end ? Theme.navyNS : f.marker.color.readableInk.nsColor
            var text = CGRect(x: f.frame.minX + 6, y: f.frame.minY + 3, width: f.frame.width - 10, height: f.frame.height - 4)
            ink.setFill()
            switch kind {
            case .start: // ▶ au pied du trait
                let p = NSBezierPath(); p.move(to: CGPoint(x: f.frame.minX + 6, y: f.frame.midY - 4)); p.line(to: CGPoint(x: f.frame.minX + 13, y: f.frame.midY)); p.line(to: CGPoint(x: f.frame.minX + 6, y: f.frame.midY + 4)); p.close(); p.fill()
                text.origin.x += 11; text.size.width -= 11
            case .end: // ■ contre le trait
                CGRect(x: f.frame.maxX - 13, y: f.frame.midY - 3.5, width: 7, height: 7).fill()
                text.size.width -= 11
            case .point, .region: break
            }
            guard text.width > 8 else { continue }
            let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingTail
            f.marker.label.draw(with: text, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: [.font: Self.flagFont, .foregroundColor: ink, .paragraphStyle: p])
        }
    }

    /// « < o > » sur un instant ; « < o » et « o > » aux bouts d'une région, reliés par une ligne sous son nom.
    private func handles(_ f: Flag, on: Bool, _ dirty: NSRect) {
        let y = f.frame.midY, a = x(f.at), b = x(f.to), region = f.marker.kind == .region
        guard CGRect(x: a - 14, y: f.frame.minY, width: b - a + 28, height: f.frame.height).intersects(dirty) else { return }
        let ink = on ? Theme.redNS : Theme.navyNS, color = f.marker.color.nsColor
        if region {
            color.withAlphaComponent(0.28).setFill(); CGRect(x: a, y: f.frame.minY, width: b - a, height: f.frame.height).fill(using: .sourceOver)
            ink.setFill(); CGRect(x: a, y: y - 1, width: b - a, height: 2).fill()
        }
        func chevron(_ at: CGFloat, _ way: CGFloat) {
            let p = NSBezierPath()
            p.move(to: CGPoint(x: at + way * 5.5, y: y - 5)); p.line(to: CGPoint(x: at + way * 10, y: y)); p.line(to: CGPoint(x: at + way * 5.5, y: y + 5))
            p.lineWidth = 2; p.lineCapStyle = .round; p.lineJoinStyle = .round
            ink.setStroke(); p.stroke()
        }
        func ring(_ at: CGFloat) {
            let o = NSBezierPath(ovalIn: CGRect(x: at - 4, y: y - 4, width: 8, height: 8))
            NSColor.white.setFill(); o.fill(); o.lineWidth = 1.75; ink.setStroke(); o.stroke()
        }
        chevron(a, -1); chevron(b, 1); ring(a)
        if region { ring(b) }
    }

    // MARK: Dessin

    override func draw(_ dirty: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        Theme.canvasNS.setFill(); bounds.fill()
        let s = videos.state, lanes = lanes
        for l in lanes.rows { // fond de chaque piste, pour voir où poser
            switch l.row {
            case .sound, .track, .caption, .markers: Theme.navyNS.withAlphaComponent(videos.pick == pickOf(l.row) ? 0.12 : 0.05).setFill(); CGRect(x: 0, y: l.y, width: bounds.width, height: l.height).fill()
            default: break
            }
        }
        // Une graduation tous les 70 points au moins.
        let step = [0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600].first { CGFloat($0) * pace >= 70 } ?? 1200
        let ink: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular), .foregroundColor: Theme.navyNS.withAlphaComponent(0.75)]
        for t in stride(from: 0, through: s.length, by: step) {
            Theme.navyNS.withAlphaComponent(0.3).setFill(); CGRect(x: x(t), y: 13, width: 1, height: 7).fill()
            clock(t, tenths: step < 1).draw(at: CGPoint(x: x(t) + 3, y: 2), withAttributes: ink)
        }
        for (i, c) in s.clips.enumerated() {
            let f = clipFrame(i).insetBy(dx: 1, dy: 0)
            guard f.insetBy(dx: 0, dy: -60).intersects(dirty) else { continue }
            block(f, on: videos.pick == .clip(c.id), dirty, ctx) {
                images(c.media, f, c.start, c.speed, dirty)
                tag((s.blend(i) > 0 ? [tr("transition")] : []) + (c.speed == 1 ? [] : [Self.times(c.speed)]) + (c.volume == 0 ? [tr("muet")] : []), f)
            }
            let w = CGRect(x: f.minX, y: lanes.top + Lanes.film + Lanes.gap, width: f.width, height: Lanes.sound)
            wave(c.media, c.sounds, w, c.start, c.speed, c.volume * s.volume, dirty, ctx)
        }
        for p in s.pieces {
            let f = pieceFrame(p).insetBy(dx: 1, dy: 0), t = s.track(p.track)
            guard f.intersects(dirty), let t else { continue }
            block(f, on: videos.pick == .piece(p.id), dirty, ctx, dim: !t.on) {
                if t.isVideo { images(p.media, f, p.start, p.speed, dirty) } else { NSColor.white.setFill(); f.fill(); wave(p.media, p.sounds, f, p.start, p.speed, p.volume * t.volume, dirty, ctx) }
                tag((p.speed == 1 ? [] : [Self.times(p.speed)]) + (p.volume == 0 ? [tr("muet")] : []), f)
            }
        }
        for (i, n) in s.notes.enumerated() {
            let on = videos.pick == .note(n.id), t = VideoTool(n.annotation)
            let name = n.annotation.kind.isWritten || n.annotation.kind == .number ? tr("\(t.label) : \(n.annotation.text.replacingOccurrences(of: "\n", with: " "))") : t.label
            for r in bars(i) where r.intersects(dirty) {
                let b = NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4)
                (n.hides ? Theme.navyNS : NSColor.white).setFill(); b.fill()
                (on ? Theme.redNS : Theme.navyNS.withAlphaComponent(0.4)).setStroke(); b.lineWidth = on ? 2.5 : 1; b.stroke()
                ctx.saveGState(); b.addClip()
                name.draw(at: CGPoint(x: r.minX + 7, y: r.minY + 3), withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: n.hides ? NSColor.white : Theme.navyNS])
                ctx.restoreGState()
            }
        }
        for (i, z) in s.zooms.enumerated() {
            for r in zoomBars(i) where r.intersects(dirty) {
                let b = NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4), on = videos.pick == .zoom(z.id)
                NSColor.white.setFill(); b.fill(); Theme.blueNS.withAlphaComponent(0.2).setFill(); b.fill()
                (on ? Theme.redNS : Theme.blueNS).setStroke(); b.lineWidth = on ? 2.5 : 1; b.stroke()
                ctx.saveGState(); b.addClip()
                tr("Zoom \(Self.times(Double((10 / z.area.width).rounded() / 10)))").draw(at: CGPoint(x: r.minX + 7, y: r.minY + 3), withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: Theme.navyNS])
                ctx.restoreGState()
            }
        }
        for (i, c) in s.captions.enumerated() {
            for r in captionBars(i).map({ $0.insetBy(dx: 0.5, dy: 0) }) where r.intersects(dirty) {
                let b = NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4), on = videos.pick == .caption(c.id)
                Theme.navyNS.setFill(); b.fill()
                if on { Theme.redNS.setStroke(); b.lineWidth = 2.5; b.stroke() }
                ctx.saveGState(); b.addClip()
                (c.text.isEmpty ? "…" : c.text.replacingOccurrences(of: "\n", with: " ")).draw(at: CGPoint(x: r.minX + 7, y: r.minY + 5), withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white])
                ctx.restoreGState()
            }
        }
        if videos.pick == .silences, let quiet = videos.quiet { // ce qui va partir
            for r in quiet {
                for l in lanes.rows {
                    switch l.row { case .film, .sound: break; case .track(let t) where videos.follows && !t.isBackground: break; default: continue }
                    let f = CGRect(x: x(r.lowerBound), y: l.y, width: max(2, x(r.upperBound) - x(r.lowerBound)), height: l.height)
                    guard f.intersects(dirty) else { continue }
                    Theme.redNS.withAlphaComponent(0.45).setFill(); f.fill(using: .sourceOver)
                    Theme.redNS.setFill(); CGRect(x: f.minX, y: f.minY, width: 1.5, height: f.height).fill(); CGRect(x: f.maxX - 1.5, y: f.minY, width: 1.5, height: f.height).fill()
                }
            }
        }
        if let r = videos.range {
            let a = x(r.lowerBound), b = x(r.upperBound)
            Theme.navyNS.withAlphaComponent(0.2).setFill(); CGRect(x: a, y: Lanes.ruler, width: b - a, height: bounds.height).fill(using: .sourceOver)
            Theme.navyNS.withAlphaComponent(0.35).setFill(); CGRect(x: a, y: 12, width: b - a, height: Lanes.ruler - 12).fill(using: .sourceOver)
            Theme.navyNS.setFill(); for e in [a, b - 1] { CGRect(x: e, y: 0, width: 1, height: bounds.height).fill() }
        }
        draw(flags(), dirty, ctx)
        if let target {
            Theme.redNS.setFill(); CGRect(x: x(s.offset(target)) - 2, y: lanes.top - 4, width: 4, height: Lanes.film + 8).fill()
        }
        let at = x(playback.head.time)
        Theme.redNS.setFill()
        CGRect(x: at - 1, y: 0, width: 2, height: bounds.height).fill()
        NSBezierPath(roundedRect: CGRect(x: at - 6, y: 0, width: 12, height: 12), xRadius: 3, yRadius: 3).fill()
    }
    private func pickOf(_ r: Lanes.Row) -> VideoModel.Pick? {
        switch r { case .sound: .track(VideoEdit.main); case .track(let t): .track(t.id); case .markers(let t): .markers(t.id); default: nil }
    }
    private static func times(_ v: Double) -> String { "\(v.formatted(.number.locale(Language.locale)))×" }

    /// Cadre arrondi, contour, et bords à saisir quand il est choisi.
    private func block(_ f: CGRect, on: Bool, _ dirty: NSRect, _ ctx: CGContext, dim: Bool = false, _ inside: () -> Void) {
        let shape = NSBezierPath(roundedRect: f, xRadius: 5, yRadius: 5)
        ctx.saveGState()
        shape.addClip()
        Theme.navyNS.setFill(); f.fill()
        inside()
        if dim { Theme.canvasNS.withAlphaComponent(0.7).setFill(); f.fill(using: .sourceOver) }
        ctx.restoreGState()
        (on ? Theme.redNS : Theme.navyNS.withAlphaComponent(0.35)).setStroke()
        shape.lineWidth = on ? 3 : 1
        shape.stroke()
        guard on, f.width > 16 else { return }
        for e in [f.minX, f.maxX - 6] { Theme.redNS.setFill(); CGRect(x: e, y: f.minY + 4, width: 6, height: f.height - 8).fill(); NSColor.white.setFill(); CGRect(x: e + 2.5, y: f.midY - 8, width: 1, height: 16).fill() }
    }
    private func images(_ media: UUID, _ f: CGRect, _ start: Double, _ speed: Double, _ dirty: NSRect) {
        guard let strip = playback.strips[media], let first = strip.first else { return }
        let w = max(8, f.height * CGFloat(first.image.width) / CGFloat(first.image.height))
        for px in stride(from: f.minX, to: f.maxX, by: w) where CGRect(x: px, y: f.minY, width: w, height: f.height).intersects(dirty) {
            let t = start + Double((px + w / 2 - f.minX) / pace) * speed
            let near = strip.min { abs($0.time - t) < abs($1.time - t) }!
            NSImage(cgImage: near.image, size: .zero).draw(in: CGRect(x: px, y: f.minY, width: w, height: f.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }
    private func tag(_ words: [String], _ f: CGRect) {
        guard !words.isEmpty else { return }
        let t = NSAttributedString(string: words.joined(separator: " · "), attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .bold), .foregroundColor: NSColor.white])
        let r = CGRect(x: f.minX + 5, y: f.maxY - 20, width: t.size().width + 10, height: 16)
        Theme.navyNS.setFill(); NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4).fill()
        t.draw(at: CGPoint(x: r.minX + 5, y: r.minY + 1))
    }
    /// Onde sonore, une barre tous les deux points. Sa hauteur suit le volume.
    private func wave(_ media: UUID, _ only: [Int]?, _ f: CGRect, _ start: Double, _ speed: Double, _ volume: Double, _ dirty: NSRect, _ ctx: CGContext) {
        let lists = (playback.waves[media] ?? []).enumerated().filter { only?.contains($0.offset) ?? true }.map(\.element)
        Theme.navyNS.withAlphaComponent(0.25).setFill(); CGRect(x: f.minX, y: f.midY - 0.5, width: f.width, height: 1).fill(using: .sourceOver)
        guard !lists.isEmpty, volume > 0 else { return }
        var bars: [CGRect] = []
        for px in stride(from: max(f.minX, dirty.minX - 2 - (dirty.minX - f.minX).truncatingRemainder(dividingBy: 2)), to: min(f.maxX, dirty.maxX), by: 2) {
            let a = start + Double((px - f.minX) / pace) * speed, b = a + Double(2 / pace) * speed
            let i = max(0, Int(a * Waves.rate)), j = max(i + 1, Int((b * Waves.rate).rounded(.up)))
            let top = lists.map { l in i < l.count ? l[i..<min(l.count, j)].max() ?? 0 : 0 }.max() ?? 0
            // Racine : une voix normale doit se voir, pas seulement les éclats.
            let h = CGFloat(min(1, sqrt(top) * Float(volume))) * (f.height - 6)
            if h >= 1 { bars.append(CGRect(x: px, y: f.midY - h / 2, width: 1.4, height: h)) }
        }
        ctx.setFillColor(Theme.navyNS.cgColor); ctx.fill(bars)
    }

    // MARK: Souris et clavier

    override func keyDown(with e: NSEvent) { if !studioKey(e, videos, playback) { super.keyDown(with: e) } }
    override func resetCursorRects() {
        let frames = videos.state.clips.indices.map(clipFrame) + videos.state.pieces.map(pieceFrame) + videos.state.notes.indices.flatMap(bars) + videos.state.zooms.indices.flatMap(zoomBars) + videos.state.captions.indices.flatMap(captionBars)
        for f in frames where f.width > 16 { for e in [f.minX, f.maxX - 7] { addCursorRect(CGRect(x: e, y: f.minY, width: 7, height: f.height), cursor: .resizeLeftRight) } }
        for f in flags() where f.hasHandles { for at in [f.at, f.to] { addCursorRect(CGRect(x: x(at) - Self.grip, y: f.frame.minY, width: 2 * Self.grip, height: f.frame.height), cursor: .resizeLeftRight) } }
    }
    private func part(_ x: CGFloat, _ f: CGRect) -> Part {
        let edge = min(7, f.width / 4)
        return x < f.minX + edge ? .left : x > f.maxX - edge ? .right : .body
    }

    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self)
        playback.pause()
        let p = convert(e.locationInWindow, from: nil), s = videos.state
        held = nil
        held = pace
        drag = nil
        if hold(at: p) == nil { videos.range = nil }
        if e.modifierFlags.contains(.shift), p.y < Lanes.ruler || hold(at: p) == nil { // Maj : choisir une plage, où qu'on soit
            videos.range = nil
            playback.seek(time(p.x))
            drag = .range(playback.head.time, p.x)
        } else if let h = hold(at: p) {
            let f = h.flag
            videos.choose(f.marker, f.at, f.to)
            playback.seek(h.part == .end ? f.to : f.at)
            shifted = false
            // Maj déplace toujours, sans étirer.
            if e.modifierFlags.contains(.shift) { drag = .marker(f, .all, p.x, mate: nil) } else { drag = .marker(f, h.part, p.x, mate: h.mate) }
        } else if e.clickCount == 2, let row = lanes.markers(at: p.y) {
            playback.seek(time(p.x))
            videos.addMarker(at: playback.head.time, on: row)
        } else if let i = s.clips.indices.first(where: { clipFrame($0).contains(p) }) {
            let c = s.clips[i]
            videos.pick = .clip(c.id)
            switch part(p.x, clipFrame(i)) {
            case .left: drag = .trim(c, left: true, p.x)
            case .right: drag = .trim(c, left: false, p.x)
            case .body: drag = .clip(c.id, p.x); playback.seek(time(p.x))
            }
        } else if let piece = s.pieces.first(where: { pieceFrame($0).contains(p) }) {
            videos.pick = .piece(piece.id)
            drag = .piece(piece, part(p.x, pieceFrame(piece)), p.x)
        } else if let i = s.notes.indices.reversed().first(where: { bars($0).contains { $0.insetBy(dx: -2, dy: -1).contains(p) } }) {
            let n = s.notes[i], f = bars(i).first { $0.insetBy(dx: -2, dy: -1).contains(p) }!
            videos.pick = .note(n.id)
            let speed = s.locate(time(p.x)).map { s.clips[$0.index].speed } ?? 1
            drag = .note(n, part(p.x, f), p.x, speed: speed)
            // On doit voir ce qu'on vient de choisir.
            if !s.spans(n).contains(where: { $0.lowerBound <= playback.head.time && playback.head.time < $0.upperBound }) { playback.seek(max(0, time(f.minX)) + 0.02) }
        } else if let i = s.zooms.indices.first(where: { zoomBars($0).contains { $0.insetBy(dx: -2, dy: -1).contains(p) } }) {
            let z = s.zooms[i], f = zoomBars(i).first { $0.insetBy(dx: -2, dy: -1).contains(p) }!
            videos.pick = .zoom(z.id)
            drag = .zoom(z, part(p.x, f), p.x, speed: s.locate(time(p.x)).map { s.clips[$0.index].speed } ?? 1)
            if !s.spans(z).contains(where: { $0.lowerBound <= playback.head.time && playback.head.time < $0.upperBound }) { playback.seek(max(0, time(f.minX)) + 0.02) }
        } else if let i = s.captions.indices.first(where: { captionBars($0).contains { $0.contains(p) } }) {
            let c = s.captions[i], f = captionBars(i).first { $0.contains(p) }!
            videos.pick = .caption(c.id)
            drag = .caption(c, part(p.x, f), p.x, speed: s.locate(time(p.x)).map { s.clips[$0.index].speed } ?? 1)
            if s.caption(at: playback.head.time)?.id != c.id { playback.seek(max(0, time(f.minX)) + 0.02) }
        } else {
            if p.y >= Lanes.ruler { videos.pick = lanes.markers(at: p.y).map { .markers($0) } ?? lanes.track(at: p.y).map { .track($0) } }
            videos.range = nil
            playback.seek(time(p.x))
            // La règle déplace la tête de lecture ; le vide des pistes choisit une plage.
            drag = p.y < Lanes.ruler ? .head : .range(playback.head.time, p.x)
        }
        needsDisplay = true
    }

    /// Accroche aux coupes, au début, aux repères et à la tête de lecture, à six points près.
    private func snapped(_ t: Double, length: Double, but moved: Set<UUID> = []) -> Double {
        let s = videos.state, on = Set(s.markerTracks.filter(\.on).map(\.id)), head = moved.isEmpty ? [playback.head.time] : [] // un repère tiré emmène la tête de lecture
        let marks = [0] + head + s.clips.indices.map { s.offset($0 + 1) } + s.spots().filter { on.contains($0.marker.track) && !moved.contains($0.marker.id) }.flatMap { [$0.at, $0.to] }, near = Double(6 / pace)
        let moves = marks.flatMap { [$0 - t, $0 - t - length] }.filter { abs($0) < near }
        return t + (moves.min { abs($0) < abs($1) } ?? 0)
    }

    /// Nouveau début et nouvelle fin d'une barre tirée de `d` secondes, sans sortir du fichier.
    private func slid(_ a: Double, _ b: Double, _ part: Part, _ d: Double, _ media: UUID) -> (Double, Double) {
        let limit = videos.record?.media(media)?.duration ?? b
        switch part {
        case .left: return (max(0, min(b - VideoEdit.least, a + d)), b)
        case .right: return (a, min(limit, max(a + VideoEdit.least, b + d)))
        case .body: let s = max(0, min(limit - (b - a), a + d)); return (s, s + b - a)
        }
    }

    override func mouseDragged(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        switch drag {
        case .head: playback.seek(time(p.x))
        case .range(let from, let x0):
            guard videos.range != nil || abs(p.x - x0) >= 4 else { break }
            let to = max(0, min(videos.state.length, snapped(time(p.x), length: 0)))
            videos.range = abs(to - from) > 0.02 ? min(from, to)...max(from, to) : nil
        case .trim(let c, let left, let from):
            let d = Double((p.x - from) / pace) * c.speed, limit = videos.record?.media(c.media)?.duration ?? c.end
            if left { videos.state.trim(c.id, start: c.start + d, limit: limit) } else { videos.state.trim(c.id, end: c.end + d, limit: limit) }
        case .clip(_, let from):
            guard target != nil || abs(p.x - from) > 5 else { return }
            // Avant le premier passage dont le milieu est à droite de la souris.
            let i = videos.state.clips.indices.first { clipFrame($0).midX > p.x } ?? videos.state.clips.count
            target = videos.state.clips.count > 1 ? i : nil
        case .piece(let old, let part, let from):
            let d = Double((p.x - from) / pace), limit = videos.record?.media(old.media)?.duration ?? old.end
            switch part {
            case .left: videos.state.trimPiece(old.id, left: snapped(old.at + d, length: 0), limit: limit)
            case .right: videos.state.trimPiece(old.id, right: snapped(old.until + d, length: 0), limit: limit)
            case .body: videos.state.movePiece(old.id, to: abs(p.x - from) < 3 ? old.at : snapped(old.at + d, length: old.length), track: lanes.track(at: p.y))
            }
        case .note(var n, let part, let from, let speed):
            (n.start, n.end) = slid(n.start, n.end, part, Double((p.x - from) / pace) * speed, n.media)
            videos.update(n)
        case .zoom(var z, let part, let from, let speed):
            (z.start, z.end) = slid(z.start, z.end, part, Double((p.x - from) / pace) * speed, z.media)
            videos.update(z)
        case .caption(var c, let part, let from, let speed):
            // Entre ses voisins : deux sous-titres ne se recouvrent pas.
            let others = videos.state.captions.filter { $0.id != c.id && $0.media == c.media }, long = c.end - c.start
            let low = others.map(\.end).filter { $0 <= c.start + 0.01 }.max() ?? 0, high = others.map(\.start).filter { $0 >= c.end - 0.01 }.min() ?? .infinity
            (c.start, c.end) = slid(c.start, c.end, part, Double((p.x - from) / pace) * speed, c.media)
            if part == .body { c.start = max(low, min(high - long, c.start)); c.end = c.start + long } else { c.start = max(low, c.start); c.end = min(high, c.end) }
            videos.update(c)
        case .marker(let f, let part, let from, let mate):
            var m = f.marker, d = Double((p.x - from) / pace), now = part == .end ? f.to : f.at
            let moved = Set([m.id] + (mate.map { [$0.marker.id] } ?? [])), s = videos.state
            // Un simple clic, même tremblant, ne le déplace pas.
            let still = abs(p.x - from) < 3
            if part == .all {
                if !still {
                    let long = f.to - f.at
                    now = max(0, min(s.length - long, snapped(f.at + d, length: long, but: moved)))
                    d = now - f.at
                    m = m.tail == nil ? s.anchored(m, at: now) : s.spread(m, now, now + long)
                }
                if let row = lanes.markers(at: p.y) { m.track = row }
            } else if !still {
                let fixed = part == .start ? f.to : f.at
                now = max(0, min(s.length, snapped(now + d, length: 0, but: moved)))
                if let mate { // la frontière reste commune, sans avaler l'une des deux
                    let a = part == .start ? mate.at : f.at, b = part == .start ? f.to : mate.to, least = min(0.05, (b - a) / 4)
                    now = max(a + least, min(b - least, now))
                    videos.update(part == .start ? s.spread(mate.marker, mate.at, now) : s.spread(mate.marker, now, mate.to))
                }
                // Refermée sur elle-même, la région redevient un instant.
                if CGFloat(abs(now - fixed)) * pace < 4 { m = s.spread(m, fixed, fixed); now = fixed } else { m = s.spread(m, now, fixed); m.chosen = nil }
            } else if let mate { videos.update(mate.marker) }
            if !still { shifted = true }
            videos.update(m)
            if let s = videos.state.spots().first(where: { $0.marker.id == m.id }) { videos.range = s.to > s.at ? s.at...s.to : nil }
            playback.seek(now)
        case nil: break
        }
        if drag != nil { autoscroll(with: e) }
        needsDisplay = true
    }

    // MARK: Nom écrit dans la frise

    private(set) lazy var pen = LabelPen(self)
    /// Ouvre l'étiquette à la place de son nom.
    func write(_ id: UUID) {
        guard let f = flags().first(where: { $0.marker.id == id }) else { return }
        pen.close()
        videos.choose(f.marker, f.at, f.to)
        pen.open(id, f.marker.name)
        placePen()
        scrollToVisible(pen.field.frame.insetBy(dx: -30, dy: 0))
        superview?.enclosingScrollView?.documentView?.scrollToVisible(convert(pen.field.frame, to: superview?.enclosingScrollView?.documentView))
    }
    /// Le champ suit l'étiquette, et s'élargit avec le texte.
    func placePen() {
        guard let id = pen.id else { return }
        guard let f = flags().first(where: { $0.marker.id == id }) else { pen.close(); return }
        let w = max(110, (pen.field.stringValue as NSString).size(withAttributes: [.font: Self.flagFont]).width + 24)
        let left = f.marker.kind == .region ? (x(f.at) + x(f.to) - w) / 2 : f.marker.kind == .end ? f.frame.maxX - w : f.frame.minX
        pen.field.frame = CGRect(x: max(2, min(bounds.width - w - 2, left)), y: f.frame.minY, width: w, height: f.frame.height)
    }
    func written(_ id: UUID, _ text: String) {
        guard var m = videos.state.markers.first(where: { $0.id == id }) else { return }
        m.name = text; videos.update(m); placePen(); needsDisplay = true
    }
    /// `next` : passe à l'étiquette suivante, ou à la précédente.
    func finished(_ id: UUID, next: Bool? = nil) {
        videos.named(id)
        window?.makeFirstResponder(self)
        if let next, let s = videos.label(after: id, forward: next) { playback.seek(s.at); write(s.marker.id) }
        needsDisplay = true
    }
    func erased(_ id: UUID) {
        videos.pick = .marker(id); videos.range = nil
        videos.removePicked()
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    /// Clic droit : poser un repère sous la souris, ou régler celui qui s'y trouve.
    override func menu(for e: NSEvent) -> NSMenu? {
        let p = convert(e.locationInWindow, from: nil), m = NSMenu()
        m.autoenablesItems = false
        func add(_ title: String, to menu: NSMenu? = nil, _ run: @escaping () -> Void) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: #selector(runItem), keyEquivalent: "")
            i.target = self; i.representedObject = run
            (menu ?? m).addItem(i)
            return i
        }
        let videos = videos, playback = playback
        if let f = flag(at: p) {
            videos.pick = .marker(f.marker.id)
            _ = add(tr("Renommer")) { videos.naming = f.marker.id }
            let kinds = NSMenu(); kinds.autoenablesItems = false
            for k in Marker.Kind.allCases { add(k.title, to: kinds) { videos.change(f.marker, to: k) }.state = f.marker.kind == k ? .on : .off }
            let sort = NSMenuItem(title: tr("Sorte"), action: nil, keyEquivalent: ""); sort.submenu = kinds; m.addItem(sort)
            let colors = NSMenu(); colors.autoenablesItems = false
            for (c, name) in Theme.markerInks { let i = add(name, to: colors) { videos.paint(f.marker, c) }; i.state = f.marker.color == c ? .on : .off; i.image = Theme.dot(c) }
            let i = NSMenuItem(title: tr("Couleur"), action: nil, keyEquivalent: ""); i.submenu = colors; m.addItem(i)
            m.addItem(.separator())
            if let r = videos.state.stretches(on: f.marker.track).first(where: { $0.start.id == f.marker.id || $0.end.id == f.marker.id }) {
                _ = add(tr("Retirer cette partie de la vidéo")) { videos.cut(r.from...r.to) }
                _ = add(tr("Ne garder que cette partie")) { videos.cut(r.from...r.to, keep: true) }
                m.addItem(.separator())
            }
            _ = add(tr("Supprimer le repère")) { videos.pick = .marker(f.marker.id); videos.removePicked() }
        } else {
            let at = max(0, min(videos.state.length, time(p.x))), row = lanes.markers(at: p.y)
            if let r = videos.range, r.contains(at) {
                _ = add(tr("Étiqueter la plage")) { videos.addRegion(r.lowerBound, r.upperBound, on: row) }
                _ = add(tr("Retirer cette partie de la vidéo")) { videos.cut(r) }
                _ = add(tr("Ne garder que cette partie")) { videos.cut(r, keep: true) }
                m.addItem(.separator())
            }
            _ = add(tr("Poser un repère ici")) { playback.pause(); playback.seek(at); videos.addMarker(at: at, on: row) }
            _ = add(tr("Poser une région ici")) { playback.pause(); playback.seek(at); videos.addRegion(at, min(videos.state.length, at + videos.usualRegion), on: row) }
            _ = add(tr("Poser un début ici")) { playback.pause(); playback.seek(at); videos.addMarker(at: at, on: row, .start) }
            _ = add(tr("Poser une fin ici")) { playback.pause(); playback.seek(at); videos.addMarker(at: at, on: row, .end) }
            let colors = NSMenu(); colors.autoenablesItems = false
            for (c, name) in Theme.markerInks { add(name, to: colors) { playback.pause(); playback.seek(at); videos.addMarker(at: at, on: row, ink: c) }.image = Theme.dot(c) }
            let i = NSMenuItem(title: tr("Poser un repère de couleur"), action: nil, keyEquivalent: ""); i.submenu = colors; m.addItem(i)
        }
        return m
    }
    @objc private func runItem(_ i: NSMenuItem) { (i.representedObject as? () -> Void)?() }

    override func mouseUp(with e: NSEvent) {
        defer { drag = nil; target = nil; held = nil; fit(); window?.invalidateCursorRects(for: self) }
        switch drag {
        case .trim: videos.commit(tr("Raccourcir"))
        case .piece(_, let part, _): videos.commit(part == .body ? tr("Déplacer le morceau") : tr("Raccourcir"))
        case .note, .zoom, .caption: videos.commit(tr("Changer le moment"))
        case .marker(let f, let part, _, _):
            videos.commit(tr("Déplacer le repère"))
            // Un clic sur le nom l'ouvre, comme dans Audacity.
            if !shifted, part == .all, f.frame.contains(convert(e.locationInWindow, from: nil)) { videos.naming = f.marker.id }
        case .range: if let r = videos.range { playback.seek(r.lowerBound) }
        case .clip(let id, _):
            guard let target, let i = videos.state.clips.firstIndex(where: { $0.id == id }) else { return }
            videos.state.moveClip(id, to: target > i ? target - 1 : target)
            videos.commit(tr("Déplacer le passage"))
        case .head, nil: break
        }
    }
}

/// Champ où l'on écrit le nom d'une étiquette, dans la frise.
@MainActor
final class LabelPen: NSObject, NSTextFieldDelegate {
    let field = NSTextField()
    private(set) var id: UUID?
    private weak var strip: TimelineStrip?
    /// Nom d'avant, rendu par Échap.
    private var old = ""
    init(_ s: TimelineStrip) {
        strip = s
        super.init()
        field.font = .systemFont(ofSize: 11, weight: .semibold)
        field.isBordered = false; field.drawsBackground = true; field.backgroundColor = .white; field.textColor = Theme.navyNS
        field.focusRingType = .none; field.usesSingleLineMode = true; field.cell?.isScrollable = true
        field.wantsLayer = true; field.layer?.borderColor = Theme.redNS.cgColor; field.layer?.borderWidth = 1.5; field.layer?.cornerRadius = 4
        field.placeholderString = tr("Nom")
        field.setAccessibilityLabel(tr("Nom de l’étiquette"))
        field.delegate = self
    }
    func open(_ id: UUID, _ text: String) {
        self.id = id; old = text
        field.stringValue = text
        strip?.addSubview(field)
        strip?.window?.makeFirstResponder(field)
    }
    /// Range le champ sans rien changer d'autre.
    func close() { guard id != nil else { return }; id = nil; field.removeFromSuperview() }
    private func end(next: Bool? = nil) { guard let now = id else { return }; close(); strip?.finished(now, next: next) }
    func controlTextDidChange(_ n: Notification) { if let id { strip?.written(id, field.stringValue) } }
    func controlTextDidEndEditing(_ n: Notification) { end() }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool { command(s) }
    func command(_ s: Selector) -> Bool {
        guard let now = id else { return false }
        switch s {
        case #selector(NSResponder.insertNewline(_:)): end()
        case #selector(NSResponder.cancelOperation(_:)): strip?.written(now, old); end()
        case #selector(NSResponder.insertTab(_:)): end(next: true)
        case #selector(NSResponder.insertBacktab(_:)): end(next: false)
        // Effacer un nom déjà vide supprime l'étiquette.
        case #selector(NSResponder.deleteBackward(_:)), #selector(NSResponder.deleteForward(_:)):
            guard field.currentEditor()?.string.isEmpty ?? field.stringValue.isEmpty else { return false }
            close(); strip?.erased(now)
        default: return false
        }
        return true
    }
}

struct TimelineBox: NSViewRepresentable {
    @ObservedObject var videos: VideoModel
    @ObservedObject var playback: Playback
    @ObservedObject var head: Playhead
    var zoom: Double

    /// Refait la largeur quand la fenêtre change. Le défilement vertical revient à la liste des pistes, qui bouge avec.
    final class Scroll: NSScrollView {
        override func layout() { super.layout(); (documentView as? TimelineStrip)?.fit() }
        override func scrollWheel(with e: NSEvent) { if abs(e.scrollingDeltaY) > abs(e.scrollingDeltaX) { nextResponder?.scrollWheel(with: e) } else { super.scrollWheel(with: e) } }
    }
    func makeNSView(context: Context) -> Scroll {
        let s = Scroll()
        s.documentView = TimelineStrip(videos, playback)
        s.hasHorizontalScroller = true; s.autohidesScrollers = true; s.scrollerStyle = .overlay
        s.verticalScrollElasticity = .none
        s.backgroundColor = Theme.canvasNS
        return s
    }
    func updateNSView(_ s: Scroll, context: Context) {
        guard let t = s.documentView as? TimelineStrip else { return }
        t.zoom = zoom
        t.fit()
        t.follow()
        s.window?.invalidateCursorRects(for: t)
        t.placePen()
        // Après la mise à jour : ouvrir le champ change ce qui est affiché.
        if let id = videos.naming { DispatchQueue.main.async { if videos.naming == id { videos.naming = nil; t.write(id) } } }
    }
}
