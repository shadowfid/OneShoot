import CoreGraphics

/// Poignée d'un rectangle : dx et dy valent -1, 0 ou 1 (0 = ce côté ne bouge pas).
public struct Grip: Equatable, Sendable {
    public let dx, dy: Int
    public init(_ dx: Int, _ dy: Int) { self.dx = dx; self.dy = dy }
    public static let all = [Grip(-1, -1), Grip(0, -1), Grip(1, -1), Grip(1, 0), Grip(1, 1), Grip(0, 1), Grip(-1, 1), Grip(-1, 0)]

    public func point(in r: CGRect) -> CGPoint {
        CGPoint(x: r.midX + CGFloat(dx) * r.width / 2, y: r.midY + CGFloat(dy) * r.height / 2)
    }

    /// Rectangle obtenu en amenant cette poignée sur `p`. Le côté opposé reste en place, même si on le dépasse.
    public func resize(_ r: CGRect, to p: CGPoint) -> CGRect {
        var x0 = r.minX, x1 = r.maxX, y0 = r.minY, y1 = r.maxY
        if dx < 0 { x0 = p.x } else if dx > 0 { x1 = p.x }
        if dy < 0 { y0 = p.y } else if dy > 0 { y1 = p.y }
        return CGRect(x: min(x0, x1), y: min(y0, y1), width: abs(x1 - x0), height: abs(y1 - y0))
    }
}

/// Avec Maj : carré pour une forme, angle multiple de 45° pour une flèche.
public func constrained(_ p: CGPoint, from s: CGPoint, arrow: Bool) -> CGPoint {
    let dx = p.x - s.x, dy = p.y - s.y
    if arrow {
        let step = CGFloat.pi / 4, len = hypot(dx, dy)
        let a = (atan2(dy, dx) / step).rounded() * step
        return CGPoint(x: s.x + cos(a) * len, y: s.y + sin(a) * len)
    }
    let side = max(abs(dx), abs(dy))
    return CGPoint(x: s.x + (dx < 0 ? -side : side), y: s.y + (dy < 0 ? -side : side))
}
