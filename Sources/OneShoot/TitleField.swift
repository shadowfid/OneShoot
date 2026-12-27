import OneShootCore
import SwiftUI

/// Titre d'une capture posée. Il est gardé avec Entrée, ou en quittant le champ.
struct TitleField: View {
    let model: AppModel
    let id: UUID
    let title: String
    @ViewState private var draft: String
    @FocusState private var writing: Bool

    init(model: AppModel, id: UUID, title: String) {
        self.model = model; self.id = id; self.title = title
        _draft = ViewState(initialValue: title)
    }

    var body: some View {
        TextField(tr("Sans titre"), text: $draft).textFieldStyle(.roundedBorder).focused($writing)
            .onSubmit { model.setTitle(draft, of: id) }
            .onChange(of: writing) { _, on in if !on { model.setTitle(draft, of: id) } }
            .onChange(of: title) { _, now in draft = now } // annulation, ou retrait de tous les titres
            .onDisappear { if writing { model.setTitle(draft, of: id) } }
    }
}
