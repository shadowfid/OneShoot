import AppKit

/// Une diapositive : son texte et son allure restent avec le fichier qui la montre, pour la modifier plus tard.
public struct Slide: Codable, Equatable, Sendable {
    public enum Layout: String, CaseIterable, Sendable { case title, chapter, points, columns, quote, end }
    /// Par leur nom : une version plus ancienne remplace celles qu'elle ne connaît pas.
    public var kind: String, ink: String
    public var title: String, text: String
    /// Image PNG, réduite.
    public var logo: Data?
    public var layout: Layout { get { Layout(rawValue: kind) ?? .title } set { kind = newValue.rawValue } }
    public var tint: Backdrop.Tint { get { Backdrop.Tint(rawValue: ink) ?? .navy } set { ink = newValue.rawValue } }
    public init(_ layout: Layout, title: String? = nil, text: String? = nil, tint: Backdrop.Tint = .navy, logo: Data? = nil) {
        kind = layout.rawValue; ink = tint.rawValue; self.logo = logo
        self.title = title ?? layout.sample.0; self.text = text ?? layout.sample.1
    }
    /// Durée proposée, en secondes.
    public static let usual = 5.0

    /// Réduit un logo : inutile de garder une affiche.
    public static func logo(_ i: CGImage) -> Data? {
        let k = min(1, 600 / CGFloat(max(i.width, i.height))), w = max(1, Int(CGFloat(i.width) * k)), h = max(1, Int(CGFloat(i.height) * k))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage().flatMap { Renderer.pngData($0, scale: 1) }
    }

    /// Clarté moyenne d'une image détourée, de 0 à 1 ; rien si elle est pleine : elle porte alors son propre fond.
    static func lightness(_ i: CGImage) -> Double? {
        let n = 48
        var p = [UInt8](repeating: 0, count: n * n * 4)
        guard let ctx = CGContext(data: &p, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(i, in: CGRect(x: 0, y: 0, width: n, height: n))
        var light = 0.0, seen = 0.0
        for k in stride(from: 0, to: p.count, by: 4) { light += 0.3 * Double(p[k]) + 0.59 * Double(p[k + 1]) + 0.11 * Double(p[k + 2]); seen += Double(p[k + 3]) }
        guard seen > 0, seen < Double(n * n) * 255 * 0.97 else { return nil }
        return light / seen
    }

    /// Dessine la diapositive à cette taille, en pixels.
    public func image(width: Int, height: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let w = CGFloat(width), h = CGFloat(height), u = min(w / 760, h / 720)
        ctx.translateBy(x: 0, y: h); ctx.scaleBy(x: 1, y: -1)
        let (from, to) = Backdrop(tint: tint).colors
        if let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [from.cgColor(), to.cgColor()] as CFArray, locations: [0, 1]) { ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: w, y: h), options: []) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        defer { NSGraphicsContext.restoreGraphicsState() }

        let dark = tint == .navy || tint == .red || tint == .blue
        let strong = dark ? NSColor.white : NSColor(srgbRed: 0.055, green: 0.133, blue: 0.188, alpha: 1), soft = strong.withAlphaComponent(0.82)
        let accent = tint == .red || tint == .blue ? NSColor.white : NSColor(srgbRed: 0.902, green: 0.224, blue: 0.275, alpha: 1)
        let side = min(96 * u, w * 0.09), area = CGRect(x: side, y: 72 * u, width: w - 2 * side, height: h - 144 * u)
        let title = self.title.trimmingCharacters(in: .whitespacesAndNewlines), text = self.text.trimmingCharacters(in: .whitespacesAndNewlines)

        /// Un texte réduit jusqu'à tenir dans sa place.
        func fit(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight, _ color: NSColor, _ width: CGFloat, _ tall: CGFloat, centered: Bool = false) -> (NSAttributedString, CGFloat) {
            var z = size * u
            while true {
                let p = NSMutableParagraphStyle()
                p.alignment = centered ? .center : .natural; p.lineSpacing = z * 0.12
                let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: z, weight: weight), .foregroundColor: color, .paragraphStyle: p])
                // Un mot plus large que la place serait coupé en deux : on réduit aussi pour lui.
                let word = s.split(whereSeparator: \.isWhitespace).map { NSAttributedString(string: String($0), attributes: [.font: NSFont.systemFont(ofSize: z, weight: weight)]).size().width }.max() ?? 0
                let box = ceil(a.boundingRect(with: CGSize(width: width, height: 100_000), options: [.usesLineFragmentOrigin]).height)
                if s.isEmpty { return (a, 0) }
                if (box <= tall && word <= width) || z < 7 * u { return (a, min(box, tall)) }
                z *= 0.93
            }
        }
        func put(_ t: (NSAttributedString, CGFloat), _ x: CGFloat, _ y: CGFloat, _ width: CGFloat) { t.0.draw(with: CGRect(x: x, y: y, width: width, height: t.1), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]) }
        func bar(_ x: CGFloat, _ y: CGFloat) { accent.setFill(); NSBezierPath(roundedRect: CGRect(x: x, y: y, width: 64 * u, height: 6 * u), xRadius: 3 * u, yRadius: 3 * u).fill() }
        let mark = logo.flatMap { Renderer.open($0)?.image }
        func sign(_ box: CGRect, centered: Bool, right: Bool = false) {
            guard let mark else { return }
            let k = min(box.width / CGFloat(mark.width), box.height / CGFloat(mark.height)), s = CGSize(width: CGFloat(mark.width) * k, height: CGFloat(mark.height) * k)
            let r = CGRect(x: centered ? box.midX - s.width / 2 : right ? box.maxX - s.width : box.minX, y: box.midY - s.height / 2, width: s.width, height: s.height)
            // Un logo de la teinte du fond ne se verrait pas : il se pose sur une plaque.
            if let l = Self.lightness(mark), dark ? l < 0.55 : l > 0.8 {
                let pad = r.height * 0.22
                (dark ? NSColor.white : NSColor(srgbRed: 0.055, green: 0.133, blue: 0.188, alpha: 1)).setFill()
                NSBezierPath(roundedRect: r.insetBy(dx: -pad, dy: -pad), xRadius: pad, yRadius: pad).fill()
            }
            ctx.saveGState(); ctx.interpolationQuality = .high
            ctx.translateBy(x: r.minX, y: r.maxY); ctx.scaleBy(x: 1, y: -1)
            ctx.draw(mark, in: CGRect(origin: .zero, size: r.size)); ctx.restoreGState()
        }
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }

        switch layout {
        case .title, .end:
            let center = layout == .end, high = mark == nil ? 0 : 84 * u, gap = mark == nil ? 0 : 36 * u
            let a = fit(title, 68, .bold, strong, area.width, area.height * 0.5, centered: center), b = fit(text, 30, .regular, soft, area.width, area.height * 0.22, centered: center)
            var y = area.midY - (high + gap + a.1 + 62 * u + b.1) / 2
            sign(CGRect(x: area.minX, y: y, width: center ? area.width : min(area.width, 420 * u), height: high), centered: center)
            y += high + gap
            put(a, area.minX, y, area.width); y += a.1 + 28 * u
            bar(center ? area.midX - 32 * u : area.minX, y); y += 34 * u
            put(b, area.minX, y, area.width)
        case .chapter:
            let a = fit(text, 28, .semibold, accent == .white ? soft : accent, area.width, area.height * 0.2), b = fit(title, 60, .bold, strong, area.width - 40 * u, area.height * 0.6)
            let y = area.midY - (a.1 + 16 * u + b.1) / 2
            accent.setFill(); NSBezierPath(roundedRect: CGRect(x: area.minX, y: y, width: 8 * u, height: a.1 + 16 * u + b.1), xRadius: 4 * u, yRadius: 4 * u).fill()
            put(a, area.minX + 40 * u, y, area.width - 40 * u); put(b, area.minX + 40 * u, y + a.1 + 16 * u, area.width - 40 * u)
        case .points:
            let a = fit(title, 48, .bold, strong, area.width, area.height * 0.3)
            put(a, area.minX, area.minY, area.width); bar(area.minX, area.minY + a.1 + 18 * u)
            let items = lines.filter { !$0.isEmpty }, top = area.minY + a.1 + 60 * u, room = area.maxY - top - (mark == nil ? 0 : 56 * u)
            // Tous à la même taille : celle qui les fait tenir ensemble.
            var size: CGFloat = 32, made: [(NSAttributedString, CGFloat)] = []
            while true {
                made = items.map { fit($0, size, .regular, strong, area.width - 40 * u, 100_000) }
                if made.map({ $0.1 + size * 0.6 * u }).reduce(0, +) <= room || size < 8 { break }
                size *= 0.93
            }
            var y = top
            for m in made where y < area.maxY {
                accent.setFill(); NSBezierPath(ovalIn: CGRect(x: area.minX, y: y + size * 0.42 * u, width: size * 0.36 * u, height: size * 0.36 * u)).fill()
                put(m, area.minX + 40 * u, y, area.width - 40 * u)
                y += m.1 + size * 0.6 * u
            }
        case .columns:
            let a = fit(title, 48, .bold, strong, area.width, area.height * 0.3)
            put(a, area.minX, area.minY, area.width); bar(area.minX, area.minY + a.1 + 18 * u)
            // Une ligne vide sépare les deux colonnes ; la première ligne de chacune est son titre.
            let cut = lines.firstIndex(of: "") ?? lines.count, sides = [Array(lines[..<cut]), lines[min(cut + 1, lines.count)...].filter { !$0.isEmpty }]
            let top = area.minY + a.1 + 60 * u, tall = w < h, gap = 28 * u, room = area.maxY - top - (mark == nil ? 0 : 56 * u)
            let cell = tall ? CGSize(width: area.width, height: (room - gap) / 2) : CGSize(width: (area.width - gap) / 2, height: room)
            let pad = 28 * u, inner = cell.width - 2 * pad
            let made = sides.map { s in
                let head = fit(s.first ?? "", 30, .bold, strong, inner, cell.height * 0.3)
                return (head, fit(s.dropFirst().joined(separator: "\n"), 26, .regular, soft, inner, max(10, cell.height - 2 * pad - head.1 - 14 * u)))
            }
            // Des cartes à la taille du texte le plus long.
            let high = min(cell.height, max(150 * u, made.map { $0.0.1 + $0.1.1 }.max()! + 2 * pad + 14 * u))
            for (i, m) in made.enumerated() {
                let r = CGRect(x: area.minX + (tall ? 0 : CGFloat(i) * (cell.width + gap)), y: top + (tall ? CGFloat(i) * (high + gap) : 0), width: cell.width, height: high)
                strong.withAlphaComponent(0.09).setFill(); NSBezierPath(roundedRect: r, xRadius: 16 * u, yRadius: 16 * u).fill()
                put(m.0, r.minX + pad, r.minY + pad, inner); put(m.1, r.minX + pad, r.minY + pad + m.0.1 + 14 * u, inner)
            }
        case .quote:
            let q = fit("“", 150, .heavy, accent, 200 * u, 180 * u), a = fit(title, 46, .medium, strong, area.width, area.height * 0.55), b = fit(text, 26, .regular, soft, area.width, area.height * 0.15)
            let y = area.midY - (90 * u + a.1 + 26 * u + b.1) / 2
            put(q, area.minX - 6 * u, y - 30 * u, 200 * u); put(a, area.minX, y + 90 * u, area.width); put(b, area.minX, y + 90 * u + a.1 + 26 * u, area.width)
        }
        if layout != .title, layout != .end { sign(CGRect(x: area.minX, y: h - 72 * u, width: area.width, height: 40 * u), centered: false, right: true) }
        return ctx.makeImage()
    }
}

extension Slide.Layout {
    /// Texte d'exemple, à remplacer.
    public var sample: (String, String) {
        switch self {
        case .title: (tr("Titre de la vidéo"), tr("Ce que l’on va apprendre"))
        case .chapter: (tr("Nom du chapitre"), tr("Étape 1"))
        case .points: (tr("Au programme"), tr("Premier point\nDeuxième point\nTroisième point"))
        case .columns: (tr("Avant et après"), tr("Avant\nCe qui posait problème\n\nAprès\nCe qui a changé"))
        case .quote: (tr("Une phrase à retenir"), tr("Son auteur"))
        case .end: (tr("Merci !"), tr("Une question ? Écrivez-nous"))
        }
    }
}

/// Modèle de démarrage : des diapositives déjà en ordre, avec la place de ce qu'il reste à filmer.
public enum Starter: String, CaseIterable, Sendable {
    case tutorial, demo, training, answer
    /// Chaque diapositive, et le nom du repère posé juste après elle quand il y a quelque chose à filmer.
    public var plan: [(slide: Slide, film: String?)] {
        switch self {
        case .tutorial: [(Slide(.title, title: tr("Comment faire…"), text: tr("Le résultat en une phrase")), nil), (Slide(.points), nil), (Slide(.chapter, title: tr("Première étape")), tr("Filmer l’étape 1")), (Slide(.chapter, title: tr("Deuxième étape"), text: tr("Étape 2")), tr("Filmer l’étape 2")), (Slide(.end, title: tr("C’est terminé"), text: tr("Une question ? Écrivez-nous")), nil)]
        case .demo: [(Slide(.title, title: tr("Nom du produit"), text: tr("Ce qu’il change pour vous")), nil), (Slide(.columns), tr("Filmer la démonstration")), (Slide(.quote), nil), (Slide(.end), nil)]
        case .training: [(Slide(.title, title: tr("Titre de la formation"), text: tr("Module 1")), nil), (Slide(.points, title: tr("Objectifs")), nil), (Slide(.chapter, text: tr("Partie 1")), tr("Filmer la partie 1")), (Slide(.points, title: tr("À retenir")), nil), (Slide(.end, title: tr("Fin du module"), text: tr("Rendez-vous au prochain")), nil)]
        case .answer: [(Slide(.title, title: tr("Votre question"), text: tr("La réponse en images")), tr("Filmer la réponse")), (Slide(.end), nil)]
        }
    }
}

extension VideoEdit {
    /// Glisse des passages à ce moment, et rend l'endroit où ils commencent.
    @discardableResult public mutating func insert(_ new: [Clip], at t: Double) -> Double {
        if t > 0.001, t < filmLength - 0.001 { split(at: t) }
        let k = (0...clips.count).min { abs(offset($0) - t) < abs(offset($1) - t) } ?? clips.count, at = offset(k)
        clips.insert(contentsOf: new, at: k)
        return at
    }
    /// Tout ce qui tenait à un fichier tient maintenant à un autre, de même durée.
    public mutating func swap(_ old: UUID, for new: UUID) {
        for i in clips.indices where clips[i].media == old { clips[i].media = new }
        for i in pieces.indices where pieces[i].media == old { pieces[i].media = new }
        for i in notes.indices where notes[i].media == old { notes[i].media = new }
        for i in zooms.indices where zooms[i].media == old { zooms[i].media = new }
        for i in captions.indices where captions[i].media == old { captions[i].media = new }
        for i in markers.indices { if markers[i].media == old { markers[i].media = new }; if markers[i].tail?.media == old { markers[i].tail?.media = new } }
    }
}

/// Les pages d'une présentation enregistrée en PDF.
public enum Deck {
    public static let most = 200
    /// Une page, aussi grande que possible dans cette place, sur du blanc.
    public static func page(_ n: Int, of d: CGPDFDocument, in room: CGSize) -> CGImage? {
        guard let p = d.page(at: n) else { return nil }
        let box = p.getBoxRect(.cropBox), turned = p.rotationAngle % 180 != 0, size = turned ? CGSize(width: box.height, height: box.width) : box.size
        guard size.width > 0, size.height > 0 else { return nil }
        let k = min(room.width / size.width, room.height / size.height), w = Int((size.width * k / 2).rounded()) * 2, h = Int((size.height * k / 2).rounded()) * 2
        guard w > 1, h > 1, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(.white); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.interpolationQuality = .high
        ctx.scaleBy(x: CGFloat(w) / size.width, y: CGFloat(h) / size.height)
        ctx.concatenate(p.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: size), rotate: 0, preserveAspectRatio: true))
        ctx.clip(to: box); ctx.drawPDFPage(p)
        return ctx.makeImage()
    }
}
