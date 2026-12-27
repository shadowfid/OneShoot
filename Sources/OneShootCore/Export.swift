import AppKit
import ImageIO
import UniformTypeIdentifiers

public enum ExportFormat: String, Codable, CaseIterable, Sendable {
    case png, jpeg, pdf
    public var type: UTType { self == .png ? .png : self == .jpeg ? .jpeg : .pdf }
    public var label: String {
        switch self {
        case .png: return tr("PNG, qualité parfaite")
        case .jpeg: return tr("JPEG, plus léger")
        case .pdf: return "PDF"
        }
    }
}

extension Renderer {
    /// Fichier prêt à envoyer. `reduced` ramène une image Retina à sa taille à l'écran, donc environ quatre fois moins de pixels.
    public static func exportData(_ image: CGImage, scale: CGFloat, format: ExportFormat, reduced: Bool) -> Data? {
        let small = reduced && scale > 1
        let w = small ? max(1, Int((CGFloat(image.width) / scale).rounded())) : image.width
        let h = small ? max(1, Int((CGFloat(image.height) / scale).rounded())) : image.height
        let final = small ? 1 : scale
        guard small || format == .jpeg else { return format == .pdf ? pdfData([(image, scale)]) : pngData(image, scale: scale) }
        // Le JPEG n'a pas de transparence : les coins d'une fenêtre deviennent blancs, pas noirs.
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let all = CGRect(x: 0, y: 0, width: w, height: h)
        if format == .jpeg { ctx.setFillColor(.white); ctx.fill(all) }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: all)
        guard let out = ctx.makeImage() else { return nil }
        switch format {
        case .png: return pngData(out, scale: final)
        case .pdf: return pdfData([(out, final)])
        case .jpeg:
            let data = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(dest, out, [kCGImageDestinationLossyCompressionQuality: 0.85,
                                                   kCGImagePropertyDPIWidth: 72 * final, kCGImagePropertyDPIHeight: 72 * final] as CFDictionary)
            return CGImageDestinationFinalize(dest) ? data as Data : nil
        }
    }

    /// Une page par image, à sa taille.
    public static func pdfData(_ pages: [(CGImage, CGFloat)]) -> Data? {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data), let ctx = CGContext(consumer: consumer, mediaBox: nil, nil) else { return nil }
        for (image, scale) in pages {
            var box = CGRect(x: 0, y: 0, width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
            ctx.beginPage(mediaBox: &box)
            ctx.draw(image, in: box)
            ctx.endPage()
        }
        ctx.closePDF()
        return data as Data
    }
}
