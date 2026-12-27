import CoreGraphics
import CoreML
import Foundation
import os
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

    /// Texte visible : dans la feuille, et pas sous un floutage. Avec une zone, seulement ce qu'elle contient.
    public func visibleText(_ state: EditState, in zone: CGRect? = nil) -> String {
        visibleLines(state, in: zone).map(\.text).joined(separator: "\n")
    }

    func visibleLines(_ state: EditState, in zone: CGRect? = nil) -> [Line] {
        let blurs = state.annotations.filter { $0.kind == .pixelate && $0.blur != .shade }, around = blurs.filter(\.outside)
        let seen = lines.filter { l in
            let c = CGPoint(x: l.box.midX, y: l.box.midY)
            return state.crop?.contains(c) != false && !blurs.contains { !$0.outside && $0.blurArea.contains(c) }
                && (around.isEmpty || around.contains { $0.blurArea.contains(c) })
        }
        guard let zone else { return seen }
        // Une ligne compte si la zone en couvre la moitié ; sinon, on prend celles qu'elle touche.
        let touched = seen.filter { $0.box.midY >= zone.minY && $0.box.midY <= zone.maxY && $0.box.intersects(zone) }
        let most = touched.filter { $0.box.intersection(zone).width >= $0.box.width / 2 }
        return most.isEmpty ? touched : most
    }

    /// Le texte visible, rangé en lignes et en colonnes. `nil` s'il ne forme pas un tableau.
    public func table(_ state: EditState, in zone: CGRect? = nil) -> [[String]]? {
        let all = visibleLines(state, in: zone).sorted { $0.box.midY < $1.box.midY }
        guard all.count >= 4 else { return nil }
        // Colonnes : les textes qui se chevauchent en largeur vont ensemble.
        var columns: [ClosedRange<CGFloat>] = []
        for b in all.map(\.box).sorted(by: { $0.minX < $1.minX }) {
            if let last = columns.last, b.minX <= last.upperBound { columns[columns.count - 1] = last.lowerBound...max(last.upperBound, b.maxX) }
            else { columns.append(b.minX...b.maxX) }
        }
        guard columns.count >= 2 else { return nil }
        // Rangées de texte : tout ce qui est à la même hauteur.
        var rows: [(lines: [Line], box: CGRect)] = []
        for l in all {
            if let last = rows.last, let first = last.lines.first, l.box.midY - first.box.midY < min(l.box.height, first.box.height) / 2 {
                rows[rows.count - 1] = (last.lines + [l], last.box.union(l.box))
            } else { rows.append(([l], l.box)) }
        }
        // Un tableau aéré a des textes sur plusieurs lignes : seul un grand écart y sépare deux rangées.
        let height = all.map(\.box.height).sorted()[all.count / 2]
        let wide = zip(rows, rows.dropFirst()).map { $1.box.minY - $0.box.maxY > height * 0.6 }
        let far = wide.filter { $0 }.count, partial = rows.filter { $0.lines.count < columns.count }.count
        let airy = far * 4 >= wide.count || (far > 0 && partial * 3 >= rows.count)
        var groups: [[Line]] = []
        for (i, r) in rows.enumerated() {
            if i > 0, airy, !wide[i - 1] { groups[groups.count - 1] += r.lines } else { groups.append(r.lines) }
        }
        guard groups.count >= 2 else { return nil }
        return groups.map { g in
            columns.map { c in
                g.filter { c.contains($0.box.midX) }.map { $0.text.replacingOccurrences(of: "\t", with: " ") }.joined(separator: " ")
            }
        }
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

    enum Way: CaseIterable { case processor, system, fast }

    /// Le processeur d'abord : la puce neuronale prépare son modèle à la première lecture, parfois pendant plus d'une minute,
    /// et peut échouer. Si une façon de lire échoue, on essaie la suivante.
    static func recognize(_ image: CGImage, ways: [Way] = Way.allCases, perform: (VNRecognizeTextRequest, Way) throws -> Void = { _, _ in }) throws -> VNRecognizeTextRequest {
        var failure: Error = CocoaError(.featureUnsupported)
        for way in ways {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = way == .fast ? .fast : .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = ["fr-FR", "en-US"]
            do {
                if way == .processor {
                    for (stage, devices) in try request.supportedComputeStageDevices {
                        if let cpu = devices.first(where: { if case .cpu = $0 { true } else { false } }) { request.setComputeDevice(cpu, for: stage) }
                    }
                }
                try perform(request, way)
                try VNImageRequestHandler(cgImage: image).perform([request])
                return request
            } catch {
                failure = error
                Logger(subsystem: "local.oneshoot.app", category: "lecture").error("Lecture du texte (\(String(describing: way), privacy: .public)) : \(String(describing: error), privacy: .public)")
            }
        }
        throw failure
    }

    private static func readPart(_ image: CGImage, scale: CGFloat) throws -> Reading {
        let request = try recognize(image)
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
