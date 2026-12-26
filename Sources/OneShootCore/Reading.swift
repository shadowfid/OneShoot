import CoreGraphics
import Foundation
import Vision

/// Texte lu dans une capture. La lecture se fait sur le Mac : rien n'est envoyé ailleurs.
public struct Reading: Codable, Equatable, Sendable {
    public struct Line: Codable, Equatable, Sendable {
        public var text: String
        /// En points, origine en haut à gauche de l'image d'origine, comme les annotations.
        public var box: CGRect
    }
    public var lines: [Line] = []
    /// Endroits où se trouvent des e-mails, téléphones, IBAN ou numéros de carte.
    public var sensitive: [CGRect] = []

    public init() {}

    /// À augmenter quand la lecture change : les captures déjà lues le sont alors de nouveau.
    static let version = 1

    public var text: String { lines.map(\.text).joined(separator: "\n") }

    /// Texte visible : dans la feuille, et pas sous un floutage.
    public func visibleText(_ state: EditState) -> String {
        let blurs = state.annotations.filter { $0.kind == .pixelate && $0.blur != .shade }, around = blurs.filter(\.outside)
        return lines.filter { l in
            let c = CGPoint(x: l.box.midX, y: l.box.midY)
            return state.crop?.contains(c) != false && !blurs.contains { !$0.outside && $0.blurArea.contains(c) }
                && (around.isEmpty || around.contains { $0.blurArea.contains(c) })
        }.map(\.text).joined(separator: "\n")
    }

    public static func read(_ image: CGImage, scale: CGFloat) throws -> Reading {
        // Une page longue serait trop réduite pour être lue d'un coup : on la lit par morceaux qui se recouvrent.
        let part = 3000, overlap = 300
        guard image.height > part + overlap else { return try readPart(image, scale: scale) }
        var out = Reading(), y = 0
        while y < image.height {
            let h = min(part, image.height - y), last = y + h >= image.height
            guard let piece = image.cropping(to: CGRect(x: 0, y: y, width: image.width, height: h)) else { break }
            let found = try readPart(piece, scale: scale)
            // Chaque ligne n'est gardée que dans un morceau, celui où elle est loin du bord.
            let from = y == 0 ? -1 : CGFloat(overlap / 2) / scale, to = last ? .infinity : CGFloat(h - overlap / 2) / scale
            func kept(_ r: CGRect) -> Bool { r.midY >= from && r.midY < to }
            let dy = CGFloat(y) / scale
            out.lines += found.lines.filter { kept($0.box) }.map { Line(text: $0.text, box: $0.box.offsetBy(dx: 0, dy: dy)) }
            out.sensitive += found.sensitive.filter(kept).map { $0.offsetBy(dx: 0, dy: dy) }
            if last { break }
            y += part - overlap
        }
        return out
    }

    private static func readPart(_ image: CGImage, scale: CGFloat) throws -> Reading {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["fr-FR", "en-US"]
        try VNImageRequestHandler(cgImage: image).perform([request])
        let size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        // Vision compte de 0 à 1, depuis le bas.
        func points(_ r: CGRect) -> CGRect {
            CGRect(x: r.minX * size.width, y: (1 - r.maxY) * size.height, width: r.width * size.width, height: r.height * size.height)
        }
        var out = Reading()
        for found in request.results ?? [] {
            guard let best = found.topCandidates(1).first else { continue }
            out.lines.append(Line(text: best.string, box: points(found.boundingBox)))
            for range in sensitiveRanges(in: best.string) {
                let box = (try? best.boundingBox(for: range))?.boundingBox ?? found.boundingBox
                out.sensitive.append(points(box).insetBy(dx: -3, dy: -2))
            }
        }
        return out
    }

    private static let patterns = [
        #"[A-Z0-9._%+-]+ ?@ ?[A-Z0-9-]+(?:\.[A-Z0-9-]+)*\.[A-Z]{2,}"#,          // e-mail
        #"\b[A-Z]{2}\d{2}(?: ?[A-Z0-9]{4}){2,7}(?: ?[A-Z0-9]{1,4})?\b"#,          // IBAN
        #"(?:\+|\b00)\d{1,3}[ .-]?(?:\(0\)[ .-]?)?\d{1,3}(?:[ .-]?\d{2,4}){2,4}\b"#, // téléphone international
        #"\b0\d(?:[ .-]?\d{2}){4}\b"#,                                             // téléphone à dix chiffres
        #"\b\d(?:[ -]?\d){12,18}\b"#,                                              // carte ; après les téléphones, que l'indicatif rend aussi longs
    ].map { try! NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    /// Morceaux d'une ligne à cacher, sans chevauchement.
    public static func sensitiveRanges(in s: String) -> [Range<String.Index>] {
        var out: [Range<String.Index>] = []
        for p in patterns {
            for m in p.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
                guard let r = Range(m.range, in: s), !out.contains(where: { $0.overlaps(r) }) else { continue }
                // Un IBAN contient des chiffres : une phrase en capitales n'en est pas un.
                if p === patterns[1], s[r].filter(\.isNumber).count < 10 { continue }
                out.append(r)
            }
        }
        return out
    }
}

private struct SavedReading: Codable {
    var version: Int; var reading: Reading
    /// Captures posées au moment de la lecture ; absentes le plus souvent.
    var pictures: [Annotation]?
}

extension CaptureStore {
    private func readingURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("texte.json") }

    /// Lecture déjà faite, s'il y en a une à jour.
    public func reading(_ id: UUID) -> Reading? {
        guard let d = try? Data(contentsOf: readingURL(id)), let s = try? JSONDecoder().decode(SavedReading.self, from: d),
              s.version == Reading.version else { return nil }
        return s.reading
    }

    /// La même, seulement si les captures posées n'ont pas bougé depuis.
    public func reading(_ rec: CaptureRecord) -> Reading? {
        guard let d = try? Data(contentsOf: readingURL(rec.id)), let s = try? JSONDecoder().decode(SavedReading.self, from: d),
              s.version == Reading.version, (s.pictures ?? []) == rec.state.pictures else { return nil }
        return s.reading
    }

    /// Lit la capture et garde le résultat à côté de l'image. `nil` si l'image a disparu ou reste illisible.
    public func read(_ rec: CaptureRecord) -> Reading? {
        if let r = reading(rec) { return r }
        // Les captures posées se lisent avec l'image, là où elles sont.
        guard let image = original(rec.id), let f = rec.state.flattened(into: image, scale: rec.scale), var r = try? Reading.read(f.image, scale: rec.scale) else { return nil }
        if f.origin != .zero {
            r.lines = r.lines.map { Reading.Line(text: $0.text, box: $0.box.offsetBy(dx: f.origin.x, dy: f.origin.y)) }
            r.sensitive = r.sensitive.map { $0.offsetBy(dx: f.origin.x, dy: f.origin.y) }
        }
        let placed = rec.state.pictures
        if FileManager.default.fileExists(atPath: folder(rec.id).path) {
            try? JSONEncoder().encode(SavedReading(version: Reading.version, reading: r, pictures: placed.isEmpty ? nil : placed)).write(to: readingURL(rec.id), options: .atomic)
        }
        return r
    }
}
