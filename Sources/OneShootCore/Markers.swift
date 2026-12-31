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
    public enum Kind: String, Codable, CaseIterable, Sendable { case point, start, end, region }
    /// Fin d'une région, attachée comme son début.
    public struct Tail: Codable, Equatable, Sendable {
        public var media: UUID?
        public var time: Double
        public init(media: UUID?, time: Double) { self.media = media; self.time = time }
    }
    public var id = UUID()
    public var track: UUID
    /// Vide après la fin de la vidéo principale : `time` est alors un moment du montage, sinon un temps du fichier.
    public var media: UUID?
    public var time: Double
    public var name = ""
    public var color: RGBA
    /// Présente, l'étiquette couvre une région ; sinon, un instant.
    public var tail: Tail?
    /// Choisi à la main ; sinon, d'après le premier mot de l'étiquette.
    public var chosen: Kind?
    public init(track: UUID, media: UUID? = nil, time: Double, name: String = "", color: RGBA = .orange) { self.track = track; self.media = media; self.time = time; self.name = name; self.color = color }
    public var label: String {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.isEmpty else { return t }
        switch kind { case .point: return tr("Repère"); case .start: return tr("Début"); case .end: return tr("Fin"); case .region: return tr("Région") }
    }
    /// Couleurs des repères, dans l'ordre où elles sont prises : deux voisines ne se ressemblent pas.
    public static let palette: [RGBA] = [.orange, .blue, .green, .red, RGBA(0.56, 0.32, 0.86), .yellow, RGBA(0.05, 0.68, 0.70), RGBA(0.93, 0.36, 0.62)]
    private var words: [String] { name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.map(String.init) }
    private static let starts: Set = ["debut", "start", "begin", "beginning"], ends: Set = ["fin", "end"]
    /// « Début de la narration » ouvre un passage, « Fin de la narration » le ferme.
    public var kind: Kind {
        if tail != nil { return .region }
        if let chosen { return chosen }
        guard let w = words.first else { return .point }
        return Self.starts.contains(w) ? .start : Self.ends.contains(w) ? .end : .point
    }
    /// Nom du passage ouvert par ce début, sans « Début de la ».
    var passage: String {
        var w = name.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let first = w.first, Marker(track: track, time: 0, name: first).kind == .start else { return w.isEmpty ? tr("Passage") : w.joined(separator: " ") }
        w.removeFirst()
        if let k = w.first?.lowercased(), ["de", "du", "des", "of"].contains(k) {
            w.removeFirst()
            if k == "de" || k == "of", let k = w.first?.lowercased(), ["la", "the"].contains(k) { w.removeFirst() }
        }
        if let k = w.first { for e in ["d’", "d'", "l’", "l'"] where k.lowercased().hasPrefix(e) && k.count > 2 { w[0] = String(k.dropFirst(2)); break } }
        while let k = w.first, k.allSatisfy({ !$0.isLetter && !$0.isNumber }) { w.removeFirst() }
        return w.isEmpty ? tr("Passage") : w.joined(separator: " ")
    }
    /// Ce dont parle l'étiquette, sans « début » ni « fin ».
    var subject: [String] { let w = words; return w.first.map { Self.starts.contains($0) || Self.ends.contains($0) } == true ? Array(w.dropFirst()) : w }
}

extension VideoEdit {
    /// Moments du montage où un repère se voit : plusieurs si son passage sert deux fois, aucun s'il a été retiré.
    public func moments(_ m: Marker) -> [Double] {
        guard let media = m.media else { return [m.time] }
        return clips.indices.filter { clips[$0].media == media && m.time >= clips[$0].start && m.time < clips[$0].end }.map { offset($0) + (m.time - clips[$0].start) / clips[$0].speed }
    }
    /// Plages du montage que couvre une région. Coupée au milieu, elle rétrécit ; coupée au bord, il en reste ce qui se voit.
    public func ranges(_ m: Marker) -> [ClosedRange<Double>] {
        guard let tail = m.tail else { return [] }
        let starts = moments(m), ends = tail.media == nil ? [tail.time] : clips.indices.filter { clips[$0].media == tail.media && tail.time > clips[$0].start + 0.0001 && tail.time <= clips[$0].end + 0.0001 }.map { offset($0) + (tail.time - clips[$0].start) / clips[$0].speed }
        let whole = starts.enumerated().compactMap { i, a in ends.first { $0 > a && (i + 1 == starts.count || $0 <= starts[i + 1] + 0.001) }.map { a...$0 } }
        guard whole.isEmpty, let media = m.media, media == tail.media, tail.time > m.time else { return whole }
        return spans(media, m.time, tail.time)
    }
    /// Repères visibles, dans l'ordre du montage ; d'une seule piste si elle est précisée. `to` est la fin d'une région, sinon `at`.
    public func spots(on track: UUID? = nil) -> [(marker: Marker, at: Double, to: Double)] {
        markers.filter { track == nil || $0.track == track }.flatMap { m in m.tail == nil ? moments(m).map { (m, $0, $0) } : ranges(m).map { (m, $0.lowerBound, $0.upperBound) } }.sorted { $0.1 < $1.1 }
    }
    /// Ligne de chaque repère visible de la piste : deux régions qui se chevauchent vont l'une sous l'autre.
    public func lines(on track: UUID) -> [Int] {
        let all = spots(on: track), most = 4
        var ends: [Double] = [], out = all.map { _ in 0 }
        for (i, s) in all.enumerated() where s.marker.tail != nil {
            let k = ends.firstIndex { $0 <= s.at + 0.001 } ?? min(ends.count, most - 1)
            if k == ends.count { ends.append(s.to) } else { ends[k] = max(ends[k], s.to) }
            out[i] = k
        }
        for (i, s) in all.enumerated() where s.marker.tail == nil {
            out[i] = (0..<most).first { k in !all.indices.contains { all[$0].marker.tail != nil && out[$0] == k && all[$0].at < s.at - 0.001 && s.at + 0.001 < all[$0].to } } ?? 0
        }
        return out
    }
    /// Passages d'une piste, d'un début à sa fin : celle qui parle de la même chose, sinon la première avant un autre début.
    public func stretches(on track: UUID) -> [(start: Marker, end: Marker, from: Double, to: Double)] {
        let all = spots(on: track)
        var used = Set<Int>(), out: [(start: Marker, end: Marker, from: Double, to: Double)] = []
        for s in all where s.marker.kind == .region { out.append((s.marker, s.marker, s.at, s.to)) }
        for (i, s) in all.enumerated() where s.marker.kind == .start {
            let after = all.indices.filter { $0 > i && all[$0].at - s.at > 0.01 && !used.contains($0) }, ends = after.filter { all[$0].marker.kind == .end }
            let same = s.marker.subject.isEmpty ? nil : ends.first { all[$0].marker.subject == s.marker.subject }
            let next = after.first { [.start, .end].contains(all[$0].marker.kind) }.flatMap { k in all[k].marker.kind == .end ? k : nil }
            guard let e = same ?? next else { continue }
            used.insert(e)
            out.append((s.marker, all[e].marker, s.at, all[e].at))
        }
        return out.sorted { $0.from < $1.from }
    }
    /// Tous les passages du montage, ou d'une piste, avec un nom : « Début de la narration » donne « narration ».
    public func passages(on track: UUID? = nil) -> [(name: String, from: Double, to: Double)] {
        markerTracks.filter { track == nil || $0.id == track }.flatMap { stretches(on: $0.id) }.sorted { $0.from < $1.from }.map { ($0.start.passage, $0.from, $0.to) }
    }
    /// Couleurs des repères visibles d'une piste, dans l'ordre de la palette.
    public func colors(on track: UUID) -> [RGBA] {
        let used = Set(spots(on: track).map(\.marker.color))
        return Marker.palette.filter(used.contains) + used.subtracting(Marker.palette).sorted { ($0.r, $0.g, $0.b) < ($1.r, $1.g, $1.b) }
    }
    /// Le montage réduit à ce passage. Rien s'il n'y a plus d'image de la vidéo principale.
    public func excerpt(_ a: Double, _ b: Double) -> VideoEdit? {
        var e = self, at = 0.0
        e.clips = clips.compactMap { c in
            defer { at += c.length }
            let lo = max(a, at), hi = min(b, at + c.length)
            guard hi - lo > 0.01 else { return nil }
            var n = c
            n.start = c.start + (lo - at) * c.speed; n.end = c.start + (hi - at) * c.speed
            if lo > at { n.fadeIn = nil; n.blend = nil }
            if hi < at + c.length { n.fadeOut = nil }
            return n
        }
        guard !e.clips.isEmpty else { return nil }
        e.clips[0].blend = nil
        e.pieces = pieces.compactMap { p in
            let lo = max(a, p.at), hi = min(b, p.until)
            guard hi - lo > 0.01 else { return nil }
            var n = p
            n.start = p.start + (lo - p.at) * p.speed; n.end = p.start + (hi - p.at) * p.speed; n.at = lo - a
            if lo > p.at { n.fadeIn = nil; n.enter = nil }
            if hi < p.until { n.fadeOut = nil; n.leave = nil }
            return n
        }
        return e
    }
    /// Le même repère, attaché à ce moment du montage.
    public func anchored(_ m: Marker, at t: Double) -> Marker {
        var m = m
        let t = max(0, min(length, t))
        if t < filmLength + 0.001, let (i, s) = locate(t) { m.media = clips[i].media; m.time = max(clips[i].start, min(clips[i].end - 0.01, s)) } else { m.media = nil; m.time = t }
        return m
    }
    /// La fin d'une région, attachée à ce moment : à une coupe, elle reste sur l'image d'avant.
    public func tail(at t: Double) -> Marker.Tail {
        let t = max(0, min(length, t))
        guard t < filmLength + 0.001 else { return .init(media: nil, time: t) }
        let i = clips.indices.first { t <= offset($0) + clips[$0].length + 0.0005 } ?? clips.count - 1
        guard clips.indices.contains(i) else { return .init(media: nil, time: t) }
        return .init(media: clips[i].media, time: max(clips[i].start + 0.001, min(clips[i].end, clips[i].start + (t - offset(i)) * clips[i].speed)))
    }
    /// Le même repère, posé sur cette plage du montage ; un simple instant si elle est vide.
    public func spread(_ m: Marker, _ a: Double, _ b: Double) -> Marker {
        var n = anchored(m, at: min(a, b))
        n.tail = abs(b - a) < 0.02 ? nil : tail(at: max(a, b))
        return n
    }
    /// Pose une étiquette sur une plage. La piste et la couleur se choisissent comme pour un repère.
    public mutating func addRegion(_ a: Double, _ b: Double, on track: UUID? = nil, color: RGBA? = nil, name: String = "") -> UUID {
        let home = home(track)
        let m = spread(Marker(track: home, time: 0, name: name, color: color ?? freshColor), a, b)
        markers.append(m)
        return m.id
    }
    /// Un début et sa fin deviennent une seule étiquette ; un autre repère s'étend jusqu'à `end`.
    public mutating func makeRegion(_ id: UUID, end: Double) {
        guard let i = markers.firstIndex(where: { $0.id == id }), markers[i].tail == nil, let at = moments(markers[i]).first else { return }
        if let s = stretches(on: markers[i].track).first(where: { $0.start.id == id || $0.end.id == id }) {
            var m = spread(s.start, s.from, s.to)
            m.id = id; m.chosen = nil; m.name = s.start.name.isEmpty ? "" : s.start.passage
            markers[i] = m
            markers.removeAll { $0.id != id && ($0.id == s.start.id || $0.id == s.end.id) }
        } else { markers[i] = spread(markers[i], at, max(at + 0.1, end)); markers[i].chosen = nil }
    }
    /// Monte ou descend une piste de repères parmi les autres.
    public mutating func moveMarkerTrack(_ id: UUID, by d: Int) {
        guard let i = markerTracks.firstIndex(where: { $0.id == id }), markerTracks.indices.contains(i + d) else { return }
        markerTracks.swapAt(i, i + d)
    }
    /// La piste demandée, sinon la première ; elle est créée s'il n'y en a pas.
    private mutating func home(_ track: UUID?) -> UUID {
        if let t = markerTracks.first(where: { $0.id == track }) ?? markerTracks.first { return t.id }
        return addMarkerTrack()
    }
    /// Pose un repère, sur la première piste de repères si aucune n'est précisée. Elle est créée s'il n'y en a pas.
    /// Renvoie celui qui s'y trouve déjà, le cas échéant.
    /// Sans couleur précisée, il prend celle qui a le moins servi.
    public mutating func addMarker(at t: Double, on track: UUID? = nil, color: RGBA? = nil) -> UUID {
        let home = home(track)
        if let near = spots(on: home).first(where: { $0.marker.tail == nil && abs($0.at - t) < 0.04 }) { return near.marker.id }
        let m = anchored(Marker(track: home, time: 0, color: color ?? freshColor), at: t)
        markers.append(m)
        return m.id
    }
    private var freshColor: RGBA {
        let used = Marker.palette.map { c in markers.filter { $0.color == c }.count }
        return Marker.palette[used.firstIndex(of: used.min()!)!]
    }
    /// Une fin prend la couleur du début qu'elle ferme.
    public mutating func matchColor(_ id: UUID) {
        guard let i = markers.firstIndex(where: { $0.id == id }), markers[i].kind == .end,
              let s = stretches(on: markers[i].track).first(where: { $0.end.id == id }) else { return }
        markers[i].color = s.start.color
    }
    @discardableResult public mutating func addMarkerTrack() -> UUID {
        let used = Set(markerTracks.map(\.name)), base = tr("Repères")
        let t = MarkerTrack(name: used.contains(base) ? (2...).lazy.map { "\(base) \($0)" }.first { !used.contains($0) }! : base)
        markerTracks.append(t)
        return t.id
    }
    public mutating func removeMarkerTrack(_ id: UUID) {
        markerTracks.removeAll { $0.id == id }
        markers.removeAll { $0.track == id }
    }
    /// Repère suivant ou précédent, sur les pistes allumées.
    public func spot(after t: Double, forward: Bool) -> (marker: Marker, at: Double, to: Double)? {
        let on = Set(markerTracks.filter(\.on).map(\.id)), all = spots().filter { on.contains($0.marker.track) }
        return forward ? all.first { $0.at > t + 0.02 } : all.last { $0.at < t - 0.02 }
    }
    /// « 0:12 Le ticket », un repère par ligne.
    public func list(of track: UUID, color: RGBA? = nil) -> String { spots(on: track).filter { color == nil || $0.marker.color == color }.map { "\(clock($0.at)) \($0.marker.label)" }.joined(separator: "\n") }
}
