import OneShootCore
import SwiftUI

/// Noms des pistes, à gauche de la frise : enregistrer dessus, allumer ou éteindre, renommer.
struct TrackNames: View {
    @ObservedObject var videos: VideoModel
    static let width: CGFloat = 168
    @ViewState private var renaming: UUID?
    @ViewState private var name = ""

    var body: some View {
        let lanes = Lanes(videos.state)
        ZStack(alignment: .topLeading) {
            Color.white
            ForEach(Array(lanes.rows.enumerated()), id: \.offset) { _, l in
                switch l.row {
                case .film: line("Vidéo", "film", VideoEdit.main, on: nil, arm: "Enregistrer à la suite").frame(height: l.height).offset(y: l.y)
                case .sound: line("Son de la vidéo", "waveform", nil, on: videos.state.volume > 0, arm: nil).frame(height: l.height).offset(y: l.y)
                case .track(let t):
                    line(t.name, Self.symbol(t.source), t.id, on: t.on, arm: "Enregistrer sur cette piste").frame(height: l.height).offset(y: l.y)
                        .contextMenu { items(t) }
                case .caption:
                    Label("Sous-titres", systemImage: "captions.bubble").font(.system(size: 12, weight: .semibold)).labelStyle(.titleAndIcon)
                        .padding(.leading, 8).frame(width: Self.width, height: l.height, alignment: .leading).offset(y: l.y)
                case .note, .zoom: EmptyView()
                }
            }
        }
        .frame(width: Self.width, height: lanes.height)
        .alert("Renommer la piste", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Nom", text: $name)
            Button("Renommer") {
                let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
                if let id = renaming, var t = videos.state.track(id), !n.isEmpty { t.name = n; videos.update(t); videos.commit("Renommer la piste") }
            }
            Button("Annuler", role: .cancel) {}
        }
    }
    static func symbol(_ s: Track.Source) -> String { switch s { case .image: "rectangle.on.rectangle"; case .mic: "mic"; case .system: "speaker.wave.2" } }

    /// `id` vide : le son de la vidéo principale, où l'on n'enregistre pas.
    private func line(_ title: String, _ symbol: String, _ id: UUID?, on: Bool?, arm: String?) -> some View {
        let armed = id.map(videos.armed.contains) ?? false, isMain = id == nil || id == VideoEdit.main
        return HStack(spacing: 4) {
            Button { if id != VideoEdit.main { videos.pick = .track(id ?? VideoEdit.main) } } label: {
                HStack(spacing: 6) {
                    Image(systemName: symbol).font(.system(size: 12)).frame(width: 18)
                    Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(title)
            if let on {
                Button { toggle(id) } label: { Image(systemName: isMain || videos.state.track(id!)?.isVideo == false ? (on ? "speaker.wave.2.fill" : "speaker.slash.fill") : (on ? "eye" : "eye.slash")).font(.system(size: 12)).foregroundStyle(on ? Theme.navy : Theme.slate).frame(width: 24, height: 24).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help(on ? "Éteindre la piste" : "Allumer la piste").accessibilityLabel(on ? "Éteindre \(title)" : "Allumer \(title)")
            }
            if let id, let arm {
                Button { videos.arm(id) } label: {
                    Image(systemName: armed ? "record.circle.fill" : "record.circle").font(.system(size: 15)).foregroundStyle(armed ? Theme.deepRed : Theme.slate).frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(armed ? "Choisie : le prochain enregistrement ira ici" : arm).accessibilityLabel("\(arm) : \(title)").accessibilityAddTraits(armed ? .isSelected : [])
            }
        }
        .padding(.leading, 8).padding(.trailing, 6).frame(width: Self.width).background(armed ? Theme.deepRed.opacity(0.08) : .clear)
    }
    private func toggle(_ id: UUID?) {
        if let id, var t = videos.state.track(id) { t.on.toggle(); videos.update(t) } else { videos.state.volume = videos.state.volume > 0 ? 0 : 1 }
        videos.commit("Allumer ou éteindre la piste")
    }
    @ViewBuilder private func items(_ t: Track) -> some View {
        Button("Renommer…") { name = t.name; renaming = t.id }
        if t.isVideo { Button("Poser une vidéo du Mac…") { if let u = videos.chooseFile() { Task { await videos.append(file: u, onto: t.id) } } } } else {
            Button("Poser un son du Mac…") { if let u = videos.chooseFile(sound: true) { Task { await videos.append(file: u, onto: t.id) } } }
        }
        Divider()
        Button("Supprimer la piste", role: .destructive) { videos.removeTrack(t.id) }
    }
}

/// Tout ce qu'on peut ajouter au montage.
struct AddMenu: View {
    @ObservedObject var videos: VideoModel
    let record: VideoRecord
    private var others: [VideoRecord] { videos.records.filter { $0.id != record.id } }
    var body: some View {
        Menu {
            Button("Un sous-titre ici", systemImage: "captions.bubble") { videos.playback?.pause(); videos.addCaption(at: videos.playback?.head.time ?? 0) }
            if Listener.available {
                Menu("Sous-titres d’après la voix", systemImage: "waveform.and.mic") {
                    ForEach(Listener.languages, id: \.0) { l in Button(l.1) { videos.playback?.pause(); Task { await videos.hearCaptions(l.0) } } }
                }
            }
            Section("Nouvelle piste") {
                Button("Voix (micro)", systemImage: "mic") { videos.addTrack(.mic) }
                Button("Son du Mac", systemImage: "speaker.wave.2") { videos.addTrack(.system) }
                Button("Vidéo par-dessus", systemImage: "rectangle.on.rectangle") { videos.addTrack(.image) }
                Button("Musique ou son du Mac…", systemImage: "music.note") { if let u = videos.chooseFile(sound: true) { Task { await videos.append(file: u, onto: videos.addTrack(.mic, named: "Musique")) } } }
            }
            Section("À la suite") {
                ForEach(others) { r in Button("\(r.title)  (\(clock(r.edit.length)))") { Task { await videos.append(r) } } }
                Button("Un fichier vidéo…") { if let u = videos.chooseFile() { Task { await videos.append(file: u) } } }
            }
            Section("Image fixe, pendant 4 secondes") {
                Menu("Dans la vidéo, ici") { pictures(over: false) }
                Menu("Par-dessus") { pictures(over: true) }
            }
            if !others.isEmpty {
                Section("Vidéo par-dessus") {
                    ForEach(others) { r in Button("\(r.title)  (\(clock(r.edit.length)))") { Task { await videos.append(r, onto: videos.addTrack(.image, armed: false)) } } }
                }
            }
        } label: { Label("Ajouter", systemImage: "plus") }
            .menuStyle(.button).buttonStyle(BoxButton()).fixedSize().disabled(videos.importing).help("Un sous-titre, une piste, un son, une image ou une autre vidéo")
    }
}

private extension AddMenu {
    @ViewBuilder func pictures(over: Bool) -> some View {
        ForEach(videos.captures(), id: \.id) { c in Button(c.title) { Task { await videos.append(capture: c.id, over: over) } } }
        Divider()
        Button("Un fichier image…") { if let u = videos.chooseImage() { Task { await videos.append(imageFile: u, over: over) } } }
    }
}

/// Choix des pistes au moment d'enregistrer.
struct TargetMenu: View {
    @ObservedObject var videos: VideoModel
    var body: some View {
        Menu(videos.target.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? "Une nouvelle vidéo") {
            Toggle("À la suite de la vidéo", isOn: on(VideoEdit.main))
            ForEach(videos.state.tracks) { t in Toggle(t.name, isOn: on(t.id)) }
            Divider()
            Button("Nouvelle piste : voix (micro)") { videos.addTrack(.mic) }
            Button("Nouvelle piste : son du Mac") { videos.addTrack(.system) }
            Button("Nouvelle piste : vidéo par-dessus") { videos.addTrack(.image) }
            if !videos.armed.isEmpty { Divider(); Button("Faire une nouvelle vidéo") { videos.disarm() } }
        }
        .accessibilityLabel("Enregistrer sur")
    }
    private func on(_ id: UUID) -> Binding<Bool> { Binding(get: { videos.armed.contains(id) }, set: { _ in videos.arm(id) }) }
}
