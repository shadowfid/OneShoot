import AVFoundation

/// Dessin d'un son : la plus forte valeur de chaque cinquantième de seconde, de 0 à 1.
enum Waves {
    static let rate = 50.0

    /// Sons déjà lus : un fichier filmé ne change jamais.
    private static let known = NSCache<NSString, Box>()
    private final class Box { let waves: [[Float]]; init(_ w: [[Float]]) { waves = w } }
    static func cached(_ url: URL) async -> [[Float]] {
        if let b = known.object(forKey: url.path as NSString) { return b.waves }
        let w = await read(url)
        if !Task.isCancelled { known.setObject(Box(w), forKey: url.path as NSString) }
        return w
    }

    /// Une liste par son du fichier.
    static func read(_ url: URL) async -> [[Float]] {
        let asset = AVURLAsset(url: url)
        var out: [[Float]] = []
        for t in (try? await asset.loadTracks(withMediaType: .audio)) ?? [] { out.append((try? peaks(asset, t)) ?? []) }
        return out
    }
    private static func peaks(_ asset: AVAsset, _ track: AVAssetTrack) throws -> [Float] {
        let hz = 8000.0, reader = try AVAssetReader(asset: asset)
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: hz, AVNumberOfChannelsKey: 1,
                                                                          AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
        guard reader.canAdd(out) else { return [] }
        reader.add(out)
        guard reader.startReading() else { return [] }
        var all: [Float] = []
        while let s = out.copyNextSampleBuffer() {
            guard let b = CMSampleBufferGetDataBuffer(s) else { continue }
            let n = CMBlockBufferGetDataLength(b) / 2
            var pcm = [Int16](repeating: 0, count: n)
            guard n > 0, CMBlockBufferCopyDataBytes(b, atOffset: 0, dataLength: n * 2, destination: &pcm) == noErr else { continue }
            // Rangé selon l'heure du son : un micro qui démarre en retard garde son retard.
            let first = max(0, s.presentationTimeStamp.seconds)
            for (i, v) in pcm.enumerated() {
                let k = Int((first + Double(i) / hz) * rate)
                while all.count <= k { all.append(0) }
                all[k] = max(all[k], abs(Float(v)) / 32768)
            }
        }
        return all
    }
}
