import Foundation

enum CaptureMode: Equatable { case interactive, fullScreen, sameRegion, scrolling }

/// Minuteur : une fois la zone choisie, temps laissé pour préparer l'écran avant de prendre l'image.
struct CaptureTimer: Codable, Equatable {
    var on = false
    var seconds = 5
    static let choices = [3, 5, 10]

    private static let key = "minuteur"
    static func saved(_ defaults: UserDefaults) -> CaptureTimer {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(CaptureTimer.self, from: $0) } ?? CaptureTimer()
    }
    func save(_ defaults: UserDefaults) { defaults.set(try? JSONEncoder().encode(self), forKey: Self.key) }
}
