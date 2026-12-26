import AppKit

public struct RGBA: Codable, Hashable, Sendable {
    public var r, g, b: CGFloat
    public init(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) { self.r = r; self.g = g; self.b = b }

    public func cgColor(alpha: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: alpha) }
    public var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }

    /// Noir ou blanc, selon ce qui reste lisible posé sur cette couleur.
    public var readableInk: RGBA {
        0.299 * r + 0.587 * g + 0.114 * b > 0.6 ? RGBA(0.07, 0.07, 0.07) : RGBA(1, 1, 1)
    }

    public static let red = RGBA(0.90, 0.20, 0.17)
    public static let orange = RGBA(0.96, 0.57, 0.12)
    public static let yellow = RGBA(1.00, 0.84, 0.04)
    public static let green = RGBA(0.18, 0.71, 0.34)
    public static let blue = RGBA(0.12, 0.48, 0.95)
    public static let black = RGBA(0.07, 0.07, 0.07)
    public static let white = RGBA(1, 1, 1)
}

public enum AnnotationKind: String, Codable, Sendable {
    case rectangle, ellipse, triangle, arrow, text, callout, number, highlight, pixelate

    /// Formes fermées, dessinées en contour ou pleines.
    public static let shapes: [AnnotationKind] = [.rectangle, .ellipse, .triangle]
    public var isShape: Bool { Self.shapes.contains(self) }
    /// Le texte se saisit au clavier.
    public var isWritten: Bool { self == .text || self == .callout }
}

/// Une annotation posée sur une capture. Les coordonnées sont en points,
/// origine en haut à gauche de l'image d'origine (jamais de la version recadrée).
public struct Annotation: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var kind: AnnotationKind
    public var start: CGPoint
    public var end: CGPoint
    public var color: RGBA
    public var lineWidth: CGFloat
    public var text: String
    public var fontSize: CGFloat
    /// Forme pleine ; sinon seul le contour est dessiné et le milieu reste transparent.
    public var filled: Bool

    public init(kind: AnnotationKind, start: CGPoint, end: CGPoint, color: RGBA = .red,
                lineWidth: CGFloat = 4, text: String = "", fontSize: CGFloat = 20, filled: Bool = false) {
        self.kind = kind; self.start = start; self.end = end; self.color = color
        self.lineWidth = lineWidth; self.text = text; self.fontSize = fontSize; self.filled = filled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decode(AnnotationKind.self, forKey: .kind)
        start = try c.decode(CGPoint.self, forKey: .start)
        end = try c.decode(CGPoint.self, forKey: .end)
        color = try c.decode(RGBA.self, forKey: .color)
        lineWidth = try c.decode(CGFloat.self, forKey: .lineWidth)
        text = try c.decode(String.self, forKey: .text)
        fontSize = try c.decode(CGFloat.self, forKey: .fontSize)
        // Absent des captures faites avec la version 0.1.
        filled = try c.decodeIfPresent(Bool.self, forKey: .filled) ?? false
    }

    public var padding: CGSize { kind == .callout ? CGSize(width: 12, height: 7) : CGSize(width: 8, height: 4) }
    public var font: NSFont { .systemFont(ofSize: fontSize, weight: .semibold) }
    public var attributedText: NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color.readableInk.nsColor])
    }

    /// Rectangle englobant de l'annotation.
    public var frame: CGRect {
        if kind.isWritten {
            let s = attributedText.size()
            let w = ceil(s.width) + padding.width * 2, h = ceil(s.height) + padding.height * 2
            // Une bulle est centrée sur `start` ; `end` est le bout de sa pointe, hors du cadre.
            return kind == .text ? CGRect(x: start.x, y: start.y, width: w, height: h)
                : CGRect(x: start.x - w / 2, y: start.y - h / 2, width: w, height: h)
        }
        if kind == .number { // pastille centrée sur le point cliqué, élargie à partir de deux chiffres
            let h = ceil(fontSize * 1.8), w = max(h, ceil(attributedText.size().width + fontSize * 0.9))
            return CGRect(x: start.x - w / 2, y: start.y - h / 2, width: w, height: h)
        }
        return CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                      width: abs(end.x - start.x), height: abs(end.y - start.y))
    }

    public func moved(dx: CGFloat, dy: CGFloat) -> Annotation {
        var a = self
        a.start.x += dx; a.start.y += dy
        if kind == .callout { return a } // la pointe reste sur ce qu'elle montre
        a.end.x += dx; a.end.y += dy
        return a
    }

    /// Tracé d'une forme, rentré d'une demi-épaisseur pour que le contour reste dans le cadre.
    var shapePath: CGPath {
        let inset = filled ? 0 : lineWidth / 2
        let r = frame.insetBy(dx: min(inset, frame.width / 2), dy: min(inset, frame.height / 2))
        switch kind {
        case .ellipse: return CGPath(ellipseIn: r, transform: nil)
        case .triangle:
            let p = CGMutablePath()
            p.move(to: CGPoint(x: r.midX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            p.closeSubpath()
            return p
        default:
            let c = min(3, r.width / 2, r.height / 2)
            return CGPath(roundedRect: r, cornerWidth: c, cornerHeight: c, transform: nil)
        }
    }

    /// Pointe d'une bulle, du corps jusqu'à `end`. Vide si le bout est sous la bulle.
    var tailPath: CGPath {
        let p = CGMutablePath(), f = frame
        guard !f.contains(end) else { return p }
        let inset = min(f.width, f.height, fontSize * 2) / 2
        let base = CGPoint(x: max(f.minX + inset, min(f.maxX - inset, end.x)), y: max(f.minY + inset, min(f.maxY - inset, end.y)))
        let len = hypot(end.x - base.x, end.y - base.y), half = min(inset, fontSize * 0.6)
        let nx = -(end.y - base.y) / len * half, ny = (end.x - base.x) / len * half
        p.move(to: end)
        p.addLine(to: CGPoint(x: base.x + nx, y: base.y + ny))
        p.addLine(to: CGPoint(x: base.x - nx, y: base.y - ny))
        p.closeSubpath()
        return p
    }

    /// Bulle écartée de sa pointe, pour ne pas cacher ce qu'elle montre, et gardée dans `bounds` si elle y tient.
    public func settled(in bounds: CGRect) -> Annotation {
        guard kind == .callout else { return self }
        var a = self
        let w = frame.width, h = frame.height, gap = fontSize
        func fit(_ v: CGFloat, _ half: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat {
            hi - lo < 2 * half ? (lo + hi) / 2 : max(lo + half, min(hi - half, v))
        }
        func keepInside() {
            a.start = CGPoint(x: fit(a.start.x, w / 2, bounds.minX, bounds.maxX), y: fit(a.start.y, h / 2, bounds.minY, bounds.maxY))
        }
        var dx = start.x - end.x, dy = start.y - end.y
        let len = hypot(dx, dy)
        if len < 1 { dx = 0; dy = -1 } else { dx /= len; dy /= len }
        let need = min(dx == 0 ? .infinity : (w / 2 + gap) / abs(dx), dy == 0 ? .infinity : (h / 2 + gap) / abs(dy))
        if len < need { a.start = CGPoint(x: end.x + dx * need, y: end.y + dy * need) }
        keepInside()
        if a.frame.contains(end) { // coincée contre un bord : au-dessus ou au-dessous, du côté libre
            let above = end.y - bounds.minY >= bounds.maxY - end.y
            a.start.y = end.y + (above ? -1 : 1) * (h / 2 + gap)
            keepInside()
        }
        return a
    }

    /// Numéro à donner à la prochaine pastille.
    public static func nextNumber(in list: [Annotation]) -> Int {
        (list.filter { $0.kind == .number }.compactMap { Int($0.text) }.max() ?? 0) + 1
    }

    public func contains(_ p: CGPoint, tolerance: CGFloat) -> Bool {
        switch kind {
        case .arrow:
            return Self.distance(from: p, toSegment: start, end) <= lineWidth + tolerance
        case .rectangle, .ellipse, .triangle:
            // Une forme vide se saisit par son trait : ce qu'elle entoure reste cliquable.
            let path = shapePath
            let edge = path.copy(strokingWithWidth: (filled ? 0 : lineWidth) + 2 * tolerance + 0.01, lineCap: .round, lineJoin: .round, miterLimit: 1)
            return edge.contains(p) || (filled && path.contains(p))
        case .callout:
            return frame.insetBy(dx: -tolerance, dy: -tolerance).contains(p) || tailPath.contains(p)
        case .text, .number, .highlight, .pixelate:
            return frame.insetBy(dx: -tolerance, dy: -tolerance).contains(p)
        }
    }

    static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let len2 = dx * dx + dy * dy
        let t = len2 == 0 ? 0 : max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }
}

/// Tout ce que l'éditeur change. L'image d'origine n'est jamais modifiée.
public struct EditState: Codable, Equatable, Sendable {
    public var annotations: [Annotation] = []
    public var crop: CGRect?
    public init(annotations: [Annotation] = [], crop: CGRect? = nil) {
        self.annotations = annotations; self.crop = crop
    }
}
