import AppKit
import AVFoundation
import CoreImage
import OneShootCore

/// Monte les passages bout à bout. Le même montage sert à la lecture et à l'export : ce qu'on voit est ce qu'on exporte.
enum VideoBuilder {
    struct Built: @unchecked Sendable {
        let asset: AVComposition
        let video: AVVideoComposition
        let audio: AVAudioMix?
    }
    enum Failure: LocalizedError {
        case missing
        var errorDescription: String? { "Un fichier de cette vidéo est introuvable ou illisible." }
    }

    /// Fiche d'un fichier vidéo, ou rien s'il n'a pas d'image.
    static func inspect(_ url: URL, scale: CGFloat?) async throws -> Media {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Failure.missing }
        let (size, turn, range) = try await track.load(.naturalSize, .preferredTransform, .timeRange)
        let r = CGRect(origin: .zero, size: size).applying(turn), w = Int(r.width.rounded()), h = Int(r.height.rounded())
        guard w > 1, h > 1, range.duration.seconds > 0 else { throw Failure.missing }
        // Un fichier importé n'a pas d'échelle : les traits et les textes gardent une taille lisible.
        return Media(file: url.lastPathComponent, duration: range.end.seconds, width: w, height: h, scale: scale ?? max(1, CGFloat(max(w, h)) / 1280))
    }

    /// `longest` réduit l'image. `with` choisit les éléments dessinés ; un floutage l'est toujours.
    static func build(_ rec: VideoRecord, _ store: VideoStore, longest: CGFloat = .infinity, with shown: @Sendable (Note) -> Bool = { _ in true }) async throws -> Built {
        let out = AVMutableComposition()
        guard let film = out.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw Failure.missing }
        var sounds: [AVMutableCompositionTrack] = [], levels: [[(CMTime, Float)]] = []
        var steps: [Step] = [], at = CMTime.zero, rate: Float = 30
        var assets: [UUID: AVURLAsset] = [:]
        for clip in rec.edit.clips {
            guard let media = rec.media(clip.media) else { throw Failure.missing }
            let asset = assets[media.id] ?? AVURLAsset(url: store.url(media, of: rec.id), options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            assets[media.id] = asset
            guard let source = try await asset.loadTracks(withMediaType: .video).first else { throw Failure.missing }
            let (whole, turn, size, fps) = try await source.load(.timeRange, .preferredTransform, .naturalSize, .nominalFrameRate)
            rate = max(rate, min(60, fps.rounded()))
            let range = time(clip.start, clip.end).intersection(whole)
            guard range.duration > .zero else { continue }
            try film.insertTimeRange(range, of: source, at: at)
            for (k, t) in try await asset.loadTracks(withMediaType: .audio).enumerated() {
                if k == sounds.count, let new = out.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) { sounds.append(new); levels.append([]) }
                guard k < sounds.count else { continue }
                let heard = try await t.load(.timeRange).intersection(range)
                if heard.duration > .zero { try sounds[k].insertTimeRange(heard, of: t, at: at + (heard.start - range.start)) }
            }
            var length = range.duration
            if clip.speed != 1 {
                length = CMTime(seconds: range.duration.seconds / clip.speed, preferredTimescale: 600)
                out.scaleTimeRange(CMTimeRange(start: at, duration: range.duration), toDuration: length)
            }
            for k in sounds.indices { levels[k].append((at, Float(clip.volume))) }
            let layers = rec.edit.notes.filter { $0.media == media.id && $0.end > clip.start && $0.start < clip.end && ($0.hides || shown($0)) }
                .sorted { $0.hides && !$1.hides }.compactMap { Layer($0, media: media) }
            steps.append(Step(timeRange: CMTimeRange(start: at, duration: length), track: film.trackID, from: range.start.seconds, speed: clip.speed, media: media, turn: turn, raw: size, layers: layers))
            at = at + length
        }
        guard !steps.isEmpty else { throw Failure.missing }
        let k = min(1, longest / CGFloat(max(rec.width, rec.height)))
        let video = AVMutableVideoComposition()
        video.customVideoCompositorClass = Compositor.self
        video.frameDuration = CMTime(value: 1, timescale: CMTimeScale(rate))
        video.renderSize = CGSize(width: max(2, (CGFloat(rec.width) * k / 2).rounded(.down) * 2), height: max(2, (CGFloat(rec.height) * k / 2).rounded(.down) * 2))
        video.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        video.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        video.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        video.instructions = steps
        let mix = AVMutableAudioMix()
        mix.inputParameters = zip(sounds, levels).map { track, list in
            let p = AVMutableAudioMixInputParameters(track: track)
            p.audioTimePitchAlgorithm = .spectral // la voix garde sa hauteur quand la vitesse change
            for (t, v) in list { p.setVolume(v, at: t) }
            return p
        }
        return Built(asset: out, video: video, audio: sounds.isEmpty ? nil : mix)
    }

    private static func time(_ a: Double, _ b: Double) -> CMTimeRange {
        CMTimeRange(start: CMTime(seconds: a, preferredTimescale: 600), end: CMTime(seconds: b, preferredTimescale: 600))
    }

    static func generator(_ b: Built, largest: CGFloat) -> AVAssetImageGenerator {
        let g = AVAssetImageGenerator(asset: b.asset)
        g.videoComposition = b.video
        g.maximumSize = CGSize(width: largest, height: largest)
        g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero
        return g
    }

    // MARK: Image par image

    /// Un élément prêt à poser, en pixels de l'image filmée, origine en bas à gauche.
    struct Layer: @unchecked Sendable {
        let note: Note
        /// Élément dessiné, ou forme d'un floutage ovale.
        let image: CIImage?
        let area: CGRect

        init?(_ n: Note, media: Media) {
            note = n
            let a = n.annotation, s = media.scale, all = CGRect(x: 0, y: 0, width: media.width, height: media.height)
            func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX * s, y: all.height - r.maxY * s, width: r.width * s, height: r.height * s) }
            if n.hides {
                area = flip(a.frame).intersection(all).integral
                guard !area.isEmpty else { return nil }
                image = a.oval ? Self.draw(area) { ctx in
                    ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fillEllipse(in: flip(a.frame))
                } : nil
                return
            }
            // Large : la pointe d'une flèche ou d'une bulle dépasse de son cadre.
            var r = a.frame.union(CGRect(origin: a.start, size: .zero)).union(CGRect(origin: a.end, size: .zero))
            for p in a.points + a.via { r = r.union(CGRect(origin: p, size: .zero)) }
            let more = a.lineWidth * 6 + a.fontSize * 2 + 24
            area = flip(r.insetBy(dx: -more, dy: -more)).intersection(all).integral
            guard !area.isEmpty else { return nil }
            image = Self.draw(area) { ctx in
                ctx.translateBy(x: 0, y: all.height); ctx.scaleBy(x: s, y: -s)
                Renderer.draw(a, in: ctx)
            }
            if image == nil { return nil }
        }
        private static func draw(_ area: CGRect, _ body: (CGContext) -> Void) -> CIImage? {
            guard let ctx = CGContext(data: nil, width: Int(area.width), height: Int(area.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.translateBy(x: -area.minX, y: -area.minY)
            body(ctx)
            return ctx.makeImage().map { CIImage(cgImage: $0).transformed(by: CGAffineTransform(translationX: area.minX, y: area.minY)) }
        }

        func placed(on base: CIImage, scale: CGFloat) -> CIImage {
            guard note.hides else { return image?.composited(over: base) ?? base }
            let a = note.annotation, cell = max(4, Renderer.blockSize(a.strength) * scale)
            var cover: CIImage
            switch a.blur {
            case .mosaic: cover = base.clampedToExtent().applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: cell, kCIInputCenterKey: CIVector(x: area.minX, y: area.minY)])
            case .soft: cover = base.clampedToExtent().applyingGaussianBlur(sigma: cell * 0.6)
            case .solid, .shade: cover = CIImage(color: CIColor(cgColor: a.color.cgColor()))
            }
            cover = cover.cropped(to: area)
            if a.oval {
                guard let image else { return cover.composited(over: base) } // sans la forme, on cache tout le cadre
                return cover.applyingFilter("CIBlendWithAlphaMask", parameters: [kCIInputBackgroundImageKey: base, kCIInputMaskImageKey: image])
            }
            return cover.composited(over: base)
        }
    }

    /// Un passage du montage.
    final class Step: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
        let timeRange: CMTimeRange
        let enablePostProcessing = false, containsTweening = true
        let requiredSourceTrackIDs: [NSValue]?
        let passthroughTrackID = kCMPersistentTrackID_Invalid
        let track: CMPersistentTrackID, from: Double, speed: Double, media: Media, turn: CGAffineTransform, raw: CGSize, layers: [Layer]

        init(timeRange: CMTimeRange, track: CMPersistentTrackID, from: Double, speed: Double, media: Media, turn: CGAffineTransform, raw: CGSize, layers: [Layer]) {
            self.timeRange = timeRange; self.track = track; self.from = from; self.speed = speed
            self.media = media; self.turn = turn; self.raw = raw; self.layers = layers
            requiredSourceTrackIDs = [NSNumber(value: track)]
        }

        func image(_ source: CIImage, at t: CMTime, in size: CGSize) -> CIImage {
            var i = source
            if !turn.isIdentity { // les vidéos de téléphone sont couchées
                func flip(_ h: CGFloat) -> CGAffineTransform { CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: h) }
                i = i.transformed(by: flip(raw.height)).transformed(by: turn).transformed(by: flip(CGFloat(media.height)))
            }
            let e = i.extent
            i = i.transformed(by: CGAffineTransform(translationX: -e.minX, y: -e.minY))
                .transformed(by: CGAffineTransform(scaleX: CGFloat(media.width) / e.width, y: CGFloat(media.height) / e.height))
            let now = from + (t - timeRange.start).seconds * speed
            for l in layers where l.note.shows(at: now) { i = l.placed(on: i, scale: media.scale) }
            let k = min(size.width / CGFloat(media.width), size.height / CGFloat(media.height)), all = CGRect(origin: .zero, size: size)
            return i.cropped(to: CGRect(x: 0, y: 0, width: media.width, height: media.height))
                .transformed(by: CGAffineTransform(scaleX: k, y: k), highQualityDownsample: true)
                .transformed(by: CGAffineTransform(translationX: ((size.width - CGFloat(media.width) * k) / 2).rounded(), y: ((size.height - CGFloat(media.height) * k) / 2).rounded()))
                .composited(over: CIImage(color: .black).cropped(to: all)).cropped(to: all)
        }
    }

    final class Compositor: NSObject, AVVideoCompositing, @unchecked Sendable {
        private static let context = CIContext(options: [.cacheIntermediates: false])
        private static let space = CGColorSpace(name: CGColorSpace.itur_709)!
        private static let format: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferMetalCompatibilityKey as String: true]
        let sourcePixelBufferAttributes: [String: any Sendable]? = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        let requiredPixelBufferAttributesForRenderContext: [String: any Sendable] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        func renderContextChanged(_ c: AVVideoCompositionRenderContext) {}
        func startRequest(_ r: AVAsynchronousVideoCompositionRequest) {
            autoreleasepool {
                guard let step = r.videoCompositionInstruction as? Step, let out = r.renderContext.newPixelBuffer() else { r.finish(with: Failure.missing); return }
                let size = r.renderContext.size
                let base = r.sourceFrame(byTrackID: step.track).map { CIImage(cvPixelBuffer: $0, options: [.colorSpace: Self.space]) }
                let image = base.map { step.image($0, at: r.compositionTime, in: size) } ?? CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: size))
                Self.context.render(image, to: out, bounds: CGRect(origin: .zero, size: size), colorSpace: Self.space)
                r.finish(withComposedVideoFrame: out)
            }
        }
    }
}
