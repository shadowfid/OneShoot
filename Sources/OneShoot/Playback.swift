import AppKit
import AVFoundation
import OneShootCore

/// Tête de lecture, à part : elle bouge trente fois par seconde, le reste de l'écran non.
@MainActor
final class Playhead: ObservableObject {
    /// Moment du montage, en secondes.
    @Published fileprivate(set) var time = 0.0
    @Published fileprivate(set) var playing = false
}

/// Lecture du montage dans le studio. Les floutages sont dans l'image ; les annotations sont dessinées par-dessus, pour pouvoir les saisir.
@MainActor
final class Playback: ObservableObject {
    let player = AVPlayer(), head = Playhead()
    @Published private(set) var failed = false
    /// Petites images de chaque fichier, pour la frise.
    @Published private(set) var strips: [UUID: [(time: Double, image: CGImage)]] = [:]
    private var task: Task<Void, Never>?, watch: Any?, shown: VideoRecord?
    /// Ce que le lecteur montre vraiment : un montage plus récent peut être encore en préparation.
    private var loaded: Loaded?
    /// Son de chaque fichier, pour la frise.
    @Published private(set) var waves: [UUID: [[Float]]] = [:]

    private struct Loaded {
        /// Ce qui change les images et les sons lus.
        let clips: [Clip], tracks: [Track], pieces: [Piece], volume: Double
        /// Ce qui change seulement leur dessin.
        let boxes: [CGRect], baked: [Note], zooms: [Zoom], frame: String?
        init(_ e: VideoEdit) {
            zooms = e.zooms; frame = e.frame
            clips = e.clips; tracks = e.tracks; volume = e.volume
            pieces = e.pieces.map { var p = $0; p.box = .zero; return p }
            boxes = e.pieces.map(\.box)
            let over = Set(e.pieces.map(\.media))
            // Une transition garde les annotations de l'image qui s'efface.
            let blends = e.clips.indices.contains { e.blend($0) > 0 }
            baked = e.notes.filter { blends || $0.hides || over.contains($0.media) }
        }
        func sameFilm(_ o: Loaded) -> Bool { clips == o.clips && tracks == o.tracks && pieces == o.pieces && volume == o.volume }
        func sameLook(_ o: Loaded) -> Bool { boxes == o.boxes && baked == o.baked && zooms == o.zooms && frame == o.frame }
    }
    private var rate: NSKeyValueObservation?
    private(set) var length = 0.0

    init() {
        player.actionAtItemEnd = .pause
        watch = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { if let self, self.player.rate != 0 { self.head.time = min(self.length, max(0, t.seconds)); self.checkEnd(at: self.head.time) } }
        }
        rate = player.observe(\.rate) { [weak self] p, _ in
            let on = p.rate != 0
            Task { @MainActor in self?.head.playing = on }
        }
    }

    /// À appeler à chaque changement enregistré : ne refait que ce qui a changé.
    /// `flat` : image entière, le temps de régler un zoom.
    func show(_ r: VideoRecord, _ store: VideoStore, flat: Bool = false) {
        var r = r
        if flat { r.edit.zooms = [] }
        let old = shown
        guard old?.edit != r.edit || old?.media != r.media else { return }
        let new = Loaded(r.edit), sameClips = loaded.map(new.sameFilm) ?? false && player.currentItem != nil
        if sameClips, loaded.map(new.sameLook) ?? false { task?.cancel(); shown = r; return }
        shown = r
        length = r.edit.length
        head.time = min(head.time, length)
        task?.cancel()
        task = Task { [weak self] in
            do {
                let b = try await VideoBuilder.build(r, store, captions: false) { _ in false }
                guard !Task.isCancelled, let self else { return }
                if sameClips, let item = self.player.currentItem { item.videoComposition = b.video } else {
                    let item = AVPlayerItem(asset: b.asset)
                    item.videoComposition = b.video; item.audioMix = b.audio
                    item.audioTimePitchAlgorithm = .spectral
                    self.player.replaceCurrentItem(with: item)
                }
                self.loaded = new
                self.failed = false
                self.seek(self.head.time)
            } catch { if !Task.isCancelled { self?.failed = true } }
        }
        for m in r.media where waves[m.id] == nil {
            waves[m.id] = []
            let url = store.url(m, of: r.id)
            Task { [weak self] in let w = await Waves.cached(url); self?.waves[m.id] = w }
        }
        for m in r.media where m.hasImage && strips[m.id] == nil {
            strips[m.id] = []
            let url = store.url(m, of: r.id)
            Task { [weak self] in
                let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
                g.appliesPreferredTrackTransform = true
                g.maximumSize = CGSize(width: 200, height: 112)
                let every = max(0.5, m.duration / 40), near = CMTime(seconds: every / 4, preferredTimescale: 600)
                g.requestedTimeToleranceBefore = near; g.requestedTimeToleranceAfter = near
                for t in stride(from: 0, to: m.duration, by: every) {
                    guard let self else { return }
                    if let i = try? await g.image(at: CMTime(seconds: t, preferredTimescale: 600)).image { self.strips[m.id, default: []].append((t, i)) }
                }
            }
        }
    }

    /// Plage en cours de lecture ; à sa fin, on revient à son début.
    private(set) var range: ClosedRange<Double>?
    func play(_ r: ClosedRange<Double>) {
        if head.time < r.lowerBound || head.time >= r.upperBound - 0.05 { seek(r.lowerBound) }
        range = r
        player.play()
    }
    /// À appeler pendant la lecture.
    func checkEnd(at t: Double) {
        guard let r = range, t >= r.upperBound - 0.01 else { return }
        range = nil
        player.pause(); seek(r.lowerBound)
    }

    /// Pour les tests.
    func settled() async { await task?.value }

    func toggle() {
        range = nil
        if player.rate != 0 { player.pause(); return }
        if head.time >= length - 0.05 { seek(0) }
        player.play()
    }
    /// Lit pendant qu'on enregistre une voix. Renvoie l'heure exacte du départ, pour caler la prise dessus.
    func playAlong() -> CMTime? {
        guard head.time < length - 0.05, let item = player.currentItem, item.status == .readyToPlay else { return nil }
        let start = CMClockGetTime(CMClockGetHostTimeClock()) + CMTime(value: 3, timescale: 10)
        player.automaticallyWaitsToMinimizeStalling = false
        player.setRate(1, time: CMTime(seconds: head.time, preferredTimescale: 600), atHostTime: start)
        return start
    }
    func resume() { if head.time < length - 0.05 { player.play() } }
    func pause() { range = nil; if player.rate != 0 { player.pause() } }
    func seek(_ t: Double) {
        head.time = min(length, max(0, t))
        // Tout à la fin il n'y a plus d'image : on montre la dernière.
        player.seek(to: CMTime(seconds: min(head.time, max(0, length - 0.02)), preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
    func stop() {
        task?.cancel(); player.pause(); player.replaceCurrentItem(with: nil); shown = nil; loaded = nil
    }
}
