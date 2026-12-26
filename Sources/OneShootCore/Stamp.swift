import AppKit

/// Symbole rond, dans la couleur choisie.
public enum Mark: String, Codable, CaseIterable, Sendable { case check, cross, question, warning, star, heart }

/// Ce qu'un tampon montre : quelques mots, un symbole, ou une image comme un logo.
/// L'image est gardée avec l'annotation : retirer un logo de la liste ne change pas les captures qui le portent.
public enum Stamp: Codable, Equatable, Sendable {
    case words(String), mark(Mark), picture(Data)

    /// Image prête à servir de tampon, en PNG, transparence comprise. Une image immense est réduite.
    public static func picture(from url: URL, largest: CGFloat = 1000) -> Data? {
        guard let image = NSImage(contentsOf: url), image.isValid, image.size.width > 0, image.size.height > 0 else { return nil }
        let bitmap = image.representations.filter { $0 is NSBitmapImageRep }.max { $0.pixelsWide < $1.pixelsWide }
        // Un dessin PDF ou SVG n'a pas de pixels : il est tracé à la plus grande taille.
        let px = bitmap.map { CGSize(width: $0.pixelsWide, height: $0.pixelsHigh) } ?? CGSize(width: image.size.width * 100, height: image.size.height * 100)
        guard px.width > 0, px.height > 0 else { return nil }
        let k = min(1, largest / max(px.width, px.height))
        let w = max(1, Int((px.width * k).rounded())), h = max(1, Int((px.height * k).rounded()))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        image.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage().flatMap { Renderer.pngData($0, scale: 1) }
    }
}

/// Images déjà ouvertes : un tampon est redessiné à chaque mouvement de la souris.
private final class Pictures: @unchecked Sendable {
    static let shared = Pictures()
    private let cache = NSCache<NSData, CGImage>()
    func image(_ d: Data) -> CGImage? {
        if let i = cache.object(forKey: d as NSData) { return i }
        guard let s = CGImageSourceCreateWithData(d as CFData, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return nil }
        cache.setObject(i, forKey: d as NSData)
        return i
    }
}

extension Annotation {
    /// Un tampon de mots penche un peu, comme donné à la main.
    static let tilt: CGFloat = -7 * .pi / 180

    /// Blanc, sauf avec une couleur trop claire pour s'y détacher, comme le jaune.
    private var stampPaper: RGBA { 0.299 * color.r + 0.587 * color.g + 0.114 * color.b > 0.7 ? .black : .white }

    private var stampText: NSAttributedString {
        guard case .words(let s)? = stamp else { return NSAttributedString() }
        return NSAttributedString(string: s.uppercased(), attributes: [.font: NSFont.systemFont(ofSize: 100, weight: .heavy), .kern: 5, .foregroundColor: color.nsColor])
    }
    /// Taille d'un tampon de mots, droit, pour des lettres de 100 points.
    private var wordsBox: CGSize { let s = stampText.size(); return CGSize(width: ceil(s.width) + 90, height: ceil(s.height) + 40) }

    /// Place qu'il prend une fois penché.
    private var wordsOuter: CGSize {
        let b = wordsBox, t = tilted ? abs(Self.tilt) : 0
        return CGSize(width: b.width * cos(t) + b.height * sin(t), height: b.width * sin(t) + b.height * cos(t))
    }

    /// Largeur divisée par hauteur.
    var stampRatio: CGFloat {
        switch stamp {
        case .words: let s = wordsOuter; return s.width / s.height
        case .picture(let d): return Pictures.shared.image(d).map { CGFloat($0.width) / CGFloat($0.height) } ?? 1
        case .mark, nil: return 1
        }
    }

    /// Tampon centré sur `c`, qui couvre la même surface qu'un carré de côté `side`.
    public func stamped(at c: CGPoint, side: CGFloat) -> Annotation {
        var a = self
        let r = max(0.01, stampRatio), h = side / sqrt(r), w = h * r
        a.start = CGPoint(x: c.x - w / 2, y: c.y - h / 2)
        a.end = CGPoint(x: c.x + w / 2, y: c.y + h / 2)
        return a
    }
    public var stampSide: CGFloat { sqrt(frame.width * frame.height) }

    /// Tiré par un coin : les proportions restent, le coin opposé ne bouge pas.
    public func resizedStamp(_ grip: Grip, to p: CGPoint) -> Annotation {
        var a = self
        let f = frame, o = Grip(-grip.dx, -grip.dy).point(in: f), r = max(0.01, stampRatio)
        let h = max(12, (p.y - o.y) * CGFloat(grip.dy), (p.x - o.x) * CGFloat(grip.dx) / r), w = h * r
        a.start = CGPoint(x: grip.dx < 0 ? o.x - w : o.x, y: grip.dy < 0 ? o.y - h : o.y)
        a.end = CGPoint(x: a.start.x + w, y: a.start.y + h)
        return a
    }

    /// Tampon rangé dans un coin de la feuille, avec un peu de marge.
    public func inCorner(_ grip: Grip, of sheet: CGRect) -> Annotation {
        let f = frame, m = min(sheet.width, sheet.height) * 0.03
        let x = grip.dx < 0 ? sheet.minX + m : sheet.maxX - m - f.width, y = grip.dy < 0 ? sheet.minY + m : sheet.maxY - m - f.height
        return moved(dx: x - f.minX, dy: y - f.minY)
    }

    func drawStamp(_ ctx: CGContext) {
        let f = frame
        guard let stamp, f.width > 0.5, f.height > 0.5 else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        // D'un seul bloc : sinon le fond se verrait à travers les lettres.
        ctx.setAlpha(opacity)
        ctx.beginTransparencyLayer(in: f.insetBy(dx: -2, dy: -2), auxiliaryInfo: nil)
        defer { ctx.endTransparencyLayer() }
        switch stamp {
        case .picture(let d):
            guard let i = Pictures.shared.image(d) else { return }
            ctx.interpolationQuality = .high
            Renderer.drawImage(i, in: f, ctx: ctx)
        case .mark(let m):
            ctx.translateBy(x: f.midX, y: f.midY)
            ctx.scaleBy(x: f.width / 2, y: f.height / 2)
            drawMark(m, ctx)
        case .words:
            let k = f.height / wordsOuter.height, b = wordsBox
            ctx.translateBy(x: f.midX, y: f.midY)
            ctx.scaleBy(x: k, y: k)
            if tilted { ctx.rotate(by: Self.tilt) }
            let r = CGRect(x: -b.width / 2, y: -b.height / 2, width: b.width, height: b.height)
            func outline(_ inset: CGFloat, _ corner: CGFloat) { ctx.addPath(CGPath(roundedRect: r.insetBy(dx: inset, dy: inset), cornerWidth: corner, cornerHeight: corner, transform: nil)) }
            ctx.setFillColor(stampPaper.cgColor(alpha: 0.92)); outline(0, 24); ctx.fillPath()
            ctx.setStrokeColor(color.cgColor()); ctx.setLineWidth(11); outline(5.5, 19); ctx.strokePath()
            let t = stampText, s = t.size()
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            t.draw(at: CGPoint(x: -(s.width - 5) / 2, y: -s.height / 2)) // l'espace après la dernière lettre ne compte pas
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    /// Dans un cercle de rayon 1 autour de l'origine.
    private func drawMark(_ m: Mark, _ ctx: CGContext) {
        let ink = stampPaper
        ctx.setFillColor(ink.cgColor()); ctx.fillEllipse(in: CGRect(x: -1, y: -1, width: 2, height: 2))
        ctx.setFillColor(color.cgColor()); ctx.fillEllipse(in: CGRect(x: -0.92, y: -0.92, width: 1.84, height: 1.84))
        ctx.setFillColor(ink.cgColor()); ctx.setStrokeColor(ink.cgColor())
        ctx.setLineWidth(0.24); ctx.setLineCap(.round); ctx.setLineJoin(.round)
        func line(_ p: [(CGFloat, CGFloat)]) { ctx.addLines(between: p.map { CGPoint(x: $0.0, y: $0.1) }) }
        switch m {
        case .check: line([(-0.44, 0.04), (-0.12, 0.36), (0.46, -0.32)]); ctx.strokePath()
        case .cross: line([(-0.34, -0.34), (0.34, 0.34)]); line([(0.34, -0.34), (-0.34, 0.34)]); ctx.strokePath()
        case .warning:
            line([(0, -0.5), (0, 0.1)]); ctx.strokePath()
            ctx.fillEllipse(in: CGRect(x: -0.14, y: 0.36, width: 0.28, height: 0.28))
        case .question:
            ctx.setLineWidth(0.21)
            ctx.addArc(center: CGPoint(x: 0, y: -0.24), radius: 0.28, startAngle: .pi, endAngle: .pi * 0.42, clockwise: false)
            ctx.addQuadCurve(to: CGPoint(x: 0, y: 0.24), control: CGPoint(x: 0, y: 0.1)); ctx.strokePath()
            ctx.fillEllipse(in: CGRect(x: -0.13, y: 0.42, width: 0.26, height: 0.26))
        case .star:
            line((0..<10).map { i in
                let a = CGFloat(i) * .pi / 5 - .pi / 2, r: CGFloat = i % 2 == 0 ? 0.66 : 0.29
                return (cos(a) * r, sin(a) * r + 0.04)
            })
            ctx.closePath(); ctx.fillPath()
        case .heart:
            ctx.move(to: CGPoint(x: 0, y: 0.56))
            ctx.addCurve(to: CGPoint(x: 0, y: -0.24), control1: CGPoint(x: -0.95, y: -0.05), control2: CGPoint(x: -0.42, y: -0.78))
            ctx.addCurve(to: CGPoint(x: 0, y: 0.56), control1: CGPoint(x: 0.42, y: -0.78), control2: CGPoint(x: 0.95, y: -0.05))
            ctx.closePath(); ctx.fillPath()
        }
    }
}

// MARK: Logos de l'utilisateur

public struct Logo: Identifiable, Equatable, Sendable {
    public let url: URL
    public let data: Data
    public var id: URL { url }
}

extension CaptureStore {
    private var logoFolder: URL { root.appendingPathComponent("Logos", isDirectory: true) }

    /// Du plus ancien au plus récent.
    public func logos() -> [Logo] {
        ((try? FileManager.default.contentsOfDirectory(at: logoFolder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "png" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { u in (try? Data(contentsOf: u)).map { Logo(url: u, data: $0) } }
    }
    public func addLogo(_ data: Data, date: Date = Date()) throws {
        guard !logos().contains(where: { $0.data == data }) else { return }
        try FileManager.default.createDirectory(at: logoFolder, withIntermediateDirectories: true)
        try data.write(to: logoFolder.appendingPathComponent("\(Int(date.timeIntervalSince1970 * 1000))-\(UUID().uuidString.prefix(4)).png"), options: .atomic)
    }
    /// À la corbeille : le logo reste récupérable.
    public func trash(_ logo: Logo) throws { try FileManager.default.trashItem(at: logo.url, resultingItemURL: nil) }
}
