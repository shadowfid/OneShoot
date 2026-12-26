import AppKit
import ScreenCaptureKit

/// Image figée d'un écran, prise avant d'afficher la sélection.
struct ScreenShot {
    let screen: NSScreen
    let image: CGImage
    let scale: CGFloat
    /// Position dans l'espace global de Quartz (origine en haut à gauche de l'écran principal).
    let bounds: CGRect
    var display: CGDirectDisplayID { screen.displayID ?? 0 }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? { deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID }
}

struct WindowInfo {
    let id: CGWindowID
    let app: String
    let title: String
    let frame: CGRect // espace global de Quartz
    var label: String { title.isEmpty || title == app ? app : "\(app) – \(title)" }
}

enum CaptureError: LocalizedError {
    case notAllowed, noScreen, replaced
    var errorDescription: String? {
        switch self {
        case .notAllowed: return "macOS bloque l’enregistrement de l’écran pour OneShoot."
        case .replaced: return "OneShoot a été mise à jour pendant qu’elle était ouverte."
        case .noScreen: return "Aucun écran n’a pu être capturé."
        }
    }
}

/// Repère si les fichiers de l'app ont été remplacés depuis son ouverture, par une mise à jour par exemple.
/// macOS ne reconnaît alors plus l'app ouverte et redemande l'autorisation, même si elle est déjà donnée.
struct LaunchedFile {
    let path: String
    private let number: UInt64?

    init(path: String) { self.path = path; number = Self.number(path) }
    var replaced: Bool { Self.number(path) != number }

    private static func number(_ path: String) -> UInt64? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.systemFileNumber] as? UInt64
    }
}

@MainActor
enum ScreenCapture {
    /// Lu à l'ouverture de l'app, voir `AppDelegate`.
    static let launched = LaunchedFile(path: Bundle.main.executablePath ?? CommandLine.arguments[0])

    static func ensureAllowed() throws {
        if launched.replaced { throw CaptureError.replaced }
        if CGPreflightScreenCaptureAccess() { return }
        // Affiche la demande de macOS la première fois, et inscrit l'app dans les Réglages.
        if CGRequestScreenCaptureAccess() { return }
        throw CaptureError.notAllowed
    }

    /// Marque les fenêtres qui servent à capturer (voile, décompte, vignette) : elles ne sont jamais dans l'image.
    static let helper = NSUserInterfaceItemIdentifier("outil-de-capture")
    static var helpers: Set<CGWindowID> {
        Set(NSApp.windows.filter { $0.identifier == helper && $0.windowNumber > 0 }.map { CGWindowID($0.windowNumber) })
    }

    /// Tout l'écran sauf OneShoot, ou sauf ses seuls outils de capture quand on veut la montrer.
    private static func filter(_ display: SCDisplay, _ content: SCShareableContent, includingSelf: Bool) -> SCContentFilter {
        if includingSelf {
            let tools = helpers
            return SCContentFilter(display: display, excludingWindows: content.windows.filter { tools.contains($0.windowID) })
        }
        return SCContentFilter(display: display, excludingApplications: content.applications.filter { $0.processID == getpid() }, exceptingWindows: [])
    }

    /// Capture tous les écrans. Les fenêtres de OneShoot n'y sont que si on le demande.
    static func grabScreens(includingSelf: Bool) async throws -> [ScreenShot] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        var shots: [ScreenShot] = []
        for screen in NSScreen.screens {
            guard let id = screen.displayID,
                  let display = content.displays.first(where: { $0.displayID == id }) else { continue }
            let image = try await shoot(filter(display, content, includingSelf: includingSelf))
            shots.append(ScreenShot(screen: screen, image: image,
                                    scale: CGFloat(image.width) / screen.frame.width, bounds: CGDisplayBounds(id)))
        }
        if shots.isEmpty { throw CaptureError.noScreen }
        return shots
    }

    /// Un écran prêt à être repris plusieurs fois de suite.
    @MainActor
    struct Source {
        private let filter: SCContentFilter
        let scale: CGFloat

        init(_ screen: NSScreen, includingSelf: Bool) async throws {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let id = screen.displayID, let display = content.displays.first(where: { $0.displayID == id }) else { throw CaptureError.noScreen }
            filter = ScreenCapture.filter(display, content, includingSelf: includingSelf)
            scale = CGFloat(filter.pointPixelScale)
        }

        /// `rect` en points, origine en haut à gauche de l'écran.
        func grab(_ rect: CGRect) async throws -> CGImage {
            let config = SCStreamConfiguration()
            config.sourceRect = rect
            config.width = Int((rect.width * scale).rounded())
            config.height = Int((rect.height * scale).rounded())
            config.showsCursor = false
            config.captureResolution = .best
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        }
    }

    /// Capture une fenêtre seule, même si une autre la recouvre en partie.
    static func grabWindow(_ id: CGWindowID) async throws -> (CGImage, CGFloat)? {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard let window = content.windows.first(where: { $0.windowID == id }) else { return nil }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        return (try await shoot(filter), CGFloat(filter.pointPixelScale))
    }

    private static func shoot(_ filter: SCContentFilter) async throws -> CGImage {
        let config = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale)
        config.width = Int((filter.contentRect.width * scale).rounded())
        config.height = Int((filter.contentRect.height * scale).rounded())
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        config.captureResolution = .best
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    /// Fenêtres ordinaires visibles, de l'avant vers l'arrière.
    static func windows(includingSelf: Bool) -> [WindowInfo] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[CFString: Any]] ?? []
        return windows(in: list, includingSelf: includingSelf, helpers: helpers)
    }

    static func windows(in list: [[CFString: Any]], includingSelf: Bool, helpers: Set<CGWindowID>) -> [WindowInfo] {
        list.compactMap { w in
            guard (w[kCGWindowLayer] as? Int) == 0,
                  (w[kCGWindowAlpha] as? Double ?? 1) > 0,
                  let pid = w[kCGWindowOwnerPID] as? pid_t, includingSelf || pid != getpid(),
                  let id = w[kCGWindowNumber] as? CGWindowID, !helpers.contains(id),
                  let dict = w[kCGWindowBounds] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: dict),
                  frame.width >= 40, frame.height >= 40 else { return nil }
            return WindowInfo(id: id, app: w[kCGWindowOwnerName] as? String ?? "Fenêtre",
                              title: w[kCGWindowName] as? String ?? "", frame: frame)
        }
    }
}
