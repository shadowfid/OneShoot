import AppKit
import AVFoundation
import OneShootCore
import ScreenCaptureKit

/// Réglages choisis avant de filmer, gardés d'une fois à l'autre.
struct RecordOptions: Codable, Equatable {
    var system = true, mic = false, pointer = true, clicks = true, countdown = true
    var fps = 30
    /// Le widget montre les réglages de la vidéo, et filme l'écran entier. Facultatifs : absents des anciens réglages.
    var widget: Bool?, whole: Bool?
    var mode: CaptureMode { whole == true ? .fullScreen : .interactive }
    /// macOS sait montrer les clics depuis la version 15.
    static var canShowClicks: Bool { if #available(macOS 15, *) { true } else { false } }

    private static let key = "enregistrement"
    static func saved(_ d: UserDefaults) -> RecordOptions { d.data(forKey: key).flatMap { try? JSONDecoder().decode(RecordOptions.self, from: $0) } ?? RecordOptions() }
    func save(_ d: UserDefaults) { d.set(try? JSONEncoder().encode(self), forKey: Self.key) }
}

enum RecordError: LocalizedError {
    case microphone, noMicrophone, tooSmall
    var errorDescription: String? {
        switch self {
        case .microphone: tr("macOS bloque le micro pour OneShoot. Activez-le dans Réglages Système > Confidentialité et sécurité > Micro, ou éteignez le micro dans « Enregistrer ».")
        case .noMicrophone: tr("Aucun micro n’a été trouvé. Branchez-en un, ou éteignez le micro dans « Enregistrer ».")
        case .tooSmall: tr("Cette zone est trop petite pour une vidéo.")
        }
    }
}

/// Reçoit les images et les sons, tous sur la même file d'attente.
private final class Tap: NSObject, SCStreamOutput, SCStreamDelegate, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "oneshoot.enregistrement", qos: .userInitiated)
    let writer: MovieWriter
    var micClock: CMClock?
    /// Le flux s'est arrêté seul : fenêtre fermée, écran débranché, ou arrêt demandé dans la barre de macOS.
    let ended: @Sendable (Error?) -> Void
    private var told = false

    init(_ writer: MovieWriter, ended: @escaping @Sendable (Error?) -> Void) { self.writer = writer; self.ended = ended }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard sample.isValid else { return }
        if type == .audio { writer.sound(sample, .system) } else if type == .screen {
            let info = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first
            guard (info?[.status] as? Int).flatMap(SCFrameStatus.init) == .complete, let image = sample.imageBuffer else { return }
            writer.frame(image, at: sample.presentationTimeStamp)
        }
        // Disque plein, par exemple : inutile de continuer à filmer pour rien.
        if let f = writer.failure, !told { told = true; ended(f) }
    }
    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let micClock else { return }
        // Le micro a sa propre horloge ; sans cela, la voix se décalerait de l'image.
        let t = CMSyncConvertTime(sample.presentationTimeStamp, from: micClock, to: CMClockGetHostTimeClock())
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48000), presentationTimeStamp: t, decodeTimeStamp: .invalid), moved: CMSampleBuffer?
        CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: sample, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &moved)
        if let moved { writer.sound(moved, .mic) }
    }
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        queue.async { if !self.told { self.told = true; self.ended(nil) } }
    }
}

/// Filme une zone, une fenêtre ou un écran, avec le son.
@MainActor
final class Recorder {
    private let tap: Tap, stream: SCStream?, mic: AVCaptureSession?
    private var awake: NSObjectProtocol?
    let size: (width: Int, height: Int, scale: CGFloat)
    private(set) var paused = false
    private var since: Date?, before = 0.0
    var elapsed: Double { before + (since.map { Date().timeIntervalSince($0) } ?? 0) }

    /// À demander avant de choisir la zone : la question de macOS ne doit pas arriver pendant qu'on filme.
    static func allowMicrophone() async throws {
        guard AVCaptureDevice.default(for: .audio) != nil else { throw RecordError.noMicrophone }
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw RecordError.microphone }
    }

    /// Heure du Mac au premier son ou à la première image.
    func began() async -> CMTime? {
        for _ in 0..<200 {
            let t = await withCheckedContinuation { c in tap.queue.async { c.resume(returning: self.tap.writer.begun) } }
            if let t { return t }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return nil
    }

    /// `choice` vide : du son seulement.
    init(_ choice: Selection?, options: RecordOptions, includingSelf: Bool, to url: URL, ended: @escaping @MainActor (Error?) -> Void) async throws {
        let config = SCStreamConfiguration(), filter: SCContentFilter?
        if let choice {
            let source = try await ScreenCapture.film(choice, includingSelf: includingSelf)
            size = recordingSize(source.size, scale: source.scale)
            guard source.size.width >= 40, source.size.height >= 40 else { throw RecordError.tooSmall }
            filter = source.filter
            if let r = source.rect { config.sourceRect = r }
            config.width = size.width; config.height = size.height
            config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(options.fps))
        } else {
            size = (0, 0, 1)
            filter = options.system ? try await ScreenCapture.soundOnly() : nil // le micro seul n'a pas besoin de l'écran
            config.width = 16; config.height = 16
            config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        }
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.colorSpaceName = CGColorSpace.itur_709
        config.queueDepth = 8
        config.showsCursor = options.pointer
        config.captureResolution = .best
        config.ignoreShadowsSingleWindow = true
        if #available(macOS 15, *) { config.showMouseClicks = options.pointer && options.clicks }
        if options.system {
            config.capturesAudio = true
            config.excludesCurrentProcessAudio = true
            config.sampleRate = 48000; config.channelCount = 2
        }
        let writer = try MovieWriter(url: url, width: size.width, height: size.height, fps: options.fps, sounds: (options.system ? [.system] : []) + (options.mic ? [.mic] : []))
        tap = Tap(writer) { e in Task { @MainActor in ended(e) } }
        let tap = tap
        stream = filter.map { SCStream(filter: $0, configuration: config, delegate: tap) }
        if choice != nil { try stream?.addStreamOutput(tap, type: .screen, sampleHandlerQueue: tap.queue) }
        if options.system { try stream?.addStreamOutput(tap, type: .audio, sampleHandlerQueue: tap.queue) }
        mic = options.mic ? try Self.microphone(tap) : nil
        if let mic { await Task.detached { mic.startRunning() }.value }
        tap.micClock = mic?.synchronizationClock
        do { try await stream?.startCapture() } catch { mic?.stopRunning(); throw error }
        since = Date()
        awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: tr("Enregistrement de l’écran"))
    }

    private static func microphone(_ tap: Tap) throws -> AVCaptureSession {
        guard let device = AVCaptureDevice.default(for: .audio) else { throw RecordError.noMicrophone }
        let s = AVCaptureSession(), out = AVCaptureAudioDataOutput(), input = try AVCaptureDeviceInput(device: device)
        guard s.canAddInput(input), s.canAddOutput(out) else { throw RecordError.noMicrophone }
        s.addInput(input); s.addOutput(out)
        out.audioSettings = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
                             AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false]
        out.setSampleBufferDelegate(tap, queue: tap.queue)
        return s
    }

    func togglePause() {
        paused.toggle()
        let t = CMClockGetTime(CMClockGetHostTimeClock()), w = tap.writer, stop = paused
        tap.queue.async { if stop { w.pause(at: t) } else { w.resume(at: t) } }
        if paused { before = elapsed; since = nil } else { since = Date() }
    }

    /// Arrête et termine le fichier. Renvoie sa durée.
    func finish() async throws -> Double {
        let t = CMClockGetTime(CMClockGetHostTimeClock())
        before = elapsed; since = nil
        try? await stream?.stopCapture() // déjà arrêté si la fenêtre s'est fermée
        if let mic { await Task.detached { mic.stopRunning() }.value }
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
        await withCheckedContinuation { c in tap.queue.async { c.resume() } } // les dernières images sont passées
        return try await tap.writer.finish(at: t)
    }
}
