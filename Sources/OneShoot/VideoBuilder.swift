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
        case missing, silent
        var errorDescription: String? { self == .silent ? tr("Ce fichier n’a pas de son lisible.") : tr("Un fichier de cette vidéo est introuvable ou illisible.") }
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

    /// Fiche d'un fichier de son.
    static func inspectSound(_ url: URL) async throws -> Media {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw Failure.silent }
        let range = try await track.load(.timeRange)
        guard range.duration.seconds > 0 else { throw Failure.silent }
        return Media(file: url.lastPathComponent, duration: range.end.seconds, width: 0, height: 0, scale: 1)
    }

    /// Sons d'une piste du montage : une piste d'Apple par son du fichier.
    private final class Voice {
        var tracks: [AVMutableCompositionTrack] = [], levels: [[(from: CMTime, until: CMTime, start: CMTime, volume: Float, fade: Fade)]] = []
        /// Musique de fond : son volume suit les paroles.
        var duck: Ducking?
        func add(_ asset: AVAsset, _ range: CMTimeRange, at: CMTime, speed: Double, volume: Double, fade: Fade, only: [Int]?, to out: AVMutableComposition) async throws {
            for (k, t) in try await asset.loadTracks(withMediaType: .audio).enumerated() where only?.contains(k) ?? true {
                while tracks.count <= k {
                    guard let new = out.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { return }
                    tracks.append(new); levels.append([])
                }
                let heard = try await t.load(.timeRange).intersection(range)
                guard heard.duration > .zero else { continue }
                let shift = heard.start - range.start, place = at + (speed == 1 ? shift : CMTime(seconds: shift.seconds / speed, preferredTimescale: 48000))
                try tracks[k].insertTimeRange(heard, of: t, at: place)
                if speed != 1 { tracks[k].scaleTimeRange(CMTimeRange(start: place, duration: heard.duration), toDuration: CMTime(seconds: heard.duration.seconds / speed, preferredTimescale: 48000)) }
                levels[k].append((place, place + CMTime(seconds: heard.duration.seconds / speed, preferredTimescale: 48000), at, Float(volume), fade))
            }
        }
        var mix: [AVMutableAudioMixInputParameters] {
            zip(tracks, levels).map { track, list in
                let p = AVMutableAudioMixInputParameters(track: track)
                p.audioTimePitchAlgorithm = .spectral // la voix garde sa hauteur quand la vitesse change
                for l in list {
                    if let duck {
                        // Des rampes bout à bout, qui portent à la fois les fondus et la baisse : deux rampes ne doivent jamais se recouvrir.
                        let a = l.from.seconds, b = l.until.seconds, s = l.start.seconds, f = l.fade
                        let marks = (duck.points(a, b) + [s + f.into, s + f.length - f.out].filter { $0 > a && $0 < b }).sorted()
                        func level(_ t: Double) -> Float { l.volume * Float(f.level(at: t - s) * duck.level(at: t)) }
                        for (x, y) in zip(marks, marks.dropFirst()) where y - x > 0.001 {
                            p.setVolumeRamp(fromStartVolume: level(x), toEndVolume: level(y), timeRange: CMTimeRange(start: CMTime(seconds: x, preferredTimescale: 48000), end: CMTime(seconds: y, preferredTimescale: 48000)))
                        }
                        continue
                    }
                    func ramp(_ a: Double, _ b: Double, _ from: Float, _ to: Float) {
                        let r = CMTimeRange(start: l.start + CMTime(seconds: a, preferredTimescale: 48000), end: l.start + CMTime(seconds: b, preferredTimescale: 48000))
                        p.setVolumeRamp(fromStartVolume: from, toEndVolume: to, timeRange: r)
                    }
                    if l.fade.into > 0 { ramp(0, l.fade.into, 0, l.volume) } else { p.setVolume(l.volume, at: l.from) }
                    if l.fade.out > 0 { ramp(l.fade.length - l.fade.out, l.fade.length, l.volume, 0) }
                }
                return p
            }
        }
    }

    /// Dernières images déjà lues, pour les transitions : un réglage refait le montage, pas la lecture.
    nonisolated(unsafe) private static let ends = NSCache<NSString, CGImage>()
    /// Image d'un fichier à ce moment, telle qu'elle est enregistrée. À défaut, celle d'avant.
    private static func frame(_ asset: AVURLAsset, at t: Double) async -> CIImage? {
        let key = "\(asset.url.path) \(t)" as NSString
        var i = ends.object(forKey: key)
        for near in [0.0, 1.5] where i == nil {
            let g = AVAssetImageGenerator(asset: asset)
            g.requestedTimeToleranceBefore = CMTime(seconds: near, preferredTimescale: 600); g.requestedTimeToleranceAfter = .zero
            i = try? await g.image(at: CMTime(seconds: max(0, t), preferredTimescale: 600)).image
        }
        guard let i else { return nil }
        ends.setObject(i, forKey: key)
        return CIImage(cgImage: i, options: [.colorSpace: CGColorSpace(name: CGColorSpace.itur_709)!])
    }

    /// `longest` réduit l'image. `with` choisit les éléments dessinés sur la vidéo principale ; un floutage l'est toujours, et tout ce qui est sur une vidéo ajoutée aussi.
    static func build(_ rec: VideoRecord, _ store: VideoStore, longest: CGFloat = .infinity, canvas: CGSize? = nil, captions: Bool = true, with shown: @Sendable (Note) -> Bool = { _ in true }) async throws -> Built {
        let out = AVMutableComposition()
        guard let film = out.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw Failure.missing }
        let voice = Voice()
        var voices = [voice]
        var steps: [Step] = [], at = CMTime.zero, rate: Float = 30
        var assets: [UUID: AVURLAsset] = [:]
        func open(_ id: UUID) throws -> (Media, AVURLAsset) {
            guard let media = rec.media(id) else { throw Failure.missing }
            let asset = assets[id] ?? AVURLAsset(url: store.url(media, of: rec.id), options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            assets[id] = asset
            return (media, asset)
        }
        var before: (clip: Clip, shot: Shot, asset: AVURLAsset)?
        for (n, clip) in rec.edit.clips.enumerated() {
            let (media, asset) = try open(clip.media)
            guard let source = try await asset.loadTracks(withMediaType: .video).first else { throw Failure.missing }
            let (whole, turn, size, fps) = try await source.load(.timeRange, .preferredTransform, .naturalSize, .nominalFrameRate)
            rate = max(rate, min(60, fps.rounded()))
            let range = time(clip.start, clip.end).intersection(whole)
            guard range.duration > .zero else { continue }
            try film.insertTimeRange(range, of: source, at: at)
            try await voice.add(asset, range, at: at, speed: clip.speed, volume: clip.volume * rec.edit.volume, fade: rec.edit.soundFade(n), only: clip.sounds, to: out)
            var length = range.duration
            if clip.speed != 1 {
                length = CMTime(seconds: range.duration.seconds / clip.speed, preferredTimescale: 600)
                film.scaleTimeRange(CMTimeRange(start: at, duration: range.duration), toDuration: length)
            }
            func layers(_ shown: (Note) -> Bool) -> [Layer] {
                rec.edit.notes.filter { $0.media == media.id && $0.end > clip.start && $0.start < clip.end && ($0.hides || shown($0)) }
                    .sorted { $0.hides && !$1.hides }.compactMap { Layer($0, media: media) }
            }
            var shot = Shot(timeRange: CMTimeRange(start: at, duration: length), track: film.trackID, from: range.start.seconds, speed: clip.speed, media: media, turn: turn, raw: size, layers: layers(shown), zooms: rec.edit.zooms.filter { $0.media == media.id }, fade: clip.fade)
            shot.tone = clip.mood
            if rec.edit.frameTint != nil, media.slide == nil { shot.box = VideoEdit.framed; shot.round = true }
            let long = rec.edit.blend(n)
            if long > 0, let b = before, let last = await frame(b.asset, at: b.shot.from + b.shot.timeRange.duration.seconds * b.shot.speed - 0.02) {
                shot.before = Before(shot: b.shot, last: last, length: long, style: clip.transition)
            }
            if rec.edit.blend(n + 1) > 0 { // l'image qui s'efface garde tout ce qui était posé dessus
                var all = shot
                all.layers = layers { _ in true }; all.before = nil
                before = (clip, all, asset)
            }
            steps.append(Step(timeRange: shot.timeRange, base: shot))
            at = at + length
        }
        guard !steps.isEmpty else { throw Failure.missing }
        var overs: [Shot] = []
        var speech: [ClosedRange<Double>] = []
        if rec.edit.tracks.contains(where: { $0.on && $0.isBackground }) {
            var waves: [UUID: [[Float]]] = [:]
            for m in rec.media where rec.edit.clips.contains(where: { $0.media == m.id }) || rec.edit.pieces.contains(where: { $0.media == m.id }) { waves[m.id] = await Waves.cached(store.url(m, of: rec.id)) }
            speech = rec.edit.speech(waves, rate: Waves.rate)
        }
        for track in rec.edit.tracks where track.on {
            let own = Voice()
            if track.isBackground { own.duck = Ducking(speech, low: track.duckLevel ?? Ducking.usual) }
            voices.append(own)
            var images: AVMutableCompositionTrack?, free = CMTime.zero
            for p in rec.edit.pieces(on: track.id) {
                let (media, asset) = try open(p.media), whole = CMTimeRange(start: .zero, duration: try await asset.load(.duration))
                let range = time(p.start, p.end).intersection(whole), place = max(free, CMTime(seconds: p.at, preferredTimescale: 600))
                guard range.duration > .zero else { continue }
                let length = p.speed == 1 ? range.duration : CMTime(seconds: range.duration.seconds / p.speed, preferredTimescale: 600)
                try await own.add(asset, range, at: place, speed: p.speed, volume: p.volume * track.volume, fade: p.fade, only: p.sounds, to: out)
                free = place + length
                guard track.isVideo, let source = try await asset.loadTracks(withMediaType: .video).first else { continue }
                if images == nil { images = out.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) }
                guard let images else { throw Failure.missing }
                let (seen, turn, size) = try await source.load(.timeRange, .preferredTransform, .naturalSize), shown = range.intersection(seen)
                guard shown.duration > .zero else { continue }
                let late = CMTime(seconds: (shown.start - range.start).seconds / p.speed, preferredTimescale: 600)
                try images.insertTimeRange(shown, of: source, at: place + late)
                let lasts = p.speed == 1 ? shown.duration : CMTime(seconds: shown.duration.seconds / p.speed, preferredTimescale: 600)
                if p.speed != 1 { images.scaleTimeRange(CMTimeRange(start: place + late, duration: shown.duration), toDuration: lasts) }
                let layers = rec.edit.notes.filter { $0.media == media.id && $0.end > p.start && $0.start < p.end }.sorted { $0.hides && !$1.hides }.compactMap { Layer($0, media: media) }
                var over = Shot(timeRange: CMTimeRange(start: place + late, duration: lasts), track: images.trackID, from: shown.start.seconds, speed: p.speed, media: media, turn: turn, raw: size, layers: layers, zooms: rec.edit.zooms.filter { $0.media == media.id }, fade: p.fade, late: late.seconds, box: p.box)
                over.piece = p
                overs.append(over)
            }
        }
        // Un morceau dépasse la fin de la vidéo principale : la suite est sur fond noir.
        if rec.edit.length - at.seconds > 0.02 {
            let end = max(out.duration, CMTime(seconds: rec.edit.length, preferredTimescale: 600))
            film.insertEmptyTimeRange(CMTimeRange(start: at, end: end))
            steps.append(Step(timeRange: CMTimeRange(start: at, end: end), base: nil))
        } else if out.duration > at {
            // Un son qui dépasse de quelques millièmes laisserait un instant sans image, et l'export échouerait.
            out.removeTimeRange(CMTimeRange(start: at, end: out.duration))
        }
        steps = steps.map { s in Step(timeRange: s.timeRange, base: s.base, overs: overs.filter { $0.timeRange.intersection(s.timeRange).duration > .zero }) }
        for s in steps { s.tint = rec.edit.frameTint }
        let k = min(1, longest / CGFloat(max(rec.width, rec.height)))
        if let canvas { // l'image entière, au milieu
            let z = min(canvas.width / CGFloat(rec.width), canvas.height / CGFloat(rec.height)), w = (CGFloat(rec.width) * z).rounded(), h = (CGFloat(rec.height) * z).rounded()
            let stage = CGRect(x: ((canvas.width - w) / 2).rounded(), y: ((canvas.height - h) / 2).rounded(), width: w, height: h)
            for s in steps { s.stage = stage }
        }
        let video = AVMutableVideoComposition()
        video.customVideoCompositorClass = Compositor.self
        video.frameDuration = CMTime(value: 1, timescale: CMTimeScale(rate))
        video.renderSize = canvas ?? CGSize(width: max(2, (CGFloat(rec.width) * k / 2).rounded(.down) * 2), height: max(2, (CGFloat(rec.height) * k / 2).rounded(.down) * 2))
        video.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        video.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        video.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        if captions {
            // Debout, les applications de téléphone couvrent le haut et le bas : les sous-titres s'en écartent.
            let size = video.renderSize, edge = canvas != nil && size.height > size.width ? (size.height * 0.12).rounded() : 0
            let art = Dictionary(uniqueKeysWithValues: rec.edit.captions.map { ($0.id, Self.art($0.text, rec.edit.captionLook, CGSize(width: size.width, height: size.height - 2 * edge))?.transformed(by: CGAffineTransform(translationX: 0, y: edge))) })
            let lines = rec.edit.lines.compactMap { l in art[l.caption.id].flatMap { $0 }.map { Line(from: l.from, to: l.to, image: $0) } }
            for s in steps { s.lines = lines.filter { $0.to > s.timeRange.start.seconds && $0.from < s.timeRange.end.seconds } }
        }
        video.instructions = steps
        let mix = AVMutableAudioMix()
        mix.inputParameters = voices.flatMap(\.mix)
        return Built(asset: out, video: video, audio: mix.inputParameters.isEmpty ? nil : mix)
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

    /// L'image prise dans son animation, autour de ce point.
    static func posed(_ i: CIImage, _ p: Motion.Pose, around c: CGPoint, in size: CGSize) -> CIImage {
        guard p != .still else { return i }
        let s = CGFloat(p.scale), o = i.transformed(by: CGAffineTransform(translationX: c.x * (1 - s) + CGFloat(p.dx) * size.width, y: c.y * (1 - s) - CGFloat(p.dy) * size.height).scaledBy(x: s, y: s))
        return p.alpha >= 1 ? o : o.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: pow(p.alpha, 2.2))])
    }
    /// Rectangle plein aux coins arrondis.
    static func plate(_ r: CGRect, _ c: CIColor, _ size: CGSize) -> CIImage {
        CIFilter(name: "CIRoundedRectangleGenerator", parameters: [kCIInputExtentKey: CIVector(cgRect: r), kCIInputRadiusKey: size.width * 0.011, kCIInputColorKey: c])?.outputImage ?? CIImage(color: c).cropped(to: r)
    }
    static func backdrop(_ tint: Backdrop.Tint, under r: CGRect?, _ size: CGSize) -> CIImage {
        let all = CGRect(origin: .zero, size: size), (a, b) = Backdrop(tint: tint).colors
        let paper = CIFilter(name: "CILinearGradient", parameters: ["inputPoint0": CIVector(x: 0, y: size.height), "inputPoint1": CIVector(x: size.width, y: 0), "inputColor0": CIColor(cgColor: a.cgColor()), "inputColor1": CIColor(cgColor: b.cgColor())])?.outputImage?.cropped(to: all) ?? CIImage(color: CIColor(cgColor: b.cgColor())).cropped(to: all)
        guard let r else { return paper }
        let shade = plate(r.offsetBy(dx: 0, dy: -size.height * 0.012), CIColor(red: 0, green: 0, blue: 0, alpha: 0.5), size).applyingGaussianBlur(sigma: Double(size.width) * 0.012)
        return shade.composited(over: paper).cropped(to: all)
    }

    /// Un sous-titre prêt à poser, en pixels du montage.
    struct Line: @unchecked Sendable { let from: Double, to: Double, image: CIImage }
    private static func art(_ text: String, _ look: CaptionLook, _ size: CGSize) -> CIImage? {
        let all = CGRect(origin: .zero, size: size)
        guard let area = look.frame(text, in: all)?.insetBy(dx: -2, dy: -2).integral.intersection(all), !area.isEmpty,
              let ctx = CGContext(data: nil, width: Int(area.width), height: Int(area.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: -area.minX, y: area.maxY); ctx.scaleBy(x: 1, y: -1)
        look.draw(text, in: all, ctx)
        return ctx.makeImage().map { CIImage(cgImage: $0).transformed(by: CGAffineTransform(translationX: area.minX, y: size.height - area.maxY)) }
    }

    /// Dernière image du passage d'avant : elle s'efface sur le début du suivant.
    final class Before: @unchecked Sendable {
        let shot: Shot, last: CIImage, length: Double, style: Blend
        init(shot: Shot, last: CIImage, length: Double, style: Blend) { self.shot = shot; self.last = last; self.length = length; self.style = style }
        /// La dernière image, posée sur `floor`, mêlée à la nouvelle.
        func mixed(with new: CIImage, on floor: CIImage, in size: CGSize, after t: Double) -> CIImage {
            let end = shot.timeRange.end - CMTime(value: 12, timescale: 600), now = shot.moment(end), all = CGRect(origin: .zero, size: size)
            var i = shot.fitted(shot.upright(last, now: now), in: size, at: end).composited(over: floor)
            if let m = shot.marks(now: now) { i = shot.fitted(m, in: size, at: end).composited(over: i) }
            return Self.mix(i.cropped(to: all), new.cropped(to: all), CGFloat(Blend.progress(t, of: length)), style, all).cropped(to: all)
        }
        private static func see(_ i: CIImage, _ level: CGFloat) -> CIImage { i.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: level)]) }
        /// `k` va de 0, l'ancienne image, à 1, la nouvelle.
        static func mix(_ old: CIImage, _ new: CIImage, _ k: CGFloat, _ style: Blend, _ all: CGRect) -> CIImage {
            func moved(_ i: CIImage, _ x: CGFloat) -> CIImage { i.transformed(by: CGAffineTransform(translationX: (x * all.width).rounded(), y: 0)) }
            func grown(_ i: CIImage, _ s: CGFloat) -> CIImage { i.transformed(by: CGAffineTransform(translationX: all.midX * (1 - s), y: all.midY * (1 - s)).scaledBy(x: s, y: s)) }
            switch style {
            case .fade: return see(old, 1 - k).composited(over: new)
            case .black, .white:
                let veil = CIImage(color: style == .black ? .black : .white).cropped(to: all)
                return k < 0.5 ? see(veil, k * 2).composited(over: old) : see(veil, 2 - k * 2).composited(over: new)
            case .push: return moved(new, 1 - k).composited(over: moved(old, -k)).composited(over: old)
            case .slide: return moved(new, 1 - k).composited(over: old)
            case .wipe: return new.cropped(to: CGRect(x: 0, y: 0, width: (all.width * k).rounded(), height: all.height)).composited(over: old)
            case .iris:
                let far = hypot(all.width, all.height) / 2 * k
                guard far > 1, let mask = CIFilter(name: "CIRadialGradient", parameters: [kCIInputCenterKey: CIVector(x: all.midX, y: all.midY), "inputRadius0": far, "inputRadius1": far + max(2, all.width * 0.004), "inputColor0": CIColor.white, "inputColor1": CIColor.clear])?.outputImage else { return old }
                return new.applyingFilter("CIBlendWithAlphaMask", parameters: [kCIInputBackgroundImageKey: old, kCIInputMaskImageKey: mask.cropped(to: all)])
            case .zoom: return see(grown(old, 1 + 0.6 * k), 1 - k).composited(over: new)
            case .blur:
                let s = Double(sin(.pi * k) * all.width * 0.02)
                func soft(_ i: CIImage) -> CIImage { s < 0.3 ? i : i.clampedToExtent().applyingGaussianBlur(sigma: s).cropped(to: all) }
                return see(soft(old), 1 - k).composited(over: soft(new))
            }
        }
    }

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

        /// `pose` : où en est l'animation d'une annotation. Un floutage ne s'anime pas, il cacherait trop tard.
        func placed(on base: CIImage, scale: CGFloat, _ pose: Motion.Pose = .still) -> CIImage {
            guard note.hides else {
                guard let image, pose != .still else { return image?.composited(over: base) ?? base }
                let f = note.annotation.frame, w = base.extent.width, h = base.extent.height
                return VideoBuilder.posed(image, pose, around: CGPoint(x: f.midX * scale, y: h - f.midY * scale), in: CGSize(width: w, height: h)).composited(over: base)
            }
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

    /// Un morceau de fichier montré pendant un moment du montage.
    struct Shot: @unchecked Sendable {
        let timeRange: CMTimeRange, track: CMPersistentTrackID, from: Double, speed: Double, media: Media, turn: CGAffineTransform, raw: CGSize
        var layers: [Layer]
        var zooms: [Zoom] = [], fade = Fade(nil, nil, length: 1), late = 0.0
        var before: Before?
        var tone: Tone?
        /// Encadrée : ses coins sont arrondis.
        var round = false
        /// Le morceau posé par-dessus, pour ses animations.
        var piece: Piece?
        /// Place dans l'image, de 0 à 1, origine en haut à gauche.
        var box = CGRect(x: 0, y: 0, width: 1, height: 1)

        /// Image droite, à la taille du fichier, avec ses floutages.
        func upright(_ source: CIImage, now: Double) -> CIImage {
            var i = source
            if !turn.isIdentity { // les vidéos de téléphone sont couchées
                func flip(_ h: CGFloat) -> CGAffineTransform { CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: h) }
                i = i.transformed(by: flip(raw.height)).transformed(by: turn).transformed(by: flip(CGFloat(media.height)))
            }
            let e = i.extent
            i = i.transformed(by: CGAffineTransform(translationX: -e.minX, y: -e.minY))
                .transformed(by: CGAffineTransform(scaleX: CGFloat(media.width) / e.width, y: CGFloat(media.height) / e.height))
            for l in layers where l.note.hides && l.note.shows(at: now) { i = l.placed(on: i, scale: media.scale) }
            return colored(i).cropped(to: all)
        }
        private func colored(_ i: CIImage) -> CIImage {
            func controls(_ saturation: Double, _ contrast: Double, _ brightness: Double = 0) -> CIImage { i.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: saturation, kCIInputContrastKey: contrast, kCIInputBrightnessKey: brightness]) }
            func heat(_ to: CGFloat) -> CIImage { i.applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 6500, y: 0), "inputTargetNeutral": CIVector(x: to, y: 0)]) }
            switch tone {
            case nil: return i
            case .vivid: return controls(1.35, 1.08)
            case .warm: return heat(5000)
            case .cool: return heat(8500)
            case .faded: return controls(0.6, 0.85, 0.05)
            case .mono: return controls(0, 1.05)
            }
        }
        private var all: CGRect { CGRect(x: 0, y: 0, width: media.width, height: media.height) }
        func moment(_ t: CMTime) -> Double { from + (t - timeRange.start).seconds * speed }
        /// Annotations de ce moment, sans l'image.
        func marks(now: Double) -> CIImage? {
            layers.filter { !$0.note.hides && $0.note.shows(at: now) }.reduce(nil as CIImage?) { b, l in l.placed(on: b ?? CIImage(color: .clear).cropped(to: all), scale: media.scale, l.note.pose(at: now, speed: speed)) }?.cropped(to: all)
        }
        /// Rectangle qu'elle occupe, et son échelle.
        func place(in size: CGSize) -> (CGRect, CGFloat) {
            let r = CGRect(x: box.minX * size.width, y: (1 - box.maxY) * size.height, width: box.width * size.width, height: box.height * size.height)
            let k = min(r.width / CGFloat(media.width), r.height / CGFloat(media.height))
            return (CGRect(x: (r.midX - CGFloat(media.width) * k / 2).rounded(), y: (r.midY - CGFloat(media.height) * k / 2).rounded(), width: CGFloat(media.width) * k, height: CGFloat(media.height) * k), k)
        }
        /// Met une image du fichier à sa place dans le montage.
        func fitted(_ i: CIImage, in size: CGSize, at t: CMTime) -> CIImage {
            let (place, k) = place(in: size)
            // Un zoom agrandit l'image dans la même place : ce qui dépasse est coupé.
            let v = VideoEdit.view(zooms, at: moment(t), speed: speed), s = k / v.width
            var o = i.transformed(by: CGAffineTransform(scaleX: s, y: s), highQualityDownsample: true)
                .transformed(by: CGAffineTransform(translationX: place.minX - v.minX * CGFloat(media.width) * s, y: place.minY - (1 - v.maxY) * CGFloat(media.height) * s))
            if v.width < 1 { o = o.cropped(to: place) }
            if round { o = o.applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: VideoBuilder.plate(place, .white, size)]) }
            if let piece { o = VideoBuilder.posed(o, piece.pose(at: piece.at + late + (t - timeRange.start).seconds), around: CGPoint(x: place.midX, y: place.midY), in: size) }
            let level = fade.level(at: late + (t - timeRange.start).seconds)
            // Core Image mélange la lumière, pas ce que l'œil voit : sans cette courbe, le fondu irait trop vite.
            return level >= 1 ? o : o.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: pow(level, 2.2))])
        }
    }

    /// Un passage du montage : la vidéo principale, les vidéos posées dessus, puis les annotations.
    final class Step: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
        let timeRange: CMTimeRange
        let enablePostProcessing = false, containsTweening = true
        let requiredSourceTrackIDs: [NSValue]?
        let passthroughTrackID = kCMPersistentTrackID_Invalid
        /// Absente après la fin de la vidéo principale.
        let base: Shot?, overs: [Shot]
        /// Fixés avant de donner le montage au lecteur.
        fileprivate(set) var lines: [Line] = []
        /// Place de la vidéo dans une image d'une autre forme.
        fileprivate(set) var stage: CGRect?
        /// Fond autour de la vidéo principale.
        fileprivate(set) var tint: Backdrop.Tint?

        init(timeRange: CMTimeRange, base: Shot?, overs: [Shot] = []) {
            self.timeRange = timeRange; self.base = base; self.overs = overs
            requiredSourceTrackIDs = Set((base.map { [$0.track] } ?? []) + overs.map(\.track)).sorted().map { NSNumber(value: $0) }
        }

        func image(at t: CMTime, in size: CGSize, _ frame: (CMPersistentTrackID) -> CIImage?) -> CIImage {
            var i = film(at: t, in: stage?.size ?? size, frame)
            let all = CGRect(origin: .zero, size: size)
            if let stage {
                /// L'image agrandie autour de son centre, posée au milieu. Un rien plus grande : agrandir assombrit le tout dernier pixel des bords.
                func spread(_ z: CGFloat) -> CIImage {
                    let z = z * (1 + 6 / min(stage.width, stage.height))
                    return i.transformed(by: CGAffineTransform(scaleX: z, y: z)).transformed(by: CGAffineTransform(translationX: stage.midX - stage.width * z / 2, y: stage.midY - stage.height * z / 2))
                }
                let front = spread(1).cropped(to: stage)
                if stage.width < size.width - 1 || stage.height < size.height - 1 {
                    // La même image, agrandie pour tout couvrir, floue et assombrie.
                    let z = max(size.width / stage.width, size.height / stage.height)
                    let back = spread(z).cropped(to: all).clampedToExtent().applyingGaussianBlur(sigma: 36).applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: -0.12, kCIInputSaturationKey: 0.9]).cropped(to: all)
                    i = front.composited(over: back)
                } else { i = front }
            }
            let s = t.seconds + 0.0005
            if let l = lines.last(where: { $0.from <= s && s < $0.to }) { i = l.image.composited(over: i) }
            return i.cropped(to: all)
        }
        /// Le montage de ce moment, sans les sous-titres.
        private func film(at t: CMTime, in size: CGSize, _ frame: (CMPersistentTrackID) -> CIImage?) -> CIImage {
            let all = CGRect(origin: .zero, size: size)
            /// Ce qui se voit derrière un passage : du noir, ou le fond choisi et l'ombre de la vidéo.
            func floor(_ s: Shot?) -> CIImage {
                guard let tint, s == nil || s!.round else { return CIImage(color: .black).cropped(to: all) }
                return VideoBuilder.backdrop(tint, under: s?.place(in: size).0, size)
            }
            var i = floor(base), moving = false
            if let base, let f = frame(base.track) { i = base.fitted(base.upright(f, now: base.moment(t)), in: size, at: t).composited(over: i) }
            if let base, let b = base.before, (t - base.timeRange.start).seconds < b.length {
                i = b.mixed(with: i, on: floor(b.shot), in: size, after: (t - base.timeRange.start).seconds)
                moving = b.style != .fade
            }
            for o in overs where o.timeRange.containsTime(t) {
                guard let f = frame(o.track) else { continue }
                let now = o.moment(t)
                i = o.fitted(o.upright(f, now: now), in: size, at: t).composited(over: i)
                if let m = o.marks(now: now) { i = o.fitted(m, in: size, at: t).composited(over: i) }
            }
            if !moving, let base, let m = base.marks(now: base.moment(t)) { i = base.fitted(m, in: size, at: t).composited(over: i) }
            return i.cropped(to: all)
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
                let image = step.image(at: r.compositionTime, in: size) { id in r.sourceFrame(byTrackID: id).map { CIImage(cvPixelBuffer: $0, options: [.colorSpace: Self.space]) } }
                Self.context.render(image, to: out, bounds: CGRect(origin: .zero, size: size), colorSpace: Self.space)
                r.finish(withComposedVideoFrame: out)
            }
        }
    }
}
