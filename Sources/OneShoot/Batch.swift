import CoreGraphics
import Foundation
import OneShootCore

/// Écrit plusieurs captures annotées dans un dossier, l'une après l'autre et hors du fil de l'interface.
enum Batch {
    struct Result: Sendable { var files: [URL] = [], failed = 0 }

    /// Un fichier déjà présent n'est jamais remplacé : le nouveau prend un numéro.
    static func free(_ name: String, _ ext: String, in dir: URL) -> URL {
        var url = dir.appendingPathComponent("\(name).\(ext)"), n = 2
        while FileManager.default.fileExists(atPath: url.path) { url = dir.appendingPathComponent("\(name) \(n).\(ext)"); n += 1 }
        return url
    }

    static func write(_ list: [(rec: CaptureRecord, name: String)], from store: CaptureStore, to dir: URL, _ choice: ExportChoice,
                      step: @escaping @Sendable (Int) async -> Void) async -> Result {
        var out = Result()
        for (n, one) in list.enumerated() {
            await step(n + 1)
            autoreleasepool {
                do {
                    guard let img = store.rendered(one.rec),
                          let data = Renderer.exportData(img, scale: one.rec.scale, format: choice.format, reduced: choice.reduced) else { throw StoreError.encoding }
                    let url = free(one.name, choice.format.type.preferredFilenameExtension ?? choice.format.rawValue, in: dir)
                    try data.write(to: url, options: .withoutOverwriting)
                    out.files.append(url)
                } catch { out.failed += 1 }
            }
        }
        return out
    }
}
