import Foundation
import OneShootCore

/// Ce qui part dans le presse-papiers après une capture.
enum Copies: String, Codable, CaseIterable {
    case none, image, text
    var label: String {
        switch self { case .none: return "Rien"; case .image: return "L’image"; case .text: return "Le texte lu dedans" }
    }
}

/// Tout ce qui se choisit avant une capture.
struct Recipe: Codable, Equatable {
    var mode = CaptureMode.interactive
    var vignette = false, pointer = false
    var copies = Copies.image
    var timer = CaptureTimer()
    /// Fond posé autour de l'image ; aucun s'il est absent.
    var backdrop: Backdrop.Tint?
}

extension Recipe {
    /// Un réglage ajouté plus tard ne doit pas faire perdre les préréglages déjà enregistrés.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        mode = try c.decodeIfPresent(CaptureMode.self, forKey: .mode) ?? mode
        vignette = try c.decodeIfPresent(Bool.self, forKey: .vignette) ?? vignette
        pointer = try c.decodeIfPresent(Bool.self, forKey: .pointer) ?? pointer
        copies = try c.decodeIfPresent(Copies.self, forKey: .copies) ?? copies
        timer = try c.decodeIfPresent(CaptureTimer.self, forKey: .timer) ?? timer
        backdrop = try c.decodeIfPresent(Backdrop.Tint.self, forKey: .backdrop)
    }

    /// Nom proposé pour un préréglage.
    var title: String {
        var t = mode.label
        if copies == .text { t += " + copier le texte" }
        if timer.on { t += " dans \(timer.seconds) s" }
        if let backdrop { t += ", fond \(backdrop.label.lowercased())" }
        return t
    }
}

/// Réglages de capture gardés sous un nom, à lancer d'un clic ou avec leur propre raccourci.
struct Preset: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var recipe: Recipe

    static let starters = [
        Preset(name: "Zone + copier le texte", recipe: Recipe(copies: .text)),
        Preset(name: "Zone avec fond marine", recipe: Recipe(backdrop: .navy)),
        Preset(name: "Plein écran dans 5 s", recipe: Recipe(mode: .fullScreen, timer: CaptureTimer(on: true, seconds: 5))),
        Preset(name: "Page longue", recipe: Recipe(mode: .scrolling)),
    ]
    static let most = 20
}

extension Backdrop.Tint {
    var label: String { switch self { case .navy: "Marine"; case .red: "Rouge"; case .blue: "Bleu"; case .light: "Gris clair"; case .white: "Blanc" } }
}
