import CoreGraphics

/// Aligner et répartir plusieurs éléments, d'après leur cadre.
public enum Arrange: String, CaseIterable, Sendable {
    case left, center, right, top, middle, bottom, spreadAcross, spreadDown

    /// Répartir n'a de sens qu'à partir de trois éléments.
    public var minimum: Int { self == .spreadAcross || self == .spreadDown ? 3 : 2 }

    /// Déplacement de chaque cadre, dans le même ordre.
    public func moves(_ boxes: [CGRect]) -> [CGVector] {
        guard boxes.count >= minimum, let first = boxes.first else { return boxes.map { _ in .zero } }
        let all = boxes.reduce(first) { $0.union($1) }
        switch self {
        case .left: return boxes.map { CGVector(dx: all.minX - $0.minX, dy: 0) }
        case .center: return boxes.map { CGVector(dx: all.midX - $0.midX, dy: 0) }
        case .right: return boxes.map { CGVector(dx: all.maxX - $0.maxX, dy: 0) }
        case .top: return boxes.map { CGVector(dx: 0, dy: all.minY - $0.minY) }
        case .middle: return boxes.map { CGVector(dx: 0, dy: all.midY - $0.midY) }
        case .bottom: return boxes.map { CGVector(dx: 0, dy: all.maxY - $0.maxY) }
        case .spreadAcross: return Self.spread(boxes.map { ($0.minX, $0.width) }, from: all.minX, to: all.maxX).map { CGVector(dx: $0, dy: 0) }
        case .spreadDown: return Self.spread(boxes.map { ($0.minY, $0.height) }, from: all.minY, to: all.maxY).map { CGVector(dx: 0, dy: $0) }
        }
    }

    /// Même vide entre deux éléments voisins.
    private static func spread(_ items: [(start: CGFloat, size: CGFloat)], from lo: CGFloat, to hi: CGFloat) -> [CGFloat] {
        let gap = (hi - lo - items.reduce(0) { $0 + $1.size }) / CGFloat(items.count - 1)
        var at = lo, out = [CGFloat](repeating: 0, count: items.count)
        for i in items.indices.sorted(by: { items[$0].start + items[$0].size / 2 < items[$1].start + items[$1].size / 2 }) {
            out[i] = at - items[i].start
            at += items[i].size + gap
        }
        return out
    }
}

/// Aimant : pendant un déplacement, un bord ou un milieu proche d'un autre se cale dessus.
public struct Snap: Equatable, Sendable {
    public var offset = CGVector.zero
    /// Repères à montrer : positions des lignes verticales et horizontales.
    public var xs: [CGFloat] = [], ys: [CGFloat] = []

    public init(_ box: CGRect, to others: [CGRect], within reach: CGFloat) {
        func marks(_ lo: CGFloat, _ hi: CGFloat) -> [CGFloat] { [lo, (lo + hi) / 2, hi] }
        func find(_ mine: [CGFloat], _ theirs: [CGFloat]) -> (CGFloat, [CGFloat]) {
            var best: CGFloat?
            for t in theirs { for m in mine where abs(t - m) <= reach && abs(t - m) < abs(best ?? .infinity) { best = t - m } }
            guard let d = best else { return (0, []) }
            return (d, Array(Set(theirs.filter { t in mine.contains { abs($0 + d - t) < 0.01 } })).sorted())
        }
        let (dx, x) = find(marks(box.minX, box.maxX), others.flatMap { marks($0.minX, $0.maxX) })
        let (dy, y) = find(marks(box.minY, box.maxY), others.flatMap { marks($0.minY, $0.maxY) })
        offset = CGVector(dx: dx, dy: dy); xs = x; ys = y
    }
}
