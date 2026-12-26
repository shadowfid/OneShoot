import OneShootCore
import SwiftUI

struct RootView: View {
    @ObservedObject var model: AppModel
    let capture: (CaptureMode) -> Void

    var body: some View {
        VStack(spacing: 0) {
            Header(model: model, capture: capture)
            Divider()
            if model.tab == .library || model.current == nil {
                LibraryView(model: model, capture: capture)
            } else {
                EditorView(model: model)
            }
        }
        .background(Color.white)
        .foregroundStyle(Theme.navy)
        .tint(Theme.deepRed)
        .frame(minWidth: 940, minHeight: 600)
        .alert("Un problème est survenu", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK") {}
        } message: { Text(model.error ?? "") }
        .alert("Autorisation nécessaire", isPresented: $model.needsPermission) {
            Button("Ouvrir les Réglages") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
            }
            Button("Plus tard", role: .cancel) {}
        } message: {
            Text("macOS bloque l’enregistrement de l’écran. Activez OneShoot dans Réglages Système > Confidentialité et sécurité > Enregistrement de l’écran, puis relancez l’app.")
        }
    }
}

// MARK: - En-tête

private struct Header: View {
    @ObservedObject var model: AppModel
    let capture: (CaptureMode) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Group {
                Button { capture(.interactive) } label: { Label("Capturer", systemImage: "viewfinder") }
                    .buttonStyle(BoxButton(filled: true)).help("Zone ou fenêtre (⌃⇧4)")
                Button { capture(.fullScreen) } label: { Label("Plein écran", systemImage: "display") }
                    .buttonStyle(BoxButton()).help("Écran entier (⌃⇧3)")
                Menu {
                    Button("Même zone que la dernière fois  (⌃⇧5)") { capture(.sameRegion) }
                    Section("Avec un délai, pour ouvrir un menu") {
                        ForEach(CaptureMode.delays, id: \.self) { s in Button("Dans \(s) secondes") { capture(.delayed(s)) } }
                    }
                } label: { Label("Autres captures", systemImage: "timer").labelStyle(.iconOnly) }
                    .menuStyle(.button).buttonStyle(BoxButton()).menuIndicator(.hidden).fixedSize()
                    .help("Même zone, ou avec un délai")
                TabButton(title: "Bibliothèque", active: model.tab == .library) { model.endTextEditing(); model.tab = .library }
                    .padding(.leading, 8)
                TabButton(title: "Éditeur", active: model.tab == .editor) {
                    if model.current != nil { model.tab = .editor } else if let c = model.captures.first { model.open(c.id) }
                }
                .disabled(model.captures.isEmpty)
            }
            Spacer(minLength: 0)
            if let logo = Theme.logo {
                Image(nsImage: logo).resizable().scaledToFit().frame(height: 32).accessibilityLabel("Olorun Technologies")
            }
            Spacer(minLength: 0)
            Group {
                Button { model.copy() } label: { Label("Copier", systemImage: "doc.on.doc") }.buttonStyle(BoxButton())
                Button { model.export() } label: { Label("Exporter", systemImage: "square.and.arrow.up") }.buttonStyle(BoxButton())
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 54)
    }
}

private struct TabButton: View {
    let title: String, active: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).fontWeight(active ? .bold : .regular).foregroundStyle(active ? Theme.navy : Theme.slate)
                .padding(.horizontal, 8).frame(height: 32)
                .overlay(alignment: .bottom) { if active { Theme.red.frame(height: 3) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct BoxButton: ButtonStyle {
    var filled = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 13, weight: .semibold)).lineLimit(1).fixedSize()
            .padding(.horizontal, 12).frame(height: 30)
            .foregroundStyle(filled ? .white : Theme.navy)
            .background(RoundedRectangle(cornerRadius: 6).fill(filled ? Theme.deepRed : .white))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(filled ? .clear : Theme.line))
            .opacity(!enabled ? 0.4 : c.isPressed ? 0.7 : 1)
    }
}

// MARK: - Éditeur

private struct EditorView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(Tool.allCases) { t in
                    ToolButton(title: t.label, symbol: t.symbol, active: model.tool == t) { model.pick(t) }
                }
                Spacer()
                ToolButton(title: "Annuler", symbol: "arrow.uturn.backward", active: false) { model.endTextEditing(); model.undo.undo() }
                    .disabled(!model.undo.canUndo)
                ToolButton(title: "Rétablir", symbol: "arrow.uturn.forward", active: false) { model.endTextEditing(); model.undo.redo() }
                    .disabled(!model.undo.canRedo)
            }
            .padding(.horizontal, 14).padding(.vertical, 6)
            Divider()
            HStack(spacing: 0) {
                Canvas(model: model)
                Divider()
                Properties(model: model).frame(width: 224)
            }
            Divider()
            Tray(model: model)
        }
    }
}

private struct ToolButton: View {
    let title: String, symbol: String, active: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 16, weight: .medium)).frame(height: 18)
                Text(title).font(.system(size: 12))
            }
            .frame(width: 74, height: 46)
            .foregroundStyle(active ? .white : Theme.navy)
            .background(RoundedRectangle(cornerRadius: 6).fill(active ? Theme.navy : .clear))
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.35)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

private struct Properties: View {
    @ObservedObject var model: AppModel
    private static let colors: [(RGBA, String)] = [(.red, "Rouge"), (.orange, "Orange"), (.yellow, "Jaune"), (.green, "Vert"),
                                                   (.blue, "Bleu"), (.black, "Noir"), (.white, "Blanc")]
    private static let quick: [Style] = [Style(color: .red, lineWidth: 4), Style(color: .blue, lineWidth: 4),
                                         Style(color: .black, lineWidth: 3), Style(color: .red, lineWidth: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title).font(.system(size: 14, weight: .bold))
            if model.tool == .crop { crop } else if let kind = model.styledKind { controls(kind) } else {
                Text("Cliquez sur une annotation pour la modifier, ou choisissez un outil.").font(.system(size: 13)).foregroundStyle(Theme.slate)
            }
            if model.selected != nil {
                Button { model.deleteSelection() } label: { Label("Supprimer", systemImage: "trash") }.buttonStyle(BoxButton())
            }
            Spacer()
            if let r = model.record {
                let c = model.state.crop ?? model.fullRect
                VStack(alignment: .leading, spacing: 3) {
                    Text(r.title).font(.system(size: 13, weight: .semibold)).lineLimit(3)
                    Text("\(Int((c.width * r.scale).rounded())) × \(Int((c.height * r.scale).rounded())) px").font(.system(size: 12)).foregroundStyle(Theme.slate)
                }
            }
            HStack(spacing: 6) {
                Button("Ajuster") { model.zoom(.fit) }.buttonStyle(BoxButton())
                Button("100 %") { model.zoom(.actual) }.buttonStyle(BoxButton())
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var title: String {
        if let k = model.selected?.kind { return k.tool.label }
        return model.tool.label
    }

    private var crop: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Tracez la zone à garder, ou tirez les poignées. L’original est conservé.").font(.system(size: 13)).foregroundStyle(Theme.slate)
            Button("Appliquer") { model.applyCrop() }.buttonStyle(BoxButton(filled: true))
            Button("Image entière") { model.resetCrop() }.buttonStyle(BoxButton())
            Button("Annuler") { model.pick(.select) }.buttonStyle(BoxButton())
        }
    }

    @ViewBuilder private func controls(_ kind: AnnotationKind) -> some View {
        if kind == .pixelate {
            Text("La zone est remplacée par de gros pavés dans l’image copiée ou exportée. L’original reste dans la bibliothèque.")
                .font(.system(size: 13)).foregroundStyle(Theme.slate)
        } else {
            if kind.isShape {
                section("Forme") {
                    Picker("Forme", selection: Binding(get: { kind }, set: { model.setShape($0) })) {
                        Image(systemName: "rectangle").accessibilityLabel("Rectangle").tag(AnnotationKind.rectangle)
                        Image(systemName: "circle").accessibilityLabel("Ellipse").tag(AnnotationKind.ellipse)
                        Image(systemName: "triangle").accessibilityLabel("Triangle").tag(AnnotationKind.triangle)
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    Text("Maj : carré ou cercle parfait").font(.system(size: 11)).foregroundStyle(Theme.slate)
                }
                section("Remplissage") {
                    Picker("Remplissage", selection: Binding(get: { model.style.filled }, set: { var s = model.style; s.filled = $0; model.setStyle(s) })) {
                        Text("Contour").tag(false)
                        Text("Pleine").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden()
                }
            }
            if kind == .number {
                if let a = model.selected, let n = Int(a.text) {
                    Stepper("Numéro : \(n)", value: Binding(get: { n }, set: { model.setNumber($0) }), in: 1...999).font(.system(size: 13))
                } else {
                    Text("Cliquez pour poser le numéro \(Annotation.nextNumber(in: model.state.annotations)).").font(.system(size: 13)).foregroundStyle(Theme.slate)
                }
            }
            if kind == .arrow || (kind.isShape && !model.style.filled) {
                section("Styles rapides") {
                    HStack(spacing: 8) {
                        ForEach(Array(Self.quick.enumerated()), id: \.offset) { i, q in
                            Button { var s = model.style; s.color = q.color; s.lineWidth = q.lineWidth; model.setStyle(s) } label: {
                                RoundedRectangle(cornerRadius: 3).strokeBorder(Color(nsColor: q.color.nsColor), lineWidth: q.lineWidth)
                                    .frame(width: 42, height: 30).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).accessibilityLabel("Style rapide \(i + 1)")
                        }
                    }
                }
            }
            section("Couleur") {
                HStack(spacing: 7) {
                    ForEach(Self.colors, id: \.1) { c, name in
                        Button { var s = model.style; s.color = c; model.setStyle(s) } label: {
                            Circle().fill(Color(nsColor: c.nsColor)).overlay(Circle().strokeBorder(Theme.line))
                                .frame(width: 20, height: 20)
                                .overlay(Circle().strokeBorder(Theme.navy, lineWidth: 2).padding(-3).opacity(model.style.color == c ? 1 : 0))
                        }
                        .buttonStyle(.plain).help(name).accessibilityLabel(name)
                        .accessibilityAddTraits(model.style.color == c ? .isSelected : [])
                    }
                }
            }
            if kind == .arrow || (kind.isShape && !model.style.filled) {
                section("Épaisseur : \(Int(model.style.lineWidth)) pt") {
                    Slider(value: Binding(get: { model.style.lineWidth }, set: { var s = model.style; s.lineWidth = $0.rounded(); model.setStyle(s, final: false) }),
                           in: 1...16) { if !$0 { model.commit("Modifier le style") } }
                        .accessibilityLabel("Épaisseur")
                }
            }
            if kind == .callout {
                Text(model.selected == nil ? "Appuyez sur ce que vous voulez montrer, glissez jusqu’à l’endroit de la bulle, puis écrivez."
                     : "Glissez la bulle ou le bout de sa pointe. Double-clic pour changer le texte.")
                    .font(.system(size: 13)).foregroundStyle(Theme.slate).fixedSize(horizontal: false, vertical: true)
            }
            if kind.isWritten || kind == .number {
                section("Taille : \(Int(model.style.fontSize)) pt") {
                    Slider(value: Binding(get: { model.style.fontSize }, set: { var s = model.style; s.fontSize = $0.rounded(); model.setStyle(s, final: false) }),
                           in: 10...72) { if !$0 { model.commit("Modifier le style") } }
                        .accessibilityLabel("Taille du texte")
                }
            }
        }
    }

    private func section(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 12)).foregroundStyle(Theme.slate)
            content()
        }
    }
}

private struct Tray: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Captures récentes").font(.system(size: 13, weight: .bold)).padding(.horizontal, 14)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(model.captures.prefix(40)) { Cell(model: model, rec: $0, width: 136, height: 78) }
                }
                .padding(.horizontal, 14).padding(.vertical, 3)
            }
        }
        .padding(.top, 10)
        .frame(height: 160, alignment: .top)
    }
}

// MARK: - Bibliothèque

private struct LibraryView: View {
    @ObservedObject var model: AppModel
    let capture: (CaptureMode) -> Void
    @ViewState private var search = ""

    private var days: [(Date, [CaptureRecord])] {
        let q = search.trimmingCharacters(in: .whitespaces)
        let found = q.isEmpty ? model.captures : model.captures.filter { $0.title.localizedStandardContains(q) }
        return Dictionary(grouping: found) { Calendar.current.startOfDay(for: $0.createdAt) }.sorted { $0.key > $1.key }
    }

    var body: some View {
        if model.captures.isEmpty {
            VStack(spacing: 12) {
                Text("Aucune capture pour l’instant").font(.system(size: 20, weight: .bold))
                Text("Votre première capture apparaîtra ici. Raccourcis : ⌃⇧4 pour une zone ou une fenêtre, ⌃⇧3 pour l’écran entier.")
                    .foregroundStyle(Theme.slate).multilineTextAlignment(.center).frame(maxWidth: 420)
                Button { capture(.interactive) } label: { Label("Faire une capture", systemImage: "viewfinder") }.buttonStyle(BoxButton(filled: true))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    TextField("Rechercher par titre ou application", text: $search).textFieldStyle(.roundedBorder).frame(maxWidth: 340)
                    if days.isEmpty { Text("Aucune capture ne correspond à « \(search) ».").foregroundStyle(Theme.slate) }
                    ForEach(days, id: \.0) { day, items in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(Self.name(day)).font(.system(size: 15, weight: .bold))
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 16)], alignment: .leading, spacing: 18) {
                                ForEach(items) { Cell(model: model, rec: $0, width: 210, height: 130) }
                            }
                        }
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private static func name(_ day: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.dateStyle = .full
        f.doesRelativeDateFormatting = true
        let s = f.string(from: day)
        return s.prefix(1).uppercased() + s.dropFirst()
    }
}

private struct Cell: View {
    @ObservedObject var model: AppModel
    let rec: CaptureRecord
    let width: CGFloat, height: CGFloat
    @ViewState private var renaming = false
    @ViewState private var name = ""

    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    var body: some View {
        Button { model.open(rec.id) } label: {
            VStack(alignment: .leading, spacing: 3) {
                Thumb(store: model.store, rec: rec)
                    .frame(width: width, height: height)
                    .background(Theme.canvas)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(rec.id == model.current ? Theme.red : Theme.line, lineWidth: rec.id == model.current ? 3 : 1))
                Text(rec.title).font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                Text("\(Self.time.string(from: rec.createdAt)) · \(rec.pixelWidth) × \(rec.pixelHeight)").font(.system(size: 11)).foregroundStyle(Theme.slate)
            }
            .frame(width: width, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(rec.title)
        .onDrag { model.dragItem(rec) }
        .contextMenu {
            Button("Ouvrir dans l’éditeur") { model.open(rec.id) }
            Button("Copier l’image") { model.copy(rec.id) }
            Button("Exporter…") { model.export(rec.id) }
            Button("Renommer…") { name = rec.title; renaming = true }
            Divider()
            Button("Mettre à la corbeille", role: .destructive) { model.delete(rec.id) }
        }
        .alert("Renommer la capture", isPresented: $renaming) {
            TextField("Titre", text: $name)
            Button("Renommer") { model.rename(rec.id, to: name) }
            Button("Annuler", role: .cancel) {}
        }
    }
}

private struct Thumb: View {
    let store: CaptureStore
    let rec: CaptureRecord
    @ViewState private var image: CGImage?

    var body: some View {
        ZStack {
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() }
        }
        .task(id: rec.state) {
            let store = store, rec = rec
            let made = await Task.detached(priority: .utility) { store.thumbnail(rec, maxPixels: 440) }.value
            if !Task.isCancelled { image = made }
        }
    }
}
