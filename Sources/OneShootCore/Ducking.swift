import Foundation

/// Volume d'une musique de fond : entier, puis plus bas pendant les paroles.
public struct Ducking: Equatable, Sendable {
    /// Part du volume gardée pendant les paroles, durée de la descente avant elles et de la remontée après.
    public static let usual = 0.25, down = 0.3, up = 0.7
    /// Moments où l'on parle, dans l'ordre.
    public let speech: [ClosedRange<Double>]
    public let low: Double
    /// Deux paroles proches n'en font qu'une : la musique ne remonte pas entre deux phrases.
    public init(_ speech: [ClosedRange<Double>], low: Double = usual) {
        self.low = max(0, min(1, low))
        self.speech = speech.reduce(into: []) { out, r in
            if let l = out.last, r.lowerBound - l.upperBound < Self.down + Self.up + 0.5 { out[out.count - 1] = l.lowerBound...max(l.upperBound, r.upperBound) } else { out.append(r) }
        }
    }
    public func level(at t: Double) -> Double {
        var v = 1.0
        for r in speech {
            let k = t < r.lowerBound ? (r.lowerBound - t) / Self.down : t > r.upperBound ? (t - r.upperBound) / Self.up : 0
            v = min(v, low + (1 - low) * min(1, k))
        }
        return v
    }
    /// Moments où la pente change, entre ces deux-là compris.
    public func points(_ a: Double, _ b: Double) -> [Double] {
        [a, b] + speech.flatMap { [$0.lowerBound - Self.down, $0.lowerBound, $0.upperBound, $0.upperBound + Self.up] }.filter { $0 > a && $0 < b }
    }
}

extension VideoEdit {
    /// Moments où l'on entend autre chose que les musiques de fond.
    public func speech(_ waves: [UUID: [[Float]]], rate: Double) -> [ClosedRange<Double>] {
        let h = hearing(waves, rate: rate, long: length, tracks: true)
        guard let limit = Self.limit(h.heard, .normal) else { return [] }
        let blip = Int(0.06 * rate)
        return Self.runs(h.heard.map { $0 > limit }, of: true).filter { $0.count > blip }.map { Double($0.lowerBound) / rate...Double($0.upperBound) / rate }
    }
}
