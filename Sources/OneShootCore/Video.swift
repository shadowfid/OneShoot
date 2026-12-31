import CoreGraphics
import Foundation

/// Un fichier filmé ou importé, gardé tel quel dans le dossier de la vidéo.
public struct Media: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var file: String
    public var duration: Double
    /// Taille droite, en pixels ; nulle pour un fichier qui n'a que du son.
    public var width: Int, height: Int
    /// Pixels par point.
    public var scale: CGFloat
    /// La diapositive que ce fichier montre, s'il en montre une.
    public var slide: Slide?
    public var size: CGSize { CGSize(width: CGFloat(width) / scale, height: CGFloat(height) / scale) }
    public var hasImage: Bool { width > 0 && height > 0 }

    public init(id: UUID = UUID(), file: String, duration: Double, width: Int, height: Int, scale: CGFloat) {
        self.id = id; self.file = file; self.duration = duration; self.width = width; self.height = height; self.scale = scale
    }
}

/// Un passage gardé dans le montage. `start` et `end` sont des temps du fichier d'origine, en secondes.
public struct Clip: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var media: UUID
    public var start: Double, end: Double
    public var speed = 1.0, volume = 1.0
    /// Sons du fichier à entendre ; tous si rien n'est précisé.
    public var sounds: [Int]?
    /// Durée des fondus de l'image et du son, en secondes du montage.
    public var fadeIn: Double?, fadeOut: Double?
    /// Durée du passage progressif de l'image d'avant à celle-ci. Le montage ne change pas de longueur.
    public var blend: Double?
    /// Blend et ambiance de couleur, par leur nom : une version plus ancienne ignore celles qu'elle ne connaît pas.
    public var style: String?, tone: String?
    public init(media: UUID, start: Double, end: Double, speed: Double = 1, volume: Double = 1, sounds: [Int]? = nil) {
        self.media = media; self.start = start; self.end = end; self.speed = speed; self.volume = volume; self.sounds = sounds
    }
    /// Durée une fois monté.
    public var length: Double { max(0, end - start) / speed }
    public var fade: Fade { Fade(fadeIn, fadeOut, length: length) }
}

/// Une annotation ou un floutage, attaché à l'image filmée : couper ou déplacer un passage ne le décale jamais.
public struct Note: Codable, Identifiable, Equatable, Sendable {
    public var media: UUID
    public var start: Double, end: Double
    /// En points de l'image filmée.
    public var annotation: Annotation
    /// Animations d'entrée et de sortie.
    public var enter: String?, leave: String?
    public var id: UUID { annotation.id }
    public init(media: UUID, start: Double, end: Double, annotation: Annotation) {
        self.media = media; self.start = start; self.end = end; self.annotation = annotation
    }
    public var hides: Bool { annotation.kind == .pixelate }
    public func shows(at t: Double) -> Bool {
        // Un floutage déborde de chaque côté : il ne doit manquer sur aucune image, même à un arrondi près.
        let more = hides ? 0.05 : 0
        return t >= start - more && t < end + more
    }
}

/// Le montage : des passages mis bout à bout, et ce qu'on a posé dessus. Les fichiers filmés ne changent jamais.
public struct VideoEdit: Codable, Equatable, Sendable {
    public var clips: [Clip] = []
    public var notes: [Note] = []
    /// Pistes ajoutées, de celle du dessous à celle du dessus, et ce qui est posé dessus.
    public var tracks: [Track] = []
    public var pieces: [Piece] = []
    public var zooms: [Zoom] = []
    public var captions: [Caption] = []
    public var captionLook = CaptionLook()
    /// Repères pour s'y retrouver ; jamais dans la vidéo exportée.
    public var markerTracks: [MarkerTrack] = []
    public var markers: [Marker] = []
    /// Fond posé autour de la vidéo principale ; aucun, elle prend toute l'image.
    public var frame: String?
    /// Volume de la piste de son de la vidéo principale.
    public var volume = 1.0
    /// Plus petit passage qu'on puisse garder.
    public static let least = 0.2

    public init(clips: [Clip] = [], notes: [Note] = []) { self.clips = clips; self.notes = notes }

    /// Les montages d'avant les pistes se relisent tels quels.
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        clips = try c.decode([Clip].self, forKey: .clips)
        notes = try c.decodeIfPresent([Note].self, forKey: .notes) ?? []
        tracks = try c.decodeIfPresent([Track].self, forKey: .tracks) ?? []
        pieces = try c.decodeIfPresent([Piece].self, forKey: .pieces) ?? []
        zooms = try c.decodeIfPresent([Zoom].self, forKey: .zooms) ?? []
        captions = try c.decodeIfPresent([Caption].self, forKey: .captions) ?? []
        captionLook = try c.decodeIfPresent(CaptionLook.self, forKey: .captionLook) ?? CaptionLook()
        markerTracks = try c.decodeIfPresent([MarkerTrack].self, forKey: .markerTracks) ?? []
        markers = try c.decodeIfPresent([Marker].self, forKey: .markers) ?? []
        frame = try c.decodeIfPresent(String.self, forKey: .frame)
        volume = try c.decodeIfPresent(Double.self, forKey: .volume) ?? 1
    }

    /// Durée de la vidéo principale.
    public var filmLength: Double { clips.reduce(0) { $0 + $1.length } }
    /// Durée totale : un morceau peut dépasser la vidéo principale, sur fond noir.
    public var length: Double { max(filmLength, pieces.filter { p in track(p.track)?.on == true }.map(\.until).max() ?? 0) }
    /// Durée de la transition au début d'un passage ; le premier n'en a pas.
    public func blend(_ i: Int) -> Double { i > 0 && clips.indices.contains(i) ? min(max(0, clips[i].blend ?? 0), clips[i].length) : 0 }
    /// Fondus du son d'un passage : ceux qu'on a réglés, et un creux bref autour d'une transition pour que le son ne change pas d'un coup.
    public func soundFade(_ i: Int) -> Fade {
        let c = clips[i], a = min(0.3, blend(i) / 2), b = min(0.3, blend(i + 1) / 2)
        return Fade(max(c.fadeIn ?? 0, a), max(c.fadeOut ?? 0, b), length: c.length)
    }
    /// Moment du montage où commence un passage.
    public func offset(_ i: Int) -> Double { clips.prefix(i).reduce(0) { $0 + $1.length } }

    /// Passage à ce moment du montage, et temps correspondant dans son fichier.
    public func locate(_ t: Double) -> (index: Int, time: Double)? {
        var at = 0.0
        for (i, c) in clips.enumerated() {
            if t < at + c.length || i == clips.count - 1 { return (i, min(c.end, max(c.start, c.start + (t - at) * c.speed))) }
            at += c.length
        }
        return nil
    }

    public func canSplit(at t: Double) -> Bool {
        guard t > 0, t < filmLength, let (i, s) = locate(t) else { return false }
        return s - clips[i].start >= Self.least && clips[i].end - s >= Self.least
    }
    /// Coupe en deux le passage sous la tête de lecture.
    @discardableResult public mutating func split(at t: Double) -> Bool {
        guard canSplit(at: t), let (i, s) = locate(t) else { return false }
        var second = clips[i]
        second.id = UUID(); second.start = s; second.fadeIn = nil; second.blend = nil
        clips[i].end = s; clips[i].fadeOut = nil
        clips.insert(second, at: i + 1)
        return true
    }

    /// Retire un passage ; le dernier reste, une vidéo vide n'a pas de sens.
    @discardableResult public mutating func removeClip(_ id: UUID) -> Bool {
        guard clips.count > 1, let i = clips.firstIndex(where: { $0.id == id }) else { return false }
        clips.remove(at: i)
        return true
    }

    /// Place un passage au rang `to`.
    public mutating func moveClip(_ id: UUID, to: Int) {
        guard let i = clips.firstIndex(where: { $0.id == id }) else { return }
        let c = clips.remove(at: i)
        clips.insert(c, at: max(0, min(clips.count, to)))
    }

    /// Change le début ou la fin d'un passage, sans sortir du fichier.
    public mutating func trim(_ id: UUID, start: Double? = nil, end: Double? = nil, limit: Double) {
        guard let i = clips.firstIndex(where: { $0.id == id }) else { return }
        if let start { clips[i].start = max(0, min(clips[i].end - Self.least, start)) }
        if let end { clips[i].end = min(limit, max(clips[i].start + Self.least, end)) }
    }

    /// Moments du montage où un élément se voit : plusieurs si son passage a été coupé ou sert deux fois.
    public func spans(_ n: Note) -> [ClosedRange<Double>] { spans(n.media, n.start, n.end) }
    public func spans(_ c: Caption) -> [ClosedRange<Double>] { spans(c.media, c.start, c.end) }
    public func spans(_ z: Zoom) -> [ClosedRange<Double>] { spans(z.media, z.start, z.end) }
    func spans(_ media: UUID, _ start: Double, _ end: Double) -> [ClosedRange<Double>] {
        var out: [ClosedRange<Double>] = [], at = 0.0
        for c in clips {
            let a = max(start, c.start), b = min(end, c.end)
            if c.media == media, b > a {
                let r = (at + (a - c.start) / c.speed)...(at + (b - c.start) / c.speed)
                if let l = out.last, r.lowerBound - l.upperBound < 0.001 { out[out.count - 1] = l.lowerBound...r.upperBound } else { out.append(r) }
            }
            at += c.length
        }
        return out
    }
    /// Éléments à montrer sur l'image `time` du fichier `media`.
    public func notes(of media: UUID, at time: Double) -> [Note] { notes.filter { $0.media == media && $0.shows(at: time) } }
}

public struct VideoRecord: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public let createdAt: Date
    /// Taille du montage, en pixels ; toujours paire, les encodeurs l'exigent.
    public var width: Int, height: Int
    public var media: [Media]
    public var edit: VideoEdit

    public init(id: UUID, title: String, createdAt: Date, media: Media) {
        self.id = id; self.title = title; self.createdAt = createdAt
        width = max(2, media.width / 2 * 2); height = max(2, media.height / 2 * 2)
        self.media = [media]
        edit = VideoEdit(clips: [Clip(media: media.id, start: 0, end: media.duration)])
    }
    public func media(_ id: UUID) -> Media? { media.first { $0.id == id } }
}

/// Vidéos sur disque : un dossier par vidéo, avec ses fichiers filmés et `video.json`.
public struct VideoStore: Sendable {
    public let root: URL
    public init(root: URL) { self.root = root }

    public func folder(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    public func url(_ m: Media, of id: UUID) -> URL { folder(id).appendingPathComponent(m.file) }
    private func meta(_ id: UUID) -> URL { folder(id).appendingPathComponent("video.json") }

    /// Crée le dossier d'une nouvelle vidéo et renvoie l'emplacement de son fichier.
    public func prepare(_ id: UUID, file: String) throws -> URL {
        try FileManager.default.createDirectory(at: folder(id), withIntermediateDirectories: true)
        return folder(id).appendingPathComponent(file)
    }

    public func load() -> [VideoRecord] {
        folders().compactMap { dir in
            (try? Data(contentsOf: dir.appendingPathComponent("video.json"))).flatMap { try? JSONDecoder().decode(VideoRecord.self, from: $0) }
        }.sorted { $0.createdAt > $1.createdAt }
    }
    private func folders() -> [URL] { (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.creationDateKey])) ?? [] }

    /// Prises faites sur une piste et jamais posées dans le montage, pour la même raison.
    public func strays(_ r: VideoRecord) -> [String] {
        let known = Set(r.media.map(\.file))
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder(r.id).path)) ?? []).filter { $0.hasPrefix(Self.take) && !known.contains($0) }.sorted()
    }
    /// Début du nom d'une prise.
    public static let take = "prise-"

    /// Enregistrements restés sans fiche : l'app ou le Mac s'est arrêté pendant qu'on filmait.
    public func orphans() -> [(id: UUID, file: String, date: Date)] {
        folders().compactMap { dir in
            guard let id = UUID(uuidString: dir.lastPathComponent), !FileManager.default.fileExists(atPath: meta(id).path),
                  let movie = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil))?.first(where: { $0.pathExtension == "mov" }) else { return nil }
            return (id, movie.lastPathComponent, (try? dir.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date())
        }
    }

    public func save(_ r: VideoRecord) throws { try JSONEncoder().encode(r).write(to: meta(r.id), options: .atomic) }
    public func trash(_ id: UUID) throws { try FileManager.default.trashItem(at: folder(id), resultingItemURL: nil) }
}

/// Taille d'enregistrement en pixels : paire, et jamais au-delà de ce que tous les lecteurs savent lire.
public func recordingSize(_ points: CGSize, scale: CGFloat, longest: CGFloat = 3840) -> (width: Int, height: Int, scale: CGFloat) {
    let k = min(scale, longest / max(points.width, points.height, 1))
    func even(_ v: CGFloat) -> Int { max(2, Int((v * k / 2).rounded(.down)) * 2) }
    return (even(points.width), even(points.height), k)
}

/// « 1:05 », ou « 1:02:03 » au-delà d'une heure.
public func clock(_ t: Double, tenths: Bool = false) -> String {
    let all = Int((max(0, t) * 10 + 0.001).rounded(.down)), s = all / 10
    let base = s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    return tenths ? base + Language.comma + "\(all % 10)" : base
}
