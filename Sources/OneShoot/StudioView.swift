import OneShootCore
import SwiftUI

/// Studio de montage : couper, assembler, annoter, exporter.
struct StudioView: View {
    @ObservedObject var videos: VideoModel
    let record: VideoRecord
    @StateObject private var playback = Playback()
    @ViewState private var zoom = 1.0

    var body: some View { GeometryReader { room in content(room.size.height) } }
    private func content(_ height: CGFloat) -> some View {
        let rows = Lanes(videos.state).height + 2
        return VStack(spacing: 0) {
            top
            Divider()
            HStack(spacing: 0) {
                tools
                Divider()
                if playback.failed { Text(tr("Un fichier de cette vidéo est introuvable ou illisible.")).frame(maxWidth: .infinity, maxHeight: .infinity) } else {
                    StageBox(videos: videos, head: playback.head, playback: playback)
                }
                Divider()
                Inspector(videos: videos, record: record, playback: playback).frame(width: 236)
            }
            Divider()
            Transport(videos: videos, playback: playback, head: playback.head, record: record, zoom: $zoom)
            Divider()
            ScrollView(.vertical) {
                HStack(alignment: .top, spacing: 0) {
                    TrackNames(videos: videos)
                    Rectangle().fill(Theme.line).frame(width: 1)
                    TimelineBox(videos: videos, playback: playback, head: playback.head, zoom: zoom)
                }
                .frame(height: max(rows, 150))
            }
            .background(Theme.canvas)
            .frame(height: max(150, min(rows, height * 0.45, height - 395))) // l'image et les outils gardent leur place
        }
        .onAppear { videos.playback = playback; playback.show(record, videos.store) }
        .onChange(of: record) { _, r in playback.show(r, videos.store, flat: videos.pickedZoom != nil) }
        .onChange(of: videos.pickedZoom != nil) { _, flat in playback.show(videos.record ?? record, videos.store, flat: flat) }
        .onDisappear { videos.commit(tr("Modifier")); playback.stop() }
        .sheet(item: $videos.draft) { d in SlideSheet(videos: videos, size: CGSize(width: record.width, height: record.height), draft: d) { videos.draft = nil } }
    }

    private var top: some View {
        HStack(spacing: 8) {
            Button { videos.open(nil) } label: { Label(tr("Vidéos"), systemImage: "chevron.left") }.buttonStyle(BoxButton()).help(tr("Revenir à la liste"))
            Text(record.title).font(.system(size: 15, weight: .bold)).lineLimit(1)
            Spacer()
            Button { videos.undo.undo() } label: { Image(systemName: "arrow.uturn.backward") }.buttonStyle(BoxButton()).help(tr("Annuler (⌘Z)")).accessibilityLabel(undoTitle)
            Button { videos.undo.redo() } label: { Image(systemName: "arrow.uturn.forward") }.buttonStyle(BoxButton()).help(tr("Rétablir (⇧⌘Z)")).accessibilityLabel(tr("Rétablir"))
            if let p = videos.progress {
                ProgressView(value: p).frame(width: 110)
                Text("\(Int(p * 100)) %").font(.system(size: 12)).monospacedDigit().frame(width: 40, alignment: .leading)
                Button(tr("Arrêter l’export")) { videos.cancelExport() }.buttonStyle(BoxButton())
            } else { ExportItems(videos: videos, record: record).menuStyle(.button).buttonStyle(BoxButton(filled: true)).fixedSize() }
        }
        .padding(.horizontal, 14).frame(height: 48)
    }

    private var tools: some View {
        VStack(spacing: 2) {
            ForEach(VideoTool.allCases, id: \.self) { t in
                let on = videos.tool == t
                Button { videos.tool = t; if t != .select { videos.pick = nil } } label: {
                    Image(systemName: t.symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(on ? .white : Theme.navy).frame(width: 36, height: 26)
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
            Button { videos.play(playback) } label: { Image(systemName: head.playing ? "pause.fill" : "play.fill").frame(width: 16) }
                .buttonStyle(BoxButton(filled: true)).help(head.playing ? tr("Pause (Espace)") : tr("Lire (Espace)")).accessibilityLabel(head.playing ? tr("Pause") : tr("Lire"))
            Text("\(clock(head.time, tenths: true)) / \(clock(videos.state.length, tenths: true))").font(.system(size: 13, weight: .semibold)).monospacedDigit().frame(minWidth: 112, alignment: .leading)
            Button { playback.pause(); videos.split(at: head.time) } label: { Label(tr("Couper ici"), systemImage: "scissors") }
                .buttonStyle(BoxButton()).disabled(!videos.canSplit(at: head.time)).help(tr("Coupe en deux ce qui est choisi, sous la tête de lecture"))
            Button { videos.removePicked() } label: { Label(tr("Supprimer"), systemImage: "trash") }
                .buttonStyle(BoxButton()).disabled(!videos.canRemovePicked).help(tr("Ce qui est choisi dans la frise ou sur l’image (⌫)"))
            AddMenu(videos: videos, record: record)
            MarkerMenu(videos: videos, playback: playback)
            Button { videos.pick = videos.pick == .silences ? nil : .silences; videos.tool = .select } label: { Image(systemName: "waveform.badge.minus").foregroundStyle(videos.pick == .silences ? Theme.deepRed : Theme.navy) }
                .buttonStyle(BoxButton()).help(tr("Retirer les silences")).accessibilityLabel(tr("Retirer les silences")).accessibilityAddTraits(videos.pick == .silences ? .isSelected : [])
            Button { playback.pause(); Task { await videos.snapshot(at: head.time) } } label: { Image(systemName: "camera") }
                .buttonStyle(BoxButton()).disabled(videos.importing).help(tr("Ranger cette image dans la bibliothèque, pour l’annoter")).accessibilityLabel(tr("Ranger cette image dans la bibliothèque"))
            if videos.importing { ProgressView().controlSize(.small) }
            if videos.listening { Text(tr("Écoute de la voix…")).font(.system(size: 13)).foregroundStyle(Theme.slate).lineLimit(1) }
            Spacer(minLength: 0)
            Button { videos.follows.toggle() } label: { Image(systemName: videos.follows ? "link" : "link.badge.plus").foregroundStyle(videos.follows ? Theme.deepRed : Theme.slate) }
                .buttonStyle(BoxButton()).help(videos.follows ? tr("Couper la vidéo déplace aussi les autres pistes. Cliquez pour les laisser en place.") : tr("Les autres pistes restent en place quand on coupe la vidéo. Cliquez pour qu’elles suivent."))
                .accessibilityLabel(tr("Les pistes suivent la vidéo")).accessibilityAddTraits(videos.follows ? .isSelected : [])
            Image(systemName: "minus.magnifyingglass").foregroundStyle(Theme.slate)
            Slider(value: $zoom, in: 1...20).frame(width: 110).help(tr("Agrandir la frise")).accessibilityLabel(tr("Agrandir la frise"))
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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let r = videos.range { part(r) }
                if let n = videos.pickedNote { note(n) } else if let c = videos.pickedClip { clip(c) } else if let p = videos.pickedPiece { piece(p) } else if let z = videos.pickedZoom { zoom(z) } else if let c = videos.pickedCaption { caption(c).id(c.id) } else if let m = videos.pickedMarker { marker(m).id(m.id) } else if case .markers(let id) = videos.pick { markers(id) } else if videos.pick == .silences { silences } else if case .track(let id) = videos.pick { track(id) } else { tips }
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        }
        .onChange(of: videos.pick) { _, _ in videos.commit(tr("Modifier le texte")) } // un texte en cours de saisie est gardé
    }

    private func title(_ t: String) -> some View { Text(t).font(.system(size: 15, weight: .bold)) }
    private func label(_ t: String) -> some View { Text(t).font(.system(size: 12)).foregroundStyle(Theme.slate) }

    @ViewBuilder private var tips: some View {
        title(tr("Montage"))
        VStack(alignment: .leading, spacing: 6) {
            label(tr("Modèle d’effets"))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(Look.allCases, id: \.self) { l in tile(l.title, l.symbol, false) { videos.state.apply(l); videos.commit(tr("Modèle d’effets")) }.help(l.help) }
            }
        }
        frameChoice
        Divider()
        ForEach([tr("Couper : placez le trait rouge, puis « Couper ici »."), tr("Raccourcir : tirez le bord d’un passage dans la frise."), tr("Changer l’ordre : glissez un passage."),
                 tr("Annoter : choisissez un outil à gauche, puis dessinez sur l’image."), tr("Ajouter une voix, une musique ou un sous-titre : « Ajouter »."), tr("Poser un repère : touche M, 1 à 8 pour choisir sa couleur, I pour un début et O pour une fin. ↑ et ↓ vont de l’un à l’autre."), tr("Enregistrer sur une piste : allumez son rond rouge, puis « Enregistrer »."), tr("Vos fichiers d’origine ne changent jamais.")], id: \.self) {
            Text($0).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Ce qui change les silences trouvés.
    private struct Heard: Equatable { let clips: [Clip], tracks: [Track], pieces: [Piece], volume: Double, follows: Bool, rule: SilenceRule }
    private var heard: Heard { let s = videos.state; return Heard(clips: s.clips, tracks: s.tracks, pieces: s.pieces, volume: s.volume, follows: videos.follows, rule: videos.silence) }
    @ViewBuilder private var silences: some View {
        title(tr("Silences"))
        Text(tr("Trouve les moments où l’on n’entend rien.")).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            .task(id: heard) { await videos.findSilences() }
        Picker(tr("Silences"), selection: $videos.hurry) { Text(tr("Retirer")).tag(false); Text(tr("Accélérer")).tag(true) }.pickerStyle(.segmented).labelsHidden()
            .help(tr("« Accélérer » garde l’image, plus vite et sans le son : utile quand l’écran bouge encore."))
        if videos.hurry {
            Picker(tr("Vitesse"), selection: $videos.hurrySpeed) { ForEach(VideoModel.hurrySpeeds, id: \.self) { Text("\($0.formatted(.number.locale(Language.locale)))×").tag($0) } }.pickerStyle(.segmented).labelsHidden()
        }
        if let q = videos.quiet {
            if q.isEmpty {
                label(tr("Aucun silence de cette durée.")).fixedSize(horizontal: false, vertical: true)
                if videos.follows, videos.state.tracks.contains(where: { !$0.isVideo && $0.on && !$0.isBackground }) {
                    label(tr("Une musique compte comme un son, sauf si « Baisser quand on parle » est allumé sur sa piste.")).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(tr("\(clock(q.reduce(0) { $0 + $1.upperBound - $1.lowerBound } * (videos.hurry ? 1 - 1 / videos.hurrySpeed : 1), tenths: true)) en moins, en rouge dans la frise")).font(.system(size: 13, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                Button(videos.hurry ? (q.count == 1 ? tr("Accélérer 1 silence") : tr("Accélérer \(q.count) silences")) : q.count == 1 ? tr("Retirer 1 silence") : tr("Retirer \(q.count) silences")) { playback.pause(); videos.removeSilences() }.buttonStyle(BoxButton(filled: true)).help(tr("⌘Z les remet tous d’un coup"))
            }
        } else { HStack(spacing: 6) { ProgressView().controlSize(.small); label(tr("Écoute du son…")) } }
        VStack(alignment: .leading, spacing: 6) {
            label(tr("Durée minimale"))
            Picker(tr("Durée minimale"), selection: $videos.silence.least) { ForEach([0.5, 1, 2, 3], id: \.self) { Text("\($0.formatted(.number.locale(Language.locale))) s").tag($0) } }.pickerStyle(.segmented).labelsHidden()
        }
        VStack(alignment: .leading, spacing: 6) {
            label(tr("Bruit de fond"))
            Picker(tr("Bruit de fond"), selection: $videos.silence.level) { Text(tr("Faible")).tag(SilenceRule.Level.strict); Text(tr("Normal")).tag(SilenceRule.Level.normal); Text(tr("Fort")).tag(SilenceRule.Level.wide) }.pickerStyle(.segmented).labelsHidden()
        }
        .help(tr("« Fort » : un souffle ou un ventilateur compte comme un silence. « Faible » : seul le vrai silence part."))
    }

    @ViewBuilder private func clip(_ c: Clip) -> some View {
        title(videos.slide(of: c) == nil ? tr("Passage") : tr("Diapositive"))
        if videos.slide(of: c) != nil { Button { videos.edit(slideOf: c) } label: { Label(tr("Modifier le texte…"), systemImage: "pencil") }.buttonStyle(BoxButton(filled: true)).disabled(videos.importing) }
        label(tr("Durée : \(clock(c.length, tenths: true))"))
        VStack(alignment: .leading, spacing: 6) {
            label(tr("Vitesse"))
            Picker(tr("Vitesse"), selection: Binding(get: { c.speed }, set: { var n = c; n.speed = $0; videos.update(n); videos.commit(tr("Changer la vitesse")) })) {
                ForEach(Self.speeds + (Self.speeds.contains(c.speed) ? [] : [c.speed]), id: \.self) { Text($0 == 1 ? tr("Normale") : "\($0.formatted(.number.locale(Language.locale)))×").tag($0) }
            }
            .labelsHidden()
        }
        VStack(alignment: .leading, spacing: 6) {
            label(tr("Son : \(Int((c.volume * 100).rounded())) %"))
            Slider(value: Binding(get: { c.volume }, set: { var n = c; n.volume = $0; videos.update(n) }), in: 0...1) { if !$0 { videos.commit(tr("Changer le son")) } }.accessibilityLabel(tr("Volume du passage"))
            Button(c.volume == 0 ? tr("Remettre le son") : tr("Couper le son")) { var n = c; n.volume = c.volume == 0 ? 1 : 0; videos.update(n); videos.commit(tr("Changer le son")) }.buttonStyle(BoxButton())
            if c.volume > 0, !(playback.waves[c.media] ?? []).isEmpty { Button(tr("Détacher le son")) { videos.detachSound(c.id) }.buttonStyle(BoxButton()).help(tr("Le met sur une piste à lui, pour le couper ou le déplacer à part")) }
        }
        if videos.state.clips.first?.id != c.id {
            VStack(alignment: .leading, spacing: 6) {
                label(tr("Transition avec le passage d’avant"))
                let now = c.blend ?? 0 > 0 ? c.transition : nil
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    tile(tr("Aucune"), "nosign", now == nil) { videos.transition(c, nil) }
                    ForEach(Blend.allCases, id: \.self) { s in tile(s.title, s.symbol, now == s) { videos.transition(c, s) } }
                }
                if now != nil {
                    Picker(tr("Durée"), selection: Binding(get: { c.blend ?? 1 }, set: { var n = c; n.blend = $0; videos.update(n); videos.commit(tr("Transition")) })) { Text(tr("0,5 s")).tag(0.5); Text("1 s").tag(1.0); Text("2 s").tag(2.0) }.pickerStyle(.segmented).labelsHidden()
                }
                if videos.state.clips.count > 2 { Button(tr("Partout pareil")) { videos.state.setTransitions(c.transition, c.blend ?? 0); videos.commit(tr("Transition")) }.buttonStyle(BoxButton()).help(tr("Met cette transition, ou aucune, à toutes les coupes")) }
            }
        }
        VStack(alignment: .leading, spacing: 6) {
            label(tr("Couleurs"))
            Picker(tr("Couleurs"), selection: Binding(get: { c.mood }, set: { var n = c; n.tone = $0?.rawValue; videos.update(n); videos.commit(tr("Couleurs")) })) {
                Text(tr("D’origine")).tag(Tone?.none)
                ForEach(Tone.allCases, id: \.self) { Text($0.title).tag(Tone?.some($0)) }
            }
            .labelsHidden().fixedSize()
            if videos.state.clips.count > 1 { Button(tr("Pour toute la vidéo")) { for i in videos.state.clips.indices { videos.state.clips[i].tone = c.tone }; videos.commit(tr("Couleurs")) }.buttonStyle(BoxButton()) }
        }
        fades(c.fadeIn, c.fadeOut) { var n = c; n.fadeIn = $0; n.fadeOut = $1; videos.update(n); videos.commit(tr("Fondu")) }
    }

    private func tile(_ name: String, _ symbol: String, _ on: Bool, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 15)).frame(height: 18)
                Text(name).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(on ? .white : Theme.navy).frame(maxWidth: .infinity).padding(.vertical, 6).padding(.horizontal, 2)
            .background(RoundedRectangle(cornerRadius: 6).fill(on ? Theme.navy : .white)).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
    /// Entrée et sortie animées.
    private func motions(_ a: String?, _ b: String?, _ set: @escaping (String?, String?) -> Void) -> some View {
        func pick(_ name: String, _ v: String?, _ to: @escaping (String?) -> Void) -> some View {
            HStack {
                Text(name).font(.system(size: 13))
                Spacer()
                Picker(name, selection: Binding(get: { v.flatMap(Motion.init) }, set: { to($0?.rawValue) })) { Text(tr("Aucune")).tag(Motion?.none); ForEach(Motion.allCases, id: \.self) { Text($0.title).tag(Motion?.some($0)) } }.labelsHidden().fixedSize()
            }
        }
        return VStack(alignment: .leading, spacing: 6) {
            label(tr("Animation"))
            pick(tr("À l’entrée"), a) { set($0, b) }
            pick(tr("À la sortie"), b) { set(a, $0) }
        }
    }
    /// Fond autour de la vidéo principale.
    private var frameChoice: some View {
        VStack(alignment: .leading, spacing: 6) {
            label(tr("Cadre autour de la vidéo"))
            HStack(spacing: 5) {
                ForEach([nil] + Backdrop.Tint.allCases.map(Optional.init), id: \.self) { t in
                    let on = videos.state.frameTint == t, name = t?.label ?? tr("Aucun")
                    Button { videos.state.frame = t?.rawValue; videos.commit(tr("Cadre autour de la vidéo")) } label: {
                        Group {
                            if let t { RoundedRectangle(cornerRadius: 5).fill(LinearGradient(colors: [Color(nsColor: Backdrop(tint: t).colors.0.nsColor), Color(nsColor: Backdrop(tint: t).colors.1.nsColor)], startPoint: .topLeading, endPoint: .bottomTrailing)) } else { Image(systemName: "nosign").foregroundStyle(Theme.navy).frame(maxWidth: .infinity, maxHeight: .infinity) }
                        }
                        .frame(width: 26, height: 22).overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(on ? Theme.red : Theme.line, lineWidth: on ? 2.5 : 1)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help(name).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    @ViewBuilder private func caption(_ c: Caption) -> some View {
        title(tr("Sous-titre"))
        TextField(tr("Écrivez ce qui est dit"), text: Binding(get: { c.text }, set: { var n = c; n.text = $0; videos.update(n) }), axis: .vertical)
            .textFieldStyle(.roundedBorder).lineLimit(2...5).focused($writing).onSubmit { videos.commit(tr("Modifier le texte")) }
            .onChange(of: writing) { _, on in if !on { videos.commit(tr("Modifier le texte")) } }
            .onAppear { if c.text.isEmpty { writing = true } }
        Button(tr("Suivant")) { playback.pause(); if let t = videos.nextCaption(after: c) { playback.seek(t) } }.buttonStyle(BoxButton(filled: true)).help(tr("Passe au sous-titre suivant, ou en ajoute un juste après"))
        label(tr("Visible \(clock(c.end - c.start, tenths: true)). Tirez sa barre dans la frise pour changer le moment.")).fixedSize(horizontal: false, vertical: true)
        Divider()
        VStack(alignment: .leading, spacing: 6) {
            label(tr("Pour tous les sous-titres"))
            Picker(tr("Taille"), selection: Binding(get: { videos.state.captionLook.size }, set: { videos.state.captionLook.size = $0; videos.commit(tr("Taille des sous-titres")) })) {
                Text(tr("Petit")).tag(CaptionLook.Size.small); Text(tr("Moyen")).tag(CaptionLook.Size.medium); Text(tr("Grand")).tag(CaptionLook.Size.large)
            }
            .pickerStyle(.segmented).labelsHidden()
            Picker(tr("Place"), selection: Binding(get: { videos.state.captionLook.top }, set: { videos.state.captionLook.top = $0; videos.commit(tr("Place des sous-titres")) })) { Text(tr("En bas")).tag(false); Text(tr("En haut")).tag(true) }
                .pickerStyle(.segmented).labelsHidden()
        }
        Button(tr("Exporter le texte (SRT)…")) { videos.exportCaptions() }.buttonStyle(BoxButton()).help(tr("Fichier de sous-titres à part, pour YouTube ou un lecteur vidéo"))
        Button(tr("Supprimer")) { videos.removePicked() }.buttonStyle(BoxButton())
    }

    /// Ce qu'on peut faire de la plage choisie.
    @ViewBuilder private func part(_ r: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tr("Plage de \(clock(r.lowerBound, tenths: true)) à \(clock(r.upperBound, tenths: true))")).font(.system(size: 13, weight: .bold))
            HStack(spacing: 6) {
                if videos.pickedMarker?.kind != .region { Button(tr("Étiqueter")) { playback.pause(); videos.addRegion(r.lowerBound, r.upperBound) }.buttonStyle(BoxButton(filled: true)).help(tr("Pose une étiquette sur toute la plage (⌘B)")) }
                Button(tr("Retirer")) { videos.cut(r) }.buttonStyle(BoxButton()).help(tr("Retire cette partie de la vidéo"))
            }
            HStack(spacing: 6) {
                Button(tr("Ne garder que ça")) { videos.cut(r, keep: true) }.buttonStyle(BoxButton()).help(tr("Retire tout le reste de la vidéo"))
                Button { videos.range = nil } label: { Image(systemName: "xmark") }.buttonStyle(BoxButton()).help(tr("Ne plus choisir de plage (Échap)")).accessibilityLabel(tr("Ne plus choisir de plage (Échap)"))
            }
        }
        Divider()
    }

    @ViewState private var inkOnly: RGBA?
    @ViewBuilder private func marker(_ m: Marker) -> some View {
        title(tr("Repère"))
        TextField(tr("Ex. : Début de la narration"), text: Binding(get: { m.name }, set: { var n = m; n.name = $0; videos.update(n) }))
            .textFieldStyle(.roundedBorder).focused($writing).onSubmit { videos.named(m.id); writing = false }
            .onChange(of: writing) { _, on in if !on { videos.named(m.id) } }
        Picker(tr("Sorte"), selection: Binding(get: { m.kind }, set: { videos.change(m, to: $0) })) { ForEach(Marker.Kind.allCases, id: \.self) { Text($0.title).tag($0) } }
            .pickerStyle(.menu).labelsHidden().fixedSize()
        swatches(m.color, Theme.markerInks, 18) { videos.paint(m, $0) }
        if videos.state.markerTracks.count > 1 {
            VStack(alignment: .leading, spacing: 6) {
                label(tr("Piste"))
                Picker(tr("Piste"), selection: Binding(get: { m.track }, set: { var n = m; n.track = $0; videos.update(n); videos.commit(tr("Déplacer le repère")) })) { ForEach(videos.state.markerTracks) { Text($0.name).tag($0.id) } }.labelsHidden()
            }
        }
        if let r = videos.state.stretches(on: m.track).first(where: { $0.start.id == m.id || $0.end.id == m.id }) {
            VStack(alignment: .leading, spacing: 6) {
                label(m.kind == .region ? tr("Région de \(clock(r.to - r.from, tenths: true)). Tirez ses poignées pour la régler.") : tr("Passage de \(clock(r.to - r.from, tenths: true)), du début à la fin")).fixedSize(horizontal: false, vertical: true)
                Menu(tr("Exporter ce passage")) {
                    ForEach(VideoFormat.allCases, id: \.self) { f in Button(f.label) { playback.pause(); videos.export(record.id, f, part: r.from...r.to) }.disabled(!f.fits(r.to - r.from)) }
                }
                .menuStyle(.button).buttonStyle(BoxButton()).fixedSize().disabled(videos.progress != nil).help(tr("Écrit seulement cette partie de la vidéo"))
            }
        } else if m.kind == .start {
            Button(tr("Poser la fin ici")) { playback.pause(); videos.closeStretch(m, at: playback.head.time) }.buttonStyle(BoxButton()).help(tr("Placez d’abord le trait rouge à la fin du passage"))
        }
        HStack(spacing: 6) {
            Button(tr("Précédent")) { _ = videos.goToMarker(playback, forward: false) }.buttonStyle(BoxButton()).help(tr("Repère précédent (↑)"))
            Button(tr("Suivant")) { _ = videos.goToMarker(playback, forward: true) }.buttonStyle(BoxButton()).help(tr("Repère suivant (↓)"))
        }
        Button(tr("Supprimer")) { videos.removePicked() }.buttonStyle(BoxButton())
        Divider()
        list(m.track, m.id)
        passages(m.track)
        label(tr("Les repères ne se voient pas dans la vidéo exportée.")).fixedSize(horizontal: false, vertical: true)
    }
    /// Tous les passages de la piste, un fichier chacun.
    @ViewBuilder private func passages(_ track: UUID) -> some View {
        let all = videos.state.passages(on: track)
        if all.count > 1 {
            Menu(tr("Exporter les \(all.count) passages")) {
                ForEach(VideoFormat.allCases, id: \.self) { f in Button(f.label) { playback.pause(); videos.exportPassages(record.id, f, on: track) }.disabled(!all.allSatisfy { f.fits($0.to - $0.from) }) }
            }
            .menuStyle(.button).buttonStyle(BoxButton()).fixedSize().disabled(videos.progress != nil).help(tr("Un fichier par passage, dans le dossier de votre choix"))
        }
    }
    @ViewBuilder private func markers(_ id: UUID) -> some View {
        title(videos.state.markerTracks.first { $0.id == id }?.name ?? tr("Repères"))
        list(id, nil)
        Button(tr("Poser un repère ici")) { playback.pause(); videos.addMarker(at: playback.head.time, on: id) }.buttonStyle(BoxButton(filled: true)).help(tr("À la tête de lecture (M)"))
        passages(id)
        if !videos.state.spots(on: id).isEmpty {
            Button(tr("Copier la liste")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(videos.state.list(of: id, color: shownInk(id)), forType: .string) }.buttonStyle(BoxButton()).help(tr("Le moment et l’étiquette de chaque repère, un par ligne"))
        }
        HStack(spacing: 6) {
            Button(tr("Importer…")) { videos.importLabels() }.buttonStyle(BoxButton()).help(tr("Des étiquettes écrites dans un fichier texte, comme ceux d’Audacity"))
            Button(tr("Exporter…")) { videos.exportLabels(id) }.buttonStyle(BoxButton()).disabled(videos.state.spots(on: id).isEmpty).help(tr("Les étiquettes de cette piste, dans un fichier texte qu’Audacity sait lire"))
        }
        label(tr("Double-cliquez sur la piste pour en poser un à cet endroit. Glissez une étiquette pour la déplacer, ou un chevron « < > » pour l’étendre sur une région.")).fixedSize(horizontal: false, vertical: true)
        Button(tr("Supprimer la piste")) { videos.removePicked() }.buttonStyle(BoxButton())
    }
    /// Couleur gardée dans la liste ; aucune si la piste ne l'a plus.
    private func shownInk(_ track: UUID) -> RGBA? { inkOnly.flatMap { videos.state.colors(on: track).contains($0) ? $0 : nil } }
    @ViewBuilder private func list(_ track: UUID, _ now: UUID?) -> some View {
        let colors = videos.state.colors(on: track), only = shownInk(track), spots = videos.state.spots(on: track).filter { only == nil || $0.marker.color == only }
        if colors.count > 1 {
            HStack(spacing: 3) {
                ForEach(colors, id: \.self) { c in
                    let name = (Theme.markerInks + Theme.inks).first { $0.0 == c }?.1 ?? tr("Couleur")
                    Button { inkOnly = only == c ? nil : c } label: {
                        Circle().fill(Color(nsColor: c.nsColor)).overlay(Circle().strokeBorder(Theme.line)).frame(width: 12, height: 12).padding(3)
                            .overlay(Circle().strokeBorder(only == c ? Theme.navy : .clear, lineWidth: 2)).opacity(only == nil || only == c ? 1 : 0.35).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help(only == c ? tr("Montrer tous les repères") : tr("Seulement cette couleur : \(name)")).accessibilityLabel(name).accessibilityAddTraits(only == c ? .isSelected : [])
                }
                if only != nil { Button(tr("Tous")) { inkOnly = nil }.buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.red).padding(.leading, 4) }
            }
        }
        if spots.isEmpty { label(tr("Aucun repère sur cette piste.")) } else {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(spots.enumerated()), id: \.offset) { _, s in
                    Button { playback.pause(); playback.seek(s.at); videos.choose(s.marker, s.at, s.to) } label: {
                        HStack(spacing: 6) {
                            Circle().fill(Color(nsColor: s.marker.color.nsColor)).overlay(Circle().strokeBorder(Theme.line)).frame(width: 10, height: 10)
                            Text(s.marker.label).font(.system(size: 13, weight: s.marker.id == now ? .bold : .regular)).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(clock(s.at, tenths: true)).font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.slate)
                        }
                        .padding(.vertical, 3).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help(tr("Aller à ce repère"))
                }
            }
        }
    }
    private func swatches(_ now: RGBA, _ inks: [(RGBA, String)] = Theme.inks, _ size: CGFloat = 20, _ set: @escaping (RGBA) -> Void) -> some View {
        HStack(spacing: size < 20 ? 3 : 5) {
            ForEach(inks, id: \.1) { c, name in
                Button { set(c) } label: {
                    Circle().fill(Color(nsColor: c.nsColor)).frame(width: size, height: size).overlay(Circle().strokeBorder(Theme.line)).padding(2)
                        .overlay(Circle().strokeBorder(now == c ? Theme.navy : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain).help(name).accessibilityLabel(name).accessibilityAddTraits(now == c ? .isSelected : [])
            }
        }
    }

    private func volume(_ v: Double, _ set: @escaping (Double) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            label(tr("Son : \(Int((v * 100).rounded())) %"))
            Slider(value: Binding(get: { v }, set: set), in: 0...1) { if !$0 { videos.commit(tr("Changer le son")) } }.accessibilityLabel(tr("Volume"))
        }
    }

    @ViewBuilder private func piece(_ p: Piece) -> some View {
        let t = videos.state.track(p.track), m = record.media(p.media)
        title(t?.isVideo == true ? tr("Vidéo par-dessus") : tr("Son"))
        label(tr("Durée : \(clock(p.length, tenths: true)), sur « \(t?.name ?? "") »"))
        if t?.isVideo == true, let m {
            let whole = CGRect(x: 0, y: 0, width: 1, height: 1), size = CGSize(width: m.width, height: m.height), all = CGSize(width: record.width, height: record.height)
            VStack(alignment: .leading, spacing: 6) {
                label(tr("Place sur l’image"))
                HStack(spacing: 6) {
                    ForEach([(Corner.topLeft, "arrow.up.left", tr("En haut à gauche")), (.topRight, "arrow.up.right", tr("En haut à droite")), (.bottomLeft, "arrow.down.left", tr("En bas à gauche")), (.bottomRight, "arrow.down.right", tr("En bas à droite"))], id: \.2) { c, symbol, name in
                        Button { place(p, c.box(for: size, in: all)) } label: { Image(systemName: symbol).frame(width: 14) }.buttonStyle(BoxButton()).help(name).accessibilityLabel(name)
                    }
                }
                Button(tr("Toute l’image")) { place(p, whole) }.buttonStyle(BoxButton())
                label(tr("Ou glissez-la sur l’image, et tirez un coin."))
            }
        }
        volume(p.volume) { var q = p; q.volume = $0; videos.update(q) }
        if let t { duck(t) }
        if t?.isVideo == true { motions(p.enter, p.leave) { var q = p; q.enter = $0; q.leave = $1; videos.update(q); videos.commit(tr("Animation")) } }
        fades(p.fadeIn, p.fadeOut) { var q = p; q.fadeIn = $0; q.fadeOut = $1; videos.update(q); videos.commit(tr("Fondu")) }
    }

    private func fades(_ a: Double?, _ b: Double?, _ set: @escaping (Double?, Double?) -> Void) -> some View {
        func pick(_ name: String, _ v: Double?, _ to: @escaping (Double?) -> Void) -> some View {
            HStack {
                Text(name).font(.system(size: 13))
                Spacer()
                Picker(name, selection: Binding(get: { v ?? 0 }, set: { to($0 == 0 ? nil : $0) })) { Text(tr("Aucun")).tag(0.0); Text("0,5 s").tag(0.5); Text("1 s").tag(1.0); Text("2 s").tag(2.0); Text("3 s").tag(3.0) }.labelsHidden().fixedSize()
            }
        }
        return VStack(alignment: .leading, spacing: 6) {
            label(tr("Fondu de l’image et du son"))
            pick(tr("Au début"), a) { set($0, b) }
            pick(tr("À la fin"), b) { set(a, $0) }
        }
    }

    @ViewBuilder private func zoom(_ z: Zoom) -> some View {
        title(tr("Zoom"))
        VStack(alignment: .leading, spacing: 6) {
            label(tr("Agrandissement : \(Double(1 / z.area.width).formatted(.number.precision(.fractionLength(1)).locale(Language.locale)))×"))
            Slider(value: Binding(get: { Double(1 / z.area.width) }, set: { v in var n = z; let s = CGFloat(1 / v); n.area = Zoom.tidy(CGRect(x: z.area.midX - s / 2, y: z.area.midY - s / 2, width: s, height: s)); videos.update(n) }), in: 1.1...Double(1 / Zoom.least)) { if !$0 { videos.commit(tr("Régler le zoom")) } }.accessibilityLabel(tr("Agrandissement"))
        }
        label(tr("Glissez le cadre sur l’image, ou tirez un coin. La lecture montre le résultat.")).fixedSize(horizontal: false, vertical: true)
        label(tr("Tirez sa barre dans la frise pour changer le moment et la durée.")).fixedSize(horizontal: false, vertical: true)
        Button(tr("Supprimer le zoom")) { videos.removePicked() }.buttonStyle(BoxButton())
    }
    private func place(_ p: Piece, _ box: CGRect) { var q = p; q.box = box; videos.update(q); videos.commit(tr("Placer la vidéo")) }

    /// Pour une musique de fond.
    @ViewBuilder private func duck(_ t: Track) -> some View {
        if !t.isVideo {
            Toggle(tr("Baisser quand on parle"), isOn: Binding(get: { t.isBackground }, set: { on in var n = t; n.ducks = on ? true : nil; videos.update(n); videos.commit(tr("Baisser quand on parle")) }))
                .toggleStyle(.switch).controlSize(.small).font(.system(size: 13)).help(tr("Pour une musique : toute la piste s’adoucit pendant les paroles, puis remonte"))
            if t.isBackground {
                label(tr("Volume pendant les paroles"))
                Picker(tr("Volume pendant les paroles"), selection: Binding(get: { t.duckLevel ?? Ducking.usual }, set: { var n = t; n.duckLevel = $0 == Ducking.usual ? nil : $0; videos.update(n); videos.commit(tr("Volume pendant les paroles")) })) {
                    Text("50 %").tag(0.5); Text("25 %").tag(Ducking.usual); Text("10 %").tag(0.1)
                }
                .pickerStyle(.segmented).labelsHidden()
            }
        }
    }

    @ViewBuilder private func track(_ id: UUID) -> some View {
        if let t = videos.state.track(id) {
            title(t.name)
            if !t.isVideo {
                VStack(alignment: .leading, spacing: 6) {
                    label(tr("Enregistrer dessus"))
                    Picker(tr("Enregistrer dessus"), selection: Binding(get: { t.source }, set: { var n = t; n.source = $0; let on = videos.armed.contains(id); if on { videos.arm(id) }; videos.update(n); if on { videos.arm(id) }; videos.commit(tr("Changer la source")) })) {
                        Text(tr("Micro")).tag(Track.Source.mic); Text(tr("Son du Mac")).tag(Track.Source.system)
                    }
                    .pickerStyle(.segmented).labelsHidden()
                }
            }
            volume(t.volume) { var n = t; n.volume = $0; videos.update(n) }
            duck(t)
            Button(videos.armed.contains(id) ? tr("Ne plus enregistrer ici") : tr("Enregistrer sur cette piste")) { videos.arm(id) }.buttonStyle(BoxButton())
            label(tr("L’enregistrement commence à la tête de lecture et remplace ce qui se trouve dessous.")).fixedSize(horizontal: false, vertical: true)
            Button(tr("Supprimer la piste")) { videos.removeTrack(id) }.buttonStyle(BoxButton())
        } else {
            title(tr("Son de la vidéo"))
            volume(videos.state.volume) { videos.state.volume = $0 }
        }
    }

    @ViewBuilder private func note(_ n: Note) -> some View {
        let a = n.annotation
        title(VideoTool(a).label)
        if a.kind.isWritten || a.kind == .number {
            TextField(tr("Texte"), text: Binding(get: { a.text }, set: { var m = n; m.annotation.text = $0; videos.update(m) }), axis: .vertical)
                .textFieldStyle(.roundedBorder).lineLimit(1...5).focused($writing).onSubmit { videos.commit(tr("Modifier le texte")) }
                .onChange(of: writing) { _, on in if !on { videos.commit(tr("Modifier le texte")) } }
                .onAppear { if a.text == tr("Votre texte") { writing = true } }
        }
        if a.kind == .pixelate {
            Picker(tr("Façon de cacher"), selection: Binding(get: { a.blur }, set: { b in videos.restyle(n) { $0.blur = b }; videos.commit(tr("Changer le floutage")) })) {
                Text(tr("Pavés")).tag(BlurMode.mosaic); Text(tr("Flou")).tag(BlurMode.soft); Text(tr("Cache")).tag(BlurMode.solid)
            }
            .pickerStyle(.segmented).labelsHidden()
            Toggle(tr("Forme ovale"), isOn: Binding(get: { a.oval }, set: { o in videos.restyle(n) { $0.oval = o }; videos.commit(tr("Changer le floutage")) })).toggleStyle(.switch).controlSize(.small).font(.system(size: 13))
            if a.blur != .solid { slider(tr("Force"), a.strength, 0...1, n) { $0.strength = $1 } }
        }
        if a.kind != .pixelate || a.blur == .solid {
            swatches(a.color) { c in videos.restyle(n) { $0.color = c }; videos.commit(tr("Changer la couleur")) }
        }
        if a.kind == .arrow || a.kind.isShape { slider(tr("Épaisseur"), a.lineWidth, 1...16, n) { $0.lineWidth = $1.rounded() } }
        if a.kind.isShape { Toggle(tr("Forme pleine"), isOn: Binding(get: { a.filled }, set: { f in videos.restyle(n) { $0.filled = f }; videos.commit(tr("Remplir")) })).toggleStyle(.switch).controlSize(.small).font(.system(size: 13)) }
        if a.kind.isWritten || a.kind == .number { slider(tr("Taille"), a.fontSize, 10...96, n) { $0.fontSize = $1.rounded() } }
        if a.kind != .pixelate { motions(n.enter, n.leave) { var m = n; m.enter = $0; m.leave = $1; videos.update(m); videos.commit(tr("Animation")) } }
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
        label(tr("Visible \(clock(n.end - n.start, tenths: true)). Tirez sa barre dans la frise, ou :"))
        HStack(spacing: 6) {
            Button(tr("Commence ici")) { set(n) { $0.start = min($1, n.end - VideoEdit.least) } }.buttonStyle(BoxButton())
            Button(tr("Finit ici")) { set(n) { $0.end = max($1, n.start + VideoEdit.least) } }.buttonStyle(BoxButton())
        }
        Button(tr("Pendant toute la vidéo")) { var m = n; m.start = 0; m.end = record.media(n.media)?.duration ?? n.end; videos.update(m); videos.commit(tr("Changer le moment")) }.buttonStyle(BoxButton())
    }
    /// Sans effet si la tête de lecture est sur un autre fichier.
    private func set(_ n: Note, _ change: (inout Note, Double) -> Void) {
        guard playback.head.time < videos.state.filmLength + 0.001, let (i, t) = videos.state.locate(playback.head.time), videos.state.clips[i].media == n.media else { return }
        var m = n
        change(&m, t)
        videos.update(m)
        videos.commit(tr("Changer le moment"))
    }
}
