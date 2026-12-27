import OneShootCore
import SwiftUI

/// Préparation du guide : le titre, l'ordre des étapes et leur texte.
struct GuideSheet: View {
    @ObservedObject var model: AppModel
    @ViewState var steps: [UUID]
    @ViewState private var title = ""
    @ViewState private var notes: [UUID: String]
    let close: () -> Void

    init(model: AppModel, steps: [UUID], close: @escaping () -> Void) {
        self.model = model
        self.close = close
        _steps = ViewState(initialValue: steps)
        _notes = ViewState(initialValue: Dictionary(uniqueKeysWithValues: model.captures.map { ($0.id, $0.note ?? "") }))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("Guide pas à pas")).font(.system(size: 18, weight: .bold))
            TextField(tr("Titre du guide"), text: $title).textFieldStyle(.roundedBorder).font(.system(size: 14))
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(steps.enumerated()), id: \.element) { i, id in
                        if let rec = model.captures.first(where: { $0.id == id }) { row(i, rec) }
                    }
                }
                .padding(.trailing, 12)
            }
            HStack(spacing: 8) {
                Text(tr("Le texte de chaque étape est gardé avec la capture.")).font(.system(size: 12)).foregroundStyle(Theme.slate)
                Spacer()
                Button(tr("Annuler")) { finish() }.buttonStyle(BoxButton()).keyboardShortcut(.cancelAction)
                Button(tr("Créer le PDF")) {
                    model.exportGuide(title: title, steps: steps.map { ($0, notes[$0] ?? "") })
                    finish()
                }
                .buttonStyle(BoxButton(filled: true)).disabled(steps.isEmpty)
            }
        }
        .padding(20).frame(width: 640, height: 560)
        .foregroundStyle(Theme.navy).background(Color.white)
    }

    private func finish() {
        for id in steps { model.setNote(id, notes[id] ?? "") }
        close()
    }

    private func row(_ i: Int, _ rec: CaptureRecord) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(i + 1)").font(.system(size: 13, weight: .bold)).foregroundStyle(.white).frame(width: 24, height: 24).background(Circle().fill(Theme.deepRed))
            Thumb(store: model.store, rec: rec).frame(width: 150, height: 94).background(Theme.canvas).clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.line))
            TextField(tr("Que faut-il faire à cette étape ?"), text: Binding(get: { notes[rec.id] ?? "" }, set: { notes[rec.id] = $0 }), axis: .vertical)
                .textFieldStyle(.roundedBorder).lineLimit(3...8).accessibilityLabel(tr("Texte de l’étape \(i + 1)"))
            VStack(spacing: 4) {
                small("chevron.up", tr("Monter l’étape \(i + 1)"), i > 0) { steps.swapAt(i, i - 1) }
                small("chevron.down", tr("Descendre l’étape \(i + 1)"), i < steps.count - 1) { steps.swapAt(i, i + 1) }
                small("xmark", tr("Retirer l’étape \(i + 1)"), steps.count > 1) { model.setNote(rec.id, notes[rec.id] ?? ""); steps.remove(at: i) }
            }
        }
    }

    private func small(_ icon: String, _ name: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold)).frame(width: 28, height: 28)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!on).opacity(on ? 1 : 0.35).help(name).accessibilityLabel(name)
    }
}
