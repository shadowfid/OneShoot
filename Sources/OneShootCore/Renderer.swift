import AppKit
import CoreImage
import ImageIO
import UniformTypeIdentifiers

/// Dessin partagé par l'éditeur et l'export : ce qu'on voit est ce qu'on exporte.
public enum Renderer {
    /// Dessine l'image et ses annotations dans un contexte dont l'origine est en haut à gauche, en points.
    public static func draw(image: CGImage, size: CGSize, annotations: [Annotation], paper: RGBA? = nil, sheet: CGRect? = nil, in ctx: CGContext) {
        drawImage(image, in: CGRect(origin: .zero, size: size), ctx: ctx)
        // Les captures posées, puis les floutages : ils masquent l'image et ces captures, pas les autres annotations.
        let placed = annotations.filter { $0.kind == .picture }, blurs = annotations.filter { $0.kind == .pixelate }
        for a in placed { draw(a, in: ctx) }
        if placed.isEmpty { drawBlurs(blurs, image: image, size: size, ctx: ctx) } else if !blurs.isEmpty {
            if let f = Flat.of(image, size: size, placed: placed, paper: paper ?? .white, sheet: sheet) {
                ctx.saveGState()
                ctx.translateBy(x: f.area.minX, y: f.area.minY)
                drawBlurs(blurs.map { $0.shifted(dx: -f.area.minX, dy: -f.area.minY) }, image: f.image, size: f.area.size, ctx: ctx)
                ctx.restoreGState()
            } else { // faute de mémoire, mieux vaut un cache noir que de montrer ce qui doit être flouté
                for a in blurs where a.blur != .shade { ctx.addPath(a.blurArea); ctx.setFillColor(CGColor(gray: 0, alpha: 1)); ctx.fillPath() }
            }
        }
        for a in annotations where a.kind != .pixelate && a.kind != .picture {
            if a.kind == .loupe { drawLoupe(a, image: image, size: size, annotations: annotations, paper: paper, sheet: sheet, in: ctx) }
            else if a.kind == .fill { drawFill(a, under: blurs, in: ctx) } else { draw(a, in: ctx) }
        }
    }

    /// Un remplissage suit le contour des lettres : il s'arrête aux zones floutées, sinon le texte caché s'y lirait encore.
    private static func drawFill(_ a: Annotation, under blurs: [Annotation], in ctx: CGContext) {
        let f = a.frame, holes = blurs.filter { $0.blur != .shade }.map(\.blurArea).filter { $0.boundingBoxOfPath.intersects(f) }
        guard !holes.isEmpty else { return draw(a, in: ctx) }
        ctx.saveGState()
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        draw(a, in: ctx)
        ctx.setBlendMode(.clear)
        for h in holes { ctx.addPath(h); ctx.fillPath() }
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    /// Fond de la feuille, seulement si elle dépasse de l'image : sans cela, une image transparente le reste.
    public static func drawPaper(_ color: RGBA?, sheet: CGRect, size: CGSize, in ctx: CGContext) {
        guard !CGRect(origin: .zero, size: size).insetBy(dx: -0.5, dy: -0.5).contains(sheet) else { return }
        ctx.setFillColor((color ?? .white).cgColor())
        ctx.fill(sheet.insetBy(dx: -1, dy: -1).intersection(ctx.boundingBoxOfClipPath))
    }

    /// Image finale, annotations aplaties et recadrage appliqué, à la résolution d'origine.
    public static func render(image: CGImage, scale: CGFloat, state: EditState) -> CGImage? {
        let full = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        var px = full
        let points = CGSize(width: full.width / scale, height: full.height / scale)
        if state.crop != nil || state.backdrop != nil {
            let c = state.outer(points)
            px = CGRect(x: c.minX * scale, y: c.minY * scale, width: c.width * scale, height: c.height * scale)
                .integral
        }
        guard px.width >= 1, px.height >= 1 else { return nil }
        let space = image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
            ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: Int(px.width), height: Int(px.height), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: px.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.translateBy(x: -px.minX, y: -px.minY)
        ctx.scaleBy(x: scale, y: scale)
        drawSheet(image: image, size: points, state: state, in: ctx)
        return ctx.makeImage()
    }

    /// Image d'un fichier, droite, avec son échelle : 2 pour une capture d'écran Retina. Une image immense est réduite.
    public static func open(_ data: Data) -> (image: CGImage, scale: CGFloat)? {
        guard let s = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(s) > 0 else { return nil }
        let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], dpi = p?[kCGImagePropertyDPIWidth] as? Double ?? 72
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 6000] as CFDictionary
        guard let i = CGImageSourceCreateThumbnailAtIndex(s, 0, options) else { return nil }
        return (i, abs(dpi - 144) < 1 ? 2 : abs(dpi - 216) < 1 ? 3 : 1)
    }

    public static func pngData(_ image: CGImage, scale: CGFloat) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        let props = [kCGImagePropertyDPIWidth: 72 * scale, kCGImagePropertyDPIHeight: 72 * scale] as CFDictionary
        CGImageDestinationAddImage(dest, image, props)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    // MARK: - Détail

    static func drawImage(_ image: CGImage, in rect: CGRect, ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }

    public static func draw(_ a: Annotation, in ctx: CGContext) {
        guard a.opacity < 1, a.kind != .pixelate else { return drawSolid(a, in: ctx) }
        // D'un seul bloc : sinon le fond se verrait à travers les lettres, ou le trait à travers la pointe.
        ctx.saveGState()
        ctx.setAlpha(max(0, a.opacity))
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        drawSolid(a, in: ctx)
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    private static func drawSolid(_ a: Annotation, in ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        switch a.kind {
        case .rectangle, .ellipse, .triangle:
            ctx.addPath(a.shapePath)
            if a.filled {
                ctx.setFillColor(a.color.cgColor())
                ctx.fillPath()
            } else {
                if a.tinted {
                    ctx.setFillColor(a.color.cgColor(alpha: 0.22))
                    ctx.fillPath()
                    ctx.addPath(a.shapePath)
                }
                ctx.setStrokeColor(a.color.cgColor())
                ctx.setLineWidth(a.lineWidth)
                ctx.setLineJoin(.round)
                if a.dashed { ctx.setLineDash(phase: 0, lengths: [a.lineWidth * 2.4 + 2, a.lineWidth * 1.4 + 2]) }
                ctx.strokePath()
            }

        case .number:
            let f = a.frame, s = a.attributedText.size()
            drawBadge(a, ctx)
            drawText(a, at: CGPoint(x: f.midX - s.width / 2, y: f.midY - s.height / 2), ctx)

        case .highlight:
            ctx.setFillColor(a.color.cgColor(alpha: 0.38))
            // Un seul tracé : deux lignes qui se touchent ne foncent pas à leur jointure.
            ctx.addRects(a.lines.isEmpty ? [a.frame] : a.lines)
            ctx.fillPath()

        case .arrow: drawArrow(a, ctx)

        case .stamp: a.drawStamp(ctx)
        case .picture: a.drawPicture(ctx)
        case .fill: a.drawFill(ctx)

        case .text, .callout:
            let f = a.frame
            if a.kind == .callout { drawCallout(a, ctx) } else if a.hasPaper { drawLabel(a, ctx) }
            drawText(a, at: CGPoint(x: f.minX + a.padding.width, y: f.minY + a.textTop), ctx)

        case .pen:
            ctx.setStrokeColor(a.color.cgColor())
            ctx.setLineWidth(a.lineWidth); ctx.setLineCap(.round); ctx.setLineJoin(.round)
            if a.dashed { ctx.setLineDash(phase: 0, lengths: [a.lineWidth * 1.6 + 2, a.lineWidth * 2 + 3]) }
            ctx.addPath(a.penPath); ctx.strokePath()

        case .pixelate, .loupe: // dessinés avec l'image, plus haut
            break
        }
    }

    private static func drawText(_ a: Annotation, at p: CGPoint, _ ctx: CGContext) {
        let room = CGSize(width: a.isShifted || a.kind.isWritten && a.textWidth != nil ? a.textSize.width : 100_000, height: 100_000)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        if a.kind == .text, a.look == .halo {
            // Un bord clair ou sombre, selon la couleur : le texte reste lisible sur toute image.
            let edge = NSMutableAttributedString(attributedString: a.attributedText)
            edge.addAttributes([.strokeWidth: 22, .strokeColor: a.color.readableInk.nsColor], range: NSRange(location: 0, length: edge.length))
            ctx.setLineJoin(.round)
            edge.draw(with: CGRect(origin: p, size: room), options: [.usesLineFragmentOrigin])
        }
        a.attributedText.draw(with: CGRect(origin: p, size: room), options: [.usesLineFragmentOrigin])
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Fond d'un texte, sans ses lettres : l'éditeur s'en sert pendant la saisie.
    public static func drawLabel(_ a: Annotation, _ ctx: CGContext) {
        let f = a.frame, corner = min(a.labelCorner, f.width / 2, f.height / 2)
        ctx.setFillColor(a.paper.cgColor())
        ctx.addPath(CGPath(roundedRect: f, cornerWidth: corner, cornerHeight: corner, transform: nil))
        ctx.fillPath()
        guard a.look == .box else { return }
        let w = max(1.5, a.fontSize * 0.1), r = f.insetBy(dx: w / 2, dy: w / 2), c = min(corner - w / 2, r.width / 2, r.height / 2)
        ctx.setStrokeColor(a.color.cgColor())
        ctx.setLineWidth(w)
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: max(0, c), cornerHeight: max(0, c), transform: nil))
        ctx.strokePath()
    }

    // MARK: Flèches

    /// Flèche courbée à la main : chaque modèle garde son allure le long du trajet.
    private static func drawBentArrow(_ a: Annotation, _ ctx: CGContext) {
        let path = a.spine, len = Polyline.length(path), w = a.lineWidth
        guard len > 0.5 else { return }
        ctx.setStrokeColor(a.color.cgColor()); ctx.setFillColor(a.color.cgColor())
        ctx.setLineWidth(w); ctx.setLineCap(.round); ctx.setLineJoin(.round)
        let head = min(a.arrow == .double ? len / 2 : len, 8 + w * 3)
        /// Pointe au bout du trajet, dans la direction qu'il a là.
        func tip(_ p: [CGPoint], _ long: CGFloat, _ half: CGFloat, open: Bool = false) {
            guard let t = p.last, let o = Polyline.trimmed(p, end: long).last else { return }
            let l = max(0.01, hypot(t.x - o.x, t.y - o.y)), u = CGPoint(x: (t.x - o.x) / l, y: (t.y - o.y) / l)
            func wing(_ s: CGFloat) -> CGPoint { CGPoint(x: t.x - u.x * long - u.y * s, y: t.y - u.y * long + u.x * s) }
            ctx.move(to: wing(half)); ctx.addLine(to: t); ctx.addLine(to: wing(-half))
            if open { ctx.strokePath() } else { ctx.closePath(); ctx.fillPath() }
        }
        func stroke(_ p: [CGPoint]) { if p.count > 1 { ctx.addLines(between: p); ctx.strokePath() } }
        switch a.arrow {
        case .line: stroke(path)
        case .open:
            stroke(path)
            tip(path, head * 0.8, head * 0.6, open: true)
        case .taper:
            let wide = min(len, 10 + w * 4), thick = w * 0.8 + 1, body = Polyline.trimmed(path, end: wide * 0.8), total = max(0.01, Polyline.length(body))
            var gone: CGFloat = 0, left: [CGPoint] = [], right: [CGPoint] = []
            for i in body.indices {
                let p = body[max(0, i - 1)], q = body[min(body.count - 1, i + 1)], l = max(0.01, hypot(q.x - p.x, q.y - p.y))
                if i > 0 { gone += hypot(body[i].x - p.x, body[i].y - p.y) }
                let half = 0.5 + (thick - 0.5) * gone / total, n = CGPoint(x: -(q.y - p.y) / l * half, y: (q.x - p.x) / l * half)
                left.append(CGPoint(x: body[i].x + n.x, y: body[i].y + n.y)); right.append(CGPoint(x: body[i].x - n.x, y: body[i].y - n.y))
            }
            ctx.addLines(between: left + right.reversed()); ctx.closePath(); ctx.fillPath()
            tip(path, wide, wide * 0.55)
        case .classic, .double, .dashed, .dot, .curve:
            // Le trait s'arrête dans la pointe, sinon il dépasse du sommet.
            var line = Polyline.trimmed(path, end: head * 0.8)
            if a.arrow == .double { line = Polyline.trimmed(line.reversed(), end: head * 0.8) }
            if a.arrow == .dashed { ctx.setLineDash(phase: 0, lengths: [w * 1.6 + 2, w * 2 + 3]) }
            stroke(line)
            ctx.setLineDash(phase: 0, lengths: [])
            tip(path, head, head * 0.55)
            if a.arrow == .double { tip(path.reversed(), head, head * 0.55) }
            if a.arrow == .dot { let r = w * 1.3 + 2; ctx.fillEllipse(in: CGRect(x: a.start.x - r, y: a.start.y - r, width: 2 * r, height: 2 * r)) }
        }
    }

    private static func drawArrow(_ a: Annotation, _ ctx: CGContext) {
        if !a.via.isEmpty { return drawBentArrow(a, ctx) }
        let len = hypot(a.end.x - a.start.x, a.end.y - a.start.y), w = a.lineWidth
        guard len > 0.5 else { return }
        ctx.setStrokeColor(a.color.cgColor())
        ctx.setFillColor(a.color.cgColor())
        ctx.setLineWidth(w)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        func unit(_ p: CGPoint, _ q: CGPoint) -> CGPoint { let l = max(0.01, hypot(q.x - p.x, q.y - p.y)); return CGPoint(x: (q.x - p.x) / l, y: (q.y - p.y) / l) }
        func back(_ tip: CGPoint, _ u: CGPoint, _ d: CGFloat, _ side: CGFloat = 0) -> CGPoint {
            CGPoint(x: tip.x - u.x * d - u.y * side, y: tip.y - u.y * d + u.x * side)
        }
        let head = min(a.arrow == .double ? len / 2 : len, 8 + w * 3), half = head * 0.55
        let u = unit(a.arrow == .curve ? a.bend : a.start, a.end)
        func point(_ tip: CGPoint, _ u: CGPoint) {
            ctx.move(to: tip); ctx.addLine(to: back(tip, u, head, half)); ctx.addLine(to: back(tip, u, head, -half))
            ctx.closePath(); ctx.fillPath()
        }
        // Le trait s'arrête dans la pointe, sinon il dépasse du sommet.
        let stop = back(a.end, u, head * 0.8)
        switch a.arrow {
        case .line:
            ctx.move(to: a.start); ctx.addLine(to: a.end); ctx.strokePath()
        case .open:
            ctx.move(to: a.start); ctx.addLine(to: a.end)
            ctx.move(to: back(a.end, u, head * 0.8, head * 0.6)); ctx.addLine(to: a.end); ctx.addLine(to: back(a.end, u, head * 0.8, -head * 0.6))
            ctx.strokePath()
        case .taper:
            let wide = min(len, 10 + w * 4), base = wide * 0.8, thick = w * 0.8 + 1
            ctx.move(to: back(a.start, u, 0, 0.5)); ctx.addLine(to: back(a.end, u, base, thick)); ctx.addLine(to: back(a.end, u, wide, wide * 0.55))
            ctx.addLine(to: a.end)
            ctx.addLine(to: back(a.end, u, wide, -wide * 0.55)); ctx.addLine(to: back(a.end, u, base, -thick)); ctx.addLine(to: back(a.start, u, 0, -0.5))
            ctx.closePath(); ctx.fillPath()
        case .curve:
            let c = a.bend, t = max(0, 1 - head * 0.8 / (2 * max(0.01, hypot(a.end.x - c.x, a.end.y - c.y))))
            ctx.move(to: a.start)
            ctx.addQuadCurve(to: a.bent(t), control: CGPoint(x: a.start.x + (c.x - a.start.x) * t, y: a.start.y + (c.y - a.start.y) * t))
            ctx.strokePath()
            point(a.end, u)
        case .classic, .double, .dashed, .dot:
            let from = a.arrow == .double ? back(a.start, CGPoint(x: -u.x, y: -u.y), head * 0.8) : a.start
            if a.arrow == .dashed { ctx.setLineDash(phase: 0, lengths: [w * 1.6 + 2, w * 2 + 3]) }
            ctx.move(to: from); ctx.addLine(to: stop); ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])
            point(a.end, u)
            if a.arrow == .double { point(a.start, CGPoint(x: -u.x, y: -u.y)) }
            if a.arrow == .dot { let r = w * 1.3 + 2; ctx.fillEllipse(in: CGRect(x: a.start.x - r, y: a.start.y - r, width: 2 * r, height: 2 * r)) }
        }
    }

    // MARK: Bulles

    /// Pastille sans son numéro : l'éditeur s'en sert pendant la saisie.
    public static func drawBadge(_ a: Annotation, _ ctx: CGContext) {
        let f = a.frame
        ctx.setFillColor(a.color.cgColor())
        ctx.addPath(CGPath(roundedRect: f, cornerWidth: f.height / 2, cornerHeight: f.height / 2, transform: nil))
        ctx.fillPath()
    }

    /// Le corps et la pointe, sans le texte : l'éditeur s'en sert pendant la saisie.
    public static func drawCallout(_ a: Annotation, _ ctx: CGContext) {
        let color = a.color.cgColor()
        ctx.saveGState()
        // L'ombre se règle en pixels du support : on la met à l'échelle du dessin.
        let m = ctx.ctm, zoom = sqrt(abs(m.a * m.d - m.b * m.c))
        ctx.setShadow(offset: CGSize(width: 0, height: -1.5 * zoom), blur: 5 * zoom, color: CGColor(gray: 0, alpha: 0.35))
        ctx.beginTransparencyLayer(auxiliaryInfo: nil) // une seule ombre pour tout le dessin
        ctx.setFillColor(color)
        ctx.setStrokeColor(color)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        switch a.callout {
        case .bubble:
            ctx.addPath(a.tailPath); ctx.fillPath()
            ctx.addPath(a.bodyPath); ctx.fillPath()
        case .outline:
            let shape = a.tailPath.isEmpty ? a.bodyPath : a.bodyPath.union(a.tailPath)
            ctx.addPath(shape); ctx.setFillColor(a.paper.cgColor()); ctx.fillPath()
            ctx.addPath(shape); ctx.setLineWidth(max(2, a.fontSize * 0.14)); ctx.strokePath()
        case .leader:
            if !a.frame.contains(a.end) {
                let r = max(4, a.fontSize * 0.3)
                ctx.setLineWidth(max(2, a.fontSize * 0.14))
                ctx.move(to: a.tailBase); ctx.addLine(to: a.end); ctx.strokePath()
                ctx.setFillColor(.white)
                ctx.fillEllipse(in: CGRect(x: a.end.x - r - 1.5, y: a.end.y - r - 1.5, width: 2 * r + 3, height: 2 * r + 3))
                ctx.setFillColor(color)
                ctx.fillEllipse(in: CGRect(x: a.end.x - r, y: a.end.y - r, width: 2 * r, height: 2 * r))
            }
            ctx.addPath(a.bodyPath); ctx.fillPath()
        case .thought:
            for r in a.cloudPuffs + a.thoughtDots { ctx.fillEllipse(in: r) }
            ctx.addPath(CGPath(rect: a.frame.insetBy(dx: a.fontSize * 0.55, dy: a.fontSize * 0.55), transform: nil)); ctx.fillPath()
        }
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    // MARK: Floutage

    /// Côté d'un pavé, en points. Jamais moins de 12 : un texte courant doit rester illisible.
    public static func blockSize(_ strength: CGFloat) -> CGFloat { 12 + max(0, min(1, strength)) * 28 }

    static func drawBlurs(_ list: [Annotation], image: CGImage, size: CGSize, ctx: CGContext) {
        // Les ombres en dernier, et à part : un projecteur ne doit jamais remettre au jour ce qui est caché.
        for part in [list.filter { $0.blur != .shade }, list.filter { $0.blur == .shade }] { drawLayer(part, image: image, size: size, ctx: ctx) }
    }

    private static func drawLayer(_ list: [Annotation], image: CGImage, size: CGSize, ctx: CGContext) {
        let full = CGRect(origin: .zero, size: size)
        // Plusieurs flous « autour » : chaque zone reste nette, et le dernier réglage s'applique au reste.
        let around = list.filter(\.outside)
        if let last = around.last {
            let holes = around.dropFirst().reduce(around[0].blurArea) { $0.union($1.blurArea) }
            cover(last, rect: full, clip: CGPath(rect: full, transform: nil).subtracting(holes), image: image, size: size, ctx: ctx)
        }
        for a in list where !a.outside {
            cover(a, rect: a.frame.intersection(full), clip: a.blurArea, image: image, size: size, ctx: ctx)
        }
    }

    private static func cover(_ a: Annotation, rect: CGRect, clip: CGPath, image: CGImage, size: CGSize, ctx: CGContext) {
        guard !rect.isNull, rect.width >= 1, rect.height >= 1, !clip.isEmpty else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.addPath(clip)
        ctx.clip()
        if a.blur == .solid || a.blur == .shade {
            ctx.setFillColor(a.blur == .solid ? a.color.cgColor() : CGColor(gray: 0, alpha: 0.35 + 0.5 * max(0, min(1, a.strength))))
            ctx.fill(rect)
            return
        }
        // Les deux modes repartent d'une image réduite : le détail est perdu, pas seulement voilé.
        let soft = a.blur == .soft, cell = blockSize(a.strength) / (soft ? 2 : 1)
        guard var small = reduced(image, rect: rect, size: size, cell: cell) else { return }
        if soft { small = blurred(small) ?? small }
        ctx.interpolationQuality = soft ? .high : .none
        drawImage(small, in: rect, ctx: ctx)
    }

    private static func reduced(_ image: CGImage, rect: CGRect, size: CGSize, cell: CGFloat) -> CGImage? {
        let sx = CGFloat(image.width) / size.width, sy = CGFloat(image.height) / size.height
        let px = CGRect(x: rect.minX * sx, y: rect.minY * sy, width: rect.width * sx, height: rect.height * sy).integral
        let w = max(1, Int((rect.width / cell).rounded())), h = max(1, Int((rect.height / cell).rounded()))
        guard let part = image.cropping(to: px),
              let small = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        small.interpolationQuality = .high
        small.draw(part, in: CGRect(x: 0, y: 0, width: w, height: h))
        return small.makeImage()
    }

    private static let filters = CIContext(options: [.cacheIntermediates: false])

    private static func blurred(_ image: CGImage) -> CGImage? {
        let input = CIImage(cgImage: image)
        let out = input.clampedToExtent().applyingGaussianBlur(sigma: 1.2)
        return filters.createCGImage(out, from: input.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    }
}
