import CoreGraphics
import Foundation

/// Dernière zone capturée, gardée d'un lancement à l'autre.
struct LastRegion: Codable, Equatable {
    let display: CGDirectDisplayID
    /// Points, origine en haut à gauche de l'écran.
    let rect: CGRect

    private static let key = "derniereZone"

    static func load(_ defaults: UserDefaults = .standard) -> LastRegion? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(LastRegion.self, from: $0) }
    }
    func save(_ defaults: UserDefaults = .standard) { defaults.set(try? JSONEncoder().encode(self), forKey: Self.key) }

    /// Rien si l'écran n'est plus branché ou si la zone n'y tient plus.
    func selection(in shots: [ScreenShot]) -> Selection? {
        guard let shot = shots.first(where: { $0.display == display }) else { return nil }
        let r = rect.intersection(CGRect(origin: .zero, size: shot.screen.frame.size))
        return r.width >= 3 && r.height >= 3 ? .region(shot, r) : nil
    }
}
