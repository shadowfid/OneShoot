import CoreGraphics
import Foundation
import ImageIO

/// Forme remplie au pot de peinture : 255 là où la couleur est posée, moins sur les bords adoucis.
final class Mask: @unchecked Sendable {
    let image: CGImage, bytes: [UInt8], width: Int, height: Int

    init?(_ bytes: [UInt8], width: Int, height: Int) {
        guard width > 0, height > 0, bytes.count == width * height, let p = CGDataProvider(data: Data(bytes) as CFData),
              let i = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                              bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: p, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        image = i; self.bytes = bytes; self.width = width; self.height = height
    }

    private static let cache = NSCache<NSData, Mask>()
    /// Les masques déjà ouverts sont gardés : l'image est redessinée à chaque mouvement de la souris.
    static func of(_ png: Data) -> Mask? {
        if let m = cache.object(forKey: png as NSData) { return m }
        guard let s = CGImageSourceCreateWithData(png as CFData, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil),
              let ctx = CGContext(data: nil, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width, space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
        guard let d = ctx.data else { return nil }
        guard let m = Mask([UInt8](UnsafeRawBufferPointer(start: d, count: i.width * i.height)), width: i.width, height: i.height) else { return nil }
        cache.setObject(m, forKey: png as NSData)
        return m
    }
    var png: Data? { Renderer.pngData(image, scale: 1) }
}

extension Annotation {
    /// Remplissage à partir du point `p`, tel que l'image se voit avec `state`. `strength` règle la tolérance, `outside` remplit toute l'image.
    /// `nil` si le point est hors de la feuille, ou si la mémoire manque.
    public func filled(from p: CGPoint, image: CGImage, scale: CGFloat, state: EditState) -> Annotation? {
        let size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale), sheet = state.crop ?? CGRect(origin: .zero, size: size)
        let px = CGRect(x: sheet.minX * scale, y: sheet.minY * scale, width: sheet.width * scale, height: sheet.height * scale).integral
        let w = Int(px.width), h = Int(px.height), x = Int((p.x * scale).rounded(.down) - px.minX), y = Int((p.y * scale).rounded(.down) - px.minY)
        guard w > 0, h > 0, (0..<w).contains(x), (0..<h).contains(y),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: px.height); ctx.scaleBy(x: 1, y: -1)
        ctx.translateBy(x: -px.minX, y: -px.minY); ctx.scaleBy(x: scale, y: scale)
        var seen = state
        seen.backdrop = nil
        Renderer.drawSheet(image: image, size: size, state: seen, in: ctx)
        guard let data = ctx.data else { return nil }
        let r = Flood.run(data.assumingMemoryBound(to: UInt8.self), width: w, height: h, x: x, y: y, tolerance: Int((max(0, min(1, strength)) * 255).rounded()), everywhere: outside)
        guard let png = Mask(r.mask, width: r.width, height: r.height)?.png else { return nil }
        var a = self
        a.start = CGPoint(x: (px.minX + CGFloat(r.x)) / scale, y: (px.minY + CGFloat(r.y)) / scale)
        a.end = CGPoint(x: a.start.x + CGFloat(r.width) / scale, y: a.start.y + CGFloat(r.height) / scale)
        a.seed = p; a.mask = png
        return a
    }

    func drawFill(_ ctx: CGContext) {
        let f = frame
        guard f.width > 0, f.height > 0, let m = mask.flatMap(Mask.of) else { return }
        ctx.translateBy(x: f.minX, y: f.maxY); ctx.scaleBy(x: 1, y: -1)
        let r = CGRect(origin: .zero, size: f.size)
        ctx.clip(to: r, mask: m.image)
        ctx.setFillColor(color.cgColor()); ctx.fill(r)
    }

    func maskCovers(_ p: CGPoint) -> Bool {
        let f = frame
        guard f.contains(p), let m = mask.flatMap(Mask.of) else { return false }
        let x = min(m.width - 1, Int((p.x - f.minX) / f.width * CGFloat(m.width))), y = min(m.height - 1, Int((p.y - f.minY) / f.height * CGFloat(m.height)))
        return m.bytes[y * m.width + x] > 127
    }

    /// Le remplissage sans ce qui est caché : sa forme garde la trace des lettres. `nil` s'il n'en reste rien.
    func maskWithout(_ areas: [CGPath], sheet: CGRect?) -> Annotation? {
        let f = frame
        guard f.width > 0, f.height > 0, let m = mask.flatMap(Mask.of),
              let ctx = CGContext(data: nil, width: m.width, height: m.height, bitsPerComponent: 8, bytesPerRow: m.width, space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        let all = CGRect(x: 0, y: 0, width: m.width, height: m.height)
        ctx.draw(m.image, in: all)
        ctx.translateBy(x: 0, y: all.height); ctx.scaleBy(x: all.width / f.width, y: -all.height / f.height); ctx.translateBy(x: -f.minX, y: -f.minY)
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        for p in areas { ctx.addPath(p); ctx.fillPath() }
        if let sheet, !sheet.contains(f) {
            let out = CGMutablePath()
            out.addRect(f.insetBy(dx: -1, dy: -1).union(sheet.insetBy(dx: -1, dy: -1))); out.addRect(sheet)
            ctx.addPath(out); ctx.fillPath(using: .evenOdd)
        }
        guard let d = ctx.data else { return nil }
        let bytes = [UInt8](UnsafeRawBufferPointer(start: d, count: m.width * m.height))
        guard bytes.contains(where: { $0 > 0 }), let png = Mask(bytes, width: m.width, height: m.height)?.png else { return nil }
        var n = self
        n.mask = png
        if let s = seed, !(sheet?.contains(s) ?? true) { n.seed = nil }
        return n
    }

    /// Le remplissage sans les lignes de `a` à `b`, comptées en points de l'image.
    func maskCut(from a: CGFloat, to b: CGFloat) -> Annotation? {
        let f = frame
        guard let m = mask.flatMap(Mask.of), f.height > 0 else { return nil }
        func line(_ v: CGFloat) -> Int { max(0, min(m.height, Int(((v - f.minY) / f.height * CGFloat(m.height)).rounded()))) }
        let i = line(a), j = max(i, line(b)), gone = CGFloat(j - i) / CGFloat(m.height) * f.height
        guard let png = Mask(Array(m.bytes[..<(i * m.width)] + m.bytes[(j * m.width)...]), width: m.width, height: m.height - (j - i))?.png else { return nil }
        var n = self
        let top = f.minY <= a ? f.minY : f.minY >= b ? f.minY - (b - a) : a
        n.start = CGPoint(x: f.minX, y: top); n.end = CGPoint(x: f.maxX, y: top + f.height - gone)
        n.mask = png
        n.seed = nil // le point de départ a pu disparaître avec la bande
        return n
    }
}

/// Recherche des pixels d'une même couleur.
enum Flood {
    struct Result { let mask: [UInt8], x: Int, y: Int, width: Int, height: Int }

    /// `px` : quatre octets par pixel, sans marge en fin de ligne. Le pixel de départ est toujours pris.
    static func run(_ px: UnsafePointer<UInt8>, width w: Int, height h: Int, x: Int, y: Int, tolerance: Int, everywhere: Bool) -> Result {
        let s = (y * w + x) * 4, c0 = Int(px[s]), c1 = Int(px[s + 1]), c2 = Int(px[s + 2]), c3 = Int(px[s + 3])
        /// Écart de couleur avec le point de départ, transparence comprise.
        func far(_ i: Int) -> Int {
            let o = i * 4
            return max(max(abs(Int(px[o]) - c0), abs(Int(px[o + 1]) - c1)), max(abs(Int(px[o + 2]) - c2), abs(Int(px[o + 3]) - c3)))
        }
        var x0 = x, x1 = x, y0 = y, y1 = y
        var all = [UInt8](repeating: 0, count: w * h)
        return all.withUnsafeMutableBufferPointer { m in
            if everywhere {
                for j in 0..<h { for i in 0..<w where far(j * w + i) <= tolerance {
                    m[j * w + i] = 255
                    x0 = min(x0, i); x1 = max(x1, i); y0 = min(y0, j); y1 = max(y1, j)
                } }
            } else {
                // Ligne par ligne : bien plus court que pixel par pixel sur un grand fond uni.
                var todo = [(x, y)]
                while let (i, j) = todo.popLast() {
                    let row = j * w
                    guard m[row + i] == 0 else { continue }
                    var l = i, r = i
                    while l > 0, m[row + l - 1] == 0, far(row + l - 1) <= tolerance { l -= 1 }
                    while r < w - 1, m[row + r + 1] == 0, far(row + r + 1) <= tolerance { r += 1 }
                    for k in l...r { m[row + k] = 255 }
                    x0 = min(x0, l); x1 = max(x1, r); y0 = min(y0, j); y1 = max(y1, j)
                    for n in [j - 1, j + 1] where n >= 0 && n < h {
                        var inside = false
                        for k in l...r {
                            let ok = m[n * w + k] == 0 && far(n * w + k) <= tolerance
                            if ok, !inside { todo.append((k, n)) }
                            inside = ok
                        }
                    }
                }
            }
            // Bord des lettres et des courbes : la couleur y entre un peu, selon ce qu'il reste de l'ancienne. Sinon, un liseré apparaît.
            x0 = max(0, x0 - 1); y0 = max(0, y0 - 1); x1 = min(w - 1, x1 + 1); y1 = min(h - 1, y1 + 1)
            for j in y0...y1 { for i in x0...x1 where m[j * w + i] == 0 {
                var near = false, most = 1
                for b in max(0, j - 1)...min(h - 1, j + 1) { for a in max(0, i - 1)...min(w - 1, i + 1) {
                    if m[b * w + a] == 255 { near = true }
                    most = max(most, far(b * w + a))
                } }
                if near { m[j * w + i] = UInt8(254 * (most - far(j * w + i)) / most) }
            } }
            let width = x1 - x0 + 1, height = y1 - y0 + 1
            var out = [UInt8]()
            out.reserveCapacity(width * height)
            for j in y0...y1 { out.append(contentsOf: m[(j * w + x0)...(j * w + x1)]) }
            return Result(mask: out, x: x0, y: y0, width: width, height: height)
        }
    }
}
