import CoreGraphics

/// Assemble une page longue à partir d'images de la même zone, prises pendant qu'on la fait défiler.
///
/// Chaque image est comparée à la dernière reconnue pour trouver de combien de lignes le contenu a bougé.
/// En cas de doute rien n'est ajouté : mieux vaut demander de remonter que de coller de travers.
public struct Stitcher: @unchecked Sendable {
    public enum Step: Equatable, Sendable { case still, moved, lost, full }

    private static let columns = 256, tolerance = 6
    /// Au-delà, l'image finale deviendrait trop lourde à ouvrir.
    static let maxPixels = 60_000_000

    private let width: Int, rows: Int
    private var strips: [CGImage] = []
    private var last: CGImage
    private var lastGray: [UInt8]
    /// Défilement de la dernière image reconnue, et le plus loin atteint, en lignes.
    private var offset = 0, farthest = 0
    /// Nombre de lignes déjà assemblées.
    public private(set) var height: Int

    public init?(first: CGImage) {
        guard first.height >= 40, let g = Self.gray(first), let copy = Self.copy(first, from: 0, count: first.height) else { return nil }
        width = first.width; rows = first.height; height = rows
        last = first; lastGray = g; strips = [copy]
    }

    public mutating func add(_ image: CGImage) -> Step {
        guard image.width == width, image.height == rows, let g = Self.gray(image) else { return .lost }
        guard let m = Self.shift(from: lastGray, to: g, rows: rows) else { return .still }
        guard let d = m.rows else { return .lost }
        let now = offset + d
        // Le bas immobile (barre fixe) n'appartient pas à la page : on ne le gardera qu'une fois, à la fin.
        let end = now + rows - m.bottom
        if offset == farthest, d > 0 { trim(to: offset + rows - m.bottom) }
        if end > height {
            guard end * width <= Self.maxPixels else { return .full }
            guard let strip = Self.copy(image, from: height - now, count: end - height) else { return .lost }
            strips.append(strip)
            height = end
        }
        offset = now; farthest = max(farthest, now)
        last = image; lastGray = g
        return .moved
    }

    public func finish() -> CGImage? {
        // La toute fin vient de la dernière image, si elle est bien la plus basse.
        let missing = offset == farthest ? offset + rows - height : 0
        let tail = missing > 0 ? Self.copy(last, from: rows - missing, count: missing) : nil
        let all = strips + (tail.map { [$0] } ?? [])
        if all.count == 1 { return all[0] }
        let total = all.reduce(0) { $0 + $1.height }
        guard let ctx = Self.context(width, total) else { return nil }
        var y = total
        for s in all { y -= s.height; ctx.draw(s, in: CGRect(x: 0, y: y, width: width, height: s.height)) }
        return ctx.makeImage()
    }

    private mutating func trim(to wanted: Int) {
        while height > wanted, let s = strips.popLast() {
            height -= s.height
            if height < wanted, let part = Self.copy(s, from: 0, count: wanted - height) { strips.append(part); height = wanted }
        }
    }

    // MARK: Comparaison

    /// `nil` si rien n'a bougé ; `rows` est `nil` si le mouvement n'est pas reconnu.
    static func shift(from a: [UInt8], to b: [UInt8], rows h: Int) -> (rows: Int?, bottom: Int)? {
        let w = columns
        return a.withUnsafeBufferPointer { a in b.withUnsafeBufferPointer { b in
            func differs(_ i: Int, _ j: Int) -> Bool { abs(Int(a[i]) - Int(b[j])) > tolerance }
            // Lignes immobiles en haut et en bas : en-tête et barre fixes, ou simple fond uni.
            func fixed(_ y: Int) -> Bool {
                var bad = 0
                for x in 0..<w where differs(y * w + x, y * w + x) { bad += 1 }
                return bad * 50 <= w // une barre de défilement qui bouge ne compte pas
            }
            var top = 0, bottom = 0
            while top < h, fixed(top) { top += 1 }
            if top == h { return nil }
            while fixed(h - 1 - bottom) { bottom += 1 }
            let band = top..<(h - bottom)

            // Colonnes immobiles, comme un menu sur le côté : elles ne disent rien du défilement.
            let moving = (0..<w).filter { x in
                var bad = 0
                for y in band where differs(y * w + x, y * w + x) { bad += 1 }
                return bad * 50 > band.count
            }
            guard moving.count >= 4, band.count >= 24 else { return (nil, bottom) }
            // Une colonne sur quelques-unes suffit pour comparer.
            let active = stride(from: 0, to: moving.count, by: max(1, moving.count / 64)).map { moving[$0] }

            /// Lignes qui portent un dessin ; une ligne unie irait partout.
            func textured(_ p: UnsafeBufferPointer<UInt8>) -> [Int] {
                let all = band.filter { y in
                    var low = UInt8.max, high = UInt8.min
                    for x in active { let v = p[y * w + x]; low = min(low, v); high = max(high, v) }
                    return high - low > 16
                }
                let step = max(1, all.count / 96)
                return stride(from: 0, to: all.count, by: step).map { all[$0] }
            }
            let inB = textured(b), inA = textured(a)

            /// Part de points différents quand le contenu est monté de `d` lignes (descendu si `d` est négatif).
            func score(_ d: Int) -> Double? {
                var seen = 0, bad = 0
                let limit = (inA.count + inB.count) * active.count / 10 // trop différent : inutile de finir
                for y in inB where band.contains(y + d) {
                    seen += 1
                    for x in active where differs((y + d) * w + x, y * w + x) { bad += 1 }
                    if bad > limit { return nil }
                }
                // Dans l'autre sens aussi : un dessin de la première image doit se retrouver dans la seconde.
                for y in inA where band.contains(y - d) {
                    seen += 1
                    for x in active where differs(y * w + x, (y - d) * w + x) { bad += 1 }
                    if bad > limit { return nil }
                }
                return seen >= 12 ? Double(bad) / Double(seen * active.count) : nil
            }
            var best: (d: Int, score: Double)?
            // Du plus petit mouvement au plus grand : à égalité, le plus petit l'emporte.
            for k in 1..<max(2, band.count - 12) {
                for d in [k, -k] {
                    if let s = score(d), s < (best?.score ?? 1) - 0.01 { best = (d, s) }
                }
            }
            guard let m = best, m.score < 0.08 else { return (nil, bottom) }
            return (m.d, bottom)
        } }
    }

    private static func gray(_ image: CGImage) -> [UInt8]? {
        var out = [UInt8](repeating: 0, count: columns * image.height)
        let ok = out.withUnsafeMutableBytes { p -> Bool in
            guard let ctx = CGContext(data: p.baseAddress, width: columns, height: image.height, bitsPerComponent: 8, bytesPerRow: columns,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: columns, height: image.height))
            return true
        }
        return ok ? out : nil
    }

    private static func context(_ w: Int, _ h: Int) -> CGContext? {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// Copie des lignes, pour ne pas garder toute l'image d'origine en mémoire.
    private static func copy(_ image: CGImage, from y: Int, count: Int) -> CGImage? {
        guard y >= 0, count > 0, y + count <= image.height, let ctx = context(image.width, count) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: y + count - image.height, width: image.width, height: image.height))
        return ctx.makeImage()
    }
}
