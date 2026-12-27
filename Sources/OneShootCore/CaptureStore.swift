import AppKit
import ImageIO

public struct CaptureRecord: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public let createdAt: Date
    public let pixelWidth: Int
    public let pixelHeight: Int
    /// Pixels par point (2 sur un écran Retina).
    public let scale: CGFloat
    public var state: EditState
    /// Absent des captures plus anciennes, et de celles qui ne sont pas favorites.
    public var favorite: Bool?
    /// Texte de l'étape, quand la capture sert dans un guide.
    public var note: String?
    /// Nom du dossier, par exemple un client ou un projet. Un dossier existe tant qu'une capture le porte.
    public var project: String?
    public var isFavorite: Bool { favorite == true }

    /// La même capture, avec une autre image d'origine.
    func with(state: EditState, pixelWidth: Int, pixelHeight: Int) -> CaptureRecord {
        CaptureRecord(id: id, title: title, createdAt: createdAt, pixelWidth: pixelWidth, pixelHeight: pixelHeight, scale: scale,
                      state: state, favorite: favorite, note: note, project: project)
    }

    public var size: CGSize { CGSize(width: CGFloat(pixelWidth) / scale, height: CGFloat(pixelHeight) / scale) }
}

public enum StoreError: LocalizedError {
    case encoding
    public var errorDescription: String? { tr("L’image n’a pas pu être encodée en PNG.") }
}

/// Bibliothèque sur disque : un dossier par capture, avec `original.png` et `capture.json`.
public struct CaptureStore: Sendable {
    public let root: URL

    public init(root: URL) throws {
        self.root = root
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    public static var defaultRoot: URL {
        if let custom = ProcessInfo.processInfo.environment["ONESHOOT_LIBRARY"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OneShoot/Captures", isDirectory: true)
    }

    public func folder(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    public func originalURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("original.png") }
    private func metaURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("capture.json") }

    /// Les captures lisibles, la plus récente d'abord. Un dossier abîmé est ignoré, pas supprimé.
    public func load() -> [CaptureRecord] {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return dirs.compactMap { dir -> CaptureRecord? in
            guard let data = try? Data(contentsOf: dir.appendingPathComponent("capture.json")),
                  let rec = try? JSONDecoder().decode(CaptureRecord.self, from: data),
                  FileManager.default.fileExists(atPath: originalURL(rec.id).path) else { return nil }
            know(rec)
            return rec
        }.sorted { $0.createdAt > $1.createdAt }
    }

    public func add(image: CGImage, scale: CGFloat, title: String, date: Date = Date(), annotations: [Annotation] = []) throws -> CaptureRecord {
        let rec = CaptureRecord(id: UUID(), title: title, createdAt: date, pixelWidth: image.width,
                                pixelHeight: image.height, scale: scale, state: EditState(annotations: annotations))
        guard let png = Renderer.pngData(image, scale: scale) else { throw StoreError.encoding }
        try FileManager.default.createDirectory(at: folder(rec.id), withIntermediateDirectories: true)
        try png.write(to: originalURL(rec.id), options: .atomic)
        try save(rec)
        return rec
    }

    public func save(_ rec: CaptureRecord) throws {
        know(rec)
        try JSONEncoder().encode(rec).write(to: metaURL(rec.id), options: .atomic)
    }

    /// Met la capture à la corbeille : elle reste récupérable.
    /// Renvoie l'emplacement dans la corbeille.
    @discardableResult public func trash(_ id: UUID) throws -> URL? {
        var url: NSURL?
        try FileManager.default.trashItem(at: folder(id), resultingItemURL: &url)
        return url as URL?
    }

    public func original(_ id: UUID) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(originalURL(id) as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    public func rendered(_ rec: CaptureRecord) -> CGImage? {
        original(rec.id).flatMap { Renderer.render(image: $0, scale: rec.scale, state: rec.state) }
    }

    public func thumbnail(_ rec: CaptureRecord, maxPixels: CGFloat) -> CGImage? {
        guard let img = rendered(rec) else { return nil }
        let k = min(1, maxPixels / CGFloat(max(img.width, img.height)))
        let w = max(1, Int(CGFloat(img.width) * k)), h = max(1, Int(CGFloat(img.height) * k))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }
}
