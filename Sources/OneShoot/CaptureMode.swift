import Foundation

enum CaptureMode: String, Codable, CaseIterable {
    case interactive, fullScreen, sameRegion, scrolling
    /// OneShoot elle-même : sa fenêtre vient devant et y reste, puis on choisit une zone ou une fenêtre.
    case itself

    var command: Command {
        switch self { case .interactive: return .captureRegion; case .fullScreen: return .captureScreen; case .sameRegion: return .captureAgain; case .scrolling: return .captureScroll; case .itself: return .captureSelf }
    }
    var label: String { command.label }
    var symbol: String {
        switch self { case .interactive: return "viewfinder"; case .fullScreen: return "display"; case .sameRegion: return "rectangle.dashed"; case .scrolling: return "arrow.down.doc"; case .itself: return "macwindow" }
    }
}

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
