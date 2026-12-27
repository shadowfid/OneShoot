import Foundation

/// Une piste qui ne porte que des repères : « Chapitres », « À refaire »… Rien ne s'en voit dans la vidéo exportée.
public struct MarkerTrack: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var name: String
    /// Éteinte, les traits de ses repères ne passent plus sur les autres pistes.
    public var on = true
    public init(name: String) { self.name = name }
}

/// Un repère avec son étiquette, attaché à l'image filmée : il suit les coupes.
public struct Marker: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var track: UUID
    /// Vide après la fin de la vidéo principale : `time` est alors un moment du montage, sinon un temps du fichier.
    public var media: UUID?
    public var time: Double
    public var name = ""
    public var color: RGBA
    public init(track: UUID, media: UUID? = nil, time: Double, name: String = "", color: RGBA = .orange) { self.track = track; self.media = media; self.time = time; self.name = name; self.color = color }
    public var label: String { let t = name.trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? "Repère" : t }
}

extension VideoEdit {
    /// Moments du montage où un repère se voit : plusieurs si son passage sert deux fois, aucun s'il a été retiré.
    public func moments(_ m: Marker) -> [Double] {
        guard let media = m.media else { return [m.time] }
        return clips.indices.filter { clips[$0].media == media && m.time >= clips[$0].start && m.time < clips[$0].end }.map { offset($0) + (m.time - clips[$0].start) / clips[$0].speed }
    }
    /// Repères visibles, dans l'ordre du montage ; d'une seule piste si elle est précisée.
    public func spots(on track: UUID? = nil) -> [(marker: Marker, at: Double)] {
        markers.filter { track == nil || $0.track == track }.flatMap { m in moments(m).map { (m, $0) } }.sorted { $0.1 < $1.1 }
    }
    /// Le même repère, attaché à ce moment du montage.
    public func anchored(_ m: Marker, at t: Double) -> Marker {
        var m = m
        let t = max(0, min(length, t))
        if t < filmLength + 0.001, let (i, s) = locate(t) { m.media = clips[i].media; m.time = max(clips[i].start, min(clips[i].end - 0.01, s)) } else { m.media = nil; m.time = t }
        return m
    }
    /// Pose un repère, sur la première piste de repères si aucune n'est précisée. Elle est créée s'il n'y en a pas.
    /// Renvoie celui qui s'y trouve déjà, le cas échéant.
    public mutating func addMarker(at t: Double, on track: UUID? = nil) -> UUID {
        let home = markerTracks.first { $0.id == track } ?? markerTracks.first ?? MarkerTrack(name: "Repères")
        if !markerTracks.contains(where: { $0.id == home.id }) { markerTracks.append(home) }
        if let near = spots(on: home.id).first(where: { abs($0.at - t) < 0.04 }) { return near.marker.id }
        // Même couleur que les autres de la piste ; une couleur différente d'une piste à l'autre.
        let colors: [RGBA] = [.orange, .blue, .green, .yellow]
        let color = markers.last { $0.track == home.id }?.color ?? colors[(markerTracks.firstIndex { $0.id == home.id } ?? 0) % colors.count]
        let m = anchored(Marker(track: home.id, time: 0, color: color), at: t)
        markers.append(m)
        return m.id
    }
    @discardableResult public mutating func addMarkerTrack() -> UUID {
        let used = Set(markerTracks.map(\.name)), base = "Repères"
        let t = MarkerTrack(name: used.contains(base) ? (2...).lazy.map { "\(base) \($0)" }.first { !used.contains($0) }! : base)
        markerTracks.append(t)
        return t.id
    }
    public mutating func removeMarkerTrack(_ id: UUID) {
        markerTracks.removeAll { $0.id == id }
        markers.removeAll { $0.track == id }
    }
    /// Repère suivant ou précédent, sur les pistes allumées.
    public func spot(after t: Double, forward: Bool) -> (marker: Marker, at: Double)? {
        let on = Set(markerTracks.filter(\.on).map(\.id)), all = spots().filter { on.contains($0.marker.track) }
        return forward ? all.first { $0.at > t + 0.02 } : all.last { $0.at < t - 0.02 }
    }
    /// « 0:12 Le ticket », un repère par ligne.
    public func list(of track: UUID) -> String { spots(on: track).map { "\(clock($0.at)) \($0.marker.label)" }.joined(separator: "\n") }
}
