import CoreGraphics

/// Trajet d'une flèche : droit, courbé d'office, ou réglé à la main avec des points de courbure.
extension Annotation {
    /// Au-delà, les poignées se gêneraient.
    public static let maxBends = 8

    /// Points par lesquels la flèche passe, du départ à la pointe.
    var knots: [CGPoint] { [start] + via + [end] }

    /// Le trajet en petits segments droits.
    var spine: [CGPoint] {
        if !via.isEmpty { return Self.smooth(knots, steps: 40).flatMap { $0 } + [end] }
        return arrow == .curve ? (0...40).map { bent(CGFloat($0) / 40) } : [start, end]
    }

    /// Milieu de chaque morceau entre deux points : le tirer ajoute un point de courbure.
    public var bendSpots: [CGPoint] {
        via.isEmpty ? [bent(0.5)] : Self.smooth(knots, steps: 2).map { $0[1] }
    }

    /// Flèche qui passe aussi par `p`, dans le morceau `i`.
    public func bending(at i: Int, to p: CGPoint) -> Annotation {
        guard via.count < Self.maxBends else { return self }
        var a = self
        a.via.insert(p, at: min(max(0, i), via.count))
        return a
    }

    /// Courbe qui passe par tous les points, un tableau par morceau, sans le dernier point de chacun.
    /// Avec un seul point de courbure, c'est un arc régulier.
    private static func smooth(_ p: [CGPoint], steps: Int) -> [[CGPoint]] {
        let n = p.count - 1
        // L'écart de temps suit la distance : des points serrés ne font pas de boucle.
        let h = (0..<n).map { max(0.1, sqrt(hypot(p[$0 + 1].x - p[$0].x, p[$0 + 1].y - p[$0].y))) }
        let d = (0..<n).map { CGVector(dx: (p[$0 + 1].x - p[$0].x) / h[$0], dy: (p[$0 + 1].y - p[$0].y) / h[$0]) }
        var m = [CGVector](repeating: d[0], count: n + 1)
        if n > 1 {
            for i in 1..<n {
                let s = h[i - 1] + h[i]
                m[i] = CGVector(dx: (h[i] * d[i - 1].dx + h[i - 1] * d[i].dx) / s, dy: (h[i] * d[i - 1].dy + h[i - 1] * d[i].dy) / s)
            }
            m[0] = CGVector(dx: 2 * d[0].dx - m[1].dx, dy: 2 * d[0].dy - m[1].dy)
            m[n] = CGVector(dx: 2 * d[n - 1].dx - m[n - 1].dx, dy: 2 * d[n - 1].dy - m[n - 1].dy)
        }
        return (0..<n).map { i in
            (0..<steps).map { k in
                let t = CGFloat(k) / CGFloat(steps), t2 = t * t, t3 = t2 * t
                let a = 2 * t3 - 3 * t2 + 1, b = (t3 - 2 * t2 + t) * h[i], c = 3 * t2 - 2 * t3, e = (t3 - t2) * h[i]
                return CGPoint(x: a * p[i].x + b * m[i].dx + c * p[i + 1].x + e * m[i + 1].dx,
                               y: a * p[i].y + b * m[i].dy + c * p[i + 1].y + e * m[i + 1].dy)
            }
        }
    }
}

/// Mesures le long d'un trajet fait de segments.
enum Polyline {
    static func length(_ p: [CGPoint]) -> CGFloat { zip(p, p.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) } }

    /// Le même trajet, raccourci de `d` à la fin.
    static func trimmed(_ p: [CGPoint], end d: CGFloat) -> [CGPoint] {
        var out = p, left = d
        while out.count > 1, let q = out.last {
            let o = out[out.count - 2], l = hypot(q.x - o.x, q.y - o.y)
            if l > left {
                out[out.count - 1] = CGPoint(x: q.x + (o.x - q.x) * left / l, y: q.y + (o.y - q.y) * left / l)
                return out
            }
            left -= l
            out.removeLast()
        }
        return out
    }
}
