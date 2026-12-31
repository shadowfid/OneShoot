import CoreGraphics
import Foundation

/// Une piste ajoutée à la vidéo principale : d'autres images par-dessus, ou du son en plus.
public struct Track: Codable, Identifiable, Equatable, Sendable {
    /// Ce qu'on enregistre dessus.
    public enum Source: String, Codable, CaseIterable, Sendable { case image, mic, system }
    public var id = UUID()
    public var name: String
    public var source: Source
    /// Éteinte, elle ne se voit pas et ne s'entend pas.
    public var on = true
    public var volume = 1.0
    /// Musique de fond : elle baisse quand on parle, et ne compte pas comme une parole.
    public var ducks: Bool?
    /// Part du volume gardée pendant les paroles ; un quart si rien n'est précisé.
    public var duckLevel: Double?
    public var isBackground: Bool { ducks == true && !isVideo }
    public init(name: String, source: Source) { self.name = name; self.source = source }
    public var isVideo: Bool { source == .image }
}

/// Un morceau posé librement sur une piste.
public struct Piece: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var track: UUID, media: UUID
    /// Moment du montage où il commence.
    public var at: Double
    /// Temps du fichier d'origine.
    public var start: Double, end: Double
    public var speed = 1.0, volume = 1.0
    /// Sons du fichier à entendre ; tous si rien n'est précisé.
    public var sounds: [Int]?
    public var fadeIn: Double?, fadeOut: Double?
    /// Animations d'entrée et de sortie.
    public var enter: String?, leave: String?
    /// Place sur l'image, de 0 à 1, origine en haut à gauche. Sans objet pour un son.
    public var box = CGRect(x: 0, y: 0, width: 1, height: 1)
    public init(track: UUID, media: UUID, at: Double, start: Double, end: Double, speed: Double = 1, volume: Double = 1, sounds: [Int]? = nil, box: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)) {
        self.track = track; self.media = media; self.at = at; self.start = start; self.end = end
        self.speed = speed; self.volume = volume; self.sounds = sounds; self.box = box
    }
    public var length: Double { max(0, end - start) / speed }
    public var until: Double { at + length }
    public var fade: Fade { Fade(fadeIn, fadeOut, length: length) }
}

/// Place d'une vidéo posée sur une autre.
public enum Corner: CaseIterable, Sendable {
    case topLeft, topRight, bottomLeft, bottomRight
    /// Vignette d'un tiers de la largeur, dans ce coin.
    public func box(for media: CGSize, in frame: CGSize) -> CGRect {
        guard media.width > 0, media.height > 0, frame.width > 0, frame.height > 0 else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        var w = 0.35, h = w * frame.width * media.height / media.width / frame.height
        if h > 0.6 { w *= 0.6 / h; h = 0.6 }
        let mx = 0.025, my = mx * frame.width / frame.height
        return CGRect(x: self == .topLeft || self == .bottomLeft ? mx : 1 - mx - w, y: self == .topLeft || self == .topRight ? my : 1 - my - h, width: w, height: h)
    }
}

extension VideoEdit {
    /// Désigne la vidéo principale là où on attend une piste.
    public static let main = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    public func track(_ id: UUID) -> Track? { tracks.first { $0.id == id } }
    public func pieces(on track: UUID) -> [Piece] { pieces.filter { $0.track == track }.sorted { $0.at < $1.at } }
    /// Images posées sur la vidéo à ce moment, de celle du dessous à celle du dessus.
    public func overlays(at t: Double) -> [Piece] {
        tracks.filter { $0.isVideo && $0.on }.compactMap { k in pieces.first { $0.track == k.id && t >= $0.at && t < $0.until } }
    }

    /// Place libre la plus proche de `at` : deux morceaux d'une même piste ne se recouvrent jamais.
    public func room(on track: UUID, near at: Double, length: Double, except: UUID? = nil) -> Double {
        let others = pieces.filter { $0.track == track && $0.id != except }, want = max(0, at), e = 0.0001
        func free(_ t: Double) -> Bool { t >= 0 && !others.contains { t < $0.until - e && t + length > $0.at + e } }
        return ([want] + others.flatMap { [$0.until, $0.at - length] }).filter(free).min { abs($0 - want) < abs($1 - want) } ?? want
    }
    public mutating func movePiece(_ id: UUID, to at: Double, track: UUID? = nil) {
        guard let i = pieces.firstIndex(where: { $0.id == id }) else { return }
        if let track, let new = self.track(track), let old = self.track(pieces[i].track), new.isVideo == old.isVideo { pieces[i].track = track }
        pieces[i].at = room(on: pieces[i].track, near: at, length: pieces[i].length, except: id)
    }

    /// Amène un bord d'un morceau à ce moment du montage, sans sortir du fichier ni toucher ses voisins.
    public mutating func trimPiece(_ id: UUID, left: Double? = nil, right: Double? = nil, limit: Double) {
        guard let i = pieces.firstIndex(where: { $0.id == id }) else { return }
        let p = pieces[i], others = pieces.filter { $0.track == p.track && $0.id != id }
        if let left {
            let least = max(0, p.at - p.start / p.speed, others.filter { $0.at < p.at }.map(\.until).max() ?? 0)
            let to = max(least, min(p.until - Self.least, left))
            pieces[i].start = max(0, p.start + (to - p.at) * p.speed); pieces[i].at = to
        }
        if let right {
            let most = min(p.at + (limit - p.start) / p.speed, others.filter { $0.at > p.at }.map(\.at).min() ?? .infinity)
            pieces[i].end = p.start + (min(most, max(p.at + Self.least, right)) - p.at) * p.speed
        }
    }

    public func canSplitPiece(_ id: UUID, at t: Double) -> Bool {
        pieces.first { $0.id == id }.map { t - $0.at >= Self.least && $0.until - t >= Self.least } ?? false
    }
    /// Coupe un morceau en deux ; renvoie le second.
    @discardableResult public mutating func splitPiece(_ id: UUID, at t: Double) -> UUID? {
        guard canSplitPiece(id, at: t), let i = pieces.firstIndex(where: { $0.id == id }) else { return nil }
        var second = pieces[i]
        second.id = UUID(); second.at = t; second.start += (t - pieces[i].at) * second.speed; second.fadeIn = nil; second.enter = nil
        pieces[i].end = second.start; pieces[i].fadeOut = nil; pieces[i].leave = nil
        pieces.insert(second, at: i + 1)
        return second.id
    }

    /// Pose un nouvel enregistrement : il remplace ce qui se trouvait dessous, comme une nouvelle prise.
    public mutating func lay(_ p: Piece) {
        var kept: [Piece] = []
        for q in pieces {
            guard q.track == p.track, q.at < p.until, q.until > p.at else { kept.append(q); continue }
            if p.at - q.at >= Self.least { var a = q; a.end = q.start + (p.at - q.at) * q.speed; a.fadeOut = nil; a.leave = nil; kept.append(a) }
            if q.until - p.until >= Self.least { var b = q; b.id = UUID(); b.start = q.start + (p.until - q.at) * q.speed; b.at = p.until; b.fadeIn = nil; b.enter = nil; kept.append(b) }
        }
        pieces = kept + [p]
    }

    /// Pistes comme on les voit dans la frise : devant en haut pour les images, puis les sons.
    public var screens: [Track] { tracks.filter(\.isVideo).reversed() }
    public var voices: [Track] { tracks.filter { !$0.isVideo } }
    public func canMoveTrack(_ id: UUID, up: Bool) -> Bool {
        let all = track(id)?.isVideo == true ? screens : voices
        return (up ? all.first : all.last).map { $0.id != id } ?? false
    }
    /// Échange une piste avec sa voisine dans la frise. Une image plus haut passe devant.
    public mutating func moveTrack(_ id: UUID, up: Bool) {
        guard canMoveTrack(id, up: up), let t = track(id), let i = tracks.firstIndex(where: { $0.id == id }) else { return }
        let all = t.isVideo ? screens : voices, k = all.firstIndex { $0.id == id }!
        tracks.swapAt(i, tracks.firstIndex { $0.id == all[k + (up ? -1 : 1)].id }!)
    }

    public mutating func removeTrack(_ id: UUID) {
        tracks.removeAll { $0.id == id }
        pieces.removeAll { $0.track == id }
    }

    /// Sort le son d'un passage sur une piste à lui. Renvoie le morceau créé.
    @discardableResult public mutating func detachSound(_ clip: UUID) -> UUID? {
        guard let i = clips.firstIndex(where: { $0.id == clip }), clips[i].volume > 0 else { return nil }
        let c = clips[i], at = offset(i), name = tr("Son détaché")
        func fits(_ t: Track) -> Bool { !t.isVideo && t.name == name && abs(room(on: t.id, near: at, length: c.length) - at) < 0.001 }
        let track = tracks.first(where: fits) ?? Track(name: name, source: .system)
        if self.track(track.id) == nil { tracks.append(track) }
        var p = Piece(track: track.id, media: c.media, at: at, start: c.start, end: c.end, speed: c.speed, volume: c.volume, sounds: c.sounds)
        p.fadeIn = c.fadeIn; p.fadeOut = c.fadeOut
        pieces.append(p)
        clips[i].volume = 0
        return p.id
    }

    /// Nom d'une nouvelle piste : « Voix », puis « Voix 2 ». La vidéo principale s'appelle déjà « Vidéo ».
    public func freshName(_ base: String) -> String {
        let used = Set(tracks.map(\.name) + [tr("Vidéo")])
        return used.contains(base) ? (2...).lazy.map { "\(base) \($0)" }.first { !used.contains($0) }! : base
    }
}
