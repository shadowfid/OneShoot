import OneShootCore
import SwiftUI

/// Noms des pistes, à gauche de la frise : enregistrer dessus, allumer ou éteindre, renommer.
struct TrackNames: View {
    @ObservedObject var videos: VideoModel
    static let width: CGFloat = 168
    @ViewState private var renaming: UUID?
    @ViewState private var name = ""
    /// Piste qu'on est en train de glisser parmi les autres.
    @ViewState private var moving: UUID?

    var body: some View {
        let lanes = Lanes(videos.state)
        ZStack(alignment: .topLeading) {
            Color.white
            ForEach(Array(lanes.rows.enumerated()), id: \.offset) { _, l in
                switch l.row {
                case .markers(let t): markers(t).background(t.id == moving ? Theme.navy.opacity(0.1) : .clear).frame(height: l.height).simultaneousGesture(slide(t.id)).offset(y: l.y)
                case .film: line(tr("Vidéo"), "film", VideoEdit.main, on: nil, arm: tr("Enregistrer à la suite")).frame(height: l.height).offset(y: l.y)
                case .sound: line(tr("Son de la vidéo"), "waveform", nil, on: videos.state.volume > 0, arm: nil).frame(height: l.height).offset(y: l.y)
                case .track(let t):
                    line(t.name, Self.symbol(t.source), t.id, on: t.on, arm: tr("Enregistrer sur cette piste")).background(t.id == moving ? Theme.navy.opacity(0.1) : .clear).frame(height: l.height)
                        .contextMenu { items(t) }.simultaneousGesture(slide(t.id)).offset(y: l.y)
                case .caption:
                    Label(tr("Sous-titres"), systemImage: "captions.bubble").font(.system(size: 12, weight: .semibold)).labelStyle(.titleAndIcon)
                        .padding(.leading, 8).frame(width: Self.width, height: l.height, alignment: .leading).offset(y: l.y)
                case .note, .zoom: EmptyView()
                }
            }
        }
        .frame(width: Self.width, height: lanes.height).coordinateSpace(name: "pistes")
        .alert(tr("Renommer la piste"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(tr("Nom"), text: $name)
            Button(tr("Renommer")) {
                let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let id = renaming, !n.isEmpty else { return }
                if var t = videos.state.track(id) { t.name = n; videos.update(t) } else if var t = videos.state.markerTracks.first(where: { $0.id == id }) { t.name = n; videos.update(t) }
                videos.commit(tr("Renommer la piste"))
            }
            Button(tr("Annuler"), role: .cancel) {}
        }
    }
    /// Glisser le nom d'une piste la fait passer au-dessus ou en dessous de ses voisines.
    private func slide(_ id: UUID) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .named("pistes"))
            .onChanged { d in
                if moving != id { videos.commit(tr("Modifier")); moving = id }
                Self.drop(id, at: d.location.y, videos)
            }
            .onEnded { _ in moving = nil; videos.commit(tr("Déplacer la piste")) }
    }
    /// Échange la piste avec celle dont la souris a passé le milieu.
    static func drop(_ id: UUID, at y: CGFloat, _ videos: VideoModel) {
        func row(_ k: UUID) -> (y: CGFloat, height: CGFloat)? { let l = Lanes(videos.state); return l.markers(k) ?? l.track(k) }
        for _ in 0..<64 {
            let marks = videos.state.markerTracks.map(\.id), all = marks.contains(id) ? marks : (videos.state.track(id)?.isVideo == true ? videos.state.screens : videos.state.voices).map(\.id)
            guard let i = all.firstIndex(of: id) else { return }
            let up: Bool
            if i > 0, let r = row(all[i - 1]), y < r.y + r.height / 2 { up = true } else if i + 1 < all.count, let r = row(all[i + 1]), y > r.y + r.height / 2 { up = false } else { return }
            if marks.contains(id) { videos.state.moveMarkerTrack(id, by: up ? -1 : 1) } else { videos.state.moveTrack(id, up: up) }
        }
    }
    static func symbol(_ s: Track.Source) -> String { switch s { case .image: "rectangle.on.rectangle"; case .mic: "mic"; case .system: "speaker.wave.2" } }

    private func markers(_ t: MarkerTrack) -> some View {
        HStack(spacing: 4) {
            Button { videos.pick = .markers(t.id) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "flag").font(.system(size: 12)).frame(width: 18)
                    Text(t.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(tr("\(t.name) : voir la liste"))
            icon(t.on ? "eye" : "eye.slash", t.on ? tr("Cacher les traits de ces repères") : tr("Montrer les traits de ces repères")) { var n = t; n.on.toggle(); videos.update(n); videos.commit(tr("Montrer ou cacher les repères")) }
            icon("plus", tr("Poser un repère à la tête de lecture (M)")) { videos.playback?.pause(); videos.addMarker(at: videos.playback?.head.time ?? 0, on: t.id) }
        }
        .padding(.leading, 8).padding(.trailing, 6).frame(width: Self.width)
        .contextMenu {
            Button(tr("Renommer…")) { name = t.name; renaming = t.id }
            Button(tr("Monter")) { videos.moveMarkerTrack(t.id, by: -1) }.disabled(videos.state.markerTracks.first?.id == t.id)
            Button(tr("Descendre")) { videos.moveMarkerTrack(t.id, by: 1) }.disabled(videos.state.markerTracks.last?.id == t.id)
            Button(tr("Nouvelle piste de repères")) { videos.addMarkerTrack() }
            Button(tr("Exporter les étiquettes…")) { videos.exportLabels(t.id) }.disabled(videos.state.spots(on: t.id).isEmpty)
            Divider()
            Button(tr("Supprimer la piste"), role: .destructive) { videos.pick = .markers(t.id); videos.removePicked() }
        }
    }
    private func icon(_ symbol: String, _ help: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.navy).frame(width: 24, height: 24).contentShape(Rectangle()) }
            .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }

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
            .buttonStyle(.plain).help(isMain ? title : tr("\(title) : glissez pour changer l’ordre des pistes"))
            if let on {
                Button { toggle(id) } label: { Image(systemName: isMain || videos.state.track(id!)?.isVideo == false ? (on ? "speaker.wave.2.fill" : "speaker.slash.fill") : (on ? "eye" : "eye.slash")).font(.system(size: 12)).foregroundStyle(on ? Theme.navy : Theme.slate).frame(width: 24, height: 24).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help(on ? tr("Éteindre la piste") : tr("Allumer la piste")).accessibilityLabel(on ? tr("Éteindre \(title)") : tr("Allumer \(title)"))
            }
            if let id, let arm {
                Button { videos.arm(id) } label: {
                    Image(systemName: armed ? "record.circle.fill" : "record.circle").font(.system(size: 15)).foregroundStyle(armed ? Theme.deepRed : Theme.slate).frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(armed ? tr("Choisie : le prochain enregistrement ira ici") : arm).accessibilityLabel(tr("\(arm) : \(title)")).accessibilityAddTraits(armed ? .isSelected : [])
            }
        }
        .padding(.leading, 8).padding(.trailing, 6).frame(width: Self.width).background(armed ? Theme.deepRed.opacity(0.08) : .clear)
    }
    private func toggle(_ id: UUID?) {
        if let id, var t = videos.state.track(id) { t.on.toggle(); videos.update(t) } else { videos.state.volume = videos.state.volume > 0 ? 0 : 1 }
        videos.commit(tr("Allumer ou éteindre la piste"))
    }
    @ViewBuilder private func items(_ t: Track) -> some View {
        Button(tr("Renommer…")) { name = t.name; renaming = t.id }
        if t.isVideo { Button(tr("Poser une vidéo du Mac…")) { if let u = videos.chooseFile() { Task { await videos.append(file: u, onto: t.id) } } } } else {
            Button(tr("Poser un son du Mac…")) { if let u = videos.chooseFile(sound: true) { Task { await videos.append(file: u, onto: t.id) } } }
        }
        Button(t.isVideo ? tr("Monter, devant les autres") : tr("Monter")) { videos.moveTrack(t.id, up: true) }.disabled(!videos.state.canMoveTrack(t.id, up: true))
        Button(t.isVideo ? tr("Descendre, derrière les autres") : tr("Descendre")) { videos.moveTrack(t.id, up: false) }.disabled(!videos.state.canMoveTrack(t.id, up: false))
        Divider()
        Button(tr("Supprimer la piste"), role: .destructive) { videos.removeTrack(t.id) }
    }
}

/// Tout ce qu'on peut ajouter au montage.
struct AddMenu: View {
    @ObservedObject var videos: VideoModel
    let record: VideoRecord
    private var others: [VideoRecord] { videos.records.filter { $0.id != record.id } }
    var body: some View {
        Menu {
            Button(tr("Un sous-titre ici"), systemImage: "captions.bubble") { videos.playback?.pause(); videos.addCaption(at: videos.playback?.head.time ?? 0) }
            Button(tr("Un repère ici"), systemImage: "flag") { videos.playback?.pause(); videos.addMarker(at: videos.playback?.head.time ?? 0) }
            if Listener.available {
                Menu(tr("Sous-titres d’après la voix"), systemImage: "waveform.and.mic") {
                    ForEach(Listener.languages, id: \.0) { l in Button(l.1) { videos.playback?.pause(); Task { await videos.hearCaptions(l.0) } } }
                }
            }
            Menu(tr("Transition à la coupe la plus proche"), systemImage: "square.2.layers.3d") {
                ForEach(Blend.allCases, id: \.self) { s in Button(s.title, systemImage: s.symbol) { videos.transitionHere(s) } }
            }
            Section(tr("Nouvelle piste")) {
                Button(tr("Voix (micro)"), systemImage: "mic") { videos.addTrack(.mic) }
                Button(tr("Son du Mac"), systemImage: "speaker.wave.2") { videos.addTrack(.system) }
                Button(tr("Vidéo par-dessus"), systemImage: "rectangle.on.rectangle") { videos.addTrack(.image) }
                Button(tr("Musique ou son du Mac…"), systemImage: "music.note") { if let u = videos.chooseFile(sound: true) { Task { await videos.append(file: u, onto: videos.addTrack(.mic, named: tr("Musique"))) } } }
            }
            Button(tr("Nouvelle piste de repères"), systemImage: "flag") { videos.addMarkerTrack() }
            Section(tr("Diapositives")) {
                Menu(tr("Une diapositive"), systemImage: "rectangle.inset.filled") { ForEach(Slide.Layout.allCases, id: \.self) { l in Button(l.name, systemImage: l.symbol) { videos.prepare(l) } } }
                Button(tr("Un titre au début et une fin"), systemImage: "rectangle.stack") { videos.playback?.pause(); Task { await videos.dress() } }
                Button(tr("Une présentation en PDF, ici…"), systemImage: "doc.richtext") { videos.playback?.pause(); if let u = videos.chooseDeck() { Task { await videos.append(deck: u, place: .here) } } }
            }
            Section(tr("Ici, à la tête de lecture")) {
                Button(tr("Un fichier vidéo du Mac…")) { videos.playback?.pause(); if let u = videos.chooseFile() { Task { await videos.append(file: u, here: true) } } }
            }
            Section(tr("À la suite")) {
                ForEach(others) { r in Button("\(r.title)  (\(clock(r.edit.length)))") { Task { await videos.append(r) } } }
                Button(tr("Un fichier vidéo…")) { if let u = videos.chooseFile() { Task { await videos.append(file: u) } } }
            }
            Section(tr("Image fixe, pendant 4 secondes")) {
                Menu(tr("Dans la vidéo, ici")) { pictures(over: false) }
                Menu(tr("Par-dessus")) { pictures(over: true) }
            }
            if !others.isEmpty {
                Section(tr("Vidéo par-dessus")) {
                    ForEach(others) { r in Button("\(r.title)  (\(clock(r.edit.length)))") { Task { await videos.append(r, onto: videos.addTrack(.image, armed: false)) } } }
                }
            }
        } label: { Label(tr("Ajouter"), systemImage: "plus") }
            .menuStyle(.button).buttonStyle(BoxButton()).fixedSize().disabled(videos.importing).help(tr("Un sous-titre, un repère, une piste, un son, une image ou une autre vidéo"))
    }
}

extension Blend {
    var title: String {
        switch self {
        case .fade: tr("Fondu"); case .black: tr("Par le noir"); case .white: tr("Par le blanc"); case .push: tr("Pousser"); case .slide: tr("Glisser")
        case .wipe: tr("Volet"); case .iris: tr("Cercle"); case .zoom: tr("Zoom"); case .blur: tr("Flou")
        }
    }
    var symbol: String {
        switch self {
        case .fade: "circle.lefthalf.filled"; case .black: "moon.fill"; case .white: "sun.max"; case .push: "arrow.left.square"; case .slide: "rectangle.righthalf.inset.filled.arrow.right"
        case .wipe: "rectangle.lefthalf.filled"; case .iris: "circle.circle"; case .zoom: "plus.magnifyingglass"; case .blur: "drop"
        }
    }
}
extension Motion {
    var title: String { switch self { case .fade: tr("Fondu"); case .rise: tr("S’élever"); case .slide: tr("Glisser"); case .pop: tr("Surgir") } }
}
extension Tone {
    var title: String { switch self { case .vivid: tr("Vives"); case .warm: tr("Chaudes"); case .cool: tr("Froides"); case .faded: tr("Douces"); case .mono: tr("Noir et blanc") } }
}

extension Look {
    var title: String { switch self { case .plain: tr("Aucun"); case .sober: tr("Sobre"); case .lively: tr("Vif"); case .show: tr("Vitrine"); case .story: tr("Récit") } }
    var symbol: String { switch self { case .plain: "nosign"; case .sober: "circle.lefthalf.filled"; case .lively: "bolt"; case .show: "macwindow"; case .story: "book" } }
    var help: String {
        switch self {
        case .plain: tr("Retire les transitions, les animations, les couleurs et le cadre")
        case .sober: tr("Fondus courts, rien d’autre")
        case .lively: tr("Les passages se poussent, les annotations surgissent, les couleurs sont vives")
        case .show: tr("Vidéo encadrée sur un fond marine, passages qui glissent")
        case .story: tr("Passages par le noir, couleurs chaudes")
        }
    }
}

extension Marker.Kind {
    var title: String { switch self { case .point: tr("Simple"); case .start: tr("Début"); case .end: tr("Fin"); case .region: tr("Région") } }
}

/// Les repères, à portée de main quel que soit ce qui est choisi.
struct MarkerMenu: View {
    @ObservedObject var videos: VideoModel
    let playback: Playback
    var body: some View {
        Menu {
            Button(tr("Poser un repère ici (M)")) { playback.pause(); videos.addMarker(at: playback.head.time) }
            if let r = videos.range { Button(tr("Étiqueter la plage (⌘B)")) { playback.pause(); videos.addRegion(r.lowerBound, r.upperBound) } }
            Button(tr("Poser une région ici")) { playback.pause(); videos.addRegion(playback.head.time, min(videos.state.length, playback.head.time + videos.usualRegion)) }
            Button(tr("Poser un début ici (I)")) { playback.pause(); videos.addMarker(at: playback.head.time, .start) }
            Button(tr("Poser une fin ici (O)")) { playback.pause(); videos.addMarker(at: playback.head.time, .end) }
            Menu(tr("Poser un repère de couleur")) {
                ForEach(Array(Theme.markerInks.enumerated()), id: \.offset) { i, ink in
                    Button { playback.pause(); videos.addMarker(at: playback.head.time, ink: ink.0) } label: { Label { Text("\(ink.1) (\(i + 1))") } icon: { Image(nsImage: Theme.dot(ink.0)) } }
                }
            }
            Picker(tr("Couleur des prochains repères"), selection: $videos.markerInk) {
                Text(tr("Différente à chaque fois")).tag(RGBA?.none)
                ForEach(Theme.markerInks, id: \.1) { c, name in Label { Text(name) } icon: { Image(nsImage: Theme.dot(c)) }.tag(RGBA?.some(c)) }
            }
            .pickerStyle(.menu)
            Button(tr("Nouvelle piste de repères")) { videos.addMarkerTrack() }
            Button(tr("Importer des étiquettes…")) { videos.importLabels() }
            Button(tr("Exporter toutes les étiquettes…")) { videos.exportLabels() }.disabled(videos.state.spots().isEmpty)
            ForEach(videos.state.markerTracks) { t in
                let spots = videos.state.spots(on: t.id)
                if !spots.isEmpty {
                    Section(t.name) {
                        ForEach(Array(spots.enumerated()), id: \.offset) { _, s in Button("\(clock(s.at, tenths: true))   \(s.marker.label)") { playback.pause(); playback.seek(s.at); videos.pick = .marker(s.marker.id) } }
                    }
                }
            }
        } label: { Image(systemName: "flag") }
            .menuStyle(.button).buttonStyle(BoxButton()).fixedSize().help(tr("Repères : en poser un, ou aller à l’un d’eux (touches ↑ et ↓)")).accessibilityLabel(tr("Repères"))
    }
}

private extension AddMenu {
    @ViewBuilder func pictures(over: Bool) -> some View {
        ForEach(videos.captures(), id: \.id) { c in Button(c.title) { Task { await videos.append(capture: c.id, over: over) } } }
        Divider()
        Button(tr("Un fichier image…")) { if let u = videos.chooseImage() { Task { await videos.append(imageFile: u, over: over) } } }
    }
}

/// Choix des pistes au moment d'enregistrer.
struct TargetMenu: View {
    @ObservedObject var videos: VideoModel
    var body: some View {
        Menu(videos.target.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? tr("Une nouvelle vidéo")) {
            Toggle(tr("À la suite de la vidéo"), isOn: on(VideoEdit.main))
            ForEach(videos.state.tracks) { t in Toggle(t.name, isOn: on(t.id)) }
            Divider()
            Button(tr("Nouvelle piste : voix (micro)")) { videos.addTrack(.mic) }
            Button(tr("Nouvelle piste : son du Mac")) { videos.addTrack(.system) }
            Button(tr("Nouvelle piste : vidéo par-dessus")) { videos.addTrack(.image) }
            if !videos.armed.isEmpty { Divider(); Button(tr("Faire une nouvelle vidéo")) { videos.disarm() } }
        }
        .accessibilityLabel(tr("Enregistrer sur"))
    }
    private func on(_ id: UUID) -> Binding<Bool> { Binding(get: { videos.armed.contains(id) }, set: { _ in videos.arm(id) }) }
}
