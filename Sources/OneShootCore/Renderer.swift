import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Dessin partagé par l'éditeur et l'export : ce qu'on voit est ce qu'on exporte.
public enum Renderer {
    /// Dessine l'image et ses annotations dans un contexte dont l'origine est en haut à gauche, en points.
    public static func draw(image: CGImage, size: CGSize, annotations: [Annotation], in ctx: CGContext) {
        drawImage(image, in: CGRect(origin: .zero, size: size), ctx: ctx)
        // Les floutages d'abord : ils masquent l'image, pas les autres annotations.
        for a in annotations where a.kind == .pixelate { drawPixelate(a, image: image, size: size, ctx: ctx) }
        for a in annotations where a.kind != .pixelate { draw(a, in: ctx) }
    }

    /// Image finale, annotations aplaties et recadrage appliqué, à la résolution d'origine.
    public static func render(image: CGImage, scale: CGFloat, state: EditState) -> CGImage? {
        let full = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        var px = full
        if let c = state.crop {
            px = CGRect(x: c.minX * scale, y: c.minY * scale, width: c.width * scale, height: c.height * scale)
                .integral.intersection(full)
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
        draw(image: image, size: CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale),
             annotations: state.annotations, in: ctx)
        return ctx.makeImage()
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

    static func draw(_ a: Annotation, in ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        switch a.kind {
        case .rectangle, .ellipse, .triangle:
            ctx.addPath(a.shapePath)
            if a.filled {
                ctx.setFillColor(a.color.cgColor())
                ctx.fillPath()
            } else {
                ctx.setStrokeColor(a.color.cgColor())
                ctx.setLineWidth(a.lineWidth)
                ctx.setLineJoin(.round)
                ctx.strokePath()
            }

        case .number:
            let f = a.frame, s = a.attributedText.size()
            ctx.setFillColor(a.color.cgColor())
            ctx.addPath(CGPath(roundedRect: f, cornerWidth: f.height / 2, cornerHeight: f.height / 2, transform: nil))
            ctx.fillPath()
            drawText(a, at: CGPoint(x: f.midX - s.width / 2, y: f.midY - s.height / 2), ctx)

        case .highlight:
            ctx.setFillColor(a.color.cgColor(alpha: 0.38))
            ctx.fill(a.frame)

        case .arrow:
            let dx = a.end.x - a.start.x, dy = a.end.y - a.start.y
            let len = hypot(dx, dy)
            guard len > 0.5 else { return }
            let ux = dx / len, uy = dy / len
            let head = min(len, 8 + a.lineWidth * 3), half = head * 0.55
            let base = CGPoint(x: a.end.x - ux * head, y: a.end.y - uy * head)
            // Le trait s'arrête dans la pointe, sinon il dépasse du sommet.
            let stop = CGPoint(x: base.x + ux * head * 0.2, y: base.y + uy * head * 0.2)
            ctx.setStrokeColor(a.color.cgColor())
            ctx.setFillColor(a.color.cgColor())
            ctx.setLineWidth(a.lineWidth)
            ctx.setLineCap(.round)
            ctx.move(to: a.start); ctx.addLine(to: stop); ctx.strokePath()
            ctx.move(to: a.end)
            ctx.addLine(to: CGPoint(x: base.x - uy * half, y: base.y + ux * half))
            ctx.addLine(to: CGPoint(x: base.x + uy * half, y: base.y - ux * half))
            ctx.closePath(); ctx.fillPath()

        case .text, .callout:
            let f = a.frame, radius = min(a.kind == .callout ? 10 : 5, f.width / 2, f.height / 2)
            ctx.setFillColor(a.color.cgColor())
            if a.kind == .callout { ctx.addPath(a.tailPath); ctx.fillPath() }
            ctx.addPath(CGPath(roundedRect: f, cornerWidth: radius, cornerHeight: radius, transform: nil))
            ctx.fillPath()
            drawText(a, at: CGPoint(x: f.minX + a.padding.width, y: f.minY + a.padding.height), ctx)

        case .pixelate:
            break
        }
    }

    private static func drawText(_ a: Annotation, at p: CGPoint, _ ctx: CGContext) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        a.attributedText.draw(at: p)
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Côté d'un pavé : assez gros pour rendre un texte illisible, même un titre.
    static func blockSize(for rect: CGRect) -> CGFloat { max(12, min(28, min(rect.width, rect.height) / 3)) }

    static func drawPixelate(_ a: Annotation, image: CGImage, size: CGSize, ctx: CGContext) {
        let rect = a.frame.intersection(CGRect(origin: .zero, size: size))
        guard !rect.isNull, rect.width >= 1, rect.height >= 1 else { return }
        let sx = CGFloat(image.width) / size.width, sy = CGFloat(image.height) / size.height
        let px = CGRect(x: rect.minX * sx, y: rect.minY * sy, width: rect.width * sx, height: rect.height * sy).integral
        let block = blockSize(for: rect)
        let w = max(1, Int((rect.width / block).rounded())), h = max(1, Int((rect.height / block).rounded()))
        guard let part = image.cropping(to: px),
              let small = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        small.interpolationQuality = .high
        small.draw(part, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let mosaic = small.makeImage() else { return }
        ctx.saveGState()
        ctx.interpolationQuality = .none
        ctx.setShouldAntialias(false)
        drawImage(mosaic, in: rect, ctx: ctx)
        ctx.restoreGState()
    }
}
