import AppKit
import OneShootCore
import SwiftUI

/// Petite fenêtre qui apparaît après une capture, en bas à droite, sans interrompre le travail en cours.
@MainActor
final class Vignette {
    static let size = CGSize(width: 272, height: 226)
    private(set) var panel: NSPanel?
    private var closing: Task<Void, Never>?
    /// Temps d'affichage, sauf si la souris est dessus.
    var delay = Duration.seconds(8)

    func show(_ rec: CaptureRecord, model: AppModel, on screen: NSScreen, edit: @escaping () -> Void) {
        close()
        let area = screen.visibleFrame
        let p = Countdown.panel(CGRect(origin: CGPoint(x: area.maxX - Self.size.width - 16, y: area.minY + 16), size: Self.size))
        p.level = .floating
        p.hasShadow = true
        p.contentView = FirstClickView(rootView: VignetteView(model: model, rec: rec, close: { [weak self] in self?.close() }, edit: edit) { [weak self] inside in
            if inside { self?.closing?.cancel() } else { self?.closeLater() }
        })
        panel = p
        closeLater()
    }

    func reveal() { panel?.orderFrontRegardless() }

    func close() {
        closing?.cancel()
        panel?.orderOut(nil)
        panel = nil
    }

    private func closeLater() {
        closing?.cancel()
        let delay = delay
        closing = Task { [weak self] in
            try? await Task.sleep(for: delay)
            if !Task.isCancelled { self?.close() }
        }
    }
}

final class FirstClickView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct VignetteView: View {
    @ObservedObject var model: AppModel
    let rec: CaptureRecord
    let close: () -> Void, edit: () -> Void
    let hover: (Bool) -> Void

    var body: some View {
        VStack(spacing: 8) {
            Button(action: { close(); edit() }) {
                Thumb(store: model.store, rec: rec).frame(width: 256, height: 162).background(Theme.canvas)
                    .clipShape(RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).onDrag { model.dragItem(rec) }
            .help(tr("Cliquer pour annoter, ou glisser vers une autre app")).accessibilityLabel(tr("Annoter la capture \(rec.title)"))
            HStack(spacing: 6) {
                action(tr("Copier"), "doc.on.doc") { model.copy(rec.id) }
                action(tr("Annoter"), "pencil") { edit() }
                action(tr("Épingler"), "pin") { model.pin(rec.id) }
                action(tr("Mettre à la corbeille"), "trash") { model.delete(rec.id) }
                action(tr("Fermer"), "xmark") {}
            }
        }
        .padding(8).frame(width: Vignette.size.width, height: Vignette.size.height)
        .foregroundStyle(Theme.navy)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.line))
        .environment(\.colorScheme, .light)
        .onHover(perform: hover)
    }

    /// Chaque bouton agit puis referme la vignette.
    private func action(_ name: String, _ icon: String, _ run: @escaping () -> Void) -> some View {
        Button { close(); run() } label: {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold)).frame(width: 46, height: 36)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(name).accessibilityLabel(name)
    }
}
