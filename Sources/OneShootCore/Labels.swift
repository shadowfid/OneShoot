import Foundation

/// Les étiquettes d'Audacity : un fichier texte, une par ligne, « début, fin, nom » séparés par des tabulations.
public enum LabelFile {
    public typealias Line = (from: Double, to: Double, name: String)
    public static func text(_ lines: [Line]) -> String {
        lines.map { l in String(format: "%.6f\t%.6f\t", locale: Locale(identifier: "en_US_POSIX"), l.from, l.to) + l.name.split(whereSeparator: \.isWhitespace).joined(separator: " ") + "\n" }.joined()
    }
    /// Lit ce qui se lit. Les lignes de fréquences, qui commencent par « \\ », et les lignes abîmées sont passées.
    public static func lines(_ text: String) -> [Line] {
        text.split(whereSeparator: \.isNewline).compactMap { row in
            let parts = row.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            // Certains réglages de langue écrivent la virgule des nombres.
            func number(_ i: Int) -> Double? { parts.indices.contains(i) ? Double(parts[i].replacingOccurrences(of: ",", with: ".")).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } : nil }
            guard let a = number(0), let b = number(1), b >= a else { return nil }
            return (a, b, parts.count > 2 ? parts[2] : "")
        }
    }
}

extension VideoEdit {
    /// Étiquettes d'une piste, ou de toutes, au format d'Audacity. Un début et sa fin y sont une région.
    public func labels(on track: UUID? = nil) -> String {
        let pairs = markerTracks.filter { track == nil || $0.id == track }.flatMap { stretches(on: $0.id) }.filter { $0.start.id != $0.end.id }, taken = Set(pairs.flatMap { [$0.start.id, $0.end.id] })
        let all = spots(on: track).filter { !taken.contains($0.marker.id) }.map { ($0.at, $0.to, $0.marker.name) } + pairs.map { ($0.from, $0.to, $0.start.passage) }
        return LabelFile.text(all.sorted { $0.0 < $1.0 }.map { (from: $0.0, to: $0.1, name: $0.2) })
    }
    /// Pose des étiquettes lues sur une nouvelle piste. Ce qui dépasse la fin est coupé, ou laissé de côté. Renvoie la piste et le nombre d'étiquettes.
    public mutating func addLabels(_ lines: [LabelFile.Line], named name: String) -> (track: UUID, count: Int)? {
        let good = lines.filter { $0.from < length }
        guard !good.isEmpty else { return nil }
        let id = addMarkerTrack(), i = markerTracks.count - 1, used = Set(markerTracks.dropLast().map(\.name))
        if !name.isEmpty { markerTracks[i].name = used.contains(name) ? (2...).lazy.map { "\(name) \($0)" }.first { !used.contains($0) }! : name }
        for l in good { _ = addRegion(l.from, min(length, l.to), on: id, name: l.name) }
        return (id, good.count)
    }
}
