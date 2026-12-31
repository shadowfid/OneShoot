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
private func tone(at t: Double, count: Int = 1024, force: Double = 8000) -> CMSampleBuffer {
    var f = AudioStreamBasicDescription(mSampleRate: 48000, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
                                        mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0)
    var d: CMAudioFormatDescription?, block: CMBlockBuffer?, out: CMSampleBuffer?
    CMAudioFormatDescriptionCreate(allocator: nil, asbd: &f, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &d)
    let pcm = (0..<count).flatMap { i -> [Int16] in let v = Int16(force * sin(2 * .pi * 440 * (t + Double(i) / 48000))); return [v, v] }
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
    private func movie(_ url: URL, _ w: Int = 640, _ h: Int = 360, sound: Bool = true, hush: ClosedRange<Double>? = nil) async throws -> Double {
        let m = try MovieWriter(url: url, width: w, height: h, fps: 30, sounds: sound ? [.system] : [])
        let images = [red, green, blue].map { still(w, h, $0) }
        var said = 100.0
        for n in 0..<105 {
            let t = 100 + Double(n) / 30
            if n == 45 { m.pause(at: at(t)) }
            if n == 60 { m.resume(at: at(t)) }
            let real = n < 45 ? n : max(45, n - 15)
            m.frame(images[min(2, real / 30)], at: at(t))
            while sound, said < t { m.sound(tone(at: said, force: hush?.contains(said - 100) == true ? 60 : 8000), .system); said += 1024 / 48000 }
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
    private func now(_ v: VideoModel) -> VideoRecord { var r = v.record!; r.edit = v.state; return r }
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

    // MARK: Studio

    private func mouse(_ v: NSView, _ type: NSEvent.EventType, _ p: CGPoint) {
        let e = NSEvent.mouseEvent(with: type, location: v.convert(p, to: nil), modifierFlags: [], timestamp: 0, windowNumber: v.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        switch type { case .leftMouseDown: v.mouseDown(with: e); case .leftMouseDragged: v.mouseDragged(with: e); default: v.mouseUp(with: e) }
    }
    private func drag(_ v: NSView, _ a: CGPoint, _ b: CGPoint) { mouse(v, .leftMouseDown, a); mouse(v, .leftMouseDragged, b); mouse(v, .leftMouseUp, b) }
    private func key(_ v: NSView, _ code: UInt16) {
        v.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: v.window!.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!)
    }
    private func hold(_ v: NSView, _ size: CGSize) -> NSWindow {
        let w = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false
        v.frame = CGRect(origin: .zero, size: size)
        w.contentView?.addSubview(v)
        v.layoutSubtreeIfNeeded()
        return w
    }

    @Test func drawingOnTheVideo() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.undo.groupsByEvent = false
        func step(_ body: () -> Void) { v.undo.beginUndoGrouping(); body(); v.undo.endUndoGrouping() }
        v.open(id)
        let p = Playback()
        p.show(try #require(v.record), v.store); await p.settled()
        // 320 × 180 points de vidéo dans 640 × 360 points d'écran, avec 16 points de marge.
        let s = StageView(v, p), w = hold(s, CGSize(width: 672, height: 392))
        #expect(s.canvas == CGRect(x: 16, y: 16, width: 640, height: 360) && w.contentView != nil)
        p.seek(1)
        v.tool = .rectangle
        step { drag(s, CGPoint(x: 116, y: 116), CGPoint(x: 316, y: 216)) }
        var n = try #require(v.state.notes.first)
        #expect(n.annotation.frame == CGRect(x: 50, y: 50, width: 100, height: 50) && v.pick == .note(n.id) && v.tool == .select)
        #expect(n.start == 1 && abs(n.end - v.record!.media[0].duration) < 0.01) // trois secondes, sans dépasser la fin
        step { drag(s, CGPoint(x: 160, y: 117), CGPoint(x: 180, y: 137)) } // par son bord : elle se déplace
        #expect(v.state.notes[0].annotation.frame == CGRect(x: 60, y: 60, width: 100, height: 50))
        // Un clic à côté désélectionne ; un geste trop court ne pose rien.
        mouse(s, .leftMouseDown, CGPoint(x: 600, y: 340)); mouse(s, .leftMouseUp, CGPoint(x: 600, y: 340))
        #expect(v.pick == nil)
        v.tool = .arrow
        drag(s, CGPoint(x: 400, y: 300), CGPoint(x: 402, y: 301))
        #expect(v.state.notes.count == 1)
        // Le floutage couvre tout le fichier.
        v.tool = .blur
        step { drag(s, CGPoint(x: 20, y: 20), CGPoint(x: 336, y: 196)) }
        n = try #require(v.state.notes.last)
        #expect(n.hides && n.start == 0 && n.end == v.record!.media[0].duration)
        step { key(s, 51) }
        #expect(v.state.notes.count == 1)
        v.undo.undo()
        #expect(v.state.notes.count == 2 && v.store.load()[0].edit == v.state) // enregistré à chaque étape
        v.tool = .text
        step { mouse(s, .leftMouseDown, CGPoint(x: 400, y: 60)); mouse(s, .leftMouseUp, CGPoint(x: 400, y: 60)) }
        #expect(v.pickedNote?.annotation.text == "Votre texte")
        p.stop()
    }

    @Test func theTimelineCutsTrimsAndMoves() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.undo.groupsByEvent = false
        func step(_ body: () -> Void) { v.undo.beginUndoGrouping(); body(); v.undo.endUndoGrouping() }
        v.open(id)
        let p = Playback()
        p.show(try #require(v.record), v.store); await p.settled()
        let t = TimelineStrip(v, p), w = hold(t, CGSize(width: 628, height: 150)), long = v.state.length // environ 200 points par seconde
        #expect(w.contentView != nil && abs(t.pace - 200) < 5)
        mouse(t, .leftMouseDown, CGPoint(x: t.x(1), y: 5)); mouse(t, .leftMouseUp, CGPoint(x: t.x(1), y: 5))
        #expect(abs(p.head.time - 1) < 0.01)
        step { v.split(at: p.head.time) }
        #expect(v.state.clips.count == 2 && v.pick == .clip(v.state.clips[1].id))
        // Tirer le bord droit du premier passage d'une demi-seconde.
        let edge = t.clipFrame(0).maxX - 3
        step { drag(t, CGPoint(x: edge, y: 40), CGPoint(x: edge - t.pace / 2, y: 40)) }
        #expect(abs(v.state.clips[0].end - 0.5) < 0.02 && abs(v.state.length - (long - 0.5)) < 0.02)
        // Glisser le second avant le premier.
        let second = v.state.clips[1].id
        step { drag(t, CGPoint(x: t.clipFrame(1).midX, y: 40), CGPoint(x: t.x(0) + 5, y: 40)) }
        #expect(v.state.clips[0].id == second && t.target == nil)
        v.undo.undo()
        #expect(v.state.clips[1].id == second)
        // Une annotation se déplace et se raccourcit dans le temps.
        p.seek(0.6)
        step { v.add(VideoTool.rectangle.made(VideoTool.rectangle.sample, from: .zero, to: CGPoint(x: 50, y: 50), number: 1, in: CGSize(width: 320, height: 180))!, at: 0.6) }
        let n = v.state.notes[0], bar = t.bars(0)[0]
        step { drag(t, CGPoint(x: bar.maxX - 2, y: bar.midY), CGPoint(x: bar.maxX - 2 - t.pace, y: bar.midY)) }
        #expect(abs(v.state.notes[0].end - (n.end - 1)) < 0.02 && v.state.notes[0].start == n.start)
        // Supprimer le passage choisi ; le dernier reste.
        v.pick = .clip(second); step { key(t, 51) }
        #expect(v.state.clips.count == 1)
        v.pick = .clip(v.state.clips[0].id); key(t, 51)
        #expect(v.state.clips.count == 1)
        p.stop()
    }

    @Test func markersHaveTheirOwnTracks() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.undo.groupsByEvent = false
        func step(_ body: () -> Void) { v.undo.beginUndoGrouping(); body(); v.undo.endUndoGrouping() }
        v.open(id)
        let p = Playback()
        p.show(try #require(v.record), v.store); await p.settled()
        let t = TimelineStrip(v, p), w = hold(t, CGSize(width: 628, height: 220)), film = t.clipFrame(0).minY
        func letter(_ s: String, _ code: UInt16) { t.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code)!) }
        // M pose un repère : une piste apparaît au-dessus de la vidéo, et l'étiquette attend son nom.
        p.seek(1)
        step { letter("m", 41) }
        let first = try #require(v.pickedMarker)
        #expect(v.state.markerTracks.map(\.name) == ["Repères"] && v.naming == first.id && abs(first.time - 1) < 0.01)
        #expect(t.clipFrame(0).minY == film + 28 && t.flags().count == 1 && t.flags()[0].frame.maxY < t.clipFrame(0).minY)
        // Double-clic dans la piste : un second, là où l'on clique.
        let row = t.flags()[0].frame.midY
        step { t.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: t.convert(CGPoint(x: t.x(2), y: row), to: nil), modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 2, pressure: 1)!); mouse(t, .leftMouseUp, CGPoint(x: t.x(2), y: row)) }
        #expect(v.state.markers.count == 2 && abs(v.state.markers[1].time - 2) < 0.01)
        // ↑ et ↓ passent de l'un à l'autre.
        letter("", 126)
        #expect(abs(p.head.time - 1) < 0.01 && v.pick == .marker(first.id))
        letter("", 125)
        #expect(abs(p.head.time - 2) < 0.01)
        // Un clic ne déplace pas ; glisser, si, et ça s'annule.
        let f = t.flags()[0].frame
        drag(t, CGPoint(x: f.minX + 5, y: f.midY), CGPoint(x: f.minX + 6, y: f.midY))
        #expect(v.state.markers[0] == first)
        step { drag(t, CGPoint(x: f.minX + 5, y: f.midY), CGPoint(x: f.minX + 5 + t.pace / 2, y: f.midY)) }
        #expect(abs(v.state.markers[0].time - 1.5) < 0.02 && abs(p.head.time - 1.5) < 0.02)
        v.undo.undo()
        #expect(v.state.markers[0] == first)
        // Vers une seconde piste, sans changer de moment.
        step { v.addMarkerTrack() }
        let second = v.state.markerTracks[1].id, g = t.flags()[0].frame
        step { drag(t, CGPoint(x: g.minX + 5, y: g.midY), CGPoint(x: g.minX + 5, y: g.midY + 28)) }
        #expect(v.state.markers[0].track == second && v.state.markers[0].time == first.time)
        // Clic droit : poser sur la vidéo, ou régler une étiquette.
        func menu(_ at: CGPoint) -> [String] { t.menu(for: NSEvent.mouseEvent(with: .rightMouseDown, location: t.convert(at, to: nil), modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)?.items.map(\.title) ?? [] }
        let onFilm = menu(CGPoint(x: t.x(0.5), y: t.clipFrame(0).midY)), onFlag = menu(CGPoint(x: t.flags()[0].frame.minX + 4, y: t.flags()[0].frame.midY))
        #expect(onFilm == ["Poser un repère ici", "Poser une région ici", "Poser un début ici", "Poser une fin ici", "Poser un repère de couleur"] && onFlag.first == "Renommer" && onFlag.contains("Couleur"))
        // Supprimer la piste emporte ses repères ; ⌘Z les ramène.
        v.pick = .markers(second)
        step { key(t, 51) }
        #expect(v.state.markers.count == 1 && v.state.markerTracks.count == 1)
        v.undo.undo()
        #expect(v.state.markers.count == 2 && v.store.load()[0].edit == v.state)
        p.stop()
    }

    @Test func silencesGoWithTheirImages() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.open(id)
        await v.findSilences()
        #expect(v.quiet == []) // le son est continu
        // Le même film, avec un souffle entre 0,5 et 1,4 s.
        let other = UUID()
        _ = try await movie(v.store.prepare(other, file: "a.mov"), hush: 0.5...1.4)
        await v.add(other, file: "a.mov", scale: 2, title: "Pause")
        v.open(other)
        await v.findSilences()
        #expect(v.quiet == []) // moins d'une seconde
        v.silence.least = 0.5
        await v.findSilences()
        let q = try #require(v.quiet)
        #expect(q.count == 1 && abs(q[0].lowerBound - 0.65) < 0.07 && abs(q[0].upperBound - 1.25) < 0.07, "\(q)")
        let long = v.state.length
        v.removeSilences()
        #expect(v.state.clips.count == 2 && abs(long - v.state.length - 0.6) < 0.1 && v.quiet == nil)
        #expect(v.record?.edit == v.state)
        let r = try #require(v.record)
        let before = try await image(r, v, 0.4), after = try await image(r, v, 0.9)
        #expect(shows(pixel(before, 0.75, 0.75), red) && shows(pixel(after, 0.75, 0.75), green))
        await v.findSilences()
        #expect(v.quiet == [])
        v.undo.undo()
        #expect(v.state.clips.count == 1 && abs(v.state.length - long) < 0.001)
        // En accéléré : les images restent, quatre fois plus vite et muettes.
        await v.findSilences()
        v.hurry = true; v.removeSilences()
        #expect(v.state.clips.map(\.speed) == [1, 4, 1] && v.state.clips[1].volume == 0 && abs(long - v.state.length - 0.45) < 0.1)
        await v.findSilences()
        #expect(v.quiet == []) // déjà accélérés
        v.pick = .silences
        #expect(!v.canRemovePicked)
    }

    @Test func anImageOfTheVideoGoesToTheLibrary() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("oneshoot-\(UUID().uuidString)")
        let name = "oneshoot-image-\(UUID().uuidString)", d = try #require(UserDefaults(suiteName: name)), board = NSPasteboard(name: NSPasteboard.Name("oneshoot-image-\(UUID().uuidString)"))
        defer { try? FileManager.default.removeItem(at: root); d.removePersistentDomain(forName: name); board.releaseGlobally() }
        let m = AppModel(store: try CaptureStore(root: root), defaults: d, pasteboard: board), id = UUID()
        _ = try await movie(m.videos.store.prepare(id, file: "a.mov"))
        await m.videos.add(id, file: "a.mov", scale: 2, title: "Essai")
        m.tab = .videos; m.videos.open(id)
        var box = Annotation(kind: .rectangle, start: CGPoint(x: 200, y: 100), end: CGPoint(x: 300, y: 170))
        box.filled = true; box.color = .white
        m.videos.add(box, at: 1.2)
        await m.videos.snapshot(at: 1.5)
        let c = try #require(m.record), i = try #require(m.image)
        #expect(m.tab == .editor && c.pixelWidth == 640 && c.pixelHeight == 360 && c.scale == 2 && c.title.hasPrefix("Essai"))
        #expect(shows(pixel(i, 0.6, 0.2), green) && shows(pixel(i, 0.78, 0.75), (1, 1, 1))) // l'annotation est dans l'image
        #expect(m.videos.current == id && !m.videos.importing)
        await m.videos.snapshot(at: 99) // après la fin : la dernière image
        let last = try #require(m.image)
        #expect(m.captures.count == 2 && shows(pixel(last, 0.6, 0.2), blue))
    }

    @Test func everyPassageGetsItsFile() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.open(id)
        for (a, b, n) in [(0.2, 0.7, "Début de la voix"), (1.0, 1.8, "Début : prix/total")] {
            v.addMarker(at: a, .start, name: false)
            var s = try #require(v.pickedMarker)
            s.name = n; v.update(s); v.closeStretch(s, at: b)
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("oneshoot-passages-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        // Un fichier déjà là n'est pas remplacé.
        let old = dir.appendingPathComponent("01 - voix.mp4")
        try Data("à garder".utf8).write(to: old)
        var written: [URL] = []
        v.exportPassages(id, .light, to: dir) { written = $0 }
        #expect(v.progress != nil)
        await v.finishExport()
        #expect(written.map(\.lastPathComponent) == ["01 - voix 2.mp4", "02 - prix-total.mp4"] && v.progress == nil)
        #expect(try Data(contentsOf: old) == Data("à garder".utf8))
        for (u, long) in zip(written, [0.5, 0.8]) { #expect(abs(try await AVURLAsset(url: u).load(.duration).seconds - long) < 0.1) }
        // Arrêté, il n'annonce rien et rend la main.
        written = []
        v.exportPassages(id, .light, to: dir) { written = $0 }
        v.cancelExport(); await v.finishExport()
        #expect(written.isEmpty && v.progress == nil)
    }

    @Test func markersArePlacedWithTheirColour() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.open(id)
        let p = Playback()
        p.show(try #require(v.record), v.store); await p.settled()
        let t = TimelineStrip(v, p), w = hold(t, CGSize(width: 628, height: 220))
        func press(_ s: String, _ code: UInt16) { t.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code)!) }
        // La troisième touche des chiffres, même si elle écrit « " » sur un clavier français.
        p.seek(0.3); press("\"", 20)
        #expect(v.pickedMarker?.color == Marker.palette[2])
        // Au même endroit, une autre touche change la couleur sans poser de second repère.
        press("1", 83)
        #expect(v.state.markers.count == 1 && v.pickedMarker?.color == Marker.palette[0])
        // M en prend une nouvelle ; une couleur fixée au menu sert à tous, et reste au prochain lancement.
        p.seek(0.6); press("m", 41)
        #expect(v.pickedMarker?.color == Marker.palette[1])
        v.markerInk = Marker.palette[4]
        p.seek(0.9); press("m", 41)
        #expect(v.pickedMarker?.color == Marker.palette[4])
        v.markerInk = nil
        // I puis O : la fin prend la couleur du début. Repeinte à la main, elle la garde.
        p.seek(1.2); press("i", 34)
        let start = try #require(v.pickedMarker)
        p.seek(1.6); press("o", 31)
        let end = try #require(v.pickedMarker)
        #expect(start.color == Marker.palette[2] && end.color == start.color)
        v.paint(end, .red); v.named(end.id)
        #expect(v.pickedMarker?.color == .red && v.store.load()[0].edit == v.state)
        p.stop()
    }

    @Test func regionsAreStretchedByTheirHandles() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.undo.groupsByEvent = false
        func step(_ body: () -> Void) { v.undo.beginUndoGrouping(); body(); v.undo.endUndoGrouping() }
        v.open(id)
        let p = Playback()
        p.show(try #require(v.record), v.store); await p.settled()
        let t = TimelineStrip(v, p), w = hold(t, CGSize(width: 628, height: 260))
        #expect(w.contentView != nil)
        func span(_ i: Int) -> [Double] { t.flags().filter { $0.marker.id == v.state.markers[i].id }.flatMap { [$0.at, $0.to] }.map { ($0 * 20).rounded() / 20 } }
        step { v.addMarker(at: 1, name: false) }
        var y = t.flags()[0].frame.midY
        // Le rond déplace, le chevron de droite étend.
        step { drag(t, CGPoint(x: t.x(1), y: y), CGPoint(x: t.x(0.5), y: y)) }
        #expect(span(0) == [0.5, 0.5])
        step { drag(t, CGPoint(x: t.x(0.5) + 8, y: y), CGPoint(x: t.x(1.2) + 8, y: y)) }
        #expect(span(0) == [0.5, 1.2] && v.state.markers[0].kind == .region && abs(p.head.time - 1.2) < 0.02)
        // La seconde région la touche : le rond commun déplace la frontière des deux.
        step { v.addRegion(1.2, 2, on: v.state.markerTracks[0].id, name: false) }
        step { drag(t, CGPoint(x: t.x(1.2), y: y), CGPoint(x: t.x(1.5), y: y)) }
        #expect(span(0) == [0.5, 1.5] && span(1) == [1.5, 2])
        v.undo.undo()
        #expect(span(0) == [0.5, 1.2] && span(1) == [1.2, 2])
        // Un chevron n'emmène que la sienne : « > » est la fin de la première.
        step { drag(t, CGPoint(x: t.x(1.2) + 8, y: y), CGPoint(x: t.x(0.9) + 8, y: y)) }
        #expect(span(0) == [0.5, 0.9] && span(1) == [1.2, 2])
        // Par le milieu, elle se déplace entière, même vers une autre piste.
        let f = t.flags()[1].frame
        step { drag(t, CGPoint(x: f.midX, y: y), CGPoint(x: f.midX + t.pace * 0.4, y: y)) }
        #expect(span(1) == [1.6, 2.4])
        // Tirée par-dessus l'autre, elle passe sur une seconde ligne, et la vidéo descend d'autant.
        let film = t.clipFrame(0).minY
        step { drag(t, CGPoint(x: t.x(0.9), y: y), CGPoint(x: t.x(2), y: y)) }
        #expect(span(0) == [0.5, 2] && t.clipFrame(0).minY == film + Lanes.label && t.flags()[1].frame.minY > t.flags()[0].frame.maxY)
        // Refermée sur son début, elle redevient un instant.
        y = t.flags()[0].frame.midY
        step { drag(t, CGPoint(x: t.x(2), y: y), CGPoint(x: t.x(0.5) + 1, y: y)) }
        #expect(span(0) == [0.5, 0.5] && v.state.markers[0].kind == .point && v.store.load()[0].edit == v.state)
        p.stop()
    }

    @Test func aRangeIsLabelledInTheTimeline() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.undo.groupsByEvent = false
        func step(_ body: () -> Void) { v.undo.beginUndoGrouping(); body(); v.undo.endUndoGrouping() }
        v.open(id)
        let p = Playback()
        v.playback = p
        p.show(try #require(v.record), v.store); await p.settled()
        let t = TimelineStrip(v, p), w = hold(t, CGSize(width: 628, height: 260))
        func press(_ s: String, _ code: UInt16, _ m: NSEvent.ModifierFlags = []) { t.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: m, timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code)!) }
        func click(_ at: CGPoint) { mouse(t, .leftMouseDown, at); mouse(t, .leftMouseUp, at) }
        func near(_ r: ClosedRange<Double>?, _ a: Double, _ b: Double) -> Bool { r.map { abs($0.lowerBound - a) < 0.03 && abs($0.upperBound - b) < 0.03 } ?? false }
        // Glisser dans le vide sous la vidéo choisit une plage, dans les deux sens ; la règle non.
        var y = t.clipFrame(0).maxY + 12
        drag(t, CGPoint(x: t.x(1), y: y), CGPoint(x: t.x(0.4), y: y))
        #expect(near(v.range, 0.4, 1) && abs(p.head.time - 0.4) < 0.03)
        drag(t, CGPoint(x: t.x(1), y: 5), CGPoint(x: t.x(1.5), y: 5))
        #expect(v.range == nil && abs(p.head.time - 1.5) < 0.03)
        // ⌘B l'étiquette ; le nom s'écrit dans la frise.
        drag(t, CGPoint(x: t.x(0.4), y: y), CGPoint(x: t.x(1), y: y))
        step { press("b", 11, .command) }
        let one = try #require(v.pickedMarker)
        #expect(one.kind == .region && v.naming == one.id && near(v.range, 0.4, 1))
        v.naming = nil
        step { t.write(one.id); t.pen.field.stringValue = "Question 1"; t.written(one.id, "Question 1"); _ = t.pen.command(#selector(NSResponder.insertNewline(_:))) }
        #expect(v.state.markers[0].name == "Question 1" && t.pen.id == nil && t.pen.field.superview == nil && v.store.load()[0].edit == v.state)
        // La même touche ne l'étiquette pas deux fois.
        step { press("m", 41) }
        #expect(v.state.markers.count == 2 && v.state.markers[1].kind == .point)
        step { v.removePicked() }
        y = t.clipFrame(0).maxY + 12
        drag(t, CGPoint(x: t.x(1.2), y: y), CGPoint(x: t.x(2.2), y: y))
        step { press("b", 11, .command) }
        let two = try #require(v.pickedMarker)
        // Un clic sur le nom choisit sa plage et l'ouvre ; Tab passe à la suivante, en boucle.
        v.naming = nil; v.range = nil
        click(CGPoint(x: t.flags()[0].frame.midX, y: t.flags()[0].frame.midY))
        #expect(v.naming == one.id && near(v.range, 0.4, 1))
        step { t.write(one.id); _ = t.pen.command(#selector(NSResponder.insertTab(_:))) }
        #expect(t.pen.id == two.id && near(v.range, 1.2, 2.2))
        step { _ = t.pen.command(#selector(NSResponder.insertTab(_:))) }
        #expect(t.pen.id == one.id && t.pen.field.stringValue == "Question 1")
        // Échap rend le nom d'avant.
        step { t.written(one.id, "Autre"); _ = t.pen.command(#selector(NSResponder.cancelOperation(_:))) }
        #expect(v.state.markers[0].name == "Question 1" && t.pen.id == nil)
        // Effacer dans un nom vide supprime l'étiquette, et ⌘Z la ramène.
        step { t.write(two.id); _ = t.pen.command(#selector(NSResponder.deleteBackward(_:))) }
        #expect(v.state.markers.count == 1)
        v.undo.undo()
        #expect(v.state.markers.count == 2)
        // La lecture d'une plage s'arrête à sa fin et revient à son début.
        v.range = 0.5...0.9
        p.play(0.5...0.9); p.checkEnd(at: 0.7)
        #expect(p.range != nil)
        p.checkEnd(at: 0.9)
        #expect(p.range == nil && abs(p.head.time - 0.5) < 0.001 && p.player.rate == 0)
        // Retirer la plage ; puis ne garder que la fin.
        let long = v.state.length
        step { v.cut(0.4...1) }
        #expect(abs(v.state.length - long + 0.6) < 0.02 && v.range == nil && v.state.spots().count == 1)
        step { v.cut(0.6...1.6, keep: true) }
        #expect(abs(v.state.length - 1) < 0.02 && near(v.state.spots()[0].at...v.state.spots()[0].to, 0, 1))
        var said = ""
        v.fail = { said = $0 }
        v.cut(0...v.state.length)
        #expect(!said.isEmpty && abs(v.state.length - 1) < 0.02)
        // Étiquettes venues d'un fichier.
        let file = v.store.root.appendingPathComponent("Entretien.txt")
        try Data("0.1\t0.5\tRéponse\n".utf8).write(to: file)
        step { v.importLabels(file) }
        #expect(v.state.markerTracks.last?.name == "Entretien" && v.state.markers.last?.name == "Réponse" && v.pick == .markers(v.state.markerTracks.last!.id))
        p.stop()
    }

    @Test func startsAndEndsSurroundTheirPassage() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.open(id)
        let p = Playback()
        p.show(try #require(v.record), v.store); await p.settled()
        let t = TimelineStrip(v, p), w = hold(t, CGSize(width: 628, height: 220))
        func letter(_ s: String, _ code: UInt16) { t.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code)!) }
        p.seek(0.5); letter("i", 34)
        var start = try #require(v.pickedMarker)
        #expect(start.kind == .start && start.label == "Début")
        start.name = "Début de la voix"; start.color = .green; v.update(start)
        v.closeStretch(start, at: 1.5)
        let end = try #require(v.pickedMarker)
        #expect(end.kind == .end && end.name == "Fin de la voix" && end.color == .green)
        // L'étiquette du début part de son trait, celle de la fin s'y arrête.
        let f = t.flags()
        #expect(abs(f[0].frame.minX - t.x(0.5)) < 0.1 && abs(f[1].frame.maxX - t.x(1.5)) < 0.1 && f[0].frame.maxX <= f[1].frame.minX)
        // O pose une fin seule.
        p.seek(1.8); letter("o", 31)
        #expect(v.pickedMarker?.kind == .end && v.state.stretches(on: start.track).count == 1)
        // Seul le passage est écrit.
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("oneshoot-passage-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: out) }
        await withCheckedContinuation { c in v.export(id, .full, part: 0.5...1.5, to: out) { c.resume() } }
        let long = try await AVURLAsset(url: out).load(.duration).seconds
        #expect(abs(long - 1) < 0.1)
        p.stop()
    }

    @Test func addingAVideoBringsItsMarkers() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        await v.bring(v.store.url(try #require(v.records.first).media[0], of: id))
        let other = try #require(v.records.first { $0.id != id })
        v.open(other.id); v.addMarker(at: 1)
        v.open(id); v.addMarker(at: 2)
        let before = v.state.length
        await v.append(try #require(v.records.first { $0.id == other.id }))
        let at = v.state.spots().map(\.at)
        #expect(v.state.markerTracks.count == 1 && at.count == 2 && abs(at[0] - 2) < 0.01 && abs(at[1] - before - 1) < 0.01)
    }

    @Test func addingAVideoBringsItsBlurs() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        await v.bring(v.store.url(try #require(v.records.first).media[0], of: id))
        let other = try #require(v.records.first { $0.id != id })
        v.open(other.id)
        v.add(VideoTool.blur.made(VideoTool.blur.sample, from: .zero, to: CGPoint(x: 300, y: 150), number: 1, in: CGSize(width: 640, height: 360))!, at: 0)
        v.open(id)
        let before = v.state.length
        await v.append(try #require(v.records.first { $0.id == other.id }))
        #expect(v.record?.media.count == 2 && v.state.clips.count == 2 && v.state.notes.count == 1)
        #expect(abs(v.state.length - 2 * before) < 0.01 && v.state.spans(v.state.notes[0]) == [before...(2 * before)])
        v.bin = { try FileManager.default.removeItem(at: v.store.folder($0)) } // dossier d'essai
        v.delete(other.id)
        // Le montage se suffit : la vidéo ajoutée peut disparaître.
        let r = try #require(v.record)
        let added = try await image(r, v, before + 0.5)
        #expect(shows(pixel(added, 0.75, 0.75), red))
    }

    @Test func thePlayerAndTheTimelineShowTheRightImages() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.open(id)
        let r = try #require(v.record), p = Playback()
        p.show(r, v.store); await p.settled()
        let item = try #require(p.player.currentItem)
        let out = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        item.add(out)
        p.seek(2.5)
        var got: CGImage?
        for _ in 0..<100 where got == nil {
            try await Task.sleep(for: .milliseconds(50))
            if let b = out.copyPixelBuffer(forItemTime: CMTime(seconds: 2.5, preferredTimescale: 600), itemTimeForDisplay: nil) {
                let i = CIImage(cvPixelBuffer: b)
                got = CIContext().createCGImage(i, from: i.extent)
            }
        }
        #expect(item.status == .readyToPlay && item.error == nil)
        #expect(shows(pixel(try #require(got), 0.75, 0.75), blue, 45))
        for _ in 0..<100 where p.strips[r.media[0].id]?.count ?? 0 < 6 { try await Task.sleep(for: .milliseconds(50)) }
        let strip = try #require(p.strips[r.media[0].id])
        for (t, c) in [(0.5, red), (1.5, green), (2.5, blue)] {
            let near = try #require(strip.min { abs($0.time - t) < abs($1.time - t) })
            #expect(shows(pixel(near.image, 0.75, 0.75), c, 45), "vignette à \(t) s")
        }
        p.stop()
    }

    @Test func fastChangesNeverLeaveTheOldMontage() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.open(id)
        let p = Playback()
        p.show(try #require(v.record), v.store); await p.settled()
        let whole = try await #require(p.player.currentItem).asset.load(.duration).seconds
        // Une coupe, puis aussitôt une annotation : la lecture doit montrer la coupe.
        v.split(at: 1); v.removePicked()
        p.show(try #require(v.record), v.store)
        v.add(VideoTool.rectangle.made(VideoTool.rectangle.sample, from: .zero, to: CGPoint(x: 50, y: 50), number: 1, in: CGSize(width: 320, height: 180))!, at: 0.5)
        p.show(try #require(v.record), v.store); await p.settled()
        let cut = try await #require(p.player.currentItem).asset.load(.duration).seconds
        #expect(abs(whole - 3) < 0.1 && abs(cut - 1) < 0.05 && abs(p.length - 1) < 0.05)
        p.stop()
    }

    // MARK: Pistes

    /// Prise faite sur des pistes : image bleue (ou aucune), son du Mac et micro. Un son commence une seconde après le début.
    private func take(_ url: URL, image: Bool = false, sounds: [MovieWriter.Sound] = [.system, .mic], long: Double = 2) async throws {
        let m = try MovieWriter(url: url, width: image ? 320 : 0, height: image ? 180 : 0, fps: 30, sounds: sounds)
        if image { m.frame(still(320, 180, blue), at: at(50)) }
        for t in stride(from: 50.0, to: 50 + long, by: 1024 / 48000) {
            for s in sounds { m.sound(tone(at: t), s) }
            if Int(t * 47) % 4 == 0 { try await Task.sleep(for: .milliseconds(1)) }
        }
        #expect(abs(try await { try await m.finish(at: at(50 + long)) }() - long) < 0.05)
    }
    /// Plus fort son entre deux moments, tous sons du fichier confondus.
    private func loud(_ w: [[Float]], _ a: Double, _ b: Double) -> Float {
        w.map { l in l.enumerated().filter { Double($0.offset) >= a * Waves.rate && Double($0.offset) < b * Waves.rate }.map(\.element).max() ?? 0 }.max() ?? 0
    }
    private func heard(_ r: VideoRecord, _ v: VideoModel) async throws -> [[Float]] {
        let url = v.store.root.appendingPathComponent("\(UUID().uuidString).mp4")
        try await VideoExport.write(r, v.store, .light, to: url) { _ in }
        return await Waves.read(url)
    }

    @Test func tracksChooseWhereARecordingGoes() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        #expect(v.take == nil)
        v.open(id)
        #expect(v.take == nil && v.target == nil) // rien de choisi : une nouvelle vidéo
        let voice = v.addTrack(.mic), second = v.addTrack(.mic), mac = v.addTrack(.system), over = v.addTrack(.image)
        #expect(v.state.tracks.map(\.name) == ["Voix", "Voix 2", "Son du Mac", "Vidéo 2"])
        #expect(v.armed == [second, mac, over]) // un seul micro à la fois
        v.arm(voice); v.arm(over)
        #expect(v.take == .init(home: id, at: 0, image: nil, system: mac, mic: voice))
        v.options.system = false; v.options.mic = false
        #expect(v.options(for: v.take).system && v.options(for: v.take).mic && !v.options(for: nil).mic)
        v.arm(VideoEdit.main)
        #expect(v.take?.image == VideoEdit.main && v.take?.at == v.state.filmLength)
        v.arm(over)
        #expect(!v.armed.contains(VideoEdit.main) && v.target == "Vidéo 2, Son du Mac, Voix")
        v.removeTrack(over)
        #expect(!v.armed.contains(over))
        v.open(nil)
        #expect(v.take == nil)
    }

    @Test func aVoiceLandsAtThePlayhead() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.open(id)
        v.state.volume = 0; v.commit("Son")
        let voice = v.addTrack(.mic)
        var t = try #require(v.take)
        t.at = 1
        let o = v.options(for: t)
        #expect(!o.system && o.mic)
        try await take(v.store.folder(id).appendingPathComponent("prise-a.mov"), sounds: [.mic], long: 1.3)
        await v.lay(t, file: "prise-a.mov", scale: nil, options: o, skip: 0.3)
        let p = try #require(v.state.pieces.first)
        #expect(p.track == voice && p.at == 1 && abs(p.start - 0.3) < 0.001 && abs(p.length - 1) < 0.06 && v.pick == .piece(p.id))
        let w = try await heard(try #require(v.record), v)
        #expect(loud(w, 0.1, 0.9) < 0.02 && loud(w, 1.15, 1.9) > 0.1 && loud(w, 2.15, 2.9) < 0.02)
        // Piste éteinte : plus rien.
        v.state.tracks[0].on = false; v.commit("Éteindre")
        #expect(loud(try await { try await heard(v.record!, v) }(), 0, 3) < 0.02)
        // Une nouvelle prise au même endroit remplace l'ancienne.
        try await take(v.store.folder(id).appendingPathComponent("prise-b.mov"), sounds: [.mic], long: 1.3)
        await v.lay(t, file: "prise-b.mov", scale: nil, options: o)
        #expect(v.state.pieces.count == 1 && v.state.pieces[0].id != p.id && v.record?.media.count == 3)
    }

    @Test func aRecordingSplitsOntoItsTracks() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.open(id)
        let over = v.addTrack(.image), voice = v.addTrack(.mic)
        var t = try #require(v.take)
        t.at = 2
        v.options.system = true
        let o = v.options(for: t)
        try await take(v.store.folder(id).appendingPathComponent("prise-a.mov"), image: true)
        await v.lay(t, file: "prise-a.mov", scale: 1, options: o)
        let i = try #require(v.state.pieces(on: over).first), s = try #require(v.state.pieces(on: voice).first)
        // Le micro va sur sa piste ; le son du Mac, sans piste choisie, reste avec l'image.
        #expect(i.sounds == [0] && s.sounds == [1] && i.at == 2 && s.at == 2 && i.media == s.media)
        #expect(abs(v.state.length - 4) < 0.1 && abs(v.state.filmLength - 3) < 0.1)
        let r = try #require(v.record)
        // En vignette, en bas à droite, sur la vidéo principale ; puis sur fond noir après sa fin.
        let mid = CGPoint(x: i.box.midX + i.box.width / 4, y: i.box.midY + i.box.height / 4)
        for (time, back) in [(1.0, green), (2.5, blue), (3.5, (0.0, 0.0, 0.0))] {
            let f = try await image(r, v, time)
            #expect(shows(pixel(f, 0.1, 0.9), back), "\(time) s")
            if time > 2 { #expect(shows(pixel(f, mid.x, mid.y), blue), "\(time) s") }
        }
        v.state.pieces[0].box = CGRect(x: 0, y: 0, width: 1, height: 1); v.commit("Placer")
        let whole = try await image(try #require(v.record), v, 3.5)
        #expect(shows(pixel(whole, 0.1, 0.9), blue))
        // Et l'export garde toute la durée.
        let url = v.store.root.appendingPathComponent("a.mp4")
        try await VideoExport.write(try #require(v.record), v.store, .full, to: url) { _ in }
        let out = try await VideoBuilder.inspect(url, scale: 1)
        #expect(abs(out.duration - 4) < 0.15)
    }

    @Test func recordingAfterTheFilmAddsAClip() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.open(id)
        v.arm(VideoEdit.main)
        let t = try #require(v.take), o = v.options(for: t)
        try await take(v.store.folder(id).appendingPathComponent("prise-a.mov"), image: true, sounds: o.mic ? [.system, .mic] : [.system])
        await v.lay(t, file: "prise-a.mov", scale: 1, options: o)
        #expect(v.state.clips.count == 2 && abs(v.state.filmLength - 5) < 0.1 && v.state.clips[1].sounds == [0] && v.state.pieces.isEmpty)
    }

    @Test func aBlurFollowsItsVideoOntoATrack() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        await v.bring(v.store.url(try #require(v.records.first).media[0], of: id))
        let other = try #require(v.records.first { $0.id != id })
        v.open(other.id)
        var hide = VideoTool.blur.made(VideoTool.blur.sample, from: .zero, to: CGPoint(x: 640, y: 360), number: 1, in: CGSize(width: 640, height: 360))!
        hide.blur = .solid; hide.color = .yellow
        v.add(hide, at: 0)
        let extra = v.addTrack(.mic)
        v.state.pieces.append(Piece(track: extra, media: other.media[0].id, at: 0.5, start: 0, end: 1)); v.commit("Son")
        v.open(id)
        let onto = v.addTrack(.image, armed: false)
        await v.append(try #require(v.records.first { $0.id == other.id }), onto: onto)
        #expect(v.armed.isEmpty && v.state.clips.count == 1 && v.state.pieces(on: onto).count == 1 && v.state.tracks.count == 2 && v.state.pieces.count == 2)
        let b = try #require(v.state.pieces(on: onto).first).box
        // Même en lecture dans le studio, où les annotations de la vidéo principale sont dessinées à part.
        let built = try await VideoBuilder.build(try #require(v.record), v.store) { _ in false }
        let f = try await VideoBuilder.generator(built, largest: 2000).image(at: at(0.5)).image, y = pixel(f, b.midX, b.midY)
        #expect(y[0] > 200 && y[1] > 150 && y[2] < 110, "\(y)")
        // Un son du Mac se pose sur une piste.
        try await take(v.store.root.appendingPathComponent("musique.mov"), sounds: [.system])
        await v.append(file: v.store.root.appendingPathComponent("musique.mov"), onto: v.addTrack(.mic, named: "Musique"))
        #expect(v.pickedPiece.flatMap { v.state.track($0.track) }?.name == "Musique" && v.armed.isEmpty)
    }

    @Test func aLostTakeComesBackSwitchedOff() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        try await take(v.store.folder(id).appendingPathComponent("prise-a.mov"))
        let again = VideoModel(store: v.store, defaults: UserDefaults())
        await again.recover(); await again.recover()
        let e = try #require(again.records.first).edit
        #expect(e.tracks.map(\.name) == ["Prise retrouvée"] && !e.tracks[0].on && e.pieces.count == 1 && abs(e.length - 3) < 0.1)
    }

    @Test func theUpperVideoTrackIsInFront() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        func step(_ body: () -> Void) { body() }
        v.open(id)
        let film = v.record!.media[0].id, a = v.addTrack(.image, armed: false), voice = v.addTrack(.mic, armed: false), b = v.addTrack(.image, armed: false), music = v.addTrack(.system, armed: false)
        // Deux images au même endroit : la rouge du début sur a, la bleue de la fin sur b.
        v.state.pieces = [Piece(track: a, media: film, at: 1, start: 0, end: 0.9), Piece(track: b, media: film, at: 1, start: 2.05, end: 2.95)]
        step { v.commit("Préparer") }
        func front() async throws -> [Int] { try await pixel(VideoBuilder.generator(VideoBuilder.build(try #require(v.record), v.store), largest: 640).image(at: at(1.4)).image, 0.75, 0.75) }
        func order() -> [UUID] { Lanes(v.state).rows.compactMap { if case .track(let t) = $0.row { t.id } else { nil } } }
        #expect(order() == [b, a, voice, music])
        let blue = try await front()
        #expect(blue[2] > 150 && blue[0] < 100, "\(blue)")
        // On glisse le nom de la piste a au-dessus de b.
        let up = Lanes(v.state).track(b)!
        step { TrackNames.drop(a, at: up.y + 4, v); v.commit("Déplacer la piste") }
        #expect(order() == [a, b, voice, music])
        let red = try await front()
        #expect(red[0] > 150 && red[2] < 100, "\(red)")
        // Une piste d'image ne descend pas parmi les sons ; un son ne monte pas devant les images.
        TrackNames.drop(a, at: 2000, v); #expect(order() == [b, a, voice, music])
        TrackNames.drop(music, at: 0, v); #expect(order() == [b, a, music, voice] && !v.state.canMoveTrack(music, up: true))
        v.commit("Déplacer la piste")
    }

    @Test func piecesMoveInTheTimelineAndOnTheImage() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.open(id)
        let a = v.addTrack(.image, armed: false), b = v.addTrack(.image, armed: false), voice = v.addTrack(.mic)
        v.state.pieces = [Piece(track: a, media: v.record!.media[0].id, at: 0, start: 0, end: 1, box: CGRect(x: 0.5, y: 0.5, width: 0.4, height: 0.4)),
                          Piece(track: voice, media: v.record!.media[0].id, at: 0, start: 0, end: 1)]
        v.commit("Préparer")
        let p = Playback()
        v.playback = p
        p.show(try #require(v.record), v.store); await p.settled()
        let t = TimelineStrip(v, p), w = hold(t, CGSize(width: 628, height: 300)), film = v.state.pieces[0], sound = v.state.pieces[1]
        #expect(w.contentView != nil && p.player.currentItem != nil)
        p.seek(2.7)
        // Glisser d'une seconde et demie, et sur l'autre piste vidéo.
        var f = t.pieceFrame(film)
        let down = CGPoint(x: f.midX + 1.5 * t.pace, y: t.pieceFrame(film).midY - Lanes.video - Lanes.gap)
        drag(t, CGPoint(x: f.midX, y: f.midY), down)
        #expect(abs(v.state.pieces[0].at - 1.5) < 0.05 && v.state.pieces[0].track == b)
        // Un son ne va pas sur une piste vidéo.
        f = t.pieceFrame(sound)
        drag(t, CGPoint(x: f.midX, y: f.midY), CGPoint(x: f.midX + 0.5 * t.pace, y: t.pieceFrame(film).midY))
        #expect(v.state.pieces[1].track == voice && abs(v.state.pieces[1].at - 0.5) < 0.05)
        f = t.pieceFrame(v.state.pieces[1])
        drag(t, CGPoint(x: f.maxX - 2, y: f.midY), CGPoint(x: f.maxX - 2 - 0.4 * t.pace, y: f.midY))
        #expect(abs(v.state.pieces[1].length - 0.6) < 0.05)
        // Couper et supprimer le morceau choisi.
        p.seek(0.8)
        #expect(v.canSplit(at: p.head.time))
        v.split(at: p.head.time)
        #expect(v.state.pieces(on: voice).count == 2 && v.state.clips.count == 1)
        key(t, 51)
        #expect(v.state.pieces(on: voice).count == 1)
        // Sur l'image : glisser, puis tirer un coin sans déformer.
        p.seek(2)
        let s = StageView(v, p), w2 = hold(s, CGSize(width: 672, height: 392))
        #expect(w2.contentView != nil)
        drag(s, CGPoint(x: 16 + 0.7 * 640, y: 16 + 0.7 * 360), CGPoint(x: 16 + 0.3 * 640, y: 16 + 0.3 * 360))
        var box = v.state.pieces[0].box
        #expect(abs(box.minX - 0.1) < 0.01 && abs(box.minY - 0.1) < 0.01 && abs(box.width - 0.4) < 0.01)
        drag(s, CGPoint(x: 16 + 0.5 * 640, y: 16 + 0.5 * 360), CGPoint(x: 16 + 0.9 * 640, y: 16 + 0.5 * 360))
        box = v.state.pieces[0].box
        #expect(abs(box.width - 0.8) < 0.01 && abs(box.height - 0.8) < 0.01 && abs(box.minX - 0.1) < 0.01)
        p.stop()
    }

    // MARK: Zoom, images fixes, fondus

    @Test func aZoomEnlargesOnlyItsMoment() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.open(id)
        let p = Playback()
        v.playback = p
        p.show(try #require(v.record), v.store); await p.settled()
        let s = StageView(v, p), w = hold(s, CGSize(width: 672, height: 392))
        #expect(w.contentView != nil)
        // Un cadre tracé autour du damier, en haut à gauche.
        v.tool = .zoom
        drag(s, CGPoint(x: 26, y: 26), CGPoint(x: 26 + 256, y: 26 + 144))
        let z = try #require(v.pickedZoom)
        #expect(abs(z.area.width - 0.4) < 0.01 && z.area.width == z.area.height && z.start == 0 && v.tool == .select)
        // Avant : rouge à droite. Pendant : le damier remplit l'image.
        func reds(_ i: CGImage) -> Bool { shows(pixel(i, 0.75, 0.75), red) }
        v.state.zooms[0].start = 0.5; v.state.zooms[0].end = 2.5; v.commit("Moment")
        let r = try #require(v.record)
        let before = try await image(r, v, 0.3), inside = try await image(r, v, 1.4), after = try await image(r, v, 2.8)
        #expect(reds(before) && shows(pixel(after, 0.75, 0.75), blue))
        let row = (0..<40).map { pixel(inside, 0.6 + Double($0) * 0.005, 0.75)[0] }
        #expect(row.max()! - row.min()! > 150, "\(row)")
        // Ce qu'on pose pendant le zoom tombe au bon endroit de l'image d'origine.
        v.pick = nil; p.seek(1.4)
        v.tool = .rectangle
        drag(s, CGPoint(x: 16 + 0.25 * 640, y: 16 + 0.25 * 360), CGPoint(x: 16 + 0.75 * 640, y: 16 + 0.75 * 360))
        let f = try #require(v.pickedNote).annotation.frame, a = v.state.zooms[0].area
        #expect(abs(f.minX / 320 - (a.minX + a.width * 0.25)) < 0.01 && abs(f.width / 320 - a.width * 0.5) < 0.01)
        // Régler le cadre : le déplacer, puis tirer un coin.
        v.pick = .zoom(z.id)
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: 16 + x * 640, y: 16 + y * 360) }
        drag(s, at(a.midX, a.midY), at(a.midX + 0.3, a.midY + 0.3))
        #expect(abs(v.state.zooms[0].area.minX - a.minX - 0.3) < 0.01)
        let b = v.state.zooms[0].area
        drag(s, at(b.maxX, b.maxY), at(b.minX + 0.25, b.minY + 0.25))
        #expect(abs(v.state.zooms[0].area.width - 0.25) < 0.01 && abs(v.state.zooms[0].area.minX - b.minX) < 0.01)
        let t = TimelineStrip(v, p), w2 = hold(t, CGSize(width: 628, height: 300)), bar = t.zoomBars(0)[0]
        #expect(w2.contentView != nil)
        drag(t, CGPoint(x: bar.maxX - 2, y: bar.midY), CGPoint(x: bar.maxX - 2 - t.pace, y: bar.midY))
        #expect(abs(v.state.zooms[0].end - 1.5) < 0.03)
        key(t, 51)
        #expect(v.state.zooms.isEmpty)
        p.stop()
    }

    @Test func aStillImageJoinsTheFilm() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.open(id)
        let voice = v.addTrack(.mic)
        v.state.pieces.append(Piece(track: voice, media: v.record!.media[0].id, at: 2, start: 0, end: 1)); v.commit("Son")
        let p = Playback()
        v.playback = p
        p.show(try #require(v.record), v.store); await p.settled()
        p.seek(1)
        let ctx = CGContext(data: nil, width: 501, height: 281, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 501, height: 281))
        let picture = ctx.makeImage()!
        await v.append(image: picture, scale: 1, over: false)
        #expect(v.state.clips.count == 3 && v.state.clips[1].length == 4 && abs(v.state.filmLength - 7) < 0.1)
        #expect(v.state.pieces[0].at == 6) // la voix a suivi ses images
        for (t, c) in [(0.5, red), (1.2, (1.0, 1.0, 0.0)), (4.8, (1.0, 1.0, 0.0)), (5.5, green)] {
            let i = try await image(try #require(v.record), v, t)
            #expect(shows(pixel(i, 0.6, 0.6), c, 60), "\(t) s \(pixel(i, 0.6, 0.6))")
        }
        await v.append(image: picture, scale: 1, over: true)
        #expect(v.state.tracks.last?.name == "Images" && v.pickedPiece?.length == 4 && v.pickedPiece?.at == p.head.time)
        // Allongée jusqu'à une minute.
        v.state.trim(v.state.clips[1].id, end: 90, limit: v.record!.media(v.state.clips[1].media)!.duration)
        #expect(abs(v.state.clips[1].length - 60) < 0.1)
        let far = try await image({ var r = v.record!; r.edit = v.state; return r }(), v, 40)
        #expect(shows(pixel(far, 0.6, 0.6), (1, 1, 0), 60))
        p.stop()
    }

    @Test func fadesTouchImageAndSound() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.open(id)
        v.state.clips[0].fadeIn = 1; v.state.clips[0].fadeOut = 0.5; v.commit("Fondu")
        let r = try #require(v.record)
        let start = pixel(try await image(r, v, 0.02), 0.75, 0.75), half = pixel(try await image(r, v, 0.5), 0.75, 0.75), full = pixel(try await image(r, v, 1.5), 0.75, 0.75)
        #expect(start[0] < 25 && half[0] > 60 && half[0] < 200 && shows(full, green), "\(start) \(half)")
        let w = try await heard(r, v)
        #expect(loud(w, 0.02, 0.12) < loud(w, 1.2, 1.8) * 0.4 && loud(w, 1.2, 1.8) > 0.1 && loud(w, 2.88, 2.96) < loud(w, 1.2, 1.8) * 0.5)
    }

    @Test func tracksFollowUnlessToldNotTo() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.undo.groupsByEvent = false
        func step(_ body: () -> Void) { v.undo.beginUndoGrouping(); body(); v.undo.endUndoGrouping() }
        v.open(id)
        step { v.state.tracks = [Track(name: "Voix", source: .mic)]; v.state.pieces = [Piece(track: v.state.tracks[0].id, media: v.record!.media[0].id, at: 2, start: 0, end: 0.8)]; v.commit("Voix") }
        step { v.split(at: 1) }
        #expect(v.state.pieces[0].at == 2)
        step { v.pick = .clip(v.state.clips[0].id); v.removePicked() }
        #expect(abs(v.state.pieces[0].at - 1) < 0.001)
        v.undo.undo()
        #expect(v.state.pieces[0].at == 2 && v.state.clips.count == 2)
        v.follows = false
        step { v.pick = .clip(v.state.clips[0].id); v.removePicked() }
        #expect(v.state.pieces[0].at == 2)
    }

    // MARK: Transitions et sous-titres

    @Test func aBlendMixesTwoClipsWithoutChangingTheLength() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.open(id)
        v.state.split(at: 1); v.state.clips[1].blend = 0.6; v.state.clips[0].blend = 0.6 // le premier n'a rien avant lui
        // Un floutage et une annotation du premier passage, seulement.
        let media = v.record!.media[0].id
        v.state.notes = [Note(media: media, start: 0, end: 0.99, annotation: Annotation(kind: .rectangle, start: CGPoint(x: 200, y: 110), end: CGPoint(x: 300, y: 170), color: .yellow, filled: true))]
        v.commit("Transition")
        let r = try #require(v.record)
        #expect(abs(r.edit.length - 3) < 0.1 && r.edit.blend(0) == 0)
        let start = try await image(r, v, 0.05), early = pixel(try await image(r, v, 1.03), 0.6, 0.9), mid = pixel(try await image(r, v, 1.3), 0.6, 0.9), late = pixel(try await image(r, v, 1.63), 0.6, 0.9)
        #expect(shows(pixel(start, 0.6, 0.9), red))
        #expect(early[0] > 190 && early[1] < 90, "\(early)")
        #expect(mid[0] > 70 && mid[1] > 70, "\(mid)")
        #expect(shows(late, green), "\(late)")
        // L'annotation s'efface avec son image.
        let mark = pixel(try await image(r, v, 1.05), 250 / 320, 140 / 180)
        #expect(mark[0] > 200 && mark[1] > 150, "\(mark)")
        // Couper dans un passage ne répète pas la transition.
        v.state.split(at: 2)
        #expect(v.state.clips[2].blend == nil && v.state.clips[1].blend == 0.6)
    }

    @Test func everyTransitionGoesFromOneImageToTheNext() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.open(id)
        v.state.split(at: 1); v.state.clips[1].blend = 0.8
        for s in Blend.allCases {
            v.state.clips[1].style = s.rawValue
            let r = now(v)
            let first = pixel(try await image(r, v, 1.0), 0.6, 0.9), last = pixel(try await image(r, v, 1.85), 0.6, 0.9), mid = try await image(r, v, 1.4)
            #expect(first[0] > 180 && first[1] < 100, "\(s) \(first)")
            #expect(shows(last, green), "\(s) \(last)")
            let l = pixel(mid, 0.1, 0.9), c = pixel(mid, 0.5, 0.6), e = pixel(mid, 0.9, 0.9)
            switch s {
            case .black: #expect(c.max()! < 40, "\(c)")
            case .white: #expect(c.min()! > 215, "\(c)")
            case .wipe: #expect(shows(l, green) && shows(e, red), "\(l) \(e)")
            case .push, .slide: #expect(shows(l, red) && shows(e, green), "\(s) \(l) \(e)")
            case .iris: #expect(shows(c, green) && shows(e, red), "\(c) \(e)")
            case .fade, .zoom, .blur: #expect(c[0] > 50 && c[1] > 50, "\(s) \(c)")
            }
        }
    }

    @Test func theFrameTheColoursAndTheAnimationsAreExported() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.open(id)
        v.state.frame = "blue"
        let framed = try await image(now(v), v, 0.5)
        let edge = pixel(framed, 0.02, 0.5), inside = pixel(framed, 0.6, 0.85)
        #expect(edge[2] > edge[0] + 40 && shows(inside, red), "\(edge) \(inside)")
        v.state.frame = nil; v.state.clips[0].tone = "mono"
        let grey = pixel(try await image(now(v), v, 0.5), 0.6, 0.85)
        #expect(grey.max()! - grey.min()! < 12, "\(grey)")
        v.state.clips[0].tone = nil
        var n = Note(media: v.record!.media[0].id, start: 0.2, end: 0.95, annotation: Annotation(kind: .rectangle, start: CGPoint(x: 200, y: 110), end: CGPoint(x: 300, y: 170), color: .yellow, filled: true))
        n.enter = "fade"; v.state.notes = [n]
        let early = pixel(try await image(now(v), v, 0.21), 250 / 320, 140 / 180), settled = pixel(try await image(now(v), v, 0.8), 250 / 320, 140 / 180)
        #expect(early[1] < 110 && settled[1] > 150, "\(early) \(settled)")
    }

    /// Une présentation de quelques pages, chacune d'une couleur.
    private func deck(_ url: URL, _ colours: [CGColor]) throws {
        var box = CGRect(x: 0, y: 0, width: 960, height: 540)
        let ctx = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
        for c in colours { ctx.beginPDFPage(nil); ctx.setFillColor(c); ctx.fill(box); ctx.endPDFPage() }
        ctx.closePDF()
    }

    @Test func aSlideIsAddedThenRewritten() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.open(id)
        let before = v.state.length
        await v.keep(.init(slide: Slide(.title, title: "Bonjour", tint: .white), length: 2, place: .start))
        let c = try #require(v.state.clips.first), old = c.media
        #expect(v.state.clips.count == 2 && abs(v.state.length - before - 2) < 0.05 && v.slide(of: c)?.title == "Bonjour" && v.pick == .clip(c.id))
        let white = pixel(try await image(v.record!, v, 1), 0.95, 0.1), film = pixel(try await image(v.record!, v, 2.5), 0.6, 0.9)
        #expect(white.min()! > 235 && shows(film, red), "\(white) \(film)")
        // Une annotation posée sur la diapositive y reste quand le texte change.
        v.state.notes.append(Note(media: old, start: 0, end: 1, annotation: Annotation(kind: .rectangle, start: CGPoint(x: 20, y: 20), end: CGPoint(x: 60, y: 60), color: .red))); v.commit("Note")
        var s = try #require(v.slide(of: c)); s.title = "Au revoir"; s.tint = .blue
        await v.keep(.init(slide: s, length: 3, place: .here, clip: c.id))
        let now = try #require(v.state.clips.first)
        #expect(now.id == c.id && now.media != old && abs(now.length - 3) < 0.01 && v.state.notes[0].media == now.media && v.slide(of: now)?.title == "Au revoir")
        let blue = pixel(try await image(v.record!, v, 1.5), 0.95, 0.1)
        #expect(blue[2] > blue[0] + 40, "\(blue)")
        // Relue du disque, elle se modifie toujours ; la suivante garde sa couleur.
        #expect(v.store.load().first?.media(now.media)?.slide?.title == "Au revoir" && v.dressed(Slide(.points)).tint == .blue)
    }

    @Test func aPresentationIsAddedPageByPage() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.open(id)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("oneshoot-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try deck(url, [CGColor(srgbRed: 1, green: 1, blue: 0, alpha: 1), CGColor(srgbRed: 0, green: 1, blue: 1, alpha: 1), CGColor(gray: 0, alpha: 1)])
        await v.append(deck: url, place: .end)
        #expect(v.state.clips.count == 4 && v.state.clips.dropFirst().allSatisfy { $0.length == 5 })
        let start = v.state.offset(1), a = pixel(try await image(v.record!, v, start + 1), 0.5, 0.5), b = pixel(try await image(v.record!, v, start + 6), 0.5, 0.5), c = pixel(try await image(v.record!, v, start + 11), 0.5, 0.5)
        #expect(a[0] > 220 && a[2] < 60 && b[0] < 60 && b[2] > 220 && c.max()! < 20, "\(a) \(b) \(c)")
        // Un fichier qui n'est pas un PDF est refusé, et rien ne change.
        var said = ""; v.fail = { said = $0 }
        try Data("non".utf8).write(to: url)
        let kept = v.state
        await v.append(deck: url, place: .end)
        #expect(!said.isEmpty && v.state == kept && !v.importing)
    }

    @Test func aVideoStartsFromATemplate() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        await v.begin(.answer, title: "Réponse")
        let r = try #require(v.record)
        #expect(r.id != id && r.title == "Réponse" && r.edit.clips.count == 2 && r.edit.length == 10 && r.width == 1920 && r.height == 1080 && v.state.markers.count == 1)
        #expect(v.store.load().count == 2 && v.store.orphans().isEmpty)
        // La vidéo filmée se glisse entre les deux diapositives.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("oneshoot-\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: file) }
        _ = try await movie(file)
        let p = Playback(); v.playback = p; p.show(r, v.store)
        for _ in 0..<100 where p.head.time < 4.9 { p.seek(5); try await Task.sleep(for: .milliseconds(20)) }
        await v.append(file: file, here: true)
        #expect(v.state.clips.count == 3 && v.slide(of: v.state.clips[1]) == nil && v.slide(of: v.state.clips[2])?.layout == .end)
        p.stop()
        v.open(id)
        await v.dress()
        #expect(v.state.clips.map { v.slide(of: $0)?.layout } == [.title, nil, .end] && v.slide(of: v.state.clips[0])?.title == "Essai" && v.state.blend(1) == 0.5)
    }

    @Test func captionsAreWrittenFollowCutsAndExport() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.open(id)
        let p = Playback()
        v.playback = p
        p.show(try #require(v.record), v.store); await p.settled()
        v.addCaption(at: 1.2)
        var c = try #require(v.pickedCaption)
        #expect(abs(c.start - 1.2) < 0.01 && abs(c.end - v.state.length) < 0.01)
        c.end = 1.8; c.text = "Bonjour à tous"; v.update(c); v.commit("Texte")
        // Le même endroit choisit celui qui s'y trouve ; le suivant se met juste après.
        v.pick = nil; v.addCaption(at: 1.5)
        #expect(v.state.captions.count == 1 && v.pickedCaption?.id == c.id)
        let after = v.nextCaption(after: c), next = try #require(after)
        #expect(abs(next - 1.8) < 0.05 && v.state.captions.count == 2 && v.pickedCaption?.id != c.id)
        var d = try #require(v.pickedCaption); d.text = "La suite"; v.update(d); v.commit("Texte")
        let back = v.nextCaption(after: c), none = v.nextCaption(after: d)
        #expect(back != nil && v.pickedCaption?.id == d.id && v.state.captions.count == 2 && none == nil) // retour au second, sans en créer
        func white(_ t: Double, _ y: ClosedRange<Double>) async throws -> Int {
            let i = try await image(try #require(v.record), v, t)
            var n = 0
            for x in 0..<40 { for k in 0..<12 {
                let at = y.lowerBound + (y.upperBound - y.lowerBound) * Double(k) / 11, p = pixel(i, 0.3 + Double(x) * 0.01, at)
                if p[0] > 200, p[1] > 200, p[2] > 200 { n += 1 }
            } }
            return n
        }
        let without = try await white(0.6, 0.86...0.94), with = try await white(1.5, 0.86...0.94)
        #expect(without == 0 && with > 5, "\(without) \(with)")
        v.state.captionLook = CaptionLook(size: .large, top: true); v.commit("En haut")
        let moved = try await white(1.5, 0.86...0.94)
        #expect(moved == 0)
        // Retirer la première seconde avance les sous-titres avec leurs images.
        v.state.split(at: 1); v.state.removeClip(v.state.clips[0].id); v.commit("Couper")
        #expect(v.state.srt.hasPrefix("1\n00:00:00,200 --> 00:00:00,800\nBonjour à tous\n\n2\n00:00:00,80"))
        #expect(v.state.srt.contains("\nLa suite\n") && v.store.load().first?.edit == v.state)
        // Dans la frise : tirer le bord sans mordre sur le voisin, puis supprimer.
        let t = TimelineStrip(v, p), w = hold(t, CGSize(width: 628, height: 300)), k = try #require(v.state.captions.firstIndex { $0.id == c.id }), bar = t.captionBars(k)[0]
        #expect(w.contentView != nil)
        drag(t, CGPoint(x: bar.maxX - 2, y: bar.midY), CGPoint(x: bar.maxX + 60, y: bar.midY))
        #expect(v.pick == .caption(c.id) && abs(v.state.captions[k].end - 1.8) < 0.01)
        drag(t, CGPoint(x: bar.maxX - 2, y: bar.midY), CGPoint(x: bar.maxX - 2 - t.pace * 0.3, y: bar.midY))
        #expect(abs(v.state.captions[k].end - 1.5) < 0.03)
        key(t, 51)
        #expect(v.state.captions.count == 1)
        p.stop()
    }

    @Test func theVoiceBecomesCaptions() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.undo.groupsByEvent = false
        var errors: [String] = []
        v.fail = { errors.append($0) }
        v.open(id)
        v.undo.beginUndoGrouping(); v.state.split(at: 1); v.commit("Couper"); v.undo.endUndoGrouping()
        var length = 0.0, asked = ""
        v.listen = { url, l in
            length = try await AVURLAsset(url: url).load(.duration).seconds; asked = l
            return [Word("Bonjour", 0.2, 0.5), Word(" à", 0.5, 0.6), Word(" tous.", 0.6, 0.9), Word(" On", 1.2, 1.4), Word(" commence", 1.4, 2)]
        }
        v.undo.beginUndoGrouping(); await v.hearCaptions("fr_FR"); v.undo.endUndoGrouping()
        #expect(abs(length - 3) < 0.15 && asked == "fr_FR" && errors.isEmpty && !v.importing && !v.listening)
        #expect(v.state.lines.map(\.caption.text) == ["Bonjour à tous.", "On commence"])
        // Une seconde écoute n'ajoute rien par-dessus.
        await v.hearCaptions("fr_FR")
        #expect(v.state.captions.count == 2 && errors.count == 1)
        v.undo.undo()
        #expect(v.state.captions.isEmpty)
        v.listen = { _, _ in [] }
        await v.hearCaptions("fr_FR")
        #expect(errors.count == 2 && v.state.captions.isEmpty)
    }

    @Test func theSoundDipsDuringABlend() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.open(id)
        v.state.split(at: 1.5); v.commit("Couper")
        let plain = try await heard(try #require(v.record), v)
        v.state.clips[1].blend = 1; v.commit("Transition")
        let soft = try await heard(try #require(v.record), v)
        #expect(loud(plain, 1.47, 1.53) > 0.1 && loud(soft, 1.47, 1.53) < loud(plain, 1.47, 1.53) * 0.5)
        #expect(loud(soft, 0.5, 1) > 0.1 && loud(soft, 2, 2.6) > 0.1)
    }

    @Test func theVideoFitsAPhone() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.open(id)
        v.addCaption(at: 0)
        if var c = v.pickedCaption { c.text = "Ouvrez la caisse"; v.update(c); v.commit("Texte") }
        let r = try #require(v.record)
        for (f, w, h) in [(VideoFormat.vertical, 1080, 1920), (.square, 1080, 1080)] {
            let url = v.store.root.appendingPathComponent("\(f.rawValue).mp4")
            try await VideoExport.write(r, v.store, f, to: url) { _ in }
            let m = try await VideoBuilder.inspect(url, scale: 1)
            #expect(m.width == w && m.height == h && abs(m.duration - 3) < 0.15)
            let i = try await VideoBuilder.generator(VideoBuilder.build(r, v.store, canvas: f.canvas), largest: 2000).image(at: at(1.5)).image
            // Au milieu, l'image entière ; autour, la même en plus sombre, sans bande noire.
            #expect(shows(pixel(i, 0.75, 0.55), green), "\(pixel(i, 0.75, 0.55))")
            let edge = pixel(i, 0.75, 0.98)
            #expect(edge[1] > 60 && edge[1] < 200 && edge[1] > edge[0] + 30, "\(edge)")
            // Ni trait sombre au bord de l'image, ni fond qui noircit en haut et en bas.
            let top = 0.5 - 607.5 / Double(h) / 2
            for y in [top + 2 / Double(h), 1 - top - 3 / Double(h)] { #expect(shows(pixel(i, 0.75, y), green), "\(f) \(y) \(pixel(i, 0.75, y))") }
            #expect(shows(pixel(i, 0.999, 0.55), green), "\(pixel(i, 0.999, 0.55))")
            for y in [0.001, 0.999] { #expect(abs(pixel(i, 0.75, y)[1] - pixel(i, 0.75, y < 0.5 ? 0.12 : 0.9)[1]) < 25, "\(f) \(y) \(pixel(i, 0.75, y))") }
            if let out = ProcessInfo.processInfo.environment["ONESHOOT_VUES"]?.split(separator: ":").last {
                try NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: String(out)).appendingPathComponent("export-\(f.rawValue).png"))
            }
        }
        // Les formats d'avant ne changent pas de forme.
        #expect(VideoFormat.full.canvas == nil && VideoFormat.light.canvas == nil && VideoFormat.vertical.type == .mpeg4Movie)
    }

    /// Modèle, vidéo glissée au milieu, effets, région et plage retirée : tout ensemble, jusqu'au fichier exporté.
    @Test func aWholeTutorialIsMadeAndExported() async throws {
        let (v, _, clean) = try await model()
        defer { clean() }
        await v.begin(.answer, title: "Réponse")
        let file = v.store.root.appendingPathComponent("filmé.mov")
        _ = try await movie(file)
        let p = Playback(); v.playback = p; p.show(try #require(v.record), v.store)
        p.seek(5)
        await v.append(file: file, here: true)
        #expect(v.state.clips.count == 3 && abs(v.state.offset(2) - 8) < 0.1)
        v.addRegion(5.5, 7.5, name: false)
        let region = try #require(v.pickedMarker)
        v.state.apply(.show); v.commit("Effets")
        v.cut(6...6.5)
        let kept = v.state.ranges(try #require(v.state.markers.first { $0.id == region.id })), total = v.state.length
        #expect(kept.count == 1 && abs(kept[0].upperBound - kept[0].lowerBound - 1.5) < 0.05 && abs(total - 12.5) < 0.1, "\(kept) \(total)")
        let r = try #require(v.record)
        #expect(r.edit == v.state && v.store.load().first { $0.id == r.id }?.edit == r.edit)
        // La vidéo filmée est encadrée de marine ; elle ne l'était pas avant.
        // La diapositive marine, elle, remplit toute l'image : le cadre a la même couleur.
        let i = try await image(r, v, 5.8), edge = pixel(i, 0.02, 0.5), card = pixel(try await image(r, v, 1), 0.02, 0.5)
        #expect(edge[2] > edge[0] + 30 && zip(edge, card).allSatisfy { abs($0 - $1) < 14 } && shows(pixel(i, 0.75, 0.75), red), "\(edge) \(card) \(pixel(i, 0.75, 0.75))")
        let out = v.store.root.appendingPathComponent("fini.mp4")
        try await VideoExport.write(r, v.store, .vertical, to: out) { _ in }
        let m = try await VideoBuilder.inspect(out, scale: 1)
        #expect(m.width == 1080 && m.height == 1920 && abs(m.duration - total) < 0.2)
        p.stop()
    }

    @Test func aSoundBarelyLongerThanTheFilmStillExports() async throws {
        let (v, id, clean) = try await model()
        defer { clean() }
        v.open(id)
        let song = v.store.root.appendingPathComponent("musique.m4a")
        try await take(song, sounds: [.system], long: 4)
        await v.append(file: song, onto: v.addTrack(.mic, named: "Musique"))
        for extra in [0.002, 0.015, 0.025] {
            v.state.pieces[0].end = v.state.filmLength + extra; v.commit("Longueur")
            let w = try await heard(try #require(v.record), v)
            #expect(loud(w, 1, 2) > 0.1, "\(extra)")
        }
    }

    @Test func theMusicSoftensDuringSpeech() async throws {
        let (v, _, clean) = try await model()
        defer { clean() }
        // On parle pendant la première seconde seulement ; une musique dure tout du long.
        let id = UUID()
        _ = try await movie(v.store.prepare(id, file: "a.mov"), hush: 1.0...4)
        await v.add(id, file: "a.mov", scale: 2, title: "Voix")
        v.open(id)
        let song = v.store.root.appendingPathComponent("musique.m4a")
        try await take(song, sounds: [.system], long: 3)
        let track = v.addTrack(.mic, named: "Musique")
        await v.append(file: song, onto: track)
        v.state.clips[0].volume = 0.05 // la voix reste détectée, mais on n'entend que la musique dans la mesure
        v.commit("Son")
        let plain = try await heard(try #require(v.record), v)
        var t = try #require(v.state.track(track))
        t.ducks = true; v.update(t); v.commit("Musique")
        let soft = try await heard(try #require(v.record), v)
        #expect(loud(plain, 0.2, 0.8) > 0.1 && loud(soft, 0.2, 0.8) < loud(plain, 0.2, 0.8) * 0.45, "\(loud(plain, 0.2, 0.8)) \(loud(soft, 0.2, 0.8))")
        #expect(loud(soft, 2.1, 2.7) > loud(plain, 2.1, 2.7) * 0.85)
        t.duckLevel = 0.5; v.update(t); v.commit("Un peu")
        let less = try await heard(try #require(v.record), v)
        #expect(loud(less, 0.2, 0.8) > loud(soft, 0.2, 0.8) * 1.4 && loud(less, 0.2, 0.8) < loud(plain, 0.2, 0.8) * 0.7)
        t.duckLevel = nil; v.update(t); v.commit("Bien")
        // Avec un fondu en plus, rien ne se recouvre et le montage se lit.
        v.state.pieces[0].fadeIn = 1; v.state.pieces[0].fadeOut = 2; v.commit("Fondu")
        let both = try await heard(try #require(v.record), v)
        #expect(loud(both, 0.05, 0.2) < loud(soft, 0.6, 0.8) && loud(both, 2.7, 2.9) < loud(soft, 2.1, 2.7) * 0.5)
        // Elle ne cache plus les silences.
        await v.findSilences()
        #expect(v.quiet?.count == 1)
    }

    @Test func screens() async throws {
        guard let paths = ProcessInfo.processInfo.environment["ONESHOOT_VUES"]?.split(separator: ":").map(String.init), paths.count == 2 else { return }
        if ProcessInfo.processInfo.environment["ONESHOOT_LANGUE"] == "en" { Language.current = .en } // à lancer seul : la langue vaut pour tous les essais
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("oneshoot-\(UUID().uuidString)")
        let name = "oneshoot-vues-video", d = try #require(UserDefaults(suiteName: name))
        defer { try? FileManager.default.removeItem(at: root); d.removePersistentDomain(forName: name) }
        let m = AppModel(store: try CaptureStore(root: root), defaults: d, pasteboard: NSPasteboard(name: NSPasteboard.Name("oneshoot-essais-\(ProcessInfo.processInfo.processIdentifier)")))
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
        let first = try #require(m.videos.records.first), other = try #require(m.videos.records.last)
        m.videos.open(first.id)
        await m.videos.append(other)
        m.videos.split(at: 1.4)
        m.videos.state.clips[1].speed = 2; m.videos.commit("Vitesse")
        let size = CGSize(width: 640, height: 360)
        func put(_ t: VideoTool, _ a: CGPoint, _ b: CGPoint, _ at: Double, _ text: String? = nil) {
            var n = t.made(t.sample, from: a, to: b, number: 1, in: size)!
            if let text { n.text = text }
            m.videos.add(n, at: at)
        }
        put(.blur, CGPoint(x: 40, y: 30), CGPoint(x: 240, y: 120), 0)
        put(.arrow, CGPoint(x: 520, y: 300), CGPoint(x: 380, y: 210), 0)
        put(.callout, CGPoint(x: 330, y: 260), CGPoint(x: 460, y: 120), 0, "Cliquez ici")
        try await shoot("studio", RootView(model: m) { _ in }, CGSize(width: 1240, height: 820))
        let home = first.id
        let over = m.videos.addTrack(.image, armed: false), voice = m.videos.addTrack(.mic)
        try await take(m.videos.store.folder(home).appendingPathComponent("prise-a.mov"), image: true, long: 1.6)
        await m.videos.lay(.init(home: home, at: 0, image: over, system: nil, mic: voice), file: "prise-a.mov", scale: 1, options: { var o = RecordOptions(); o.mic = true; return o }())
        m.videos.pick = .piece(m.videos.state.pieces(on: over)[0].id)
        try await shoot("studio-pistes", RootView(model: m) { _ in }, CGSize(width: 1240, height: 820))
        try await shoot("enregistrer-voix", RecordMenu(videos: m.videos, keys: m.shortcuts) { _ in }.background(Color.white), CGSize(width: 300, height: 400))
        m.videos.options.widget = true
        let panel = CapturePanel(defaults: d)
        try await shoot("widget-voix", CapturePanelView(model: m, keys: m.shortcuts, holder: panel, actions: .init(capture: { _ in }, open: {}, quit: {})), CapturePanel.size)
        m.videos.disarm()
        try await shoot("widget-video", CapturePanelView(model: m, keys: m.shortcuts, holder: panel, actions: .init(capture: { _ in }, open: {}, quit: {})), CapturePanel.size)
        m.videos.options.widget = false
        try await shoot("widget-image", CapturePanelView(model: m, keys: m.shortcuts, holder: panel, actions: .init(capture: { _ in }, open: {}, quit: {})), CapturePanel.size)
        m.videos.zoom(CGRect(x: 0.5, y: 0.45, width: 0.4, height: 0.4), at: 0)
        try await shoot("studio-zoom", RootView(model: m) { _ in }, CGSize(width: 1240, height: 820))
        for (t, text) in [(0.0, "Ouvrez la caisse, puis cliquez ici"), (1.6, "Le ticket s’imprime")] { m.videos.addCaption(at: t); if var c = m.videos.pickedCaption { c.end = min(c.end, c.start + 1.3); c.text = text; m.videos.update(c); m.videos.commit("Texte") } }
        m.videos.pick = .caption(m.videos.state.captions[0].id)
        try await shoot("studio-soustitre", RootView(model: m) { _ in }, CGSize(width: 1240, height: 820))
        m.videos.state.clips[1].blend = 0.5; m.videos.pick = .clip(m.videos.state.clips[1].id); m.videos.commit("Transition")
        try await shoot("studio-transition", RootView(model: m) { _ in }, CGSize(width: 1240, height: 820))
        let calmer = m.videos.state
        m.videos.state.clips[1].style = "iris"; m.videos.state.frame = "navy"; m.videos.commit("Cadre")
        try await shoot("studio-transition-haut", RootView(model: m) { _ in }, CGSize(width: 1240, height: 1150))
        for s in Blend.allCases {
            m.videos.state.clips[1].style = s.rawValue; m.videos.state.clips[1].blend = 0.6; m.videos.state.clips[1].speed = 1
            let i = try await image(now(m.videos), m.videos, 1.4 + 0.25)
            try #require(Renderer.pngData(i, scale: 2)).write(to: URL(fileURLWithPath: paths[1]).appendingPathComponent("rendu-\(s.rawValue).png"))
        }
        m.videos.state = calmer; m.videos.state.clips[1].style = "iris"; m.videos.state.frame = "navy"; m.videos.commit("Cadre")
        m.videos.pick = nil
        try await shoot("studio-modeles", RootView(model: m) { _ in }, CGSize(width: 1240, height: 1150))
        m.videos.state = calmer
        for (t, text) in [(0.3, "Début de la narration"), (1.7, "Le ticket"), (2.0, "Refaire la voix ici"), (4.0, "Fin de la narration")] { m.videos.addMarker(at: t, name: false); if var k = m.videos.pickedMarker { k.name = text; m.videos.update(k); m.videos.named(k.id) } }
        m.videos.addMarkerTrack(); m.videos.addMarker(at: 3, name: false)
        if var k = m.videos.pickedMarker { k.name = "Musique plus forte"; m.videos.update(k); m.videos.commit("Nom") }
        try await shoot("studio-reperes", RootView(model: m) { _ in }, CGSize(width: 1240, height: 820))
        let whole = m.videos.state
        m.videos.state.markers = []; m.videos.state.markerTracks = [MarkerTrack(name: "Entretien"), MarkerTrack(name: "Montage")]
        let two = m.videos.state.markerTracks.map(\.id), long = m.videos.state.length
        for (i, n) in ["Question 1", "Réponse 1", "Question 2", "Réponse 2"].enumerated() { _ = m.videos.state.addRegion([0, 0.3, 0.5, 0.72][i] * long, [0.3, 0.5, 0.72, 1][i] * long, on: two[0], name: n) }
        _ = m.videos.state.addRegion(0.1 * long, 0.45 * long, on: two[1], name: "À raccourcir"); _ = m.videos.state.addRegion(0.4 * long, 0.8 * long, on: two[1], name: "Musique plus forte")
        let dot = m.videos.state.addMarker(at: 0.88 * long, on: two[1]); m.videos.state.markers[m.videos.state.markers.firstIndex { $0.id == dot }!].name = "Ici"
        let picked = m.videos.state.spots(on: two[0])[1]
        m.videos.choose(picked.marker, picked.at, picked.to)
        try await shoot("studio-regions", RootView(model: m) { _ in }, CGSize(width: 1240, height: 820))
        m.videos.state = whole
        let paint = NSImage(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/olorun-logo.png")).flatMap { $0.cgImage(forProposedRect: nil, context: nil, hints: nil) }.flatMap(Slide.logo)
        for (n, l) in Slide.Layout.allCases.enumerated() {
            let s = Slide(l, tint: Backdrop.Tint.allCases[n % 5], logo: paint)
            for (w, h) in [(1280, 720), (540, 960)] { let i = try #require(s.image(width: w, height: h)); try #require(Renderer.pngData(i, scale: 2)).write(to: URL(fileURLWithPath: paths[1]).appendingPathComponent("diapo-\(l.rawValue)-\(w).png")) }
        }
        try await shoot("diapositive", SlideSheet(videos: m.videos, size: CGSize(width: 1280, height: 720), draft: .init(slide: Slide(.points, logo: paint), length: 5, place: .here)) {}, CGSize(width: 900, height: 590))
        try await shoot("diapositive-verticale", SlideSheet(videos: m.videos, size: CGSize(width: 1080, height: 1920), draft: .init(slide: Slide(.columns, tint: .light), length: 5, place: .here)) {}, CGSize(width: 900, height: 590))
        for (t, text) in [(0.0, "Début du ticket"), (0.2, "Fin du ticket")] { m.videos.addMarker(at: t, on: m.videos.state.markerTracks[0].id, name: false); if var k = m.videos.pickedMarker { k.name = text; m.videos.update(k); m.videos.named(k.id) } }
        m.videos.pick = .markers(m.videos.state.markerTracks[0].id)
        try await shoot("studio-liste", RootView(model: m) { _ in }, CGSize(width: 990, height: 700))
        let calm = UUID()
        _ = try await movie(m.videos.store.prepare(calm, file: "a.mov"), 1280, 720, hush: 0.6...1.8)
        await m.videos.add(calm, file: "a.mov", scale: 2, title: "Avec une pause", date: Date(timeIntervalSinceNow: -200_000))
        m.videos.open(calm); m.videos.silence.least = 0.5; m.videos.pick = .silences
        await m.videos.findSilences()
        try await shoot("studio-silences", RootView(model: m) { _ in }, CGSize(width: 990, height: 600))
        m.videos.silence.least = 3; m.videos.addTrack(.mic, armed: false); m.videos.pick = .silences
        await m.videos.findSilences()
        try await shoot("studio-silences-aucun", RootView(model: m) { _ in }, CGSize(width: 990, height: 600))
        m.videos.silence.least = 0.5; m.videos.hurry = true
        await m.videos.findSilences()
        try await shoot("studio-silences-vite", RootView(model: m) { _ in }, CGSize(width: 990, height: 600))
        m.videos.state.tracks[0].ducks = true; m.videos.commit("Musique")
        m.videos.pick = .track(m.videos.state.tracks[0].id)
        try await shoot("studio-musique", RootView(model: m) { _ in }, CGSize(width: 990, height: 600))
        m.videos.open(home)
        m.videos.pick = .clip(m.videos.state.clips[0].id)
        try await shoot("studio-passage", RootView(model: m) { _ in }, CGSize(width: 990, height: 600))
        m.videos.pick = .track(voice)
        try await shoot("studio-990", RootView(model: m) { _ in }, CGSize(width: 990, height: 600))
        m.videos.open(nil)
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
