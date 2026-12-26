import CoreGraphics
import Foundation
import Vision

extension RGBA {
    /// Code de la couleur, comme sur le web : #1F7AF2.
    public var hex: String {
        func part(_ v: CGFloat) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", part(r), part(g), part(b))
    }
}

/// Petit carré de pixels pris dans l'image telle qu'elle se voit, annotations comprises.
public struct Sample {
    public let image: CGImage
    /// Couleur au centre ; absente hors de la feuille.
    public let color: RGBA?

    /// `side` pixels de large, autour de `p` donné en points. Impair, pour avoir un pixel au centre.
    public static func around(_ p: CGPoint, side: Int, image: CGImage, scale: CGFloat, state: EditState) -> Sample? {
        guard side > 0, scale > 0, let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let half = CGFloat(side / 2)
        ctx.translateBy(x: 0, y: CGFloat(side)); ctx.scaleBy(x: 1, y: -1)
        ctx.translateBy(x: half - (p.x * scale).rounded(.down), y: half - (p.y * scale).rounded(.down))
        ctx.scaleBy(x: scale, y: scale)
        let size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        ctx.clip(to: state.outer(size))
        Renderer.drawSheet(image: image, size: size, state: state, in: ctx)
        guard let out = ctx.makeImage(), let data = ctx.data else { return nil }
        let px = data.advanced(by: (side / 2) * side * 4 + (side / 2) * 4).assumingMemoryBound(to: UInt8.self)
        guard px[3] > 0 else { return Sample(image: out, color: nil) }
        func part(_ i: Int) -> CGFloat { min(1, CGFloat(px[i]) / CGFloat(px[3])) }
        return Sample(image: out, color: RGBA(part(0), part(1), part(2)))
    }
}

/// QR code ou code-barres lu dans une image. Tout se fait sur le Mac.
public struct ReadCode: Equatable, Sendable, Identifiable {
    public let text: String
    public var id: String { text }

    public init(_ text: String) { self.text = text }

    /// Adresse web, si le code n'est rien d'autre. Les autres types de liens ne sont pas proposés à l'ouverture.
    public var link: URL? {
        guard !text.contains(where: \.isWhitespace), let u = URL(string: text), ["http", "https"].contains(u.scheme?.lowercased()), u.host()?.isEmpty == false else { return nil }
        return u
    }

    /// Codes de l'image, de haut en bas, chacun une seule fois.
    public static func find(in image: CGImage) throws -> [ReadCode] {
        let request = VNDetectBarcodesRequest()
        try VNImageRequestHandler(cgImage: image).perform([request])
        let found = (request.results ?? []).sorted { ($0.boundingBox.maxY, $1.boundingBox.minX) > ($1.boundingBox.maxY, $0.boundingBox.minX) }
        var out: [ReadCode] = []
        for t in found.compactMap(\.payloadStringValue) where !t.isEmpty && !out.contains(ReadCode(t)) { out.append(ReadCode(t)) }
        return out
    }
}
