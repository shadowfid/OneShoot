import CoreGraphics

extension Annotation {
    /// Trait de crayon, adouci : il passe par le milieu de chaque petit segment relevé à la souris.
    var penPath: CGPath {
        let p = CGMutablePath()
        guard let first = points.first, let last = points.last, points.count > 1 else { return p }
        p.move(to: first)
        for (a, b) in zip(points.dropFirst(), points.dropFirst(2)) { p.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a) }
        p.addLine(to: last)
        return p
    }

    // MARK: Loupe : `start` est son centre, `end` celui du détail agrandi.

    static let smallestLoupe: CGFloat = 40

    private func round(_ c: CGPoint, _ side: CGFloat) -> CGPath {
        let r = CGRect(x: c.x - side / 2, y: c.y - side / 2, width: side, height: side), k = rounded ? side * 0.12 : side / 2
        return CGPath(roundedRect: r, cornerWidth: k, cornerHeight: k, transform: nil)
    }
    var loupePath: CGPath { round(start, loupeSide) }
    /// Contour du détail, sur l'image.
    var spotPath: CGPath { round(end, spotSide) }
    var spotSide: CGFloat { loupeSide / max(1, zoom) }

    /// Trait entre les deux contours ; absent s'ils se touchent.
    var loupeLink: (CGPoint, CGPoint)? {
        let dx = start.x - end.x, dy = start.y - end.y, d = rounded ? max(abs(dx), abs(dy)) : hypot(dx, dy)
        guard d > (loupeSide + spotSide) / 2 else { return nil }
        func at(_ c: CGPoint, _ half: CGFloat) -> CGPoint { CGPoint(x: c.x + dx * half / d, y: c.y + dy * half / d) }
        return (at(end, spotSide / 2), at(start, -loupeSide / 2))
    }

    /// Loupe agrandie par un coin ; le coin opposé reste en place.
    public func resizedLoupe(_ grip: Grip, to p: CGPoint) -> Annotation {
        var a = self
        let o = Grip(-grip.dx, -grip.dy).point(in: frame), sx = CGFloat(grip.dx), sy = CGFloat(grip.dy)
        a.loupeSide = max(Self.smallestLoupe, (p.x - o.x) * sx, (p.y - o.y) * sy)
        a.start = CGPoint(x: o.x + sx * a.loupeSide / 2, y: o.y + sy * a.loupeSide / 2)
        return a
    }

    /// Loupe posée à côté du détail, du côté où la feuille a de la place.
    public func beside(in sheet: CGRect) -> Annotation {
        var a = self
        let d = loupeSide * 0.8, half = loupeSide / 2
        a.start = CGPoint(x: end.x + d + half <= sheet.maxX ? end.x + d : end.x - d, y: end.y - d - half >= sheet.minY ? end.y - d : end.y + d)
        return a
    }
}

extension Renderer {
    /// La loupe montre l'image comme on la voit : ce qui est flouté, couvert ou hors de la feuille ne réapparaît pas dedans.
    static func drawLoupe(_ a: Annotation, image: CGImage, size: CGSize, annotations: [Annotation], paper: RGBA?, sheet: CGRect?, in ctx: CGContext) {
        guard a.loupeSide > 0 else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setAlpha(max(0, min(1, a.opacity)))
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { ctx.endTransparencyLayer() }
        let w = a.lineWidth
        // Un bord blanc sous la couleur : le contour se voit sur toute image.
        func stroke(_ path: CGPath) {
            for (c, width) in [(CGColor(gray: 1, alpha: 0.9), w + 2), (a.color.cgColor(), w)] {
                ctx.addPath(path); ctx.setStrokeColor(c); ctx.setLineWidth(width); ctx.setLineCap(.round); ctx.strokePath()
            }
        }
        if let (p, q) = a.loupeLink {
            let line = CGMutablePath()
            line.move(to: p); line.addLine(to: q)
            stroke(line)
        }
        stroke(a.spotPath)

        let m = ctx.ctm, k = sqrt(abs(m.a * m.d - m.b * m.c)), full = CGRect(origin: .zero, size: size)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -2 * k), blur: 8 * k, color: CGColor(gray: 0, alpha: 0.4))
        ctx.setFillColor((paper ?? .white).cgColor())
        ctx.addPath(a.loupePath); ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(a.loupePath); ctx.clip()
        ctx.translateBy(x: a.start.x, y: a.start.y)
        ctx.scaleBy(x: max(1, a.zoom), y: max(1, a.zoom))
        ctx.translateBy(x: -a.end.x, y: -a.end.y)
        ctx.clip(to: sheet ?? full)
        ctx.interpolationQuality = .high
        draw(image: image, size: size, annotations: annotations.filter { $0.kind != .loupe }, paper: paper, sheet: sheet, in: ctx)
        ctx.restoreGState()
        stroke(a.loupePath)
    }
}
