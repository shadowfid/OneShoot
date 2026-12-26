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
    case rectangle, ellipse, triangle, arrow, text, callout, number, highlight, pixelate, stamp, pen, loupe, picture, fill

    /// Formes fermées, dessinées en contour ou pleines.
    public static let shapes: [AnnotationKind] = [.rectangle, .ellipse, .triangle]
    public var isShape: Bool { Self.shapes.contains(self) }
    /// Le texte se saisit au clavier.
    public var isWritten: Bool { self == .text || self == .callout }
}

/// Allure d'une bulle.
public enum CalloutStyle: String, Codable, CaseIterable, Sendable { case bubble, outline, leader, thought }

/// Allure d'une flèche.
public enum ArrowStyle: String, Codable, CaseIterable, Sendable { case classic, open, double, taper, curve, dashed, dot, line }

/// Allure d'un texte : étiquette de couleur, cadre blanc, lettres bordées ou lettres seules.
public enum TextLook: String, Codable, CaseIterable, Sendable { case label, box, halo, plain }

public enum FontStyle: String, Codable, CaseIterable, Sendable {
    case system, rounded, serif, mono, hand

    public func font(_ size: CGFloat, bold: Bool = true) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
        func design(_ d: NSFontDescriptor.SystemDesign) -> NSFont { base.fontDescriptor.withDesign(d).flatMap { NSFont(descriptor: $0, size: size) } ?? base }
        switch self {
        case .system: return base
        case .rounded: return design(.rounded)
        case .serif: return design(.serif)
        case .mono: return design(.monospaced)
        case .hand: return NSFont(name: bold ? "Noteworthy-Bold" : "Noteworthy-Light", size: size) ?? base
        }
    }
}

public enum TextAlign: String, Codable, CaseIterable, Sendable { case left, center, right }

/// Façon de cacher une zone.
public enum BlurMode: String, Codable, CaseIterable, Sendable {
    case mosaic, soft, solid
    /// Assombrit sans cacher : sert à attirer l'œil sur une zone.
    case shade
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
    /// Contour en pointillé, fond légèrement coloré, coins arrondis.
    public var dashed = false, tinted = false, rounded = false
    public var arrow = ArrowStyle.classic
    public var look = TextLook.label
    public var fontStyle = FontStyle.system
    /// Police du Mac choisie par son nom ; sinon `fontStyle`.
    public var family: String?
    public var bold = true, italic = false, underline = false, strike = false
    /// Absent : à gauche pour un texte, au centre pour une bulle.
    public var align: TextAlign?
    public var callout = CalloutStyle.bubble
    /// Largeur d'un texte ou d'une bulle et hauteur minimale, si elles ont été réglées à la main.
    public var textWidth, textHeight: CGFloat?
    public var blur = BlurMode.mosaic
    /// Floutage : zone ovale, tout sauf la zone, et force de 0 à 1.
    public var oval = false, outside = false
    public var strength: CGFloat = 0.4
    /// Trajet du crayon, ou du pinceau pour un floutage à main levée ; `lineWidth` est alors la taille du pinceau.
    public var points: [CGPoint] = []
    /// De 0 à 1, pour tout sauf un floutage, qui doit toujours cacher.
    public var opacity: CGFloat = 1
    /// Contenu d'un tampon ; `tilted` ne sert qu'aux mots.
    public var stamp: Stamp?
    public var tilted = true
    /// Fond d'un symbole.
    public var badge = Badge.disc
    /// Points de courbure d'une flèche, réglés à la main.
    public var via: [CGPoint] = []
    /// Lignes de texte couvertes par un surligneur qui suit le texte ; vide pour un simple rectangle.
    public var lines: [CGRect] = []
    /// Loupe : côté ou diamètre, et grossissement.
    public var loupeSide: CGFloat = 0, zoom: CGFloat = 2
    /// Fichier d'une capture posée.
    public var file: UUID?
    /// Remplissage : forme couverte, en PNG gris, et point cliqué. `strength` est alors la tolérance ; `outside` prend toute l'image.
    public var mask: Data?
    public var seed: CGPoint?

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
        dashed = try c.decodeIfPresent(Bool.self, forKey: .dashed) ?? false
        tinted = try c.decodeIfPresent(Bool.self, forKey: .tinted) ?? false
        rounded = try c.decodeIfPresent(Bool.self, forKey: .rounded) ?? false
        arrow = try c.decodeIfPresent(ArrowStyle.self, forKey: .arrow) ?? .classic
        look = try c.decodeIfPresent(TextLook.self, forKey: .look) ?? .label
        fontStyle = try c.decodeIfPresent(FontStyle.self, forKey: .fontStyle) ?? .system
        family = try c.decodeIfPresent(String.self, forKey: .family)
        bold = try c.decodeIfPresent(Bool.self, forKey: .bold) ?? true
        italic = try c.decodeIfPresent(Bool.self, forKey: .italic) ?? false
        underline = try c.decodeIfPresent(Bool.self, forKey: .underline) ?? false
        strike = try c.decodeIfPresent(Bool.self, forKey: .strike) ?? false
        align = try c.decodeIfPresent(TextAlign.self, forKey: .align)
        callout = try c.decodeIfPresent(CalloutStyle.self, forKey: .callout) ?? .bubble
        textWidth = try c.decodeIfPresent(CGFloat.self, forKey: .textWidth)
        textHeight = try c.decodeIfPresent(CGFloat.self, forKey: .textHeight)
        blur = try c.decodeIfPresent(BlurMode.self, forKey: .blur) ?? .mosaic
        oval = try c.decodeIfPresent(Bool.self, forKey: .oval) ?? false
        outside = try c.decodeIfPresent(Bool.self, forKey: .outside) ?? false
        strength = try c.decodeIfPresent(CGFloat.self, forKey: .strength) ?? 0.4
        points = try c.decodeIfPresent([CGPoint].self, forKey: .points) ?? []
        stamp = try c.decodeIfPresent(Stamp.self, forKey: .stamp)
        opacity = try c.decodeIfPresent(CGFloat.self, forKey: .opacity) ?? 1
        tilted = try c.decodeIfPresent(Bool.self, forKey: .tilted) ?? true
        via = try c.decodeIfPresent([CGPoint].self, forKey: .via) ?? []
        badge = try c.decodeIfPresent(Badge.self, forKey: .badge) ?? .disc
        lines = try c.decodeIfPresent([CGRect].self, forKey: .lines) ?? []
        loupeSide = try c.decodeIfPresent(CGFloat.self, forKey: .loupeSide) ?? 0
        zoom = try c.decodeIfPresent(CGFloat.self, forKey: .zoom) ?? 2
        file = try c.decodeIfPresent(UUID.self, forKey: .file)
        mask = try c.decodeIfPresent(Data.self, forKey: .mask)
        seed = try c.decodeIfPresent(CGPoint.self, forKey: .seed)
    }

    /// Étiquette aux bouts ronds.
    var isPill: Bool { kind == .text && rounded && hasPaper }
    var labelCorner: CGFloat { isPill ? min(frame.height / 2, fontSize * 0.8) : 5 }

    public var padding: CGSize {
        guard kind == .callout else { return CGSize(width: isPill ? ceil(fontSize * 0.65) : 8, height: 4) }
        return callout == .thought ? CGSize(width: ceil(fontSize * 1.1), height: ceil(fontSize * 0.8))
            : CGSize(width: ceil(fontSize * 0.75), height: ceil(fontSize * 0.5))
    }
    /// Fond et encre d'un texte. Une bulle « contour » est blanche, bordée de sa couleur.
    public var paper: RGBA { kind == .callout && callout == .outline || kind == .text && look == .box ? .white : color }
    public var ink: RGBA { hasPaper ? paper.readableInk : color }
    /// Faux pour des lettres posées directement sur l'image.
    public var hasPaper: Bool { kind != .text || look == .label || look == .box }
    /// Au-delà, le texte passe à la ligne.
    public var textLimit: CGFloat {
        kind.isWritten ? textWidth ?? (kind == .callout ? ceil(fontSize * 16) : .greatestFiniteMagnitude) : .greatestFiniteMagnitude
    }
    public var textSize: CGSize {
        let r = attributedText.boundingRect(with: CGSize(width: textLimit, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin])
        return CGSize(width: kind.isWritten ? textWidth ?? min(textLimit, ceil(r.width)) : ceil(r.width),
                      height: max(ceil(r.height), kind.isWritten ? textHeight ?? 0 : 0))
    }
    public var font: NSFont {
        guard kind.isWritten else { return FontStyle.system.font(fontSize) }
        var f = fontStyle.font(fontSize, bold: bold)
        // Une police absente de ce Mac : on garde celle de `fontStyle`.
        if let family, let own = NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: family]), size: fontSize), own.familyName == family {
            f = own
            if bold, let b = NSFont(descriptor: own.fontDescriptor.withSymbolicTraits(.bold), size: fontSize), b.familyName == family { f = b }
        }
        if italic {
            let d = f.fontDescriptor
            if let i = NSFont(descriptor: d.withSymbolicTraits(d.symbolicTraits.union(.italic)), size: fontSize), i.familyName == f.familyName { f = i }
        }
        return f
    }
    /// Allure des lettres ; le champ de saisie prend la même.
    public var textAttributes: [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle(), f = font
        p.alignment = switch align { case .left: .left; case .center: .center; case .right: .right; case nil: kind == .callout ? .center : .natural }
        var out: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: ink.nsColor, .paragraphStyle: p]
        guard kind.isWritten else { return out }
        // Une police sans italique est penchée au dessin.
        if italic, !f.fontDescriptor.symbolicTraits.contains(.italic) { out[.obliqueness] = 0.18 }
        if underline { out[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if strike { out[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return out
    }
    /// Vrai si les lignes ne partent pas toutes de la gauche : il faut alors connaître la largeur du bloc.
    public var isShifted: Bool { kind == .callout || align == .center || align == .right }
    public var attributedText: NSAttributedString {
        NSAttributedString(string: text, attributes: textAttributes)
    }
    private var writtenHeight: CGFloat {
        ceil(attributedText.boundingRect(with: CGSize(width: textLimit, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin]).height)
    }
    /// Du haut du cadre au texte. Dans une bulle plus haute que son texte, il est centré.
    public var textTop: CGFloat {
        guard kind == .callout, let h = textHeight else { return padding.height }
        return padding.height + max(0, floor((h - writtenHeight) / 2))
    }

    /// Rectangle englobant de l'annotation.
    public var frame: CGRect {
        if let first = lines.first { return lines.dropFirst().reduce(first) { $0.union($1) } }
        if let first = points.first {
            let box = points.reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
            return box.insetBy(dx: -lineWidth / 2, dy: -lineWidth / 2)
        }
        if !via.isEmpty { return spine.dropFirst().reduce(CGRect(origin: start, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) } }
        if kind.isWritten {
            let s = textSize
            let w = s.width + padding.width * 2, h = s.height + padding.height * 2
            // Une bulle est centrée sur `start` ; `end` est le bout de sa pointe, hors du cadre.
            return kind == .text ? CGRect(x: start.x, y: start.y, width: w, height: h)
                : CGRect(x: start.x - w / 2, y: start.y - h / 2, width: w, height: h)
        }
        if kind == .loupe { return CGRect(x: start.x - loupeSide / 2, y: start.y - loupeSide / 2, width: loupeSide, height: loupeSide) }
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
        if kind == .callout || kind == .loupe { return a } // la pointe reste sur ce qu'elle montre, et la loupe sur son détail
        a.end.x += dx; a.end.y += dy
        a.points = points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
        a.lines = lines.map { $0.offsetBy(dx: dx, dy: dy) }
        a.via = via.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
        a.seed = seed.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
        return a
    }

    /// Tient à l'image : ne se déplace pas à la main et ne se duplique pas.
    public var isFixed: Bool { kind == .fill }

    /// Copie décalée. Une pastille prend le numéro suivant ; une bulle emmène sa pointe.
    public func duplicated(in list: [Annotation], by d: CGFloat = 16) -> Annotation {
        var a = moved(dx: d, dy: d)
        a.id = UUID()
        if kind == .callout { a.end.x += d; a.end.y += d }
        if kind == .number { a.text = String(Self.nextNumber(in: list)) }
        return a
    }

    /// Surligneur calé sur les lignes de texte que le cadre tracé touche ; un simple rectangle s'il n'y en a pas.
    public func following(_ text: [CGRect]) -> Annotation {
        var a = self
        a.lines = []
        let r = a.frame
        a.lines = text.compactMap { t in
            // Une ligne compte si le cadre passe par son milieu, ou si le trait est tiré à l'intérieur d'elle.
            guard (r.minY...r.maxY).contains(t.midY) || (t.minY...t.maxY).contains(r.midY) else { return nil }
            let x0 = max(r.minX, t.minX - 2), x1 = min(r.maxX, t.maxX + 2)
            return x1 - x0 < 4 ? nil : CGRect(x: x0, y: t.minY - 1, width: x1 - x0, height: t.height + 2)
        }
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
            let c = min(rounded ? 14 : 3, r.width / 2, r.height / 2)
            return CGPath(roundedRect: r, cornerWidth: c, cornerHeight: c, transform: nil)
        }
    }

    /// Point qui courbe une flèche ; au milieu du segment quand elle est droite.
    var bend: CGPoint {
        let k: CGFloat = arrow == .curve ? 0.24 : 0
        return CGPoint(x: (start.x + end.x) / 2 + (end.y - start.y) * k, y: (start.y + end.y) / 2 - (end.x - start.x) * k)
    }
    /// Point de la flèche courbe, de 0 (départ) à 1 (pointe).
    func bent(_ t: CGFloat) -> CGPoint {
        let b = bend, u = 1 - t
        return CGPoint(x: u * u * start.x + 2 * u * t * b.x + t * t * end.x, y: u * u * start.y + 2 * u * t * b.y + t * t * end.y)
    }

    /// Texte ou bulle agrandis ou rétrécis par un bord ou un coin ; les côtés opposés restent en place.
    /// Elle ne devient jamais plus basse que son texte : dans ce cas, sa hauteur le suit de nouveau.
    public func resized(_ grip: Grip, to p: CGPoint) -> Annotation {
        var a = self
        let f = frame, pad = CGSize(width: padding.width * 2, height: padding.height * 2)
        if grip.dx != 0 { a.textWidth = max(fontSize * (kind == .callout ? 3 : 1.5), (grip.dx > 0 ? p.x - f.minX : f.maxX - p.x) - pad.width) }
        if grip.dy != 0 {
            a.textHeight = nil
            let h = (grip.dy > 0 ? p.y - f.minY : f.maxY - p.y) - pad.height
            if h > a.textSize.height { a.textHeight = h }
        }
        let size = a.frame.size
        if kind == .text { // posé par son coin, pas par son centre
            a.start = CGPoint(x: grip.dx < 0 ? f.maxX - size.width : f.minX, y: grip.dy < 0 ? f.maxY - size.height : f.minY)
            return a
        }
        a.start.x = grip.dx < 0 ? f.maxX - size.width / 2 : f.minX + size.width / 2
        a.start.y = grip.dy < 0 ? f.maxY - size.height / 2 : f.minY + size.height / 2
        return a
    }

    /// Point du corps d'où part la pointe : le plus proche de ce qui est montré.
    var tailBase: CGPoint {
        let f = frame, inset = min(f.width, f.height, fontSize * 2) / 2
        return CGPoint(x: max(f.minX + inset, min(f.maxX - inset, end.x)), y: max(f.minY + inset, min(f.maxY - inset, end.y)))
    }

    var bodyPath: CGPath {
        let f = frame
        let r = min(callout == .thought ? f.height / 2 : fontSize * 0.6, f.width / 2, f.height / 2)
        return CGPath(roundedRect: f, cornerWidth: r, cornerHeight: r, transform: nil)
    }

    /// Bosses du nuage d'une pensée, réparties sur le contour.
    var cloudPuffs: [CGRect] {
        let r = max(6, fontSize * 0.95), f = frame.insetBy(dx: r * 0.9, dy: r * 0.9)
        let nx = max(2, Int((f.width / (r * 1.5)).rounded())), ny = max(1, Int((f.height / (r * 1.5)).rounded()))
        var c: [CGPoint] = []
        for i in 0...nx { let x = f.minX + f.width * CGFloat(i) / CGFloat(nx); c += [CGPoint(x: x, y: f.minY), CGPoint(x: x, y: f.maxY)] }
        for i in 0...ny { let y = f.minY + f.height * CGFloat(i) / CGFloat(ny); c += [CGPoint(x: f.minX, y: y), CGPoint(x: f.maxX, y: y)] }
        return c.map { CGRect(x: $0.x - r, y: $0.y - r, width: 2 * r, height: 2 * r) }
    }

    /// Petits ronds qui mènent d'une pensée à ce qu'elle montre.
    var thoughtDots: [CGRect] {
        let f = frame, b = tailBase
        guard !f.contains(end) else { return [] }
        let dx = end.x - b.x, dy = end.y - b.y
        // Sortie du corps le long du trajet.
        let tx = dx == 0 ? CGFloat.infinity : ((dx > 0 ? f.maxX : f.minX) - b.x) / dx
        let ty = dy == 0 ? CGFloat.infinity : ((dy > 0 ? f.maxY : f.minY) - b.y) / dy
        let t = min(tx, ty, 1), out = CGPoint(x: b.x + dx * t, y: b.y + dy * t)
        let len = hypot(end.x - out.x, end.y - out.y)
        return [(0.3, 0.42), (0.66, 0.29), (1, 0.18)].map { at, size in
            let r = max(1.5, min(fontSize * size, len * size * 0.5))
            // Le dernier rond touche le point montré sans le dépasser.
            let d = max(0, len * at - (at == 1 ? r : 0)) / max(len, 0.01)
            return CGRect(x: out.x + (end.x - out.x) * d - r, y: out.y + (end.y - out.y) * d - r, width: 2 * r, height: 2 * r)
        }
    }

    /// Pointe d'une bulle, du corps jusqu'à `end`. Vide si le bout est sous la bulle.
    var tailPath: CGPath {
        let p = CGMutablePath(), f = frame
        guard !f.contains(end) else { return p }
        let base = tailBase
        let len = hypot(end.x - base.x, end.y - base.y), half = min(f.width, f.height, fontSize * 1.4) / 2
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

    var blurArea: CGPath {
        guard points.isEmpty else {
            if points.allSatisfy({ $0 == points[0] }) { return CGPath(ellipseIn: frame, transform: nil) }
            let p = CGMutablePath()
            p.addLines(between: points)
            return p.copy(strokingWithWidth: lineWidth, lineCap: .round, lineJoin: .round, miterLimit: 1)
        }
        return oval ? CGPath(ellipseIn: frame, transform: nil) : CGPath(rect: frame, transform: nil)
    }

    /// Numéro à donner à la prochaine pastille.
    public static func nextNumber(in list: [Annotation]) -> Int {
        (list.filter { $0.kind == .number }.compactMap { Int($0.text) }.max() ?? 0) + 1
    }

    public func contains(_ p: CGPoint, tolerance: CGFloat) -> Bool {
        switch kind {
        case .arrow:
            let path = spine
            return zip(path, path.dropFirst()).contains { Self.distance(from: p, toSegment: $0, $1) <= lineWidth + tolerance }
        case .rectangle, .ellipse, .triangle:
            // Une forme vide se saisit par son trait : ce qu'elle entoure reste cliquable.
            let path = shapePath
            let edge = path.copy(strokingWithWidth: (filled ? 0 : lineWidth) + 2 * tolerance + 0.01, lineCap: .round, lineJoin: .round, miterLimit: 1)
            return edge.contains(p) || ((filled || tinted) && path.contains(p))
        case .callout:
            if frame.insetBy(dx: -tolerance, dy: -tolerance).contains(p) { return true }
            switch callout {
            case .bubble, .outline: return tailPath.contains(p)
            case .leader: return Self.distance(from: p, toSegment: tailBase, end) <= lineWidth + tolerance
            case .thought: return thoughtDots.contains { $0.insetBy(dx: -tolerance, dy: -tolerance).contains(p) }
            }
        case .pixelate:
            let area = blurArea
            // Un flou « autour » se saisit par le bord : ce qui reste net doit rester cliquable.
            if outside { return area.copy(strokingWithWidth: 2 * tolerance + 0.01, lineCap: .round, lineJoin: .round, miterLimit: 1).contains(p) }
            return area.contains(p) || frame.insetBy(dx: -tolerance, dy: -tolerance).contains(p) && !oval && points.isEmpty
        case .pen:
            return zip(points, points.dropFirst()).contains { Self.distance(from: p, toSegment: $0, $1) <= lineWidth / 2 + tolerance }
        case .loupe:
            let ring = spotPath.copy(strokingWithWidth: lineWidth + 2 * tolerance, lineCap: .round, lineJoin: .round, miterLimit: 1)
            return loupePath.contains(p) || ring.contains(p)
        case .highlight where !lines.isEmpty:
            return lines.contains { $0.insetBy(dx: -tolerance, dy: -tolerance).contains(p) }
        case .fill: return maskCovers(p)
        case .text, .number, .highlight, .stamp, .picture:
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
    /// Feuille : la partie gardée de l'image, ou plus grande que l'image pour annoter autour.
    public var crop: CGRect?
    /// Couleur de la feuille autour de l'image ; blanche si elle n'est pas choisie.
    public var paper: RGBA?
    public var backdrop: Backdrop?
    public init(annotations: [Annotation] = [], crop: CGRect? = nil) {
        self.annotations = annotations; self.crop = crop
    }
}
