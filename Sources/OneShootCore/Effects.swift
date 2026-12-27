import CoreGraphics
import Foundation

/// Un zoom sur une zone, attaché à l'image filmée comme une annotation.
public struct Zoom: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var media: UUID
    /// Temps du fichier d'origine.
    public var start: Double, end: Double
    /// Zone agrandie, de 0 à 1, origine en haut à gauche. Largeur et hauteur égales : l'image garde ses proportions.
    public var area: CGRect
    public init(media: UUID, start: Double, end: Double, area: CGRect) { self.media = media; self.start = start; self.end = end; self.area = Self.tidy(area) }

    /// Durée de l'approche, puis du recul, en secondes du montage.
    public static let ramp = 0.6
    /// Côté le plus petit : cinq fois, au-delà l'image est trop floue.
    public static let least = 0.2

    /// Carré de même centre, assez grand et ramené dans l'image.
    public static func tidy(_ r: CGRect) -> CGRect {
        let s = min(1, max(least, max(r.width, r.height)))
        return CGRect(x: min(1 - s, max(0, r.midX - s / 2)), y: min(1 - s, max(0, r.midY - s / 2)), width: s, height: s)
    }
    /// De 0, image entière, à 1, zone en plein écran.
    public func amount(at t: Double, speed: Double) -> Double {
        guard t >= start, t < end else { return 0 }
        let r = min(Self.ramp * speed, (end - start) / 2), k = min(1, min(t - start, end - t) / r)
        return k * k * (3 - 2 * k)
    }
}

/// Fondu : de 0 à 1 au début, de 1 à 0 à la fin. S'ils ne tiennent pas dans la durée, ils sont raccourcis.
public struct Fade: Equatable, Sendable {
    public let into: Double, out: Double, length: Double
    public init(_ into: Double?, _ out: Double?, length: Double) {
        let a = max(0, into ?? 0), b = max(0, out ?? 0), k = a + b > length && a + b > 0 ? length / (a + b) : 1
        self.into = a * k; self.out = b * k; self.length = length
    }
    public func level(at t: Double) -> Double {
        max(0, min(1, into > 0 ? t / into : 1, out > 0 ? (length - t) / out : 1))
    }
}

extension VideoEdit {
    /// Partie de l'image à montrer à ce moment du fichier.
    public func view(of media: UUID, at t: Double, speed: Double) -> CGRect { Self.view(zooms.filter { $0.media == media }, at: t, speed: speed) }
    public static func view(_ zooms: [Zoom], at t: Double, speed: Double) -> CGRect {
        guard let (z, k) = zooms.map({ ($0, CGFloat($0.amount(at: t, speed: speed))) }).max(by: { $0.1 < $1.1 }), k > 0 else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        return CGRect(x: z.area.minX * k, y: z.area.minY * k, width: 1 + (z.area.width - 1) * k, height: 1 + (z.area.height - 1) * k)
    }

    /// Après un changement de la vidéo principale, remet chaque morceau en face des mêmes images qu'avant.
    /// Si ces images sont parties, il se place là où elles étaient. Deux morceaux d'une piste ne se recouvrent pas.
    public mutating func follow(_ old: VideoEdit) {
        guard clips != old.clips, Array(clips.prefix(old.clips.count)) != old.clips else { return } // un ajout à la fin ne déplace rien
        var moved: [(index: Int, at: Double)] = []
        for (i, p) in pieces.enumerated() { moved.append((i, place(p.at, from: old))) }
        for t in tracks.map(\.id) {
            var free = 0.0
            for (i, at) in moved.filter({ pieces[$0.index].track == t }).sorted(by: { ($0.at, pieces[$0.index].at) < ($1.at, pieces[$1.index].at) }) {
                pieces[i].at = max(free, at)
                free = pieces[i].until
            }
        }
    }
    private func place(_ t: Double, from old: VideoEdit) -> Double {
        guard t < old.filmLength, let (i, s) = old.locate(t) else { return max(0, t + filmLength - old.filmLength) }
        let c = old.clips[i]
        func at(_ k: Int) -> Double { offset(k) + (s - clips[k].start) / clips[k].speed }
        func has(_ k: Int) -> Bool { clips[k].media == c.media && s >= clips[k].start - 0.0001 && s < clips[k].end }
        if let k = clips.firstIndex(where: { $0.id == c.id }) {
            if has(k) { return at(k) }
            // Raccourci : au bord le plus proche.
            if !clips.indices.contains(where: has) { return s < clips[k].start ? offset(k) : offset(k) + clips[k].length }
        }
        if let k = clips.indices.filter(has).min(by: { abs(at($0) - t) < abs(at($1) - t) }) { return at(k) }
        // Passage retiré : là où commence le suivant qui reste.
        for n in old.clips.dropFirst(i + 1) { if let k = clips.firstIndex(where: { $0.id == n.id }) { return offset(k) } }
        return filmLength
    }

    /// Glisse un passage à ce moment du montage : le passage en cours est coupé, ou l'ajout se met au bord le plus proche.
    public mutating func insert(_ c: Clip, at t: Double) {
        split(at: t)
        let k = (0...clips.count).min { abs(offset($0) - t) < abs(offset($1) - t) } ?? clips.count
        clips.insert(c, at: k)
    }
}
