import CoreGraphics

/// Deux captures réunies en une seule image, l'une à côté de l'autre.
public enum Montage {
    /// Les deux images prennent la hauteur de la plus petite : aucune n'est agrandie. Les titres restent modifiables.
    public static func sideBySide(_ left: (CGImage, CGFloat), _ right: (CGImage, CGFloat), titles: (String, String))
        -> (image: CGImage, scale: CGFloat, annotations: [Annotation])? {
        let scale = max(left.1, right.1), gap: CGFloat = 24, top: CGFloat = 60
        let h = min(CGFloat(left.0.height) / left.1, CGFloat(right.0.height) / right.1)
        func width(_ i: CGImage) -> CGFloat { h * CGFloat(i.width) / CGFloat(i.height) }
        let a = CGRect(x: gap, y: top, width: width(left.0), height: h)
        let b = CGRect(x: a.maxX + gap, y: top, width: width(right.0), height: h)
        let size = CGSize(width: b.maxX + gap, height: h + top + gap)
        guard let ctx = CGContext(data: nil, width: Int((size.width * scale).rounded(.up)), height: Int((size.height * scale).rounded(.up)), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(.white)
        ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
        ctx.translateBy(x: 0, y: CGFloat(ctx.height))
        ctx.scaleBy(x: scale, y: -scale)
        ctx.interpolationQuality = .high
        for (i, r) in [(left.0, a), (right.0, b)] {
            Renderer.drawImage(i, in: r, ctx: ctx)
            ctx.setStrokeColor(CGColor(gray: 0.78, alpha: 1))
            ctx.setLineWidth(1)
            ctx.stroke(r)
        }
        guard let image = ctx.makeImage() else { return nil }
        let labels = [(titles.0, a, RGBA.black), (titles.1, b, RGBA.green)].map { t, r, c in
            Annotation(kind: .text, start: CGPoint(x: r.minX, y: 16), end: .zero, color: c, text: t, fontSize: 20)
        }
        return (image, scale, labels)
    }
}
