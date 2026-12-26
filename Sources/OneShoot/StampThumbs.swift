import AppKit
import ImageIO

/// Vignettes des tampons importés, faites à l'affichage et gardées tant que la mémoire le permet.
@MainActor
enum StampThumbs {
    private static let cache = NSCache<NSURL, NSImage>()
    static func image(_ url: URL) -> NSImage {
        if let i = cache.object(forKey: url as NSURL) { return i }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 96] as CFDictionary
        guard let s = CGImageSourceCreateWithURL(url as CFURL, nil), let t = CGImageSourceCreateThumbnailAtIndex(s, 0, options) else { return NSImage(size: NSSize(width: 48, height: 48)) }
        let i = NSImage(cgImage: t, size: NSSize(width: t.width / 2, height: t.height / 2))
        cache.setObject(i, forKey: url as NSURL)
        return i
    }
}
