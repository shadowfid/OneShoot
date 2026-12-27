import OneShootCore
import AVFoundation

/// Écrit la vidéo au fil de l'enregistrement. Les temps reçus sont ceux de l'horloge du Mac ; les pauses en sont retirées.
/// Tous les appels se font sur une même file d'attente.
final class MovieWriter: @unchecked Sendable {
    enum Sound: CaseIterable { case system, mic }
    enum Failure: LocalizedError {
        case empty
        var errorDescription: String? { tr("Rien n’a été reçu de l’écran ou du micro.") }
    }

    private let writer: AVAssetWriter
    /// Absents quand on n'enregistre que du son.
    private var video: AVAssetWriterInput?
    private var frames: AVAssetWriterInputPixelBufferAdaptor?
    private var sounds: [Sound: AVAssetWriterInput] = [:]
    /// Heure du Mac au premier instant du fichier.
    private(set) var begun: CMTime?
    private var last = CMTime.invalid
    /// Durée totale des pauses déjà finies.
    private var skipped = CMTime.zero
    private var paused: CMTime?
    /// Dernière image vue, même pendant une pause : macOS n'en envoie pas tant que rien ne bouge.
    private var seen: CVPixelBuffer?
    private var over = false

    /// Largeur nulle : du son seulement.
    init(url: URL, width: Int, height: Int, fps: Int, sounds wanted: [Sound]) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        // Écrit par morceaux : si le Mac s'arrête, ce qui est déjà filmé reste lisible.
        writer.movieFragmentInterval = CMTime(seconds: 5, preferredTimescale: 600)
        if width > 0 {
        let rate = min(40_000_000, max(2_000_000, Int(Double(width * height * fps) * 0.1)))
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: rate, AVVideoExpectedSourceFrameRateKey: fps, AVVideoMaxKeyFrameIntervalDurationKey: 2,
                                              AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel]])
        video.expectsMediaDataInRealTime = true
        frames = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: nil)
        writer.add(video)
        self.video = video
        }
        for s in wanted {
            let i = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000,
                                                                          AVNumberOfChannelsKey: s == .mic ? 1 : 2, AVEncoderBitRateKey: s == .mic ? 96_000 : 160_000])
            i.expectsMediaDataInRealTime = true
            writer.add(i)
            sounds[s] = i
        }
        guard writer.startWriting() else { throw writer.error ?? Failure.empty }
    }

    var failure: Error? { writer.status == .failed ? writer.error : nil }

    func frame(_ buffer: CVPixelBuffer, at t: CMTime) {
        guard !over else { return }
        seen = buffer
        if paused == nil { write(buffer, at: t) }
    }
    private func write(_ buffer: CVPixelBuffer, at t: CMTime) {
        let at = t - skipped
        if begun == nil { writer.startSession(atSourceTime: at); begun = at }
        guard !last.isValid || at > last, let video, let frames, video.isReadyForMoreMediaData else { return }
        if frames.append(buffer, withPresentationTime: at) { last = at }
    }

    func sound(_ sample: CMSampleBuffer, _ kind: Sound) {
        guard !over, paused == nil else { return }
        if begun == nil, video == nil {
            let at = sample.presentationTimeStamp - skipped
            writer.startSession(atSourceTime: at); begun = at
        }
        guard let begun, let input = sounds[kind], input.isReadyForMoreMediaData else { return }
        let at = sample.presentationTimeStamp - skipped
        guard at >= begun else { return }
        var timing = CMSampleTimingInfo(duration: sample.duration.isValid && sample.numSamples > 0 ? CMTimeMultiplyByRatio(sample.duration, multiplier: 1, divisor: Int32(sample.numSamples)) : .invalid,
                                        presentationTimeStamp: at, decodeTimeStamp: .invalid)
        var moved: CMSampleBuffer?
        CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: sample, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &moved)
        if let moved, input.append(moved), video == nil { last = at }
    }

    func pause(at t: CMTime) { if paused == nil { paused = t } }
    func resume(at t: CMTime) {
        guard let p = paused else { return }
        skipped = skipped + (t - p)
        paused = nil
        // L'écran a pu changer pendant la pause.
        if let seen, begun != nil { write(seen, at: t) }
    }

    /// Termine le fichier et renvoie sa durée.
    func finish(at t: CMTime) async throws -> Double {
        over = true
        guard let begun, last.isValid else { writer.cancelWriting(); throw Failure.empty }
        let end = max((paused ?? t) - skipped, last + CMTime(value: 1, timescale: 30))
        // La dernière image reste affichée jusqu'à l'arrêt, même si l'écran ne bougeait plus.
        let late = end - CMTime(value: 1, timescale: 60)
        if let seen, let video, let frames, late > last {
            for _ in 0..<50 where !video.isReadyForMoreMediaData && writer.status == .writing { try? await Task.sleep(for: .milliseconds(10)) }
            if video.isReadyForMoreMediaData { frames.append(seen, withPresentationTime: late) }
        }
        video?.markAsFinished()
        sounds.values.forEach { $0.markAsFinished() }
        writer.endSession(atSourceTime: end)
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Failure.empty }
        return (end - begun).seconds
    }
}
