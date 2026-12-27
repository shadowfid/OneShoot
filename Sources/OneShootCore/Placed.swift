import AppKit
import Foundation
import ImageIO

/// Images des captures posées sur une autre. Elles sont dans des fichiers : `capture.json` reste léger.
final class PlacedFiles: @unchecked Sendable {
    static let shared = PlacedFiles()
    private let lock = NSLock(), cache = NSCache<NSUUID, CGImage>()
    private var places: [UUID: URL] = [:]

    func know(_ id: UUID, _ url: URL) { lock.withLock { places[id] = url } }
    func image(_ id: UUID) -> CGImage? {
        if let i = cache.object(forKey: id as NSUUID) { return i }
        guard let url = lock.withLock({ places[id] }), let s = CGImageSourceCreateWithURL(url as CFURL, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return nil }
        cache.setObject(i, forKey: id as NSUUID)
        return i
    }
}

extension Annotation {
    /// Capture posée sur la feuille.
    public static func picture(_ file: UUID, in r: CGRect) -> Annotation {
        var a = Annotation(kind: .picture, start: r.origin, end: CGPoint(x: r.maxX, y: r.maxY))
        a.file = file
        return a
    }

    /// Titre d'une capture posée, sur une ligne ; trop long, il finit par « … ».
    private var titleLine: CTLine? {
        guard kind == .picture, !text.isEmpty, frame.width > 24 else { return nil }
        func line(_ s: String) -> CTLine {
            CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: fontSize, weight: .semibold), .foregroundColor: NSColor(srgbRed: 0.055, green: 0.133, blue: 0.188, alpha: 1)]))
        }
        return CTLineCreateTruncatedLine(line(text), Double(frame.width - fontSize), .end, line("…"))
    }
    /// Place que prend un titre sous une capture, avec l'écart qui les sépare.
    static func titleRoom(_ size: CGFloat) -> CGFloat { (size * 0.4).rounded() + (size * 1.6).rounded() }
    /// Place du titre, centré sous la capture.
    var titleFrame: CGRect? {
        guard let l = titleLine else { return nil }
        let w = min(frame.width, CTLineGetTypographicBounds(l, nil, nil, nil) + fontSize), h = (fontSize * 1.6).rounded()
        return CGRect(x: frame.midX - w / 2, y: frame.maxY + (fontSize * 0.4).rounded(), width: w, height: h)
    }
    /// Tout ce que montre une capture posée, titre compris.
    var pictureArea: CGRect { titleFrame.map(frame.union) ?? frame }

    private func drawTitle(_ ctx: CGContext) {
        guard let l = titleLine, let r = titleFrame else { return }
        ctx.saveGState()
        // Sur une page blanche ce fond ne se voit pas ; sur une image, il garde le titre lisible.
        ctx.setFillColor(CGColor(gray: 1, alpha: 0.92))
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: 5, cornerHeight: 5, transform: nil)); ctx.fillPath()
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        ctx.textPosition = CGPoint(x: r.minX + fontSize / 2, y: r.midY + fontSize * 0.35)
        CTLineDraw(l, ctx)
        ctx.restoreGState()
    }

    func drawPicture(_ ctx: CGContext) {
        let f = frame, k = rounded ? min(10, f.width / 2, f.height / 2) : 0
        guard f.width > 0.5, f.height > 0.5 else { return }
        let edge = CGPath(roundedRect: f, cornerWidth: k, cornerHeight: k, transform: nil)
        ctx.saveGState()
        ctx.addPath(edge); ctx.clip()
        if let i = file.flatMap(PlacedFiles.shared.image) {
            ctx.interpolationQuality = .high
            Renderer.drawImage(i, in: f, ctx: ctx)
        } else { // fichier disparu : la place reste visible
            ctx.setFillColor(CGColor(gray: 0.88, alpha: 1)); ctx.fill(f)
        }
        ctx.restoreGState()
        // Un filet gris : une fenêtre blanche se détache ainsi d'une feuille blanche.
        ctx.setStrokeColor(CGColor(gray: 0.78, alpha: 1)); ctx.setLineWidth(1)
        ctx.addPath(edge); ctx.strokePath()
        drawTitle(ctx)
    }
}

/// L'image et les captures posées dessus, réunies pour être floutées ou lues. La dernière est gardée : on redessine souvent.
final class Flat: @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var last: Flat?
    private let source: CGImage, size: CGSize, placed: [Annotation], paper: RGBA
    /// Place couverte, en points de l'image d'origine.
    let area: CGRect
    let image: CGImage

    private init(source: CGImage, size: CGSize, placed: [Annotation], paper: RGBA, area: CGRect, image: CGImage) {
        self.source = source; self.size = size; self.placed = placed; self.paper = paper; self.area = area; self.image = image
    }

    /// `sheet` : partie visible ; ce qui dépasse à la fois de l'image et d'elle ne se voit nulle part.
    static func of(_ source: CGImage, size: CGSize, placed: [Annotation], paper: RGBA, sheet: CGRect?) -> Flat? {
        let full = CGRect(origin: .zero, size: size), seen = full.union(sheet ?? full)
        var area = full
        for a in placed where !full.contains(a.pictureArea) {
            let f = a.pictureArea.intersection(seen)
            if !f.isNull { area = area.union(f) }
        }
        if area != full { area = area.integral }
        if let l = lock.withLock({ last }), l.source === source, l.size == size, l.placed == placed, l.paper == paper, l.area == area { return l }
        let k = CGFloat(source.width) / size.width
        guard let ctx = CGContext(data: nil, width: Int((area.width * k).rounded()), height: Int((area.height * k).rounded()), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(ctx.height)); ctx.scaleBy(x: k, y: -k)
        ctx.translateBy(x: -area.minX, y: -area.minY)
        // Du papier autour de l'image et sous chaque capture : un flou ne doit rien laisser voir au travers de ses bords.
        ctx.saveGState()
        ctx.addRect(area); ctx.addRect(full); ctx.clip(using: .evenOdd)
        ctx.setFillColor(paper.cgColor()); ctx.fill(area)
        ctx.restoreGState()
        ctx.setFillColor(paper.cgColor())
        for a in placed { ctx.fill(a.frame.insetBy(dx: -1, dy: -1)) }
        Renderer.drawImage(source, in: full, ctx: ctx)
        for a in placed { Renderer.draw(a, in: ctx) }
        guard let image = ctx.makeImage() else { return nil }
        let f = Flat(source: source, size: size, placed: placed, paper: paper, area: area, image: image)
        lock.withLock { last = f }
        return f
    }
}

extension EditState {
    /// Captures posées, de la plus basse à la plus haute.
    public var pictures: [Annotation] { annotations.filter { $0.kind == .picture } }

    /// Les captures posées deviennent une partie de l'image. Le reste se décale de `origin`, et rien ne change à l'œil.
    func flattened(into image: CGImage, scale: CGFloat) -> (image: CGImage, state: EditState, origin: CGPoint)? {
        guard !pictures.isEmpty else { return (image, self, .zero) }
        let size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale), full = CGRect(origin: .zero, size: size)
        guard let f = Flat.of(image, size: size, placed: pictures, paper: paper ?? .white, sheet: crop) else { return nil }
        var out = self
        out.annotations = annotations.filter { $0.kind != .picture }
        guard f.area != full else { return (f.image, out, .zero) }
        let o = f.area.origin
        out.annotations = out.annotations.map { $0.shifted(dx: -o.x, dy: -o.y) }
        out.crop = (crop ?? full).offsetBy(dx: -o.x, dy: -o.y)
        return (f.image, out, o)
    }
}

extension CaptureStore {
    private func pictures(_ id: UUID) -> URL { folder(id).appendingPathComponent("images", isDirectory: true) }
    private func pictureURL(_ file: UUID, of id: UUID) -> URL { pictures(id).appendingPathComponent("\(file.uuidString).png") }

    /// Garde une image à poser sur la capture `id`.
    public func addPicture(_ image: CGImage, scale: CGFloat, to id: UUID) throws -> UUID {
        guard let png = Renderer.pngData(image, scale: scale) else { throw StoreError.encoding }
        let file = UUID()
        try FileManager.default.createDirectory(at: pictures(id), withIntermediateDirectories: true)
        try png.write(to: pictureURL(file, of: id), options: .atomic)
        PlacedFiles.shared.know(file, pictureURL(file, of: id))
        return file
    }

    /// Fichier PNG d'une image posée, pour la copier dans une autre capture.
    public func pictureData(_ file: UUID, of id: UUID) -> Data? { try? Data(contentsOf: pictureURL(file, of: id)) }

    func know(_ rec: CaptureRecord) { for f in rec.state.pictures.compactMap(\.file) { PlacedFiles.shared.know(f, pictureURL(f, of: rec.id)) } }

    /// Supprime les images posées que la capture n'utilise plus. À faire quand aucune annulation ne peut les ramener.
    public func dropUnusedPictures(_ rec: CaptureRecord) {
        let used = Set(rec.state.pictures.compactMap { $0.file.map { "\($0.uuidString).png" } }), fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: pictures(rec.id).path)) ?? [] where !used.contains(name) {
            try? fm.removeItem(at: pictures(rec.id).appendingPathComponent(name))
        }
    }
}

extension Montage {
    /// Nombre de captures réunies d'un coup.
    public static let most = 12

    /// Place de chaque capture sur une page, en lignes. Aucune n'est agrandie ; `title` est la taille des titres écrits dessous ; `scale` limite la page à une taille raisonnable.
    public static func grid(_ sizes: [CGSize], scale: CGFloat, title: CGFloat = 0) -> (size: CGSize, frames: [CGRect]) {
        guard !sizes.isEmpty else { return (.zero, []) }
        let columns = Int(Double(sizes.count).squareRoot().rounded(.up)), gap: CGFloat = 32
        let room = (7000 / max(1, scale) - gap) / CGFloat(columns) - gap
        let cell = min(1200, room, sizes.map(\.width).max()!)
        let below = title > 0 ? Annotation.titleRoom(title) : 0
        var frames: [CGRect] = [], x = gap, y = gap, tall: CGFloat = 0, wide: CGFloat = 0
        for (i, s) in sizes.enumerated() {
            if i > 0, i % columns == 0 { x = gap; y += tall + below + gap; tall = 0 }
            let k = min(1, cell / s.width, cell * 1.25 / s.height)
            let f = CGRect(x: x, y: y, width: (s.width * k).rounded(), height: (s.height * k).rounded())
            frames.append(f)
            x = f.maxX + gap; tall = max(tall, f.height); wide = max(wide, x)
        }
        return (CGSize(width: wide, height: y + tall + below + gap), frames)
    }

    public static func page(_ size: CGSize, scale: CGFloat) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: Int((size.width * scale).rounded()), height: Int((size.height * scale).rounded()), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
        return ctx.makeImage()
    }
}
