import CoreGraphics

/// Fond posé autour de la feuille : une marge de couleur, avec une ombre et des coins arrondis.
public struct Backdrop: Codable, Equatable, Sendable {
    public enum Tint: String, Codable, CaseIterable, Sendable { case navy, red, blue, light, white }
    public var tint: Tint
    /// En points, de chaque côté.
    public var margin: CGFloat
    public init(tint: Tint = .navy, margin: CGFloat = 48) { self.tint = tint; self.margin = margin }

    /// Du haut à gauche vers le bas à droite.
    public var colors: (RGBA, RGBA) {
        switch tint {
        case .navy: return (RGBA(0.15, 0.30, 0.40), RGBA(0.055, 0.13, 0.19))
        case .red: return (RGBA(0.94, 0.36, 0.36), RGBA(0.72, 0.13, 0.19))
        case .blue: return (RGBA(0.45, 0.68, 0.96), RGBA(0.16, 0.38, 0.80))
        case .light: return (RGBA(0.95, 0.96, 0.97), RGBA(0.83, 0.86, 0.88))
        case .white: return (.white, .white)
        }
    }
}

extension EditState {
    /// Tout ce qui est exporté : la feuille, plus la marge du fond.
    public func outer(_ size: CGSize) -> CGRect {
        let sheet = crop ?? CGRect(origin: .zero, size: size)
        return backdrop.map { sheet.insetBy(dx: -$0.margin, dy: -$0.margin) } ?? sheet
    }
}

extension Renderer {
    /// La feuille entière, avec son fond s'il y en a un. L'éditeur et l'export passent tous deux par ici.
    public static func drawSheet(image: CGImage, size: CGSize, state: EditState, in ctx: CGContext) {
        let sheet = state.crop ?? CGRect(origin: .zero, size: size)
        guard let b = state.backdrop else {
            drawPaper(state.paper, sheet: sheet, size: size, in: ctx)
            draw(image: image, size: size, annotations: state.annotations, paper: state.paper, sheet: state.crop, in: ctx)
            return
        }
        let outer = state.outer(size), (from, to) = b.colors
        ctx.saveGState()
        ctx.clip(to: outer.insetBy(dx: -1, dy: -1)) // sans liseré quand la taille est arrondie au pixel
        if let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [from.cgColor(), to.cgColor()] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: outer.origin, end: CGPoint(x: outer.maxX, y: outer.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        // L'ombre se règle en pixels du support : on la met à l'échelle du dessin.
        let m = ctx.ctm, zoom = sqrt(abs(m.a * m.d - m.b * m.c)), depth = min(1, b.margin / 48)
        ctx.setShadow(offset: CGSize(width: 0, height: -8 * depth * zoom), blur: 24 * depth * zoom, color: CGColor(gray: 0, alpha: 0.4))
        ctx.beginTransparencyLayer(in: sheet, auxiliaryInfo: nil) // l'ombre suit la forme d'une fenêtre aux coins transparents
        let r = min(10, sheet.width / 2, sheet.height / 2)
        ctx.addPath(CGPath(roundedRect: sheet, cornerWidth: r, cornerHeight: r, transform: nil))
        ctx.clip()
        drawPaper(state.paper, sheet: sheet, size: size, in: ctx)
        draw(image: image, size: size, annotations: state.annotations, paper: state.paper, sheet: state.crop, in: ctx)
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }
}
