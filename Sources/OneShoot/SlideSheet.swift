import OneShootCore
import SwiftUI
import UniformTypeIdentifiers

extension Slide.Layout {
    var name: String { switch self { case .title: tr("Titre"); case .chapter: tr("Chapitre"); case .points: tr("Liste"); case .columns: tr("Deux colonnes"); case .quote: tr("Citation"); case .end: tr("Fin de vidéo") } }
    var symbol: String { switch self { case .title: "textformat.size.larger"; case .chapter: "bookmark"; case .points: "list.bullet"; case .columns: "rectangle.split.2x1"; case .quote: "quote.opening"; case .end: "hand.wave" } }
    /// Ce qu'on écrit dans le second champ.
    var hint: String {
        switch self {
        case .title, .end: tr("Sous le titre"); case .chapter: tr("Au-dessus du titre"); case .points: tr("Un point par ligne")
        case .columns: tr("Une ligne vide sépare les deux colonnes"); case .quote: tr("Auteur")
        }
    }
}
extension Starter {
    var name: String { switch self { case .tutorial: tr("Tutoriel"); case .demo: tr("Démonstration de produit"); case .training: tr("Formation"); case .answer: tr("Réponse à une question") } }
    var symbol: String { switch self { case .tutorial: "list.number"; case .demo: "sparkles"; case .training: "graduationcap"; case .answer: "questionmark.bubble" } }
}

/// Les modèles de démarrage, dans la liste des vidéos.
struct StarterMenu: View {
    @ObservedObject var videos: VideoModel
    var body: some View {
        Menu { ForEach(Starter.allCases, id: \.self) { s in Button(s.name, systemImage: s.symbol) { Task { await videos.begin(s, title: s.name) } } } } label: { Label(tr("Partir d’un modèle"), systemImage: "rectangle.stack") }
            .menuStyle(.button).buttonStyle(BoxButton()).fixedSize().disabled(videos.importing).help(tr("Des diapositives déjà en ordre, avec un repère partout où il reste à filmer"))
    }
}

/// Écrire une diapositive en la voyant.
struct SlideSheet: View {
    @ObservedObject var videos: VideoModel
    let size: CGSize
    @ViewState var draft: VideoModel.Draft
    let close: () -> Void
    private static let lengths = [3.0, 5, 8, 12]

    private func label(_ s: String) -> some View { Text(s).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.slate) }
    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 12) {
                picture.frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 6) { ForEach(Slide.Layout.allCases, id: \.self) { choice($0) } }
            }
            .frame(width: 540)
            VStack(alignment: .leading, spacing: 14) {
                Text(draft.clip == nil ? tr("Nouvelle diapositive") : tr("Modifier la diapositive")).font(.system(size: 18, weight: .bold))
                VStack(alignment: .leading, spacing: 5) {
                    label(draft.slide.layout == .quote ? tr("Citation") : tr("Titre"))
                    TextField(tr("Titre"), text: $draft.slide.title, axis: .vertical).textFieldStyle(.roundedBorder).lineLimit(1...3).font(.system(size: 14))
                }
                VStack(alignment: .leading, spacing: 5) {
                    label(draft.slide.layout.hint)
                    TextEditor(text: $draft.slide.text).font(.system(size: 14)).scrollContentBackground(.hidden).padding(4)
                        .frame(height: draft.slide.layout == .points || draft.slide.layout == .columns ? 120 : 52)
                        .background(Color.white).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line)).accessibilityLabel(draft.slide.layout.hint)
                }
                VStack(alignment: .leading, spacing: 5) {
                    label(tr("Fond"))
                    HStack(spacing: 6) { ForEach(Backdrop.Tint.allCases, id: \.self) { swatch($0) } }
                }
                VStack(alignment: .leading, spacing: 5) {
                    label(tr("Logo"))
                    HStack(spacing: 8) {
                        Button(draft.slide.logo == nil ? tr("Choisir…") : tr("Changer…")) { chooseLogo() }.buttonStyle(BoxButton())
                        if draft.slide.logo != nil { Button(tr("Retirer")) { draft.slide.logo = nil }.buttonStyle(BoxButton()) }
                    }
                }
                VStack(alignment: .leading, spacing: 5) {
                    label(tr("Durée"))
                    Picker(tr("Durée"), selection: $draft.length) { ForEach(Self.lengths + (Self.lengths.contains(draft.length) ? [] : [draft.length]), id: \.self) { Text("\($0.formatted(.number.precision(.fractionLength(0...1)).locale(Language.locale))) s").tag($0) } }.pickerStyle(.segmented).labelsHidden()
                }
                if draft.clip == nil {
                    VStack(alignment: .leading, spacing: 5) {
                        label(tr("Place"))
                        Picker(tr("Place"), selection: $draft.place) { Text(tr("Au début")).tag(VideoModel.Place.start); Text(tr("Ici")).tag(VideoModel.Place.here); Text(tr("À la fin")).tag(VideoModel.Place.end) }.pickerStyle(.segmented).labelsHidden()
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    Spacer()
                    Button(tr("Annuler"), action: close).buttonStyle(BoxButton()).keyboardShortcut(.cancelAction)
                    Button(draft.clip == nil ? tr("Ajouter") : tr("Enregistrer la diapositive")) { let d = draft; close(); Task { await videos.keep(d) } }.buttonStyle(BoxButton(filled: true)).keyboardShortcut(.return, modifiers: .command).disabled(videos.importing)
                }
            }
            .frame(width: 300)
        }
        .padding(20).frame(width: 900, height: 590).foregroundStyle(Theme.navy).background(Color.white)
    }

    /// Vue de la diapositive, aux proportions de la vidéo.
    @ViewBuilder private var picture: some View {
        let k = min(1080 / size.width, 900 / size.height)
        if let i = draft.slide.image(width: max(2, Int(size.width * k)), height: max(2, Int(size.height * k))) {
            Image(decorative: i, scale: 2).resizable().aspectRatio(size, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 6)).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line))
        }
    }
    private func choice(_ l: Slide.Layout) -> some View {
        let on = draft.slide.layout == l
        return Button {
            // Un texte d'exemple laissé tel quel suit la forme choisie ; ce qui est écrit reste.
            let old = draft.slide.layout.sample
            if draft.slide.title == old.0 { draft.slide.title = l.sample.0 }
            if draft.slide.text == old.1 { draft.slide.text = l.sample.1 }
            draft.slide.layout = l
        } label: {
            VStack(spacing: 4) { Image(systemName: l.symbol).font(.system(size: 15)).frame(height: 18); Text(l.name).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8) }
                .foregroundStyle(on ? .white : Theme.navy).frame(maxWidth: .infinity).padding(.vertical, 8).padding(.horizontal, 2)
                .background(RoundedRectangle(cornerRadius: 6).fill(on ? Theme.navy : .white)).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func swatch(_ t: Backdrop.Tint) -> some View {
        let on = draft.slide.tint == t, c = Backdrop(tint: t).colors
        return Button { draft.slide.tint = t } label: {
            RoundedRectangle(cornerRadius: 6).fill(LinearGradient(colors: [Color(nsColor: c.0.nsColor), Color(nsColor: c.1.nsColor)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 36, height: 26).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? Theme.red : Theme.line, lineWidth: on ? 2.5 : 1)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(t.label).accessibilityLabel(t.label).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func chooseLogo() {
        guard let u = videos.chooseImage(), let d = try? Data(contentsOf: u) else { return }
        guard let i = Renderer.open(d), let small = Slide.logo(i.image) else { videos.fail(tr("« \(u.lastPathComponent) » n’est pas une image lisible.")); return }
        draft.slide.logo = small
    }
}
