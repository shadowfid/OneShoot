import AppKit
import AVFoundation
@testable import OneShoot
import OneShootCore
import SwiftUI
import Testing

/// Image d'une couleur, avec un damier fin dans le quart en haut à gauche : flouté, il devient gris.
private func still(_ w: Int, _ h: Int, _ c: (CGFloat, CGFloat, CGFloat)) -> CVPixelBuffer {
    var b: CVPixelBuffer?
    CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &b)
    CVPixelBufferLockBaseAddress(b!, [])
    let ctx = CGContext(data: CVPixelBufferGetBaseAddress(b!), width: w, height: h, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(b!),
                        space: CGColorSpace(name: CGColorSpace.itur_709)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    ctx.setFillColor(CGColor(colorSpace: ctx.colorSpace!, components: [c.0, c.1, c.2, 1])!)
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    for y in stride(from: h / 2, to: h, by: 8) { for x in stride(from: 0, to: w / 2, by: 8) {
        ctx.setFillColor(CGColor(gray: (x + y) / 8 % 2 == 0 ? 0 : 1, alpha: 1)); ctx.fill(CGRect(x: x, y: y, width: 8, height: 8))
    } }
    CVPixelBufferUnlockBaseAddress(b!, [])
    return b!
}
private func tone(at t: Double, count: Int = 1024) -> CMSampleBuffer {
    var f = AudioStreamBasicDescription(mSampleRate: 48000, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
                                        mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0)
    var d: CMAudioFormatDescription?, block: CMBlockBuffer?, out: CMSampleBuffer?
    CMAudioFormatDescriptionCreate(allocator: nil, asbd: &f, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &d)
    let pcm = (0..<count).flatMap { i -> [Int16] in let v = Int16(8000 * sin(2 * .pi * 440 * (t + Double(i) / 48000))); return [v, v] }
    CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: count * 4, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: count * 4, flags: 0, blockBufferOut: &block)
    CMBlockBufferReplaceDataBytes(with: pcm, blockBuffer: block!, offsetIntoDestination: 0, dataLength: count * 4)
    CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block!, formatDescription: d!, sampleCount: count, presentationTimeStamp: CMTime(seconds: t, preferredTimescale: 48000), packetDescriptions: nil, sampleBufferOut: &out)
    return out!
}
private func at(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: 600) }

private let red: (CGFloat, CGFloat, CGFloat) = (0.9, 0.1, 0.1), green: (CGFloat, CGFloat, CGFloat) = (0.1, 0.8, 0.1), blue: (CGFloat, CGFloat, CGFloat) = (0.1, 0.1, 0.9)

@MainActor
@Suite(.serialized)
struct VideoTests {
    /// Rouge pendant une seconde, puis vert, puis bleu. Une pause d'une demi-seconde au milieu du vert, retirée du fichier.
    private func movie(_ url: URL, _ w: Int = 640, _ h: Int = 360, sound: Bool = true) async throws -> Double {
        let m = try MovieWriter(url: url, width: w, height: h, fps: 30, sounds: sound ? [.system] : [])
        let images = [red, green, blue].map { still(w, h, $0) }
        var said = 100.0
        for n in 0..<105 {
            let t = 100 + Double(n) / 30
            if n == 45 { m.pause(at: at(t)) }
            if n == 60 { m.resume(at: at(t)) }
            let real = n < 45 ? n : max(45, n - 15)
            m.frame(images[min(2, real / 30)], at: at(t))
            while sound, said < t { m.sound(tone(at: said), .system); said += 1024 / 48000 }
            try await Task.sleep(for: .milliseconds(3))
        }
        return try await m.finish(at: at(103.5))
    }
    private func model() async throws -> (VideoModel, UUID, () -> Void) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("oneshoot-\(UUID().uuidString)")
        let name = "oneshoot-video-\(UUID().uuidString)", d = try #require(UserDefaults(suiteName: name))
        let v = VideoModel(store: VideoStore(root: root), defaults: d), id = UUID()
        _ = try await movie(v.store.prepare(id, file: "a.mov"))
        await v.add(id, file: "a.mov", scale: 2, title: "Essai")
        return (v, id, { try? FileManager.default.removeItem(at: root); d.removePersistentDomain(forName: name) })
    }
    private func pixel(_ i: CGImage, _ x: Double, _ y: Double) -> [Int] {
        var p = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.itur_709)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .none
        ctx.draw(i, in: CGRect(x: -x * Double(i.width), y: -(1 - y) * Double(i.height), width: Double(i.width), height: Double(i.height)))
        return p.prefix(3).map(Int.init)
    }
    private func shows(_ p: [Int], _ c: (CGFloat, CGFloat, CGFloat), _ near: Int = 30) -> Bool {
        zip(p, [c.0, c.1, c.2]).allSatisfy { abs($0 - Int($1 * 255)) <= near }
    }
    private func image(_ r: VideoRecord, _ v: VideoModel, _ t: Double) async throws -> CGImage {
        try await VideoBuilder.generator(VideoBuilder.build(r, v.store), largest: 2000).image(at: at(t)).image
    }

    @Test func recordingWritesImagesSoundAndSkipsPauses() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        let r = try #require(v.records.first)
        #expect(r.id == id && r.width == 640 && r.height == 360 && r.media[0].size == CGSize(width: 320, height: 180))
        #expect(abs(r.edit.length - 3) < 0.1)
        let tracks = try await AVURLAsset(url: v.store.url(r.media[0], of: id)).loadTracks(withMediaType: .audio)
        #expect(tracks.count == 1)
        for (t, c) in [(0.5, red), (1.3, green), (1.7, green), (2.5, blue), (2.95, blue)] {
            let p = pixel(try await image(r, v, t), 0.75, 0.75)
            #expect(shows(p, c), "\(t) s : \(p)")
        }
        #expect(v.store.load() == [r])
    }

    @Test func aStillScreenKeepsItsFullLength() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("oneshoot-\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: url) }
        let m = try MovieWriter(url: url, width: 320, height: 180, fps: 30, sounds: [])
        m.frame(still(320, 180, red), at: at(10)) // macOS n'envoie rien de plus si l'écran ne bouge pas
        let said = try await m.finish(at: at(14)), real = try await VideoBuilder.inspect(url, scale: 1).duration
        #expect(abs(said - 4) < 0.05 && abs(real - 4) < 0.1)
        let empty = try MovieWriter(url: url.deletingPathExtension().appendingPathExtension("vide.mov"), width: 320, height: 180, fps: 30, sounds: [])
        await #expect(throws: MovieWriter.Failure.self) { try await empty.finish(at: at(1)) }
    }

    @Test func montageCutsReordersAndHides() async throws {
        let (v, _, clean) = try await model()
        defer { clean() }
        var r = try #require(v.records.first)
        // Bleu, puis rouge deux fois plus vite ; le vert est retiré.
        r.edit.split(at: 1); r.edit.split(at: 2); r.edit.removeClip(r.edit.clips[1].id)
        r.edit.moveClip(r.edit.clips[1].id, to: 0)
        r.edit.clips[1].speed = 2
        #expect(abs(r.edit.length - 1.5) < 0.06)
        let first = try await image(r, v, 0.5), second = try await image(r, v, 1.2)
        #expect(shows(pixel(first, 0.75, 0.75), blue) && shows(pixel(second, 0.75, 0.75), red))
        // Un floutage posé sur le damier, pendant le rouge seulement.
        var a = Annotation(kind: .pixelate, start: .zero, end: CGPoint(x: 160, y: 90))
        a.strength = 1
        r.edit.notes = [Note(media: r.media[0].id, start: 0, end: 1, annotation: a)]
        func contrast(_ i: CGImage) -> Int { let g = (0..<12).map { pixel(i, 0.1 + Double($0) * 0.0125, 0.2)[0] }; return g.max()! - g.min()! }
        let sharp = contrast(try await image(r, v, 0.5))
        #expect(sharp > 150)
        for blur in BlurMode.allCases where blur != .shade {
            r.edit.notes[0].annotation.blur = blur
            for oval in [false, true] {
                r.edit.notes[0].annotation.oval = oval
                let i = try await image(r, v, 1.2)
                #expect(contrast(i) < 60, "\(blur) \(oval)")
                #expect(shows(pixel(i, 0.75, 0.75), red)) // le reste de l'image ne change pas
            }
        }
        // Une annotation dessinée par le même code que l'éditeur.
        var box = Annotation(kind: .rectangle, start: CGPoint(x: 200, y: 110), end: CGPoint(x: 300, y: 170), color: .yellow, filled: true)
        box.filled = true
        r.edit.notes = [Note(media: r.media[0].id, start: 2, end: 3, annotation: box)]
        let y = pixel(try await image(r, v, 0.5), 250 / 320, 140 / 180)
        #expect(y[0] > 200 && y[1] > 170 && y[2] < 90, "\(y)")
        let later = try await image(r, v, 1.2)
        #expect(shows(pixel(later, 250 / 320, 140 / 180), red))
    }

    @Test func exportsMakeReadableFiles() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        var problems: [String] = []
        v.fail = { problems.append($0) }
        let dir = v.store.root.appendingPathComponent("sortie")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let mp4 = dir.appendingPathComponent("a.mp4"), gif = dir.appendingPathComponent("a.gif")
        try Data("ancien".utf8).write(to: mp4) // la fenêtre d'enregistrement a déjà demandé pour le remplacer
        v.export(id, .full, to: mp4); await v.finishExport()
        v.export(id, .gif, to: gif); await v.finishExport()
        #expect(problems.isEmpty && v.progress == nil)
        let m = try await VideoBuilder.inspect(mp4, scale: 1)
        #expect(m.width == 640 && m.height == 360 && abs(m.duration - 3) < 0.15)
        let heard = try await AVURLAsset(url: mp4).loadTracks(withMediaType: .audio).count
        #expect(heard == 1)
        let g = try #require(CGImageSourceCreateWithURL(gif as CFURL, nil))
        #expect((28...31).contains(CGImageSourceGetCount(g)))
        #expect(shows(pixel(try #require(CGImageSourceCreateImageAtIndex(g, 5, nil)), 0.75, 0.75), red, 45))
        #expect(!VideoFormat.gif.fits(61) && VideoFormat.full.fits(6100))
    }

    @Test func interruptedRecordingsComeBack() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        try FileManager.default.removeItem(at: v.store.folder(id).appendingPathComponent("video.json"))
        let bad = UUID()
        try Data("rien".utf8).write(to: v.store.prepare(bad, file: "b.mov"))
        let again = VideoModel(store: v.store, defaults: UserDefaults())
        #expect(again.records.isEmpty)
        await again.recover()
        #expect(again.records.map(\.id) == [id] && again.records[0].title.hasPrefix("Vidéo reprise du "))
        #expect(FileManager.default.fileExists(atPath: v.store.folder(bad).path)) // illisible, mais jamais effacé
    }

    @Test func importingCopiesAndDeletingUsesTheBin() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        var problems: [String] = [], gone: [UUID] = []
        v.fail = { problems.append($0) }; v.bin = { gone.append($0) }
        let source = v.store.url(try #require(v.records.first).media[0], of: id)
        await v.bring(source)
        #expect(v.records.count == 2 && FileManager.default.fileExists(atPath: source.path))
        let text = v.store.root.appendingPathComponent("faux.mp4")
        try Data("pas une vidéo".utf8).write(to: text)
        await v.bring(text)
        #expect(v.records.count == 2 && problems.count == 1)
        v.open(id); v.rename(id, to: "  Démo  ")
        #expect(v.record?.title == "Démo" && v.store.load().contains { $0.title == "Démo" })
        v.delete(id)
        #expect(gone == [id] && v.current == nil && v.records.count == 1)
    }

    @Test func recordBarShowsTimeAndAnswers() {
        var pauses = 0, stops = 0
        let b = RecordBar(pause: { pauses += 1 }, stop: { stops += 1 })
        b.show(65, paused: false)
        #expect(b.time.stringValue == "1:05" && b.pauseButton.title == "Pause")
        b.show(66, paused: true)
        #expect(b.pauseButton.title == "Reprendre")
        b.pauseButton.performClick(nil); b.stopButton.performClick(nil)
        #expect(pauses == 1 && stops == 1)
    }

    @Test func screens() async throws {
        guard let paths = ProcessInfo.processInfo.environment["ONESHOOT_VUES"]?.split(separator: ":").map(String.init), paths.count == 2 else { return }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("oneshoot-\(UUID().uuidString)")
        let name = "oneshoot-vues-video", d = try #require(UserDefaults(suiteName: name))
        defer { try? FileManager.default.removeItem(at: root); d.removePersistentDomain(forName: name) }
        let m = AppModel(store: try CaptureStore(root: root), defaults: d, pasteboard: NSPasteboard(name: NSPasteboard.Name("oneshoot-essais")))
        for n in 0..<2 {
            let id = UUID()
            _ = try await movie(m.videos.store.prepare(id, file: "a.mov"), 1280, 720)
            await m.videos.add(id, file: "a.mov", scale: 2, title: n == 0 ? "Démo de la caisse" : "Installation du logiciel", date: Date(timeIntervalSinceNow: Double(-n) * 90_000))
        }
        try await Task.sleep(for: .milliseconds(600))
        func shoot(_ file: String, _ view: some View, _ size: CGSize) async throws {
            let host = NSHostingView(rootView: view)
            host.appearance = NSAppearance(named: .aqua)
            let w = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: true)
            w.isReleasedWhenClosed = false; w.contentView = host
            host.frame = CGRect(origin: .zero, size: size)
            host.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(700)); host.layoutSubtreeIfNeeded()
            let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try #require(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: paths[1]).appendingPathComponent("\(file).png"))
        }
        m.tab = .videos
        try await shoot("videos", RootView(model: m) { _ in }, CGSize(width: 1240, height: 700))
        m.tab = .library
        try await shoot("entete-990", RootView(model: m) { _ in }, CGSize(width: 990, height: 600))
        try await shoot("enregistrer", RecordMenu(videos: m.videos, keys: m.shortcuts) { _ in }.background(Color.white), CGSize(width: 300, height: 400))
        let bar = RecordBar(pause: {}, stop: {})
        bar.show(65, paused: false)
        let rep = try #require(bar.bitmapImageRepForCachingDisplay(in: bar.bounds))
        bar.cacheDisplay(in: bar.bounds, to: rep)
        try #require(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: paths[1]).appendingPathComponent("barre-video.png"))
    }
}
