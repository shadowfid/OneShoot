import AVKit
import OneShootCore
import SwiftUI

/// Réglages de l'enregistrement, puis départ.
struct RecordMenu: View {
    @ObservedObject var videos: VideoModel
    @ObservedObject var keys: Shortcuts
    let start: (CaptureMode) -> Void

    private var take: VideoModel.Take? { videos.take }
    private var onlySound: Bool { take != nil && take?.image == nil }

    private func option(_ name: String, _ on: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            Text(name).font(.system(size: 13))
            Spacer(minLength: 0)
            Toggle(name, isOn: on).toggleStyle(.switch).controlSize(.small).labelsHidden()
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(onlySound ? tr("Enregistrer un son") : tr("Enregistrer une vidéo")).font(.system(size: 15, weight: .bold))
            if videos.record != nil {
                HStack { Text(tr("Sur")).font(.system(size: 13)); Spacer(); TargetMenu(videos: videos).frame(maxWidth: 210) }
                if onlySound { Text(tr("Le montage défile pendant que vous parlez. Un casque évite que le micro l’entende.")).font(.system(size: 12)).foregroundStyle(Theme.slate).fixedSize(horizontal: false, vertical: true) }
            }
            if !onlySound {
            // Une piste choisie pour un son décide déjà de l'enregistrer.
            option(tr("Son du Mac"), take?.system != nil ? .constant(true) : $videos.options.system).disabled(take?.system != nil)
            option(tr("Micro"), take?.mic != nil ? .constant(true) : $videos.options.mic).disabled(take?.mic != nil).help(tr("macOS demande votre accord la première fois"))
            option(tr("Pointeur de la souris"), $videos.options.pointer)
            if RecordOptions.canShowClicks { option(tr("Montrer les clics"), $videos.options.clicks).disabled(!videos.options.pointer) }
            }
            option(tr("Décompte de 3 secondes"), $videos.options.countdown)
            if !onlySound { HStack {
                Text(tr("Images par seconde")).font(.system(size: 13))
                Spacer()
                Picker(tr("Images par seconde"), selection: $videos.options.fps) { Text("30").tag(30); Text("60").tag(60) }.pickerStyle(.segmented).labelsHidden().fixedSize()
            } }
            Divider()
            if onlySound { Button { start(.interactive) } label: { Label(tr("Enregistrer"), systemImage: "mic") }.buttonStyle(BoxButton(filled: true)).keyboardShortcut(.defaultAction) } else { HStack(spacing: 8) {
                Button { start(.interactive) } label: { Label(tr("Zone ou fenêtre"), systemImage: "record.circle") }.buttonStyle(BoxButton(filled: true)).keyboardShortcut(.defaultAction)
                Button { start(.fullScreen) } label: { Label(tr("Écran"), systemImage: "display") }.buttonStyle(BoxButton())
            } }
            Text(keys.label(.record).map { tr("\($0) démarre et arrête, depuis n’importe quelle app.") } ?? tr("Pour arrêter : « Terminer », ou l’icône dans la barre de menus."))
                .font(.system(size: 12)).foregroundStyle(Theme.slate).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16).frame(width: 300, alignment: .leading).foregroundStyle(Theme.navy).tint(Theme.deepRed)
    }
}

struct VideosView: View {
    @ObservedObject var videos: VideoModel
    @ObservedObject var keys: Shortcuts
    let record: (CaptureMode) -> Void

    var body: some View {
        if let r = videos.record { StudioView(videos: videos, record: r).id(r.id) } else if videos.records.isEmpty {
            VStack(spacing: 12) {
                Text(tr("Aucune vidéo pour l’instant")).font(.system(size: 20, weight: .bold))
                Text(tr("Filmez une zone, une fenêtre ou tout l’écran. Vos vidéos restent sur ce Mac.")).foregroundStyle(Theme.slate)
                HStack(spacing: 8) {
                    Button { record(.interactive) } label: { Label(tr("Enregistrer une vidéo"), systemImage: "record.circle") }.buttonStyle(BoxButton(filled: true))
                    StarterMenu(videos: videos)
                    importButton
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Text(videos.records.count == 1 ? tr("1 vidéo") : tr("\(videos.records.count) vidéos")).font(.system(size: 15, weight: .bold))
                        Spacer()
                        if videos.importing { ProgressView().controlSize(.small) }
                        StarterMenu(videos: videos)
                        importButton
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 18)], alignment: .leading, spacing: 20) {
                        ForEach(videos.records) { VideoCell(videos: videos, record: $0) }
                    }
                }
                .padding(18)
            }
        }
    }
    private var importButton: some View {
        Button { if let u = videos.chooseFile() { Task { await videos.bring(u) } } } label: { Label(tr("Importer…"), systemImage: "square.and.arrow.down") }
            .buttonStyle(BoxButton()).disabled(videos.importing).help(tr("Une vidéo MP4 ou MOV de votre Mac"))
    }
}

private struct VideoCell: View {
    @ObservedObject var videos: VideoModel
    let record: VideoRecord
    @ViewState private var renaming = false
    @ViewState private var name = ""

    var body: some View {
        Button { videos.open(record.id) } label: {
            VStack(alignment: .leading, spacing: 5) {
                ZStack {
                    Theme.canvas
                    if let i = videos.thumbs[record.id] { Image(nsImage: i).resizable().scaledToFit() }
                    Image(systemName: "play.circle.fill").font(.system(size: 34)).foregroundStyle(.white, Theme.navy.opacity(0.8))
                }
                .frame(height: 158).clipShape(RoundedRectangle(cornerRadius: 6)).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line))
                .overlay(alignment: .bottomTrailing) {
                    Text(clock(record.edit.length)).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2).background(RoundedRectangle(cornerRadius: 4).fill(Theme.navy)).padding(6)
                }
                Text(record.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(record.createdAt.formatted(.dateTime.day().month(.wide).year().hour().minute().locale(Language.locale))).font(.system(size: 12)).foregroundStyle(Theme.slate)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(record.title).accessibilityLabel("\(record.title), \(clock(record.edit.length))")
        .onAppear { if videos.thumbs[record.id] == nil { videos.draw(record.id) } }
        .contextMenu {
            Button(tr("Ouvrir")) { videos.open(record.id) }
            Button(tr("Renommer…")) { name = record.title; renaming = true }
            ExportItems(videos: videos, record: record)
            Divider()
            Button(tr("Mettre à la corbeille"), role: .destructive) { videos.delete(record.id) }
        }
        .alert(tr("Renommer la vidéo"), isPresented: $renaming) {
            TextField(tr("Titre"), text: $name)
            Button(tr("Renommer")) { videos.rename(record.id, to: name) }
            Button(tr("Annuler"), role: .cancel) {}
        }
    }
}

struct ExportItems: View {
    @ObservedObject var videos: VideoModel
    let record: VideoRecord
    var body: some View {
        Menu(tr("Exporter")) {
            ForEach(VideoFormat.allCases, id: \.self) { f in
                Button(f.fits(record.edit.length) ? f.label : tr("GIF animé : une minute au plus")) { videos.export(record.id, f) }.disabled(videos.progress != nil || !f.fits(record.edit.length))
            }
            let all = record.edit.passages()
            if !all.isEmpty {
                Divider()
                Menu(tr("Chaque passage à part (\(all.count))")) {
                    ForEach(VideoFormat.allCases, id: \.self) { f in Button(f.label) { videos.exportPassages(record.id, f) }.disabled(videos.progress != nil || !all.allSatisfy { f.fits($0.to - $0.from) }) }
                }
            }
        }
    }
}
