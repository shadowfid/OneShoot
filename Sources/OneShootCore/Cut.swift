import CoreGraphics

/// Retire une bande au milieu d'une capture trop longue et rapproche ce qui reste.
public enum Cut {
    /// Image et annotations sans les points `from` à `to`, comptés depuis le haut. `nil` s'il ne resterait presque rien.
    public static func band(image: CGImage, scale: CGFloat, state: EditState, from: CGFloat, to: CGFloat) -> (image: CGImage, state: EditState)? {
        // Les captures posées sont coupées comme l'image : elles en deviennent une partie.
        if !state.pictures.isEmpty {
            guard let f = state.flattened(into: image, scale: scale) else { return nil }
            return band(image: f.image, scale: scale, state: f.state, from: from - f.origin.y, to: to - f.origin.y)
        }
        let top = max(0, Int((min(from, to) * scale).rounded())), bottom = min(image.height, Int((max(from, to) * scale).rounded()))
        let rest = image.height - (bottom - top)
        guard bottom > top, CGFloat(rest) >= 8 * scale else { return nil }
        let a = CGFloat(top) / scale, b = CGFloat(bottom) / scale
        func y(_ v: CGFloat) -> CGFloat { v <= a ? v : v >= b ? v - (b - a) : a }
        func move(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: y(p.y)) }
        func move(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: y(r.minY), width: r.width, height: y(r.maxY) - y(r.minY)) }

        var out = state, source = image
        if let c = state.crop {
            out.crop = move(c)
            guard move(c).height >= 8 else { return nil }
        }
        // Un floutage ovale ou au pinceau ne garde pas sa forme en se resserrant et pourrait découvrir ce qu'il cache.
        // Dans ce cas, les floutages sont d'abord inscrits dans l'image.
        let blurs = state.annotations.filter { $0.kind == .pixelate }
        if blurs.contains(where: { $0.blur != .shade && ($0.oval || !$0.points.isEmpty) && $0.frame.minY < b && $0.frame.maxY > a }) {
            guard let burnt = Renderer.render(image: image, scale: scale, state: EditState(annotations: blurs)) else { return nil }
            source = burnt
            out.annotations.removeAll { $0.kind == .pixelate }
        }
        out.annotations = out.annotations.compactMap { item in
            let f = item.frame
            if f.minY >= a, f.maxY <= b, !item.outside || item.kind == .fill { return nil }
            var n = item
            if item.kind == .loupe { // ni la loupe ni son détail ne s'écrasent ; sans son détail, elle n'a plus rien à montrer
                guard item.end.y <= a || item.end.y >= b else { return nil }
                n = item.moved(dx: 0, dy: y(f.minY) - f.minY); n.end = move(item.end)
                return n
            }
            if item.kind == .stamp { return item.moved(dx: 0, dy: y(f.minY) - f.minY) } // un tampon ne s'écrase pas
            if item.kind == .fill { return f.maxY <= a ? item : f.minY >= b ? item.moved(dx: 0, dy: a - b) : item.maskCut(from: a, to: b) }
            n.start = move(item.start); n.end = move(item.end)
            n.points = item.points.map(move)
            n.via = item.via.map(move)
            n.lines = item.lines.map(move).filter { $0.height > 0 }
            return n
        }

        let space = source.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: source.width, height: rest, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .none
        // Ce contexte compte depuis le bas.
        for (from, height, at) in [(0, top, rest - top), (bottom, source.height - bottom, 0)] where height > 0 {
            guard let piece = source.cropping(to: CGRect(x: 0, y: from, width: source.width, height: height)) else { return nil }
            ctx.draw(piece, in: CGRect(x: 0, y: at, width: source.width, height: height))
        }
        return ctx.makeImage().map { ($0, out) }
    }
}
