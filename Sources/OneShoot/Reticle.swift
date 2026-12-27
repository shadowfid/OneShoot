import AppKit
import OneShootCore

/// Mire affichée pendant le choix d'une zone : modèle, taille, couleur et loupe.
struct Reticle: Codable, Equatable {
    enum Style: String, Codable, CaseIterable {
        case lines, target, cross, corners
        var label: String {
            switch self {
            case .lines: return tr("Grand repère")
            case .target: return tr("Cible")
            case .cross: return tr("Croix")
            case .corners: return tr("Viseur")
            }
        }
    }
    enum Size: String, Codable, CaseIterable {
        case medium, large, huge
        var label: String { self == .medium ? tr("Normale") : self == .large ? tr("Grande") : tr("Très grande") }
        /// Largeur de la mire, en points.
        var side: CGFloat { self == .medium ? 52 : self == .large ? 76 : 108 }
        var line: CGFloat { self == .medium ? 2 : self == .large ? 2.5 : 3 }
        /// Taille d'un pixel de l'image dans la loupe.
        var loupeZoom: CGFloat { self == .medium ? 8 : self == .large ? 11 : 14 }
    }
    enum Tint: String, Codable, CaseIterable {
        case red, green, yellow, blue, white
        var label: String { switch self { case .red: tr("Rouge"); case .green: tr("Vert"); case .yellow: tr("Jaune"); case .blue: tr("Bleu"); case .white: tr("Blanc") } }
        var color: CGColor {
            switch self {
            case .red: return Theme.redNS.cgColor
            case .green: return CGColor(srgbRed: 0.10, green: 0.80, blue: 0.36, alpha: 1)
            case .yellow: return CGColor(srgbRed: 1, green: 0.84, blue: 0.04, alpha: 1)
            case .blue: return CGColor(srgbRed: 0.10, green: 0.52, blue: 1, alpha: 1)
            case .white: return CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
            }
        }
    }

    var style = Style.lines
    var size = Size.large
    var tint = Tint.red
    var loupe = true

    private static let key = "mire"
    static func saved(_ defaults: UserDefaults) -> Reticle {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Reticle.self, from: $0) } ?? Reticle()
    }
    func save(_ defaults: UserDefaults) { defaults.set(try? JSONEncoder().encode(self), forKey: Self.key) }

    /// Le modèle suivant, avec la même taille et la même couleur.
    var next: Reticle {
        var r = self
        let all = Style.allCases
        r.style = all[(all.firstIndex(of: style)! + 1) % all.count]
        return r
    }

    /// Demi-largeur de ce qui entoure le pointeur : la loupe se place au-delà.
    var reach: CGFloat { style == .lines ? size.side * 0.3 : size.side / 2 }
    /// Vide laissé autour du point visé par les lignes du grand repère.
    var gap: CGFloat { size.side * 0.2 }

    /// Traits de la mire autour de `c`. Le point visé reste toujours dégagé.
    func path(at c: CGPoint) -> CGPath {
        let p = CGMutablePath(), r = size.side / 2 - 4
        /// Les quatre bras d'une croix, de la distance `a` à la distance `b`.
        func arms(_ a: CGFloat, _ b: CGFloat) {
            for (x, y) in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0)] {
                p.move(to: CGPoint(x: c.x + x * a, y: c.y + y * a))
                p.addLine(to: CGPoint(x: c.x + x * b, y: c.y + y * b))
            }
        }
        switch style {
        case .lines:
            p.addEllipse(in: CGRect(x: c.x - gap, y: c.y - gap, width: 2 * gap, height: 2 * gap))
        case .target:
            let ring = r * 0.72
            p.addEllipse(in: CGRect(x: c.x - ring, y: c.y - ring, width: 2 * ring, height: 2 * ring))
            arms(r * 0.42, r)
        case .cross:
            arms(max(6, r * 0.2), r)
        case .corners:
            let a = r * 0.86, b = r * 0.42
            for (x, y) in [(1.0, 1.0), (-1.0, 1.0), (1.0, -1.0), (-1.0, -1.0)] {
                p.move(to: CGPoint(x: c.x + x * b, y: c.y + y * a))
                p.addLine(to: CGPoint(x: c.x + x * a, y: c.y + y * a))
                p.addLine(to: CGPoint(x: c.x + x * a, y: c.y + y * b))
            }
            arms(max(4, r * 0.12), r * 0.34)
        }
        return p
    }

    /// Lignes du grand repère, d'un bord à l'autre de `bounds`.
    func lines(at c: CGPoint, in bounds: CGRect) -> CGPath? {
        guard style == .lines else { return nil }
        let p = CGMutablePath()
        for (a, b) in [(CGPoint(x: bounds.minX, y: c.y), CGPoint(x: c.x - gap, y: c.y)), (CGPoint(x: c.x + gap, y: c.y), CGPoint(x: bounds.maxX, y: c.y)),
                       (CGPoint(x: c.x, y: bounds.minY), CGPoint(x: c.x, y: c.y - gap)), (CGPoint(x: c.x, y: c.y + gap), CGPoint(x: c.x, y: bounds.maxY))] {
            p.move(to: a); p.addLine(to: b)
        }
        return p
    }

    /// Trait de couleur bordé de blanc puis de sombre : il se voit sur n'importe quelle image.
    func draw(at c: CGPoint, in ctx: CGContext) {
        let shape = path(at: c), dot = CGRect(x: c.x, y: c.y, width: 0, height: 0)
        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        for (extra, color) in [(CGFloat(4), CGColor(gray: 0, alpha: 0.45)), (2, CGColor(gray: 1, alpha: 0.95)), (0, tint.color)] {
            ctx.addPath(shape)
            ctx.setStrokeColor(color)
            ctx.setLineWidth(size.line + extra)
            ctx.strokePath()
            ctx.setFillColor(color)
            ctx.fillEllipse(in: dot.insetBy(dx: -1.25 - extra / 2, dy: -1.25 - extra / 2))
        }
        ctx.restoreGState()
    }

    var image: NSImage {
        let side = size.side + 4
        return NSImage(size: NSSize(width: side, height: side), flipped: false) { r in
            if let ctx = NSGraphicsContext.current?.cgContext { draw(at: CGPoint(x: r.midX, y: r.midY), in: ctx) }
            return true
        }
    }
    /// C'est le vrai pointeur du Mac qui prend cette forme : il suit la souris sans retard.
    var cursor: NSCursor { let i = image; return NSCursor(image: i, hotSpot: NSPoint(x: i.size.width / 2, y: i.size.height / 2)) }
}
