import Foundation

/// Ce qui compte comme un silence à retirer.
public struct SilenceRule: Equatable, Sendable {
    public enum Level: CaseIterable, Sendable {
        case strict, normal, wide
        /// Part de la voix en dessous de laquelle on n'entend rien d'utile.
        var share: Float { switch self { case .strict: 0.05; case .normal: 0.1; case .wide: 0.2 } }
    }
    public var level = Level.normal
    /// Durée la plus courte à retirer, en secondes.
    public var least = 1.0
    public init(level: Level = .normal, least: Double = 1) { self.level = level; self.least = least }
    /// Laissé de chaque côté d'une parole, pour ne pas la rogner.
    static let margin = 0.15
    /// En dessous, un son du fichier n'est que du souffle.
    static let floor: Float = 0.003
}

extension VideoEdit {
    /// Silences de la vidéo principale, en moments du montage.
    /// `waves` : la force de chaque son d'un fichier, `rate` valeurs par seconde. `tracks` : une voix sur une autre piste compte aussi.
    /// Un passage muet que rien n'accompagne est gardé : son image est là exprès.
    public func silences(_ waves: [UUID: [[Float]]], rate: Double, _ rule: SilenceRule, tracks: Bool) -> [ClosedRange<Double>] {
        let step = 1 / rate, count = Int((filmLength * rate).rounded(.up))
        guard count > 0 else { return [] }
        var heard = [Float](repeating: 0, count: count), kept = [Bool](repeating: false, count: count)
        /// Reporte un son du fichier à sa place dans le montage. Renvoie faux s'il n'y a rien à entendre.
        func lay(_ media: UUID, _ sounds: [Int]?, _ start: Double, _ end: Double, _ speed: Double, _ at: Double, _ volume: Double) -> Bool {
            guard volume > 0, let all = waves[media] else { return false }
            let used = all.indices.filter { sounds?.contains($0) ?? true }.map { all[$0] }.filter { ($0.max() ?? 0) > SilenceRule.floor }
            for w in used {
                for j in stride(from: max(0, Int(start * rate)), to: min(w.count, Int((end * rate).rounded(.up))), by: 1) {
                    let t = at + (Double(j) * step - start) / speed, a = max(0, Int(t * rate)), b = min(count - 1, max(a, Int(((t + step / speed) * rate).rounded(.up)) - 1))
                    if a <= b { for k in a...b { heard[k] = max(heard[k], w[j] * Float(volume)) } }
                }
            }
            return !used.isEmpty
        }
        let others = tracks ? pieces.filter { p in track(p.track)?.on == true && lay(p.media, p.sounds, p.start, p.end, p.speed, p.at, p.volume * (track(p.track)?.volume ?? 1)) } : []
        for (i, c) in clips.enumerated() {
            let at = offset(i), until = at + c.length
            if lay(c.media, c.sounds, c.start, c.end, c.speed, at, c.volume * volume) || others.contains(where: { $0.at < until && $0.until > at }) { continue }
            for k in max(0, Int(at * rate))..<min(count, Int((until * rate).rounded(.up))) { kept[k] = true }
        }
        let real = heard.filter { $0 > SilenceRule.floor }.sorted()
        guard !real.isEmpty else { return [] }
        // Par rapport à la voix elle-même : un micro faible n'est pas pris pour un silence.
        let limit = max(SilenceRule.floor, real[min(real.count - 1, real.count * 9 / 10)] * rule.level.share)
        var loud = zip(heard, kept).map { $0 > limit || $1 }
        // Un bruit isolé et très bref, comme un clic de souris, ne coupe pas un silence en deux.
        let blip = Int(0.06 * rate)
        for r in Self.runs(loud, of: true) where r.count <= blip && !kept[r.lowerBound] && r.lowerBound > 0 && r.upperBound < count { for k in r { loud[k] = false } }
        return Self.runs(loud, of: false).compactMap { r in
            let a = Double(r.lowerBound) * step, b = min(filmLength, Double(r.upperBound) * step)
            guard b - a >= rule.least - 0.001 else { return nil }
            let from = r.lowerBound == 0 ? 0 : a + SilenceRule.margin, to = r.upperBound == count ? filmLength : b - SilenceRule.margin
            return to - from >= 0.1 ? from...to : nil
        }
    }
    private static func runs(_ v: [Bool], of x: Bool) -> [Range<Int>] {
        var out: [Range<Int>] = [], from: Int?
        for (i, b) in v.enumerated() { if b == x { from = from ?? i } else if let f = from { out.append(f..<i); from = nil } }
        if let f = from { out.append(f..<v.count) }
        return out
    }

    /// Retire ces moments de la vidéo principale, donnés dans l'ordre et sans se toucher. `tracks` : les autres pistes sont coupées aux mêmes endroits.
    @discardableResult public mutating func cut(_ gone: [ClosedRange<Double>], tracks: Bool) -> Bool {
        let old = self
        /// Ce qui reste entre ces deux moments.
        func left(_ a: Double, _ b: Double) -> [(from: Double, to: Double)] {
            var out: [(Double, Double)] = [], at = a
            for g in gone where g.upperBound > a && g.lowerBound < b { if g.lowerBound - at > 0.01 { out.append((at, g.lowerBound)) }; at = max(at, g.upperBound) }
            if b - at > 0.01 { out.append((at, b)) }
            return out
        }
        func lost(before t: Double) -> Double { gone.reduce(0) { $0 + max(0, min(t, $1.upperBound) - $1.lowerBound) } }
        var new: [Clip] = []
        for (i, c) in old.clips.enumerated() {
            let at = old.offset(i), parts = left(at, at + c.length)
            for (k, p) in parts.enumerated() {
                var n = c
                n.start = c.start + (p.from - at) * c.speed; n.end = min(c.end, c.start + (p.to - at) * c.speed)
                if k > 0 { n.id = UUID(); n.fadeIn = nil; n.blend = nil }
                if k < parts.count - 1 { n.fadeOut = nil }
                new.append(n)
            }
        }
        guard !gone.isEmpty, !new.isEmpty else { return false }
        // Un repère posé dans un silence rejoint la parole la plus proche : après lui, ou avant si c'est une fin.
        for i in markers.indices {
            let m = markers[i]
            if m.media == nil { if tracks { markers[i].time = max(0, m.time - lost(before: m.time)) }; continue }
            let all = old.moments(m)
            guard all.count == 1, let g = gone.first(where: { $0.contains(all[0]) }) else { continue }
            let before = g.lowerBound > 0.02 ? g.lowerBound - 0.011 : nil, after = g.upperBound < old.filmLength - 0.02 ? g.upperBound + 0.001 : nil
            if let t = m.kind == .end ? before ?? after : after ?? before { markers[i] = old.anchored(m, at: t) }
        }
        clips = new
        if tracks {
            pieces = old.pieces.flatMap { p -> [Piece] in
                let parts = left(p.at, p.until)
                return parts.enumerated().map { k, r in
                    var n = p
                    n.start = p.start + (r.from - p.at) * p.speed; n.end = min(p.end, p.start + (r.to - p.at) * p.speed); n.at = r.from - lost(before: r.from)
                    if k > 0 { n.id = UUID(); n.fadeIn = nil }
                    if k < parts.count - 1 { n.fadeOut = nil }
                    return n
                }
            }
        }
        return true
    }
}
