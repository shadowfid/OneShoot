import AVFoundation
import CoreGraphics
import OneShootCore

/// Une image fixe devient une courte vidéo : elle se coupe, s'annote et se floute comme le reste.
enum Still {
    /// Durée du fichier, donc la plus longue qu'on puisse lui donner dans le montage.
    static let longest = 60.0, usual = 4.0

    static func write(_ image: CGImage, scale: CGFloat, to url: URL) async throws -> CGFloat {
        let size = recordingSize(CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale), scale: scale)
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, size.width, size.height, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &made)
        guard let buffer = made else { throw VideoBuilder.Failure.missing }
        CVPixelBufferLockBaseAddress(buffer, [])
        let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                            space: CGColorSpace(name: CGColorSpace.itur_709)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        if let ctx {
            let all = CGRect(x: 0, y: 0, width: size.width, height: size.height)
            ctx.setFillColor(.white); ctx.fill(all) // une image détourée se lit sur du blanc
            ctx.interpolationQuality = .high
            ctx.draw(image, in: all)
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        guard ctx != nil else { throw VideoBuilder.Failure.missing }
        let w = try MovieWriter(url: url, width: size.width, height: size.height, fps: 30, sounds: [])
        for t in 0..<Int(longest) {
            w.frame(buffer, at: CMTime(value: CMTimeValue(t), timescale: 1))
            try await Task.sleep(for: .milliseconds(4))
        }
        _ = try await w.finish(at: CMTime(seconds: longest, preferredTimescale: 600))
        return size.scale
    }
}
