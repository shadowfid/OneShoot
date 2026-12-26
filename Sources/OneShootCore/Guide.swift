import AppKit
import ImageIO

/// Guide pas à pas en PDF, au format A4 : un numéro, une explication et une image par étape.
public enum Guide {
    public struct Step {
        public var text: String
        let image: CGImage
        let size: CGSize

        /// L'image est gardée en JPEG : un guide de dix captures Retina reste assez léger pour un e-mail.
        public init?(image: CGImage, scale: CGFloat, text: String) {
            guard let jpeg = Renderer.exportData(image, scale: scale, format: .jpeg, reduced: false), let source = CGDataProvider(data: jpeg as CFData),
                  let small = CGImage(jpegDataProviderSource: source, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
            self.image = small
            self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        }
    }

    static let page = CGSize(width: 595, height: 842)
    private static let margin: CGFloat = 48, bottom: CGFloat = 842 - 60, badge: CGFloat = 24
    private static let navy = NSColor(srgbRed: 0.055, green: 0.133, blue: 0.188, alpha: 1)
    private static let slate = NSColor(srgbRed: 0.231, green: 0.31, blue: 0.361, alpha: 1)
    private static let red = NSColor(srgbRed: 0.776, green: 0.157, blue: 0.204, alpha: 1)

    private struct Placed { let step: Int, text: CGRect, image: CGRect }

    private static func styled(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight, _ color: NSColor) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
    }
    private static func height(_ s: NSAttributedString, _ width: CGFloat) -> CGFloat {
        ceil(s.boundingRect(with: CGSize(width: width, height: 10_000), options: [.usesLineFragmentOrigin]).height)
    }

    /// Place chaque étape à la suite, sur une nouvelle page quand il n'y a plus la place.
    private static func layout(_ steps: [Step], from top: CGFloat) -> [[Placed]] {
        let width = page.width - 2 * margin, textWidth = width - badge - 10, fullHeight = bottom - margin
        var pages: [[Placed]] = [[]], y = top
        for (i, s) in steps.enumerated() {
            // Un texte plus long qu'une page est coupé ; il reste toujours de la place pour l'image.
            let text = s.text.isEmpty ? badge : min(fullHeight - 160, max(badge, height(styled(s.text, 12, .regular, navy), textWidth) + 5))
            // 280 points : deux étapes par page quand leur texte est court.
            let k = min(1, width / s.size.width, min(280, fullHeight - text - 10) / s.size.height)
            let image = CGSize(width: s.size.width * k, height: s.size.height * k)
            if y + text + 10 + image.height > bottom { pages.append([]); y = margin }
            pages[pages.count - 1].append(Placed(step: i, text: CGRect(x: margin + badge + 10, y: y, width: textWidth, height: text),
                                                 image: CGRect(origin: CGPoint(x: margin, y: y + text + 10), size: image)))
            y += text + 10 + image.height + 28
        }
        return pages.filter { !$0.isEmpty }
    }

    public static func pdf(title: String, steps: [Step], logo: CGImage? = nil, date: Date = Date()) -> Data? {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: page)
        guard !steps.isEmpty, let consumer = CGDataConsumer(data: data),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, [kCGPDFContextTitle: title] as CFDictionary) else { return nil }
        let width = page.width - 2 * margin
        let logoSize = logo.map { CGSize(width: 30 * CGFloat($0.width) / CGFloat($0.height), height: 30) } ?? .zero
        let titleWidth = width - (logo == nil ? 0 : logoSize.width + 20)
        let heading = styled(title, 24, .bold, navy), headingHeight = min(120, height(heading, titleWidth)), top = margin
        let day = DateFormatter()
        day.locale = Locale(identifier: "fr_FR"); day.dateStyle = .long
        let pages = layout(steps, from: top + headingHeight + 6 + 16 + 24)
        func write(_ s: NSAttributedString, _ r: CGRect) { s.draw(with: r, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]) }

        for (n, placed) in pages.enumerated() {
            ctx.beginPDFPage(nil)
            ctx.translateBy(x: 0, y: page.height)
            ctx.scaleBy(x: 1, y: -1)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            if n == 0 {
                if let logo { Renderer.drawImage(logo, in: CGRect(origin: CGPoint(x: page.width - margin - logoSize.width, y: top), size: logoSize), ctx: ctx) }
                write(heading, CGRect(x: margin, y: top, width: titleWidth, height: headingHeight))
                write(styled(day.string(from: date), 11, .regular, slate), CGRect(x: margin, y: top + headingHeight + 6, width: width, height: 16))
            }
            for p in placed {
                let circle = CGRect(x: margin, y: p.text.minY, width: badge, height: badge)
                ctx.setFillColor(red.cgColor)
                ctx.fillEllipse(in: circle)
                let number = styled(String(p.step + 1), 13, .bold, .white), size = number.size()
                number.draw(at: CGPoint(x: circle.midX - size.width / 2, y: circle.midY - size.height / 2))
                write(styled(steps[p.step].text, 12, .regular, navy), CGRect(x: p.text.minX, y: p.text.minY + 4, width: p.text.width, height: p.text.height - 4))
                Renderer.drawImage(steps[p.step].image, in: p.image, ctx: ctx)
                ctx.setStrokeColor(CGColor(srgbRed: 0.83, green: 0.855, blue: 0.875, alpha: 1))
                ctx.setLineWidth(0.5)
                ctx.stroke(p.image)
            }
            write(styled("Page \(n + 1) sur \(pages.count)", 10, .regular, slate), CGRect(x: margin, y: page.height - 40, width: width, height: 14))
            NSGraphicsContext.restoreGraphicsState()
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return data as Data
    }
}
