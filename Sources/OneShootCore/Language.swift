import Foundation

/// Langue de l'interface. Le code porte les textes français ; `English.words` en donne la traduction.
public enum Language: String, CaseIterable, Sendable {
    case fr, en
    /// Changée seulement depuis le fil principal, quand l'utilisateur choisit.
    nonisolated(unsafe) public static var current = Language.fr
    public static var locale: Locale { Locale(identifier: current == .fr ? "fr_FR" : "en_US") }
    public static var comma: String { current == .fr ? "," : "." }
    /// Son nom, dans sa propre langue.
    public var name: String { self == .fr ? "Français" : "English" }

    /// Langue à l'ouverture : celle qu'on a choisie, sinon celle du Mac. Une bibliothèque d'avant ce choix reste en français.
    public static func initial(saved: String?, mac: [String], known: Bool) -> Language {
        if let l = saved.flatMap(Language.init) { return l }
        return known || mac.first?.lowercased().hasPrefix("fr") == true ? .fr : .en
    }
}

/// Une phrase française et ses valeurs, gardées à part pour la traduire.
public struct Phrase: ExpressibleByStringInterpolation, Sendable {
    let key: String, values: [String]
    public init(stringLiteral v: String) { key = v; values = [] }
    public init(stringInterpolation i: Parts) { key = i.key; values = i.values }
    public struct Parts: StringInterpolationProtocol {
        var key = "", values: [String] = []
        public init(literalCapacity: Int, interpolationCount: Int) {}
        public mutating func appendLiteral(_ s: String) { key += s }
        public mutating func appendInterpolation<T>(_ v: T) { values.append(String(describing: v)); key += "{\(values.count)}" }
    }
    func text(_ l: Language) -> String {
        var out = l == .en ? English.words[key] ?? key : key
        guard !values.isEmpty else { return out }
        // De gauche à droite, en une passe : une valeur qui contient « {1} » n'est pas remplacée à son tour.
        var done = ""
        while let r = out.range(of: "\\{[0-9]+\\}", options: .regularExpression) {
            done += out[..<r.lowerBound]
            let i = (Int(out[r].dropFirst().dropLast()) ?? 0) - 1
            done += values.indices.contains(i) ? values[i] : ""
            out = String(out[r.upperBound...])
        }
        return done + out
    }
}
/// Le texte dans la langue choisie.
public func tr(_ p: Phrase) -> String { p.text(Language.current) }
