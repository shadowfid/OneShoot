import AVFoundation
import ImageIO
import OneShootCore
import UniformTypeIdentifiers

enum VideoFormat: String, CaseIterable, Codable {
    case full, light, vertical, square, gif
    var label: String {
        switch self { case .full: tr("MP4, qualité d’origine"); case .light: tr("MP4 léger, 1280 pixels"); case .vertical: tr("MP4 vertical pour téléphone, 1080 × 1920"); case .square: tr("MP4 carré, 1080 × 1080"); case .gif: tr("GIF animé, sans son") }
    }
    /// Taille imposée ; la vidéo y est posée entière, sur un fond flou tiré de son image.
    var canvas: CGSize? { switch self { case .vertical: CGSize(width: 1080, height: 1920); case .square: CGSize(width: 1080, height: 1080); default: nil } }
    var type: UTType { self == .gif ? .gif : .mpeg4Movie }
    /// Un GIF plus long pèserait trop lourd pour servir.
    static let longestGIF = 60.0
    func fits(_ length: Double) -> Bool { self != .gif || length <= Self.longestGIF }
}

enum VideoExport {
    /// Écrit le montage. `progress` reçoit une valeur de 0 à 1.
    static func write(_ rec: VideoRecord, _ store: VideoStore, _ format: VideoFormat, to url: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        // Écrit à côté puis mis en place : un export arrêté ne laisse pas de fichier à moitié fait.
        let part = FileManager.default.temporaryDirectory.appendingPathComponent("OneShoot-\(UUID().uuidString).\(format == .gif ? "gif" : "mp4")")
        defer { try? FileManager.default.removeItem(at: part) }
        if format == .gif {
            try await gif(VideoBuilder.build(rec, store, longest: 800), length: rec.edit.length, to: part, progress)
        } else {
            let b = try await VideoBuilder.build(rec, store, longest: format == .light ? 1280 : .infinity, canvas: format.canvas)
            guard let s = AVAssetExportSession(asset: b.asset, presetName: AVAssetExportPresetHighestQuality) else { throw VideoBuilder.Failure.missing }
            s.videoComposition = b.video
            s.audioMix = b.audio
            s.audioTimePitchAlgorithm = .spectral
            s.shouldOptimizeForNetworkUse = true
            s.outputURL = part
            s.outputFileType = .mp4
            let box = Box(s)
            let watch = Task { while !Task.isCancelled { progress(Double(box.session.progress)); try? await Task.sleep(for: .milliseconds(200)) } }
            defer { watch.cancel() }
            await withTaskCancellationHandler { await s.export() } onCancel: { box.session.cancelExport() }
            try Task.checkCancellation()
            guard s.status == .completed else { throw s.error ?? VideoBuilder.Failure.missing }
        }
        try Task.checkCancellation()
        if FileManager.default.fileExists(atPath: url.path) { _ = try FileManager.default.replaceItemAt(url, withItemAt: part) } else { try FileManager.default.moveItem(at: part, to: url) }
    }
    /// Son du montage seul, tel qu'on l'entend. Rien s'il est muet.
    static func sound(_ rec: VideoRecord, _ store: VideoStore, to url: URL) async throws -> Bool {
        let b = try await VideoBuilder.build(rec, store, longest: 160)
        guard try await !b.asset.loadTracks(withMediaType: .audio).isEmpty, let s = AVAssetExportSession(asset: b.asset, presetName: AVAssetExportPresetAppleM4A) else { return false }
        s.audioMix = b.audio
        s.audioTimePitchAlgorithm = .spectral
        s.outputURL = url; s.outputFileType = .m4a
        await s.export()
        guard s.status == .completed else { throw s.error ?? VideoBuilder.Failure.missing }
        return true
    }
    private struct Box: @unchecked Sendable { let session: AVAssetExportSession; init(_ s: AVAssetExportSession) { session = s } }

    private static func gif(_ b: VideoBuilder.Built, length: Double, to url: URL, _ progress: @Sendable (Double) -> Void) async throws {
        let fps = 10.0, count = max(1, Int(length * fps)), g = VideoBuilder.generator(b, largest: 800)
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, count, nil) else { throw VideoBuilder.Failure.missing }
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for i in 0..<count {
            try Task.checkCancellation()
            let image = try await g.image(at: CMTime(seconds: Double(i) / fps, preferredTimescale: 600)).image
            CGImageDestinationAddImage(dest, image, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: 1 / fps]] as CFDictionary)
            progress(Double(i + 1) / Double(count))
        }
        guard CGImageDestinationFinalize(dest) else { throw VideoBuilder.Failure.missing }
    }
}
