import OneShootCore
import SwiftUI

/// Couleurs de la charte Olorun.
enum Theme {
    /// Couleurs proposées dans le studio.
    static var inks: [(RGBA, String)] { [(.red, tr("Rouge")), (.orange, tr("Orange")), (.yellow, tr("Jaune")), (.green, tr("Vert")), (.blue, tr("Bleu")), (.black, tr("Noir")), (.white, tr("Blanc"))] }
    static let navyNS = NSColor(srgbRed: 0x0E / 255, green: 0x22 / 255, blue: 0x30 / 255, alpha: 1)
    static let redNS = NSColor(srgbRed: 0xE6 / 255, green: 0x39 / 255, blue: 0x46 / 255, alpha: 1)
    static let canvasNS = NSColor(srgbRed: 0xEE / 255, green: 0xF1 / 255, blue: 0xF3 / 255, alpha: 1)
    static let navy = Color(nsColor: navyNS)
    static let red = Color(nsColor: redNS)
    static let deepRed = Color(.sRGB, red: 0xC6 / 255, green: 0x28 / 255, blue: 0x34 / 255)
    static let blue = Color(.sRGB, red: 0.12, green: 0.48, blue: 0.95)
    static let blueNS = NSColor(srgbRed: 0.12, green: 0.48, blue: 0.95, alpha: 1)
    static let slate = Color(.sRGB, red: 0x3B / 255, green: 0x4F / 255, blue: 0x5C / 255)
    static let line = Color(.sRGB, red: 0xD3 / 255, green: 0xDA / 255, blue: 0xDF / 255)
    static let canvas = Color(nsColor: canvasNS)
}

extension Theme {
    static let logo = Bundle.main.url(forResource: "olorun-logo", withExtension: "png").flatMap(NSImage.init(contentsOf:))
}

/// `@State` est une macro depuis le SDK 27, et son module n'est livré qu'avec Xcode.
/// Cet alias passe par le type `State`, ce qui permet de compiler avec les seuls Command Line Tools.
typealias ViewState<Value> = SwiftUI.State<Value>
