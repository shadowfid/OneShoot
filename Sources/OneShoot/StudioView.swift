import AVKit
import OneShootCore
import SwiftUI

/// Lecteur du montage.
@MainActor
final class Playback: ObservableObject {
    let player = AVPlayer()
    @Published private(set) var failed = false
    private var task: Task<Void, Never>?

    func show(_ r: VideoRecord, _ store: VideoStore) {
        task?.cancel()
        task = Task { [weak self] in
            do {
                let b = try await VideoBuilder.build(r, store)
                guard !Task.isCancelled, let self else { return }
                let item = AVPlayerItem(asset: b.asset)
                item.videoComposition = b.video; item.audioMix = b.audio
                item.audioTimePitchAlgorithm = .spectral
                self.player.replaceCurrentItem(with: item)
            } catch { if !Task.isCancelled { self?.failed = true } }
        }
    }
    func stop() { task?.cancel(); player.pause(); player.replaceCurrentItem(with: nil) }
}

private struct PlayerBox: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> AVPlayerView { let v = AVPlayerView(); v.player = player; v.controlsStyle = .inline; return v }
    func updateNSView(_ v: AVPlayerView, context: Context) {}
}

struct StudioView: View {
    @ObservedObject var videos: VideoModel
    let record: VideoRecord
    @StateObject private var playback = Playback()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button { videos.open(nil) } label: { Label("Vidéos", systemImage: "chevron.left") }.buttonStyle(BoxButton())
                Text(record.title).font(.system(size: 15, weight: .bold)).lineLimit(1)
                Text(clock(record.edit.length)).font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.slate)
                Spacer()
                if let p = videos.progress {
                    ProgressView(value: p).frame(width: 120)
                    Button("Arrêter l’export") { videos.cancelExport() }.buttonStyle(BoxButton())
                } else { ExportItems(videos: videos, record: record).menuStyle(.button).buttonStyle(BoxButton(filled: true)).fixedSize() }
            }
            .padding(.horizontal, 14).frame(height: 50)
            Divider()
            if playback.failed { Text("Cette vidéo est introuvable ou illisible.").frame(maxWidth: .infinity, maxHeight: .infinity) } else { PlayerBox(player: playback.player) }
        }
        .onAppear { playback.show(record, videos.store) }
        .onDisappear { playback.stop() }
    }
}
