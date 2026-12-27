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
    private var loaded: (clips: [Clip], blurs: [Note])?
    private var rate: NSKeyValueObservation?
    private(set) var length = 0.0

    init() {
        player.actionAtItemEnd = .pause
        watch = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { if let self, self.player.rate != 0 { self.head.time = min(self.length, max(0, t.seconds)) } }
        }
        rate = player.observe(\.rate) { [weak self] p, _ in
            let on = p.rate != 0
            Task { @MainActor in self?.head.playing = on }
        }
    }

    /// À appeler à chaque changement enregistré : ne refait que ce qui a changé.
    func show(_ r: VideoRecord, _ store: VideoStore) {
        let old = shown
        guard old?.edit != r.edit || old?.media != r.media else { return }
        let blurs = r.edit.notes.filter(\.hides), sameClips = loaded?.clips == r.edit.clips && player.currentItem != nil
        if sameClips, loaded?.blurs == blurs { task?.cancel(); shown = r; return }
        shown = r
        length = r.edit.length
        head.time = min(head.time, length)
        task?.cancel()
        task = Task { [weak self] in
            do {
                let b = try await VideoBuilder.build(r, store) { _ in false }
                guard !Task.isCancelled, let self else { return }
                if sameClips, let item = self.player.currentItem { item.videoComposition = b.video } else {
                    let item = AVPlayerItem(asset: b.asset)
                    item.videoComposition = b.video; item.audioMix = b.audio
                    item.audioTimePitchAlgorithm = .spectral
                    self.player.replaceCurrentItem(with: item)
                }
                self.loaded = (r.edit.clips, blurs)
                self.failed = false
                self.seek(self.head.time)
            } catch { if !Task.isCancelled { self?.failed = true } }
        }
        for m in r.media where strips[m.id] == nil {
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

    /// Pour les tests.
    func settled() async { await task?.value }

    func toggle() {
        if player.rate != 0 { player.pause(); return }
        if head.time >= length - 0.05 { seek(0) }
        player.play()
    }
    func pause() { if player.rate != 0 { player.pause() } }
    func seek(_ t: Double) {
        head.time = min(length, max(0, t))
        // Tout à la fin il n'y a plus d'image : on montre la dernière.
        player.seek(to: CMTime(seconds: min(head.time, max(0, length - 0.02)), preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
    func stop() {
        task?.cancel(); player.pause(); player.replaceCurrentItem(with: nil); shown = nil; loaded = nil
    }
}
