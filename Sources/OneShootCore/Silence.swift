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
    /// Force de ce qu'on entend à chaque instant du montage, sans les musiques de fond, et les passages muets que rien n'accompagne.
    func hearing(_ waves: [UUID: [[Float]]], rate: Double, long: Double, tracks: Bool) -> (heard: [Float], alone: [Bool]) {
        let step = 1 / rate, count = max(0, Int((long * rate).rounded(.up)))
        var heard = [Float](repeating: 0, count: count), alone = [Bool](repeating: false, count: count)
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
        let others = tracks ? pieces.filter { p in
            guard let t = track(p.track), t.on, !t.isBackground else { return false }
            return lay(p.media, p.sounds, p.start, p.end, p.speed, p.at, p.volume * t.volume)
        } : []
        for (i, c) in clips.enumerated() {
            let at = offset(i), until = at + c.length
            if lay(c.media, c.sounds, c.start, c.end, c.speed, at, c.volume * volume) || others.contains(where: { $0.at < until && $0.until > at }) { continue }
            for k in stride(from: max(0, Int(at * rate)), to: min(count, Int((until * rate).rounded(.up))), by: 1) { alone[k] = true }
        }
        return (heard, alone)
    }
    /// Force en dessous de laquelle ce n'est plus une parole, par rapport à la voix elle-même : un micro faible n'est pas pris pour un silence.
    static func limit(_ heard: [Float], _ level: SilenceRule.Level) -> Float? {
        let real = heard.filter { $0 > SilenceRule.floor }.sorted()
        return real.isEmpty ? nil : max(SilenceRule.floor, real[min(real.count - 1, real.count * 9 / 10)] * level.share)
    }

    /// Silences de la vidéo principale, en moments du montage.
    /// `waves` : la force de chaque son d'un fichier, `rate` valeurs par seconde. `tracks` : une voix sur une autre piste compte aussi.
    /// Un passage muet que rien n'accompagne est gardé : son image est là exprès.
    public func silences(_ waves: [UUID: [[Float]]], rate: Double, _ rule: SilenceRule, tracks: Bool) -> [ClosedRange<Double>] {
        let (heard, kept) = hearing(waves, rate: rate, long: filmLength, tracks: tracks), step = 1 / rate, count = heard.count
        guard let limit = Self.limit(heard, rule.level) else { return [] }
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
    static func runs(_ v: [Bool], of x: Bool) -> [Range<Int>] {
        var out: [Range<Int>] = [], from: Int?
        for (i, b) in v.enumerated() { if b == x { from = from ?? i } else if let f = from { out.append(f..<i); from = nil } }
        if let f = from { out.append(f..<v.count) }
        return out
    }

    /// Retire ces moments de la vidéo principale, donnés dans l'ordre et sans se toucher. `tracks` : les autres pistes sont coupées aux mêmes endroits.
    /// `hurry` : au lieu de partir, leurs images passent tant de fois plus vite, sans le son.
    /// Une musique de fond n'est jamais coupée au milieu : elle finit seulement avec la vidéo.
    @discardableResult public mutating func cut(_ gone: [ClosedRange<Double>], tracks: Bool, hurry: Double? = nil) -> Bool {
        let old = self, rest = hurry.map { 1 / $0 } ?? 0
        /// Ce qui reste entre ces deux moments ; `fast` : en accéléré.
        func left(_ a: Double, _ b: Double) -> [(from: Double, to: Double, fast: Bool)] {
            var out: [(Double, Double, Bool)] = [], at = a
            for g in gone where g.upperBound > a && g.lowerBound < b {
                if g.lowerBound - at > 0.01 { out.append((at, g.lowerBound, false)) }
                let lo = max(at, g.lowerBound), hi = min(b, g.upperBound)
                if hurry != nil, hi - lo > 0.01 { out.append((lo, hi, true)) }
                at = max(at, g.upperBound)
            }
            if b - at > 0.01 { out.append((at, b, false)) }
            return out
        }
        /// Où arrive un moment d'avant.
        func now(_ t: Double) -> Double { t - gone.reduce(0) { $0 + max(0, min(t, $1.upperBound) - $1.lowerBound) } * (1 - rest) }
        var new: [Clip] = []
        for (i, c) in old.clips.enumerated() {
            let at = old.offset(i), parts = left(at, at + c.length)
            for (k, p) in parts.enumerated() {
                var n = c
                n.start = c.start + (p.from - at) * c.speed; n.end = min(c.end, c.start + (p.to - at) * c.speed)
                if p.fast, let hurry { n.speed *= hurry; n.volume = 0 }
                if k > 0 { n.id = UUID(); n.fadeIn = nil; n.blend = nil }
                if k < parts.count - 1 { n.fadeOut = nil }
                new.append(n)
            }
        }
        guard !gone.isEmpty, !new.isEmpty else { return false }
        for i in markers.indices {
            let m = markers[i]
            if let tail = m.tail { // une région se resserre autour de ce qui reste
                if tail.media == nil { if tracks { markers[i].tail?.time = now(tail.time) } } else if hurry == nil, let r = old.ranges(m).first, let g = gone.first(where: { $0.lowerBound < r.upperBound && r.upperBound <= $0.upperBound }) {
                    markers[i].tail = g.lowerBound > r.lowerBound ? old.tail(at: g.lowerBound) : nil
                }
            }
            if m.media == nil { if tracks { markers[i].time = now(m.time) }; continue }
            // Un repère posé dans un silence retiré rejoint la parole la plus proche : après lui, ou avant si c'est une fin.
            let all = old.moments(m)
            guard hurry == nil, all.count == 1, let g = gone.first(where: { $0.contains(all[0]) }) else { continue }
            let before = g.lowerBound > 0.02 ? g.lowerBound - 0.011 : nil, after = g.upperBound < old.filmLength - 0.02 ? g.upperBound + 0.001 : nil
            if let t = m.kind == .end ? before ?? after : after ?? before { markers[i] = old.anchored(m, at: t) }
        }
        clips = new
        guard tracks else { return true }
        let beds = Set(old.tracks.filter(\.isBackground).map(\.id)), sounds = Set(old.tracks.filter { !$0.isVideo }.map(\.id)), film = filmLength
        pieces = old.pieces.filter { !beds.contains($0.track) }.flatMap { p -> [Piece] in
            // Accéléré, un son de voix n'aurait rien à dire : seules les images restent.
            let parts = left(p.at, p.until).filter { !$0.fast || !sounds.contains(p.track) }
            return parts.enumerated().map { k, r in
                var n = p
                n.start = p.start + (r.from - p.at) * p.speed; n.end = min(p.end, p.start + (r.to - p.at) * p.speed); n.at = now(r.from)
                if r.fast, let hurry { n.speed *= hurry; n.volume = 0 }
                if k > 0 { n.id = UUID(); n.fadeIn = nil; n.enter = nil }
                if k < parts.count - 1 { n.fadeOut = nil; n.leave = nil }
                return n
            }
        }
        for t in beds {
            var free = 0.0
            for p in old.pieces(on: t) {
                var n = p
                n.at = max(free, now(p.at))
                if p.until < old.filmLength + 0.05, n.until > film { n.end = n.start + (film - n.at) * n.speed }
                guard n.length > 0.05 else { continue }
                free = n.until
                pieces.append(n)
            }
        }
        return true
    }
}
