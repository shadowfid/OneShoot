import OneShootCore
import SwiftUI

/// Studio de montage : couper, assembler, annoter, exporter.
struct StudioView: View {
    @ObservedObject var videos: VideoModel
    let record: VideoRecord
    @StateObject private var playback = Playback()
    @ViewState private var zoom = 1.0

    var body: some View {
        VStack(spacing: 0) {
            top
            Divider()
            HStack(spacing: 0) {
                tools
                Divider()
                if playback.failed { Text("Un fichier de cette vidéo est introuvable ou illisible.").frame(maxWidth: .infinity, maxHeight: .infinity) } else {
                    StageBox(videos: videos, head: playback.head, playback: playback)
                }
                Divider()
                Inspector(videos: videos, record: record, playback: playback).frame(width: 236)
            }
            Divider()
            Transport(videos: videos, playback: playback, head: playback.head, record: record, zoom: $zoom)
            Divider()
            TimelineBox(videos: videos, playback: playback, head: playback.head, zoom: zoom).frame(height: 158)
        }
        .onAppear { playback.show(record, videos.store) }
        .onChange(of: record) { _, r in playback.show(r, videos.store) }
        .onDisappear { videos.commit("Modifier"); playback.stop() }
    }

    private var top: some View {
        HStack(spacing: 8) {
            Button { videos.open(nil) } label: { Label("Vidéos", systemImage: "chevron.left") }.buttonStyle(BoxButton()).help("Revenir à la liste")
            Text(record.title).font(.system(size: 15, weight: .bold)).lineLimit(1)
            Spacer()
            Button { videos.undo.undo() } label: { Image(systemName: "arrow.uturn.backward") }.buttonStyle(BoxButton()).help("Annuler (⌘Z)").accessibilityLabel("Annuler")
            Button { videos.undo.redo() } label: { Image(systemName: "arrow.uturn.forward") }.buttonStyle(BoxButton()).help("Rétablir (⇧⌘Z)").accessibilityLabel("Rétablir")
            if let p = videos.progress {
                ProgressView(value: p).frame(width: 110)
                Text("\(Int(p * 100)) %").font(.system(size: 12)).monospacedDigit().frame(width: 40, alignment: .leading)
                Button("Arrêter l’export") { videos.cancelExport() }.buttonStyle(BoxButton())
            } else { ExportItems(videos: videos, record: record).menuStyle(.button).buttonStyle(BoxButton(filled: true)).fixedSize() }
        }
        .padding(.horizontal, 14).frame(height: 48)
    }

    private var tools: some View {
        VStack(spacing: 2) {
            ForEach(VideoTool.allCases, id: \.self) { t in
                let on = videos.tool == t
                Button { videos.tool = t; if t != .select { videos.pick = nil } } label: {
                    Image(systemName: t.symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(on ? .white : Theme.navy).frame(width: 36, height: 28)
                        .background(RoundedRectangle(cornerRadius: 6).fill(on ? Theme.navy : .clear)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(t.label).accessibilityLabel(t.label).accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(6).frame(width: 48)
    }
}

private struct Transport: View {
    @ObservedObject var videos: VideoModel
    let playback: Playback
    @ObservedObject var head: Playhead
    let record: VideoRecord
    @Binding var zoom: Double

    var body: some View {
        HStack(spacing: 8) {
            Button { playback.toggle() } label: { Image(systemName: head.playing ? "pause.fill" : "play.fill").frame(width: 16) }
                .buttonStyle(BoxButton(filled: true)).help(head.playing ? "Pause (Espace)" : "Lire (Espace)").accessibilityLabel(head.playing ? "Pause" : "Lire")
            Text("\(clock(head.time, tenths: true)) / \(clock(videos.state.length, tenths: true))").font(.system(size: 13, weight: .semibold)).monospacedDigit().frame(minWidth: 112, alignment: .leading)
            Button { playback.pause(); videos.split(at: head.time) } label: { Label("Couper ici", systemImage: "scissors") }
                .buttonStyle(BoxButton()).disabled(!videos.state.canSplit(at: head.time)).help("Coupe le passage en deux, sous la tête de lecture")
            Button { videos.removePicked() } label: { Label("Supprimer", systemImage: "trash") }
                .buttonStyle(BoxButton()).disabled(videos.pick == nil || videos.pickedClip != nil && videos.state.clips.count == 1).help("Ce qui est choisi dans la frise ou sur l’image (⌫)")
            Menu {
                ForEach(videos.records.filter { $0.id != record.id }) { r in Button("\(r.title)  (\(clock(r.edit.length)))") { Task { await videos.append(r) } } }
                if videos.records.count > 1 { Divider() }
                Button("Un fichier du Mac…") { if let u = videos.chooseFile() { Task { await videos.append(file: u) } } }
            } label: { Label("Ajouter une vidéo", systemImage: "plus.rectangle.on.rectangle") }
                .menuStyle(.button).buttonStyle(BoxButton()).fixedSize().disabled(videos.importing).help("À la suite de celle-ci")
            if videos.importing { ProgressView().controlSize(.small) }
            Spacer(minLength: 0)
            Image(systemName: "minus.magnifyingglass").foregroundStyle(Theme.slate)
            Slider(value: $zoom, in: 1...20).frame(width: 110).help("Agrandir la frise").accessibilityLabel("Agrandir la frise")
            Image(systemName: "plus.magnifyingglass").foregroundStyle(Theme.slate)
        }
        .padding(.horizontal, 14).frame(height: 46)
    }
}

/// Réglages de ce qui est choisi.
private struct Inspector: View {
    @ObservedObject var videos: VideoModel
    let record: VideoRecord
    let playback: Playback
    @FocusState private var writing: Bool
    private static let speeds = [0.5, 0.75, 1, 1.25, 1.5, 2, 4]
    private static let colors: [(RGBA, String)] = [(.red, "Rouge"), (.orange, "Orange"), (.yellow, "Jaune"), (.green, "Vert"), (.blue, "Bleu"), (.black, "Noir"), (.white, "Blanc")]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let n = videos.pickedNote { note(n) } else if let c = videos.pickedClip { clip(c) } else { tips }
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        }
        .onChange(of: videos.pick) { _, _ in videos.commit("Modifier le texte") } // un texte en cours de saisie est gardé
    }

    private func title(_ t: String) -> some View { Text(t).font(.system(size: 15, weight: .bold)) }
    private func label(_ t: String) -> some View { Text(t).font(.system(size: 12)).foregroundStyle(Theme.slate) }

    @ViewBuilder private var tips: some View {
        title("Montage")
        ForEach(["Couper : placez le trait rouge, puis « Couper ici ».", "Raccourcir : tirez le bord d’un passage dans la frise.", "Changer l’ordre : glissez un passage.",
                 "Annoter : choisissez un outil à gauche, puis dessinez sur l’image.", "Vos vidéos d’origine ne changent jamais."], id: \.self) {
            Text($0).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func clip(_ c: Clip) -> some View {
        title("Passage")
        label("Durée : \(clock(c.length, tenths: true))")
        VStack(alignment: .leading, spacing: 6) {
            label("Vitesse")
            Picker("Vitesse", selection: Binding(get: { c.speed }, set: { var n = c; n.speed = $0; videos.update(n); videos.commit("Changer la vitesse") })) {
                ForEach(Self.speeds, id: \.self) { Text($0 == 1 ? "Normale" : "\($0.formatted(.number.locale(Locale(identifier: "fr_FR"))))×").tag($0) }
            }
            .labelsHidden()
        }
        VStack(alignment: .leading, spacing: 6) {
            label("Son : \(Int((c.volume * 100).rounded())) %")
            Slider(value: Binding(get: { c.volume }, set: { var n = c; n.volume = $0; videos.update(n) }), in: 0...1) { if !$0 { videos.commit("Changer le son") } }.accessibilityLabel("Volume du passage")
            Button(c.volume == 0 ? "Remettre le son" : "Couper le son") { var n = c; n.volume = c.volume == 0 ? 1 : 0; videos.update(n); videos.commit("Changer le son") }.buttonStyle(BoxButton())
        }
    }

    @ViewBuilder private func note(_ n: Note) -> some View {
        let a = n.annotation
        title(VideoTool(a).label)
        if a.kind.isWritten || a.kind == .number {
            TextField("Texte", text: Binding(get: { a.text }, set: { var m = n; m.annotation.text = $0; videos.update(m) }), axis: .vertical)
                .textFieldStyle(.roundedBorder).lineLimit(1...5).focused($writing).onSubmit { videos.commit("Modifier le texte") }
                .onChange(of: writing) { _, on in if !on { videos.commit("Modifier le texte") } }
                .onAppear { if a.text == "Votre texte" { writing = true } }
        }
        if a.kind == .pixelate {
            Picker("Façon de cacher", selection: Binding(get: { a.blur }, set: { b in videos.restyle(n) { $0.blur = b }; videos.commit("Changer le floutage") })) {
                Text("Pavés").tag(BlurMode.mosaic); Text("Flou").tag(BlurMode.soft); Text("Cache").tag(BlurMode.solid)
            }
            .pickerStyle(.segmented).labelsHidden()
            Toggle("Forme ovale", isOn: Binding(get: { a.oval }, set: { o in videos.restyle(n) { $0.oval = o }; videos.commit("Changer le floutage") })).toggleStyle(.switch).controlSize(.small).font(.system(size: 13))
            if a.blur != .solid { slider("Force", a.strength, 0...1, n) { $0.strength = $1 } }
        }
        if a.kind != .pixelate || a.blur == .solid {
            HStack(spacing: 5) {
                ForEach(Self.colors, id: \.1) { c, name in
                    Button { videos.restyle(n) { $0.color = c }; videos.commit("Changer la couleur") } label: {
                        Circle().fill(Color(nsColor: c.nsColor)).frame(width: 20, height: 20).overlay(Circle().strokeBorder(Theme.line)).padding(2)
                            .overlay(Circle().strokeBorder(a.color == c ? Theme.navy : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain).help(name).accessibilityLabel(name).accessibilityAddTraits(a.color == c ? .isSelected : [])
                }
            }
        }
        if a.kind == .arrow || a.kind.isShape { slider("Épaisseur", a.lineWidth, 1...16, n) { $0.lineWidth = $1.rounded() } }
        if a.kind.isShape { Toggle("Forme pleine", isOn: Binding(get: { a.filled }, set: { f in videos.restyle(n) { $0.filled = f }; videos.commit("Remplir") })).toggleStyle(.switch).controlSize(.small).font(.system(size: 13)) }
        if a.kind.isWritten || a.kind == .number { slider("Taille", a.fontSize, 10...96, n) { $0.fontSize = $1.rounded() } }
        Divider()
        moment(n)
    }

    private func slider(_ name: String, _ v: CGFloat, _ r: ClosedRange<CGFloat>, _ n: Note, _ set: @escaping (inout Annotation, CGFloat) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            label(name)
            Slider(value: Binding(get: { v }, set: { x in videos.restyle(n) { set(&$0, x) } }), in: r) { if !$0 { videos.commit(name) } }.accessibilityLabel(name)
        }
    }

    /// Début et fin, réglés sur la tête de lecture.
    @ViewBuilder private func moment(_ n: Note) -> some View {
        label("Visible \(clock(n.end - n.start, tenths: true)). Tirez sa barre dans la frise, ou :")
        HStack(spacing: 6) {
            Button("Commence ici") { set(n) { $0.start = min($1, n.end - VideoEdit.least) } }.buttonStyle(BoxButton())
            Button("Finit ici") { set(n) { $0.end = max($1, n.start + VideoEdit.least) } }.buttonStyle(BoxButton())
        }
        Button("Pendant toute la vidéo") { var m = n; m.start = 0; m.end = record.media(n.media)?.duration ?? n.end; videos.update(m); videos.commit("Changer le moment") }.buttonStyle(BoxButton())
    }
    /// Sans effet si la tête de lecture est sur un autre fichier.
    private func set(_ n: Note, _ change: (inout Note, Double) -> Void) {
        guard let (i, t) = videos.state.locate(playback.head.time), videos.state.clips[i].media == n.media else { return }
        var m = n
        change(&m, t)
        videos.update(m)
        videos.commit("Changer le moment")
    }
}
