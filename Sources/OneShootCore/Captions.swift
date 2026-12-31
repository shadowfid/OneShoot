import AppKit

/// Un sous-titre, attaché à l'image filmée comme une annotation : il suit les coupes.
public struct Caption: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var media: UUID
    /// Temps du fichier d'origine.
    public var start: Double, end: Double
    public var text: String
    public init(media: UUID, start: Double, end: Double, text: String = "") { self.media = media; self.start = start; self.end = end; self.text = text }
}

/// Allure commune à tous les sous-titres d'un montage.
public struct CaptionLook: Codable, Equatable, Sendable {
    public enum Size: String, Codable, CaseIterable, Sendable { case small, medium, large }
    public var size = Size.medium, top = false
    public init(size: Size = .medium, top: Bool = false) { self.size = size; self.top = top }
    private var part: CGFloat { switch size { case .small: 0.038; case .medium: 0.052; case .large: 0.072 } }

    /// Dessine le texte dans l'image, à sa place. L'origine du contexte est en haut à gauche.
    public func draw(_ text: String, in all: CGRect, _ ctx: CGContext) {
        guard let (words, r, pad) = place(text, in: all) else { return }
        ctx.saveGState()
        ctx.setFillColor(CGColor(gray: 0, alpha: 0.72))
        let round = min(pad.height * 1.2, r.height / 2)
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: round, cornerHeight: round, transform: nil)); ctx.fillPath()
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        words.draw(with: r.insetBy(dx: pad.width, dy: pad.height), options: [.usesLineFragmentOrigin])
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
    }
    public func frame(_ text: String, in all: CGRect) -> CGRect? { place(text, in: all)?.1 }

    private func place(_ text: String, in all: CGRect) -> (NSAttributedString, CGRect, CGSize)? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, all.width > 1, all.height > 1 else { return nil }
        // D'après le petit côté : lisible aussi sur une vidéo de téléphone, debout.
        let font = max(6, min(all.width, all.height) * part), pad = CGSize(width: font * 0.6, height: font * 0.28)
        let p = NSMutableParagraphStyle(); p.alignment = .center
        let words = NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: font, weight: .semibold), .foregroundColor: NSColor.white, .paragraphStyle: p])
        let s = words.boundingRect(with: CGSize(width: all.width * 0.86 - pad.width * 2, height: all.height * 0.8), options: [.usesLineFragmentOrigin]).size
        let w = s.width.rounded(.up) + 2 + pad.width * 2, h = s.height.rounded(.up) + pad.height * 2, edge = all.height * 0.05
        return (words, CGRect(x: all.midX - w / 2, y: top ? all.minY + edge : all.maxY - edge - h, width: w, height: h), pad)
    }
}

extension VideoEdit {
    /// Sous-titre à montrer à ce moment du montage ; s'ils se chevauchent, le dernier commencé.
    public func caption(at t: Double) -> Caption? {
        guard t < filmLength + 0.001, let (i, s) = locate(t) else { return nil }
        return captions.filter { $0.media == clips[i].media && $0.start <= s && s < $0.end }.max { $0.start < $1.start }
    }
    /// Moments du montage où chaque sous-titre se voit, dans l'ordre.
    public var lines: [(caption: Caption, from: Double, to: Double)] {
        captions.flatMap { c in spans(c).map { (c, $0.lowerBound, $0.upperBound) } }.sorted { $0.1 < $1.1 }
    }

    /// Ajoute un sous-titre de trois secondes à ce moment, sans recouvrir le suivant. Rien s'il y en a déjà un, ou plus de place.
    public mutating func addCaption(at t: Double) -> UUID? {
        guard t < filmLength - 0.05, caption(at: t) == nil, let (i, s) = locate(t) else { return nil }
        let c = clips[i], next = captions.filter { $0.media == c.media && $0.start > s }.map(\.start).min() ?? .infinity
        let end = min(c.end, next, s + 3 * c.speed)
        guard end - s >= Self.least else { return nil }
        let new = Caption(media: c.media, start: s, end: end)
        captions.append(new)
        return new.id
    }

    /// Ajoute un sous-titre entre deux moments du montage. Il s'arrête à la prochaine coupe ; refusé s'il en recouvrirait un autre.
    public mutating func addCaption(from a: Double, to b: Double, _ text: String) -> Bool {
        guard b > a, a < filmLength - 0.05, let (i, s) = locate(a) else { return false }
        let c = clips[i], end = min(c.end, s + (b - a) * c.speed)
        guard end - s >= Self.least, !captions.contains(where: { $0.media == c.media && $0.start < end - 0.001 && s < $0.end - 0.001 }) else { return false }
        captions.append(Caption(media: c.media, start: s, end: end, text: text))
        return true
    }

    /// Texte au format SRT, que lisent YouTube et les lecteurs vidéo. Vide s'il n'y a rien à dire.
    public var srt: String {
        func stamp(_ t: Double) -> String { let m = Int((max(0, t) * 1000).rounded()); return String(format: "%02d:%02d:%02d,%03d", m / 3_600_000, m / 60_000 % 60, m / 1000 % 60, m % 1000) }
        func clean(_ t: String) -> String { t.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n") } // une ligne vide couperait le sous-titre
        return lines.map { (clean($0.caption.text), $0.from, $0.to) }.filter { !$0.0.isEmpty }.enumerated()
            .map { "\($0.offset + 1)\n\(stamp($0.element.1)) --> \(stamp($0.element.2))\n\($0.element.0)\n" }.joined(separator: "\n")
    }
}

/// Un mot entendu, avec son moment dans le montage.
public struct Word: Equatable, Sendable {
    public var text: String, from: Double, to: Double
    public init(_ text: String, _ from: Double, _ to: Double) { self.text = text; self.from = from; self.to = to }
}

extension VideoEdit {
    /// Regroupe des mots en sous-titres lisibles : une phrase, ou un bout de phrase de deux lignes au plus.
    /// Un sous-titre ne passe jamais une coupe, pour rester avec ses images.
    public func captions(from words: [Word]) -> [Caption] {
        struct Line { var clip: Int, text: String, from: Double, to: Double }
        var lines: [Line] = []
        for w in words where !w.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let mid = (w.from + w.to) / 2
            guard mid < filmLength, let clip = locate(mid)?.index else { continue } // après la vidéo principale, il n'y a plus d'image
            if let l = lines.last, l.clip == clip, w.from - l.to < 0.7, w.to - l.from <= 5, l.text.count + w.text.count <= 74,
               !(l.text.count >= 12 && l.text.last.map { ".?!…".contains($0) } == true) {
                lines[lines.count - 1].text += w.text; lines[lines.count - 1].to = w.to
            } else { lines.append(Line(clip: clip, text: w.text.trimmingCharacters(in: .whitespacesAndNewlines), from: w.from, to: w.to)) }
        }
        return lines.enumerated().compactMap { i, l in
            let c = clips[l.clip], low = offset(l.clip), high = low + c.length
            // Un mot bref reste une seconde à l'écran, si le suivant lui en laisse le temps.
            let next = i + 1 < lines.count && lines[i + 1].clip == l.clip ? max(lines[i + 1].from, l.from) : high
            let a = max(low, l.from), b = min(high, next, max(l.to, a + 1))
            guard b - a >= 0.1 else { return nil }
            return Caption(media: c.media, start: c.start + (a - low) * c.speed, end: c.start + (b - low) * c.speed, text: l.text)
        }
    }
    /// Ajoute ceux qui ne recouvrent aucun sous-titre déjà là, et renvoie leur nombre.
    public mutating func add(_ new: [Caption]) -> Int {
        var n = 0
        for c in new where !captions.contains(where: { $0.media == c.media && $0.start < c.end - 0.01 && $0.end > c.start + 0.01 }) { captions.append(c); n += 1 }
        return n
    }
}
