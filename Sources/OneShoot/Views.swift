import OneShootCore
import SwiftUI

struct RootView: View {
    @ObservedObject var model: AppModel
    /// Ouvre ou ferme le widget de capture.
    var widget: () -> Void = {}
    /// Commence ou termine une vidéo.
    var record: (CaptureMode) -> Void = { _ in }
    let capture: (CaptureMode) -> Void

    var body: some View {
        VStack(spacing: 0) {
            Header(model: model, videos: model.videos, keys: model.shortcuts, widget: widget, record: record, capture: capture)
            Divider()
            if model.tab == .videos {
                VideosView(videos: model.videos, keys: model.shortcuts, record: record)
            } else if model.tab == .library || model.current == nil {
                LibraryView(model: model, capture: capture)
            } else {
                EditorView(model: model, keys: model.shortcuts)
            }
        }
        .id(model.language) // une autre langue : tout l'écran est redessiné
        .background(Color.white)
        .foregroundStyle(Theme.navy)
        .tint(Theme.deepRed)
        .frame(minWidth: 990, minHeight: 600)
        .alert(tr("Un problème est survenu"), isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK") {}
        } message: { Text(model.error ?? "") }
        .alert("OneShoot", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button("OK") {}
        } message: { Text(model.notice ?? "") }
        .alert(tr("Effacer l’original pour de bon ?"), isPresented: Binding(get: { model.erasing != nil }, set: { if !$0 { model.erasing = nil } })) {
            Button(tr("Effacer"), role: .destructive) { if let id = model.erasing { Task { await model.eraseOriginal(id) } } }
            Button(tr("Annuler"), role: .cancel) {}
        } message: {
            Text(tr("Ce qui est flouté ou recadré sera retiré de l’image gardée par OneShoot. Vous ne pourrez plus enlever ces floutages, élargir le cadre, ni annuler. Les captures posées dessus se fondent dans l’image.\n\nUne forme pleine posée sur un détail ne l’efface pas : utilisez Flouter pour cela."))
        }
        .alert(tr("Mettre les vieilles captures à la corbeille ?"), isPresented: Binding(get: { model.askedDays != nil }, set: { if !$0 { model.askedDays = nil } })) {
            Button(tr("Mettre à la corbeille"), role: .destructive) { if let d = model.askedDays { model.confirmKeepDays(d) } }
            Button(tr("Annuler"), role: .cancel) {}
        } message: {
            let n = model.askedDays.map { model.old($0).count } ?? 0
            Text((n == 1 ? tr("1 capture a plus de \(CaptureOptions.age(model.askedDays ?? 0)) et part tout de suite.") : tr("\(n) captures ont plus de \(CaptureOptions.age(model.askedDays ?? 0)) et partent tout de suite."))
                 + tr(" Les suivantes partiront en atteignant cet âge. Vos favoris et vos dossiers restent."))
        }
        .alert(tr("OneShoot a été mise à jour"), isPresented: $model.needsRelaunch) {
            Button(tr("Relancer")) { model.relaunch() }
            Button(tr("Plus tard"), role: .cancel) {}
        } message: {
            Text(tr("Relancez OneShoot pour pouvoir capturer. Vos captures sont conservées."))
        }
        .alert(tr("Autorisation nécessaire"), isPresented: $model.needsPermission) {
            Button(tr("Ouvrir les Réglages")) {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
            }
            if !ScreenPermission.misplaced(Bundle.main.bundlePath) {
                if model.askedBefore { Button(tr("Réparer l’autorisation")) { model.repairPermission() } } else { Button(tr("Relancer OneShoot")) { model.relaunch() } }
            }
            Button(tr("Plus tard"), role: .cancel) {}
        } message: {
            Text(ScreenPermission.misplaced(Bundle.main.bundlePath)
                 ? tr("OneShoot n’est pas ouverte depuis Applications : macOS oubliera votre accord. Quittez-la, glissez-la dans Applications, puis ouvrez-la de là.")
                 : model.askedBefore
                 ? tr("macOS bloque l’enregistrement de l’écran. Activez OneShoot dans Réglages Système > Confidentialité et sécurité > Enregistrement de l’écran, puis relancez l’app.\n\nElle est déjà activée ? Choisissez « Réparer l’autorisation ». OneShoot se rouvre, et macOS redemande votre accord.")
                 : tr("1. Ouvrez les Réglages et activez OneShoot dans la liste.\n2. Choisissez « Quitter et rouvrir » si macOS le propose. Sinon, revenez ici et relancez OneShoot."))
        }
    }
}

// MARK: - En-tête

private struct Header: View {
    @ObservedObject var model: AppModel
    @ObservedObject var videos: VideoModel
    @ObservedObject var keys: Shortcuts
    let widget: () -> Void
    let record: (CaptureMode) -> Void
    let capture: (CaptureMode) -> Void
    @ViewState private var showOptions = false
    @ViewState private var showRecord = false

    /// Dans une fenêtre étroite, seule l'icône reste.
    @ViewBuilder private func name(_ t: String, _ icon: String, _ tight: Bool) -> some View {
        if tight { Image(systemName: icon).accessibilityLabel(t) } else { Label(t, systemImage: icon) }
    }

    var body: some View { GeometryReader { room in row(tight: room.size.width < 1230) }.frame(height: 54) }

    private func row(tight: Bool) -> some View {
        HStack(spacing: 8) {
            Group {
                Button { capture(.interactive) } label: {
                    Label(model.timer.on ? tr("Capturer · \(model.timer.seconds) s") : tr("Capturer"), systemImage: model.timer.on ? "timer" : "viewfinder")
                }
                    .buttonStyle(BoxButton(filled: true)).help(keys.hint(tr("Zone ou fenêtre"), .captureRegion))
                Button(action: widget) { name(tr("Widget"), model.widgetOpen ? "xmark.square" : "widget.small", tight) }
                    .buttonStyle(BoxButton()).help(model.widgetOpen ? tr("Fermer le widget de capture") : tr("Ouvrir le widget de capture, à placer où vous voulez dans l’écran"))
                    .accessibilityLabel(model.widgetOpen ? tr("Fermer le widget de capture") : tr("Ouvrir le widget de capture"))
                Button { capture(.fullScreen) } label: { name(tr("Plein écran"), "display", tight) }
                    .buttonStyle(BoxButton()).help(keys.hint(tr("Écran entier"), .captureScreen))
                Button { if videos.recording { record(.interactive) } else { showRecord.toggle() } } label: {
                    Label(videos.recording ? tr("Terminer") : tr("Enregistrer"), systemImage: videos.recording ? "stop.circle.fill" : "record.circle")
                }
                    .buttonStyle(BoxButton(filled: videos.recording)).help(keys.hint(videos.recording ? tr("Terminer la vidéo") : tr("Filmer une zone, une fenêtre ou l’écran"), .record))
                    .popover(isPresented: $showRecord, arrowEdge: .bottom) { RecordMenu(videos: videos, keys: keys) { showRecord = false; record($0) } }
                Button { showOptions.toggle() } label: { name(tr("Options"), "slider.horizontal.3", tight) }
                    .buttonStyle(BoxButton()).help(tr("Minuteur, mire et raccourcis clavier"))
                    .popover(isPresented: $showOptions, arrowEdge: .bottom) {
                        CaptureOptions(model: model, keys: keys) { showOptions = false; capture($0) }
                    }
                TabButton(title: tr("Bibliothèque"), active: model.tab == .library) { model.endTextEditing(); model.tab = .library }
                    .padding(.leading, 8)
                TabButton(title: tr("Éditeur"), active: model.tab == .editor) {
                    if model.current != nil { model.tab = .editor } else if let c = model.captures.first { model.open(c.id) }
                }
                .disabled(model.captures.isEmpty)
                TabButton(title: tr("Vidéos"), active: model.tab == .videos) { model.endTextEditing(); if model.tab == .videos { videos.open(nil) }; model.tab = .videos }
            }
            .fixedSize() // un libellé ne passe jamais sur deux lignes
            // Le logo prend la place qui reste ; dans une fenêtre étroite, il rétrécit puis s'efface.
            ViewThatFits(in: .horizontal) {
                if let logo = Theme.logo {
                    ForEach([32.0, 22.0], id: \.self) { h in
                        Image(nsImage: logo).resizable().frame(width: h * logo.size.width / logo.size.height, height: h).accessibilityLabel("Olorun Technologies")
                    }
                }
                Color.clear.frame(width: 0, height: 1)
            }
            .frame(maxWidth: .infinity)
            UpdateButton(updater: model.updater, tight: tight)
            if model.tab != .videos {
                Button { model.copy() } label: { Label(tr("Copier"), systemImage: "doc.on.doc") }.buttonStyle(BoxButton()).help(tr("Copier l’image, ou la zone tracée (⌘C). Pour la mettre dans une autre capture, ouvrez-la et faites ⌘V."))
                Button { model.export() } label: { Label(tr("Exporter"), systemImage: "square.and.arrow.up") }.buttonStyle(BoxButton()).help(keys.hint(tr("Exporter en PNG, JPEG ou PDF"), .export))
            }
        }
        .padding(.horizontal, 14)
        .frame(maxHeight: .infinity)
    }
}

/// Réglages choisis avant la capture, gardés d'une fois à l'autre.
struct CaptureOptions: View {
    enum Page { case capture, reticle, shortcuts, general, assistant }
    @ObservedObject var model: AppModel
    @ObservedObject var keys: Shortcuts
    @ViewState var page = Page.capture
    @ViewState private var atLogin = LoginItem.isOn
    let capture: (CaptureMode) -> Void

    static func age(_ days: Int) -> String { days == 0 ? tr("Jamais") : days == 365 ? tr("un an") : tr("\(days) jours") }

    /// Libellé à gauche, sur deux lignes au besoin, interrupteurs alignés à droite.
    private func option(_ name: String, _ on: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            Text(name).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Toggle(name, isOn: on).toggleStyle(.switch).controlSize(.small).labelsHidden()
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker(tr("Options"), selection: $page) {
                Text(tr("Capture")).tag(Page.capture)
                Text(tr("Mire")).tag(Page.reticle)
                Text(tr("Raccourcis")).tag(Page.shortcuts)
                Text(tr("Général")).tag(Page.general)
                Text("MCP").tag(Page.assistant)
            }
            .pickerStyle(.segmented).labelsHidden()
            switch page {
            case .capture: timer
            case .reticle: ReticleOptions(model: model) { capture(.interactive) }
            case .shortcuts: ShortcutList(keys: keys)
            case .general: general
            case .assistant: AssistantOptions(assistant: model.assistant, pasteboard: model.pasteboard)
            }
        }
        .padding(16).frame(width: 396, alignment: .leading)
        .foregroundStyle(Theme.navy).tint(Theme.deepRed)
        .onDisappear { keys.stopRecording() }
    }

    @ViewBuilder private var general: some View {
        option(tr("Ouvrir OneShoot au démarrage du Mac"), Binding(get: { atLogin }, set: { on in
            if let m = LoginItem.set(on) { model.error = m }
            atLogin = LoginItem.isOn
        }))
        Divider()
        // Écrit dans les deux langues : on s'y retrouve même dans la mauvaise.
        Text("Langue / Language").font(.system(size: 13, weight: .semibold))
        Picker("Langue / Language", selection: $model.language) { ForEach(Language.allCases, id: \.self) { Text($0.name).tag($0) } }
            .pickerStyle(.segmented).labelsHidden()
        Divider()
        UpdateOptions(updater: model.updater)
    }

    @ViewBuilder private var timer: some View {
            Toggle(tr("Minuteur"), isOn: $model.timer.on).toggleStyle(.switch).font(.system(size: 13, weight: .semibold))
            Picker(tr("Durée"), selection: $model.timer.seconds) {
                ForEach(CaptureTimer.choices, id: \.self) { Text("\($0) s").tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().disabled(!model.timer.on)
            Text(model.timer.on
                 ? tr("Choisissez d’abord la zone. Le décompte s’affiche à côté : vous avez \(model.timer.seconds) secondes pour ouvrir un menu ou préparer la fenêtre, puis l’image est prise.")
                 : tr("Sans minuteur, l’image est prise dès que vous avez choisi la zone."))
                .font(.system(size: 12)).foregroundStyle(Theme.slate)
                .fixedSize(horizontal: false, vertical: true).frame(height: 62, alignment: .topLeading)
            Divider()
            HStack(spacing: 12) {
                Text(tr("Copier après chaque capture")).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Picker(tr("Copier"), selection: $model.copies) { ForEach(Copies.allCases, id: \.self) { Text($0.label).tag($0) } }.labelsHidden().controlSize(.small).fixedSize()
            }
            option(tr("Montrer une vignette au lieu d’ouvrir l’éditeur"), $model.useVignette)
                .help(tr("Pour une capture lancée au clavier depuis une autre app"))
            option(tr("Inclure OneShoot dans les captures"), $model.includeSelf)
                .help(tr("Pour capturer la fenêtre de OneShoot elle-même. Sinon, elle s’efface."))
            option(tr("Montrer le pointeur de la souris"), $model.showPointer)
                .help(tr("Il est posé là où il se trouvait. Dans l’éditeur, vous pouvez le déplacer ou l’enlever."))
            HStack(spacing: 12) {
                Text(tr("Mettre les vieilles captures à la corbeille")).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Picker(tr("Âge"), selection: Binding(get: { model.keepDays }, set: { model.setKeepDays($0) })) {
                    ForEach(Cleanup.choices, id: \.self) { Text($0 == 0 ? tr("Jamais") : tr("Après \(Self.age($0))")).tag($0) }
                }
                .labelsHidden().controlSize(.small).fixedSize()
            }
            .help(tr("Les favoris et les captures rangées dans un dossier restent toujours. La corbeille permet de les reprendre."))
            Divider()
            HStack(spacing: 8) {
                Button { capture(.interactive) } label: { Label(tr("Capturer"), systemImage: "viewfinder") }
                    .buttonStyle(BoxButton(filled: true)).keyboardShortcut(.defaultAction)
                Button(tr("Même zone")) { capture(.sameRegion) }.buttonStyle(BoxButton()).help(keys.hint(tr("Reprendre la dernière zone"), .captureAgain))
            }
            Button { capture(.scrolling) } label: { Label(tr("Page longue, en défilant"), systemImage: "arrow.down.doc") }
                .buttonStyle(BoxButton()).help(keys.hint(tr("Réunit toute une page pendant que vous la faites défiler"), .captureScroll))
    }
}

private struct UpdateOptions: View {
    @ObservedObject var updater: Updater
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("Mises à jour")).font(.system(size: 13, weight: .semibold))
            Picker(tr("Mises à jour"), selection: $updater.mode) {
                Text(tr("Seulement quand je clique")).tag(Updater.Mode.manual)
                Text(tr("Me prévenir")).tag(Updater.Mode.notify)
                Text(tr("Installer toutes seules")).tag(Updater.Mode.auto)
            }
            .pickerStyle(.radioGroup).labelsHidden().font(.system(size: 13))
            Text(note).font(.system(size: 12)).foregroundStyle(Theme.slate).fixedSize(horizontal: false, vertical: true).frame(height: 48, alignment: .topLeading)
            HStack(spacing: 8) {
                UpdateButton(updater: updater, tight: false)
                Text(tr("Version \(updater.version)")).font(.system(size: 12)).foregroundStyle(Theme.slate)
            }
        }
    }
    private var note: String {
        switch updater.mode {
        case .manual: tr("OneShoot ne cherche rien sur Internet tant que vous ne cliquez pas.")
        case .notify: tr("Une recherche par jour sur GitHub. Le bouton « Mettre à jour » apparaît en haut quand une version est prête.")
        case .auto: tr("Une recherche par jour sur GitHub. La nouvelle version s’installe quand vous quittez OneShoot.")
        }
    }
}

/// Choix de la mire. Chaque aperçu est dessiné par le même code que la vraie mire.
private struct ReticleOptions: View {
    @ObservedObject var model: AppModel
    let tryIt: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.fixed(139), spacing: 10), GridItem(.fixed(139))], spacing: 10) {
                ForEach(Reticle.Style.allCases, id: \.self) { s in
                    let on = model.reticle.style == s
                    Button { model.reticle.style = s } label: {
                        VStack(spacing: 4) {
                            Image(nsImage: Self.sample(s, model.reticle)).clipShape(RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? Theme.deepRed : Theme.line, lineWidth: on ? 3 : 1))
                            Text(s.label).font(.system(size: 12, weight: on ? .bold : .regular))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel(s.label).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("Taille")).font(.system(size: 12)).foregroundStyle(Theme.slate)
                Picker(tr("Taille"), selection: $model.reticle.size) { ForEach(Reticle.Size.allCases, id: \.self) { Text($0.label).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("Couleur")).font(.system(size: 12)).foregroundStyle(Theme.slate)
                HStack(spacing: 6) {
                    ForEach(Reticle.Tint.allCases, id: \.self) { t in
                        let on = model.reticle.tint == t
                        Button { model.reticle.tint = t } label: {
                            Circle().fill(Color(cgColor: t.color)).frame(width: 22, height: 22).overlay(Circle().strokeBorder(Theme.line))
                                .padding(3).overlay(Circle().strokeBorder(on ? Theme.navy : .clear, lineWidth: 2))
                        }
                        .buttonStyle(.plain).help(t.label).accessibilityLabel(t.label).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            Toggle(tr("Loupe à côté de la mire"), isOn: $model.reticle.loupe).toggleStyle(.switch).controlSize(.small).font(.system(size: 13))
            Divider()
            HStack(spacing: 10) {
                Button(action: tryIt) { Label(tr("Essayer"), systemImage: "viewfinder") }.buttonStyle(BoxButton(filled: true))
                Text(tr("Pendant la capture, M change de mire et les flèches ajustent.")).font(.system(size: 12)).foregroundStyle(Theme.slate)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Moitié claire, moitié sombre : on voit que la mire ressort sur les deux.
    static func sample(_ s: Reticle.Style, _ r: Reticle) -> NSImage {
        var r = r
        r.style = s
        let shown = r
        return NSImage(size: NSSize(width: 139, height: 116), flipped: false) { box in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setFillColor(CGColor(srgbRed: 0.93, green: 0.945, blue: 0.953, alpha: 1)); ctx.fill(box)
            ctx.setFillColor(Theme.navyNS.cgColor); ctx.fill(CGRect(x: box.midX, y: 0, width: box.width / 2, height: box.height))
            let c = CGPoint(x: box.midX, y: box.midY)
            if let lines = shown.lines(at: c, in: box) {
                for (w, color) in [(CGFloat(3.5), CGColor(gray: shown.tint == .white ? 0 : 1, alpha: 0.6)), (1.5, shown.tint.color)] {
                    ctx.addPath(lines); ctx.setLineWidth(w); ctx.setStrokeColor(color); ctx.strokePath()
                }
            }
            shown.draw(at: c, in: ctx)
            return true
        }
    }
}

/// Un clic sur une touche, puis la nouvelle combinaison.
private struct ShortcutList: View {
    @ObservedObject var keys: Shortcuts

    var body: some View {
        Text(keys.message ?? (keys.recording == nil ? tr("Cliquez sur un raccourci pour le changer.")
             : tr("Appuyez sur la nouvelle combinaison. ⌫ retire le raccourci, Échap annule.")))
            .font(.system(size: 12, weight: keys.message == nil ? .regular : .semibold))
            .foregroundStyle(keys.message == nil ? Theme.slate : Theme.deepRed)
            .fixedSize(horizontal: false, vertical: true).frame(height: 32, alignment: .topLeading)
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                group(tr("Capturer, depuis n’importe quelle app"), Command.captures)
                group(tr("Outils"), Command.tools)
                group(tr("Éditeur"), Command.edits)
            }
            .padding(.trailing, 12)
        }
        .frame(height: 380)
        Divider()
        Button(tr("Rétablir les raccourcis d’origine")) { keys.reset() }.buttonStyle(BoxButton()).disabled(keys.isStandard)
    }

    @ViewBuilder private func group(_ title: String, _ list: [Command]) -> some View {
        Text(title).font(.system(size: 12, weight: .bold)).padding(.top, 8)
        ForEach(list, id: \.self) { c in
            let active = keys.recording == c
            HStack {
                Text(c.label).font(.system(size: 13))
                Spacer()
                Button { active ? keys.stopRecording() : keys.record(c) } label: {
                    Text(active ? tr("Appuyez…") : keys.label(c) ?? tr("Aucun")).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        .foregroundStyle(active ? .white : keys.label(c) == nil ? Theme.slate : Theme.navy)
                        .frame(width: 92, height: 26)
                        .background(RoundedRectangle(cornerRadius: 5).fill(active ? Theme.navy : Theme.canvas))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(active ? .clear : Theme.line))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(tr("Raccourci pour \(c.label) : \(keys.label(c) ?? tr("aucun"))"))
            }
        }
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
    @ObservedObject var keys: Shortcuts

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(Tool.allCases) { t in
                    ToolButton(title: t.label, symbol: t.symbol, active: model.tool == t) { model.pick(t) }
                        .onHover { inside in
                            if inside { model.hinted = t } else if model.hinted == t { model.hinted = nil }
                        }
                        .overlay(alignment: .bottom) {
                            if model.hinted == t { ToolHint(title: t == .crop ? tr("Recadrer ou agrandir la feuille") : t.label, key: keys.label(.tool(t))).offset(y: 34) }
                        }
                }
                Spacer(minLength: 0)
                ToolButton(title: undoTitle, symbol: "arrow.uturn.backward", active: false) { model.endTextEditing(); model.undo.undo() }
                    .disabled(!model.undo.canUndo)
                ToolButton(title: tr("Rétablir"), symbol: "arrow.uturn.forward", active: false) { model.endTextEditing(); model.undo.redo() }
                    .disabled(!model.undo.canRedo)
            }
            .padding(.horizontal, 14).padding(.vertical, 6)
            .zIndex(1) // les infobulles passent au-dessus de l'image
            Divider()
            HStack(spacing: 0) {
                Canvas(model: model)
                Divider()
                Properties(model: model).frame(width: 260) // place pour la barre de défilement, toujours visible avec une souris
            }
            Divider()
            Tray(model: model)
        }
    }
}

/// Petite infobulle sous un outil : son nom et son raccourci.
private struct ToolHint: View {
    let title: String, key: String?
    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 12, weight: .semibold))
            if let key {
                Text(key).font(.system(size: 12, weight: .semibold)).padding(.horizontal, 5).padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 4).fill(.white.opacity(0.18)))
            }
        }
        .foregroundStyle(.white).fixedSize()
        .padding(.horizontal, 10).frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 6).fill(Theme.navy))
        .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct ToolButton: View {
    let title: String, symbol: String, active: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Group { if symbol.isEmpty { Image(nsImage: Bucket.icon) } else { Image(systemName: symbol).font(.system(size: 16, weight: .medium)) } }.frame(height: 18)
                Text(title).font(.system(size: 12))
            }
            .frame(width: 61, height: 46) // treize outils tiennent dans la plus petite fenêtre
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
    @ViewState private var ownWords = ""
    @ViewState private var pickingFont = false
    @ViewState private var stampQuery = ""
    /// Catégorie de tampons affichée ; vide : tout.
    @ViewState private var stampCategory = ""
    @ViewState private var dropping = false
    private static var colors: [(RGBA, String)] { [(.red, tr("Rouge")), (.orange, tr("Orange")), (.yellow, tr("Jaune")), (.green, tr("Vert")),
                                                   (.blue, tr("Bleu")), (.black, tr("Noir")), (.white, tr("Blanc"))] }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title).font(.system(size: 14, weight: .bold))
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // En premier : ces actions doivent rester visibles sans faire défiler.
                    if let z = model.zone {
                        section(tr("Zone de \(Int((z.width * model.scale).rounded())) × \(Int((z.height * model.scale).rounded())) pixels")) {
                            HStack(spacing: 6) {
                                Button(tr("Copier la zone")) { model.copy() }.buttonStyle(BoxButton(filled: true)).help(tr("Copier la zone (⌘C)"))
                                Button(tr("Recadrer")) { model.cropToZone() }.buttonStyle(BoxButton()).help(tr("Ne garder que la zone"))
                            }
                            HStack(spacing: 6) {
                                Button(tr("Flouter")) { model.markZone(.pixelate) }.buttonStyle(BoxButton()).help(tr("Cacher la zone, avec vos réglages de floutage"))
                                Button(tr("Encadrer")) { model.markZone(.rectangle) }.buttonStyle(BoxButton()).help(tr("Entourer la zone d’un cadre"))
                            }
                            Text(tr("Glissez la zone pour la déplacer, ou tirez une poignée.")).font(.system(size: 12)).foregroundStyle(Theme.slate)
                        }
                    }
                    if !model.group.isEmpty { several } else if model.selected != nil {
                        HStack(spacing: 6) {
                            if model.selected?.isFixed == false { small("plus.square.on.square", model.shortcuts.hint(tr("Dupliquer"), .duplicate)) { model.duplicateSelection() } }
                            small("square.2.layers.3d.top.filled", model.shortcuts.hint(tr("Mettre devant"), .front), model.canReorder(front: true)) { model.reorder(front: true) }
                            small("square.2.layers.3d.bottom.filled", model.shortcuts.hint(tr("Mettre derrière"), .back), model.canReorder(front: false)) { model.reorder(front: false) }
                            small("doc.on.doc", model.shortcuts.hint(tr("Copier pour coller dans une autre capture"), .copyItem), model.canCopyItems) { model.copyItems() }
                            small("trash", tr("Supprimer (touche Effacer)")) { model.deleteSelection() }
                        }
                        HStack(spacing: 6) {
                            Button(tr("Copier le style")) { model.copyStyle() }.buttonStyle(BoxButton()).help(model.shortcuts.hint(tr("Pour le coller sur un autre élément"), .copyStyle))
                            if model.copiedStyle != nil { pasteStyle(tr("Coller")) }
                        }
                    }
                    if !model.group.isEmpty { EmptyView() } else if model.cutting { cut } else if model.tool == .crop { crop } else if let kind = model.styledKind { controls(kind) } else {
                        Text(tr("Tracez un cadre sur l’image pour copier cette zone. Cliquez sur une annotation pour la modifier ; avec Maj, choisissez-en plusieurs.")).font(.system(size: 13)).foregroundStyle(Theme.slate)
                        section(model.zone == nil ? tr("Texte de l’image") : tr("Texte de la zone")) {
                            HStack(spacing: 6) {
                                Button(model.reading ? tr("Lecture de l’image…") : tr("Copier le texte")) { model.copyText() }.buttonStyle(BoxButton()).disabled(model.reading)
                                    .help(model.shortcuts.hint(tr("Copier le texte lu dans l’image"), .copyText))
                                if !model.reading {
                                    Button(tr("En tableau")) { model.copyTable() }.buttonStyle(BoxButton()).help(tr("Copier un tableau en lignes et colonnes, pour Numbers ou Excel"))
                                }
                            }
                        }
                        codes
                        Button(model.picking ? tr("Cliquez sur une couleur…") : tr("Relever une couleur")) { model.togglePicking() }.buttonStyle(BoxButton())
                            .help(model.shortcuts.hint(tr("Relever une couleur dans l’image"), .pickColor))
                        if let c = model.pickedColor { code(c) }
                        Button(tr("Agrandir la feuille…")) { model.pick(.crop) }.buttonStyle(BoxButton())
                            .help(model.shortcuts.hint(tr("Ajouter de la place autour de l’image, ou la recadrer"), .tool(.crop)))
                        backdrop
                    }
                }
                .padding(.horizontal, 4).frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize).padding(.horizontal, -4)
            if let r = model.record {
                let c = model.outer
                VStack(alignment: .leading, spacing: 3) {
                    Text(r.title).font(.system(size: 13, weight: .semibold)).lineLimit(3)
                    Text("\(Int((c.width * r.scale).rounded())) × \(Int((c.height * r.scale).rounded())) px").font(.system(size: 12)).foregroundStyle(Theme.slate)
                }
            }
            HStack(spacing: 6) {
                Button(tr("Ajuster")) { model.zoom(.fit) }.buttonStyle(BoxButton())
                Button("100 %") { model.zoom(.actual) }.buttonStyle(BoxButton())
                Button { model.pin() } label: { Image(systemName: "pin") }.buttonStyle(BoxButton())
                    .help(model.shortcuts.hint(tr("Épingler au-dessus des autres fenêtres"), .pin)).accessibilityLabel(tr("Épingler à l’écran"))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var title: String {
        if !model.group.isEmpty { return tr("\(model.group.count) éléments choisis") }
        if let k = model.writing?.kind ?? model.selected?.kind { return k == .picture ? tr("Capture posée") : k.tool.label }
        return model.tool.label
    }

    private func pasteStyle(_ name: String) -> some View {
        Button(name) { model.pasteStyle() }.buttonStyle(BoxButton()).help(model.shortcuts.hint(tr("Donner ici le style copié"), .pasteStyle))
    }

    /// Réglages de plusieurs éléments à la fois.
    @ViewBuilder private var several: some View {
        HStack(spacing: 6) {
            small("plus.square.on.square", model.shortcuts.hint(tr("Dupliquer"), .duplicate)) { model.duplicateSelection() }
            small("doc.on.doc", model.shortcuts.hint(tr("Copier pour coller dans une autre capture"), .copyItem), model.canCopyItems) { model.copyItems() }
                            small("trash", tr("Supprimer (touche Effacer)")) { model.deleteSelection() }
        }
        if model.copiedStyle != nil { pasteStyle(tr("Coller le style")) }
        section(tr("Aligner")) {
            HStack(spacing: 6) {
                small("align.horizontal.left", tr("Aligner à gauche")) { model.arrange(.left) }
                small("align.horizontal.center", tr("Centrer en largeur")) { model.arrange(.center) }
                small("align.horizontal.right", tr("Aligner à droite")) { model.arrange(.right) }
            }
            HStack(spacing: 6) {
                small("align.vertical.top", tr("Aligner en haut")) { model.arrange(.top) }
                small("align.vertical.center", tr("Centrer en hauteur")) { model.arrange(.middle) }
                small("align.vertical.bottom", tr("Aligner en bas")) { model.arrange(.bottom) }
            }
        }
        section(tr("Même espace entre eux")) {
            HStack(spacing: 6) {
                small("distribute.horizontal.center", tr("Répartir en largeur"), model.group.count > 2) { model.arrange(.spreadAcross) }
                small("distribute.vertical.center", tr("Répartir en hauteur"), model.group.count > 2) { model.arrange(.spreadDown) }
            }
            if model.group.count < 3 { Text(tr("À partir de trois éléments")).font(.system(size: 12)).foregroundStyle(Theme.slate) }
        }
        section(tr("Couleur")) {
            HStack(spacing: 7) {
                ForEach(Self.colors, id: \.1) { c, name in
                    Button { model.colorGroup(c) } label: {
                        Circle().fill(Color(nsColor: c.nsColor)).overlay(Circle().strokeBorder(Theme.line)).frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain).help(name).accessibilityLabel(name)
                }
                eyedropper
            }
        }
        opacity(model.groupOpacity) { model.setGroupOpacity($0) }
        Text(tr("Glissez l’un d’eux pour les déplacer ensemble. Avec Commande, ils ne s’aimantent plus aux autres."))
            .font(.system(size: 13)).foregroundStyle(Theme.slate).fixedSize(horizontal: false, vertical: true)
    }

    /// Fond de présentation, avec une ombre et des coins arrondis.
    private var backdrop: some View {
        section(tr("Fond autour de l’image")) {
            HStack(spacing: 5) {
                swatch(tr("Sans fond"), model.state.backdrop == nil) { model.setBackdrop(nil) } fill: {
                    Image(systemName: "nosign").font(.system(size: 15)).foregroundStyle(Theme.slate).frame(width: 26, height: 26)
                }
                ForEach(Backdrop.Tint.allCases, id: \.self) { t in
                    let (a, b) = Backdrop(tint: t).colors
                    swatch(tr("Fond \(t.label.lowercased())"), model.state.backdrop?.tint == t) {
                        model.setBackdrop(Backdrop(tint: t, margin: model.state.backdrop?.margin ?? 48))
                    } fill: {
                        RoundedRectangle(cornerRadius: 4).fill(LinearGradient(colors: [Color(nsColor: a.nsColor), Color(nsColor: b.nsColor)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 26, height: 26).overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.line))
                    }
                }
            }
            if let b = model.state.backdrop {
                Text(tr("Marge : \(Int(b.margin)) pt")).font(.system(size: 12)).foregroundStyle(Theme.slate)
                Slider(value: Binding(get: { b.margin }, set: { model.setBackdrop(Backdrop(tint: b.tint, margin: $0.rounded()), final: false) }), in: 16...160) {
                    if !$0 { model.commit(tr("Changer le fond")) }
                }
                .accessibilityLabel(tr("Marge du fond"))
            }
        }
    }

    private func swatch(_ name: String, _ on: Bool, _ action: @escaping () -> Void, @ViewBuilder fill: () -> some View) -> some View {
        Button(action: action) { fill().padding(2).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? Theme.navy : .clear, lineWidth: 2)) }
            .buttonStyle(.plain).help(name).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }

    private var cut: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("Tracez de haut en bas la partie à enlever. Le haut et le bas de l’image se rejoignent."))
                .font(.system(size: 13)).foregroundStyle(Theme.slate).fixedSize(horizontal: false, vertical: true)
            if let b = model.band { Text(tr("Bande choisie : \(Int(((b.upperBound - b.lowerBound) * model.scale).rounded())) px")).font(.system(size: 13, weight: .semibold)) }
            HStack(spacing: 6) {
                Button(tr("Retirer")) { model.cutBand() }.buttonStyle(BoxButton(filled: true)).disabled(model.band == nil).opacity(model.band == nil ? 0.4 : 1)
                Button(tr("Annuler")) { model.stopCut() }.buttonStyle(BoxButton())
            }
            Text(tr("Le résultat devient une nouvelle capture. Celle-ci reste entière."))
                .font(.system(size: 13)).foregroundStyle(Theme.slate).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var crop: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("Tirez les poignées vers l’intérieur pour recadrer, ou vers l’extérieur pour agrandir la feuille autour de l’image. Vous pouvez aussi tracer la zone à garder."))
                .font(.system(size: 13)).foregroundStyle(Theme.slate).fixedSize(horizontal: false, vertical: true)
            section(tr("Ajouter de la place")) {
                Button(tr("Tout autour")) { model.extend(.all) }
                HStack(spacing: 6) {
                    Button(tr("À gauche")) { model.extend(.left) }
                    Button(tr("À droite")) { model.extend(.right) }
                }
                HStack(spacing: 6) {
                    Button(tr("En haut")) { model.extend(.top) }
                    Button(tr("En bas")) { model.extend(.bottom) }
                }
            }
            .buttonStyle(BoxButton())
            section(tr("Couleur de la feuille")) {
                HStack(spacing: 5) {
                    ForEach(Self.colors.reversed(), id: \.1) { c, name in
                        let on = (model.state.paper ?? .white) == c
                        Button { model.setPaper(c) } label: {
                            Circle().fill(Color(nsColor: c.nsColor)).frame(width: 20, height: 20)
                                .overlay(Circle().strokeBorder(Theme.line))
                                .padding(2).overlay(Circle().strokeBorder(on ? Theme.navy : .clear, lineWidth: 2))
                        }
                        .buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            HStack(spacing: 6) {
                Button(tr("Appliquer")) { model.applyCrop() }.buttonStyle(BoxButton(filled: true))
                Button(tr("Annuler")) { model.cancelCrop() }.buttonStyle(BoxButton())
            }
            Button(tr("Image entière")) { model.resetCrop() }.buttonStyle(BoxButton())
            section(tr("Capture trop longue")) {
                Button(tr("Retirer une bande…")) { model.startCut() }.buttonStyle(BoxButton())
                    .help(tr("Enlève une partie au milieu et rapproche le haut et le bas"))
            }
        }
    }

    private func gallery(_ kind: AnnotationKind) -> some View {
        section(tr("Styles rapides")) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(48), spacing: 8), count: 4), alignment: .leading, spacing: 6) {
                ForEach(QuickStyle.all(for: kind)) { q in
                    let on = q.matches(kind, model.style)
                    Button { model.apply(q) } label: {
                        Image(nsImage: Swatch.quick(q, model.style)).clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? Theme.navy : Theme.line, lineWidth: on ? 2.5 : 1))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help(kind.isShape ? tr("\(q.name) (Maj pendant le tracé : carré ou cercle parfait)") : q.name).accessibilityLabel(q.name).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    private func small(_ icon: String, _ name: String, _ on: Bool = true, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold)).frame(width: 49, height: 32)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!on).opacity(on ? 1 : 0.35).help(name).accessibilityLabel(name)
    }

    /// Styles enregistrés pour cet outil : un clic les applique, un clic droit les retire.
    private func mine(_ kind: AnnotationKind) -> some View {
        section(tr("Mes styles")) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(43), spacing: 8), count: 4), alignment: .leading, spacing: 8) {
                ForEach(Array(model.styles(for: kind).enumerated()), id: \.offset) { i, s in
                    Button { model.apply(s) } label: {
                        Image(nsImage: Swatch.image(kind, s)).clipShape(RoundedRectangle(cornerRadius: 4))
                            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(model.style == s ? Theme.navy : Theme.line, lineWidth: model.style == s ? 2 : 1))
                    }
                    .buttonStyle(.plain).accessibilityLabel(tr("Mon style \(i + 1)")).help(tr("Clic droit pour retirer ce style"))
                    .contextMenu { Button(tr("Retirer ce style")) { model.removeStyle(s, for: kind) } }
                }
                if model.styles(for: kind).count < AppModel.maxStyles {
                    Button { model.saveStyle() } label: {
                        Image(systemName: "plus").font(.system(size: 13, weight: .semibold)).frame(width: 43, height: 32)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Theme.canvas))
                            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.line)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(!model.canSaveStyle).opacity(model.canSaveStyle ? 1 : 0.4)
                    .help(tr("Garder les réglages actuels comme style")).accessibilityLabel(tr("Garder ces réglages comme style"))
                }
            }
        }
    }

    private static var words: [(String, RGBA)] { [(tr("Validé"), .green), (tr("À revoir"), .orange), (tr("Confidentiel"), .red), (tr("Brouillon"), .blue), (tr("Payé"), .green), (tr("Urgent"), .red)] }
    private var markRows: [[Mark]] {
        if model.allMarks { return Mark.rows }
        if case .mark(let m) = model.style.stamp { return Mark.fewRows(with: m) }
        return Mark.fewRows(with: nil)
    }

    private func stampButton(_ name: String, _ s: Stamp, _ color: RGBA, _ size: CGSize) -> some View {
        // Les symboles sont proposés avec le fond en cours : ce qu'on voit est ce qu'on pose.
        let badge = model.style.badge
        let on = model.style.stamp == s
        return Button { model.setStamp(s, color: color) } label: {
            Image(nsImage: Swatch.stamp(s, color, size, badge: badge)).clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? Theme.navy : Theme.line, lineWidth: on ? 2.5 : 1)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(name).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Tampons importés affichés, selon la catégorie et la recherche.
    private var shownFiles: [StampFile] {
        let q = stampQuery.trimmingCharacters(in: .whitespaces)
        return model.stampFiles.filter { (stampCategory.isEmpty || $0.category == stampCategory) && (q.isEmpty || StampSearch.matches("\($0.name) \($0.category)", q)) }
    }

    /// Haut du panneau : chercher, trier, importer.
    @ViewBuilder private var stampTools: some View {
        HStack(spacing: 6) {
            TextField(tr("Rechercher un tampon"), text: $stampQuery).textFieldStyle(.roundedBorder)
            small("square.and.arrow.down", tr("Importer des images ou un dossier")) { model.chooseStamps() }.disabled(model.importing)
        }
        if model.importing { Text(tr("Importation…")).font(.system(size: 13)).foregroundStyle(Theme.slate) }
        if !model.stampFiles.isEmpty {
            Picker(tr("Catégorie"), selection: $stampCategory) {
                Text(tr("Tous les tampons")).tag("")
                ForEach(model.stampCategories, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden().onChange(of: model.stampCategories) { _, now in if !now.contains(stampCategory) { stampCategory = "" } }
        }
    }

    @ViewBuilder private var imported: some View {
        let files = shownFiles
        if !files.isEmpty {
            section(stampCategory.isEmpty ? tr("Mes tampons") : stampCategory) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(48), spacing: 7), count: 4), alignment: .leading, spacing: 7) {
                    ForEach(files) { f in
                        Button { model.use(f) } label: {
                            Image(nsImage: StampThumbs.image(f.url)).resizable().scaledToFit().padding(5).frame(width: 48, height: 48)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.canvas)).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line)).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).help("\(f.name) · \(f.category)").accessibilityLabel(f.name)
                        .contextMenu {
                            Button(tr("Mettre ce tampon à la corbeille")) { model.remove(f) }
                            Button(tr("Mettre toute la catégorie « \(f.category) » à la corbeille")) { model.removeStamps(category: f.category) }
                        }
                    }
                }
            }
        }
    }

    /// Fonds possibles, montrés avec le symbole en cours.
    @ViewBuilder private func badges(_ m: Mark) -> some View {
        section(tr("Fond du symbole")) {
            HStack(spacing: 4) {
                ForEach(Badge.allCases, id: \.self) { b in
                    let on = model.style.badge == b
                    Button { change { $0.badge = b } } label: {
                        Image(nsImage: Swatch.stamp(.mark(m), model.style.color, CGSize(width: 27, height: 31), badge: b)).clipShape(RoundedRectangle(cornerRadius: 5))
                            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(on ? Theme.navy : Theme.line, lineWidth: on ? 2.5 : 1)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help(b.label).accessibilityLabel(b.label).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    /// Une image ou un dossier se dépose n'importe où dans ce panneau.
    private var stamps: some View {
        VStack(alignment: .leading, spacing: 18) { stampList }
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 6).fill(dropping ? Theme.canvas : .clear))
            .dropDestination(for: URL.self) { urls, _ in model.importStamps(urls.filter(\.isFileURL)); return !urls.isEmpty } isTargeted: { dropping = $0 }
    }

    @ViewBuilder private var stampList: some View {
        // Un tampon choisi montre d'abord ses réglages : la bibliothèque peut être longue.
        if model.selected != nil { stampSettings }
        stampTools
        let q = stampQuery.trimmingCharacters(in: .whitespaces)
        if !stampCategory.isEmpty { imported } else if !q.isEmpty { found(q) } else { ownStamps }
        if model.stampFiles.isEmpty {
            section(tr("Vos propres tampons")) {
                Button(tr("Importer des images…")) { model.chooseStamps() }.buttonStyle(BoxButton()).disabled(model.importing)
                Text(tr("Ou déposez ici des images ou un dossier. Ils restent sur ce Mac."))
                    .font(.system(size: 13)).foregroundStyle(Theme.slate).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Résultats d'une recherche, dans tout ce que OneShoot peut poser.
    @ViewBuilder private func found(_ q: String) -> some View {
        let marks = Mark.allCases.filter { StampSearch.matches("\($0.label) \($0.rawValue)", q) }, words = Self.words.filter { StampSearch.matches($0.0, q) }
        if !words.isEmpty {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(104), spacing: 8), count: 2), alignment: .leading, spacing: 8) {
                ForEach(words, id: \.0) { w, c in stampButton(w, .words(w), c, CGSize(width: 104, height: 36)) }
            }
        }
        if !marks.isEmpty {
            section(tr("Symboles")) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(31), spacing: 5), count: 6), alignment: .leading, spacing: 5) {
                    ForEach(marks, id: \.self) { m in stampButton(m.label, .mark(m), m.tint, CGSize(width: 31, height: 31)) }
                }
            }
        }
        imported
        if marks.isEmpty, words.isEmpty, shownFiles.isEmpty {
            Text(tr("Aucun tampon ne porte ce nom.")).font(.system(size: 13)).foregroundStyle(Theme.slate)
        }
    }

    @ViewBuilder private var ownStamps: some View {
        section(tr("Votre logo")) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(104), spacing: 8), count: 2), alignment: .leading, spacing: 8) {
                ForEach(model.logos) { l in
                    stampButton(tr("Logo (clic droit pour le retirer de la liste)"), .picture(l.data), model.style.color, CGSize(width: 104, height: 44))
                        .contextMenu { Button(tr("Retirer de la liste")) { model.removeLogo(l) } }
                }
                Button { model.chooseLogo() } label: {
                    Label(tr("Ajouter…"), systemImage: "plus").font(.system(size: 13, weight: .semibold)).frame(width: 104, height: 44)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(tr("Choisir une image : logo, signature, cachet"))
            }
        }
        section(tr("Mots")) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(104), spacing: 8), count: 2), alignment: .leading, spacing: 8) {
                ForEach(Self.words, id: \.0) { w, c in stampButton(w, .words(w), c, CGSize(width: 104, height: 36)) }
            }
            HStack(spacing: 6) {
                TextField(tr("Autre texte"), text: $ownWords).textFieldStyle(.roundedBorder).onSubmit { model.setWords(ownWords) }
                Button("OK") { model.setWords(ownWords) }.buttonStyle(BoxButton()).disabled(ownWords.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        section(tr("Symboles")) {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(markRows, id: \.self) { row in
                    HStack(spacing: 5) { ForEach(row, id: \.self) { m in stampButton(m.label, .mark(m), m.tint, CGSize(width: 31, height: 31)) } }
                }
            }
            Button(model.allMarks ? tr("Moins de symboles") : tr("Plus de symboles")) { model.allMarks.toggle() }.buttonStyle(BoxButton())
        }
        if model.selected == nil { stampSettings }
        imported
    }

    @ViewBuilder private var stampSettings: some View {
        if case .mark(let m) = model.style.stamp { badges(m) }
        if model.selected != nil {
            section(tr("Placer dans un coin")) {
                HStack(spacing: 6) {
                    small("arrow.up.left", tr("En haut à gauche")) { model.placeInCorner(Grip(-1, -1)) }
                    small("arrow.up.right", tr("En haut à droite")) { model.placeInCorner(Grip(1, -1)) }
                    small("arrow.down.left", tr("En bas à gauche")) { model.placeInCorner(Grip(-1, 1)) }
                    small("arrow.down.right", tr("En bas à droite")) { model.placeInCorner(Grip(1, 1)) }
                }
            }
        } else {
            Text(tr("Cliquez sur l’image pour poser le tampon.")).font(.system(size: 13)).foregroundStyle(Theme.slate)
        }
        switch model.style.stamp {
        case .picture: EmptyView()
        case .words:
            colors
            Toggle(tr("Incliné"), isOn: Binding(get: { model.style.tilted }, set: { var s = model.style; s.tilted = $0; model.setStyle(s) })).font(.system(size: 13))
        case .mark: colors
        }
        styleOpacity
    }

    @ViewBuilder private func controls(_ kind: AnnotationKind) -> some View {
        if kind == .stamp { stamps } else if kind == .picture { placed } else { usual(kind) }
    }

    /// Réglages d'une capture posée.
    @ViewBuilder private var placed: some View {
        if let a = model.selected {
            section(tr("Titre sous la capture")) {
                TitleField(model: model, id: a.id, title: a.text).id(a.id)
                if model.state.pictures.filter({ !$0.text.isEmpty }).count > 1 { Button(tr("Retirer tous les titres")) { model.removeTitles() }.buttonStyle(BoxButton()) }
            }
        }
        section(tr("Coins")) { choice(tr("Coins"), \.rounded, [(false, tr("Droits")), (true, tr("Arrondis"))]) }
        styleOpacity
        Text(tr("Glissez la capture pour la déplacer, ou tirez un coin pour changer sa taille. L’outil Recadrer agrandit la feuille."))
            .font(.system(size: 13)).foregroundStyle(Theme.slate).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func usual(_ kind: AnnotationKind) -> some View {
        // La galerie d'abord : c'est le choix le plus fréquent, et il se fait en un clic.
        if !QuickStyle.all(for: kind).isEmpty { gallery(kind) }
        settings(kind)
        mine(kind)
    }

    @ViewBuilder private func settings(_ kind: AnnotationKind) -> some View {
        if kind == .pixelate {
            if model.selected == nil {
                Button(model.reading ? tr("Lecture de l’image…") : tr("Flouter les données")) { model.blurSensitive() }.buttonStyle(BoxButton()).disabled(model.reading)
                    .help(tr("Trouve et floute les e-mails, téléphones, IBAN et numéros de carte"))
            }
            if let id = model.current, !model.state.hiding.isEmpty {
                Button(tr("Effacer l’original…")) { model.askErase(id) }.buttonStyle(BoxButton())
                    .help(tr("Retire pour de bon ce qui est flouté ou recadré de l’image gardée par OneShoot"))
            }
            section(tr("Mode")) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(104), spacing: 8), count: 2), alignment: .leading, spacing: 8) {
                    ForEach([(BlurMode.mosaic, tr("Pavés")), (.soft, tr("Flou")), (.solid, tr("Cache")), (.shade, tr("Ombre"))], id: \.0) { m, name in blurButton(m, name) }
                }
            }
            // Une zone déjà tracée au pinceau n'a pas d'autre forme possible, et inversement.
            if model.selected == nil {
                section(tr("Forme")) { choice(tr("Forme"), \.area, [(.rectangle, tr("Rect.")), (.oval, tr("Ovale")), (.brush, tr("Pinceau"))]) }
            } else if model.style.area != .brush {
                section(tr("Forme")) { choice(tr("Forme"), \.area, [(.rectangle, tr("Rectangle")), (.oval, tr("Ovale"))]) }
            }
            if model.style.area == .brush {
                section(tr("Taille du pinceau : \(Int(model.style.lineWidth)) pt")) {
                    Slider(value: Binding(get: { model.style.lineWidth }, set: { var s = model.style; s.lineWidth = $0.rounded(); model.setStyle(s, final: false) }),
                           in: 8...120) { if !$0 { model.commit(tr("Modifier le style")) } }
                        .accessibilityLabel(tr("Taille du pinceau"))
                }
            }
            section(model.style.blur == .shade ? tr("Zone à assombrir") : tr("Zone à cacher")) { choice(tr("Zone concernée"), \.outside, [(false, tr("Dedans")), (true, tr("Autour"))]) }
            if model.style.blur == .solid { colors } else {
                section(tr("Force : \(Int((model.style.strength * 100).rounded())) %")) {
                    Slider(value: Binding(get: { model.style.strength }, set: { var s = model.style; s.strength = $0; model.setStyle(s, final: false) }),
                           in: 0...1) { if !$0 { model.commit(tr("Modifier le style")) } }
                        .accessibilityLabel(tr("Force"))
                }
            }
            Text(model.style.blur == .shade ? tr("Attire l’œil sur une zone. Ce qui est assombri reste lisible : ce mode ne cache rien.")
                 : model.style.blur == .solid ? tr("Rien ne reste de la zone dans l’image copiée ou exportée. L’original reste dans la bibliothèque, sauf si vous l’effacez.")
                 : tr("Pour un mot de passe ou un numéro, préférez « Cache » : lui ne laisse rien deviner."))
                .font(.system(size: 12)).foregroundStyle(Theme.slate).fixedSize(horizontal: false, vertical: true)
        } else {
            if kind == .number {
                if let a = model.selected, let n = Int(a.text) {
                    Stepper(tr("Numéro : \(n)"), value: Binding(get: { n }, set: { model.setNumber($0) }), in: 1...999).font(.system(size: 13))
                    Text(tr("Double-clic sur la pastille pour taper un numéro. Les suivantes continuent après lui."))
                        .font(.system(size: 13)).foregroundStyle(Theme.slate).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(tr("Cliquez pour poser le numéro \(model.nextNumber).")).font(.system(size: 13)).foregroundStyle(Theme.slate)
                }
            }
            if kind == .callout {
                section(tr("Styles rapides")) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                        ForEach(CalloutStyle.allCases, id: \.self) { c in calloutButton(c) }
                    }
                }
            }
            if kind.isWritten { typography(kind) }
            if kind.isWritten || kind == .number { textSize }
            if kind == .loupe {
                section(tr("Forme")) { choice(tr("Forme"), \.rounded, [(false, tr("Ronde")), (true, tr("Carrée"))]) }
                section(tr("Grossissement : ×\(String(format: "%g", Double(model.style.zoom)).replacingOccurrences(of: ".", with: Language.comma))")) {
                    Slider(value: Binding(get: { model.style.zoom }, set: { var s = model.style; s.zoom = ($0 * 4).rounded() / 4; model.setStyle(s, final: false) }),
                           in: 1.5...6) { if !$0 { model.commit(tr("Modifier le style")) } }
                        .accessibilityLabel(tr("Grossissement"))
                }
            }
            if kind == .pen { section(tr("Trait")) { choice(tr("Trait"), \.dashed, [(false, tr("Plein")), (true, tr("Pointillé"))]) } }
            colors
            styleOpacity
            if kind == .fill { pouring }
            if kind == .text, model.selected == nil, model.writing == nil {
                Text(tr("Cliquez et écrivez, ou tracez d’abord la zone d’écriture.")).font(.system(size: 13)).foregroundStyle(Theme.slate).fixedSize(horizontal: false, vertical: true)
            }
            if let a = model.selected, a.kind == .arrow {
                section(tr("Courbure")) {
                    if !a.via.isEmpty { Button(tr("Redresser")) { model.straighten() }.buttonStyle(BoxButton()) }
                    Text(a.via.isEmpty ? tr("Tirez le point sombre au milieu de la flèche pour la courber.")
                         : tr("Tirez un point sombre pour ajouter une courbe. Double-clic sur un point blanc pour le retirer."))
                        .font(.system(size: 13)).foregroundStyle(Theme.slate).fixedSize(horizontal: false, vertical: true)
                }
            }
            if kind == .highlight, model.selected == nil {
                Toggle(tr("Suivre le texte"), isOn: $model.followText).font(.system(size: 13))
                Text(tr("Le surligneur se cale sur les lignes de texte trouvées. Tenez Commande pour un simple rectangle."))
                    .font(.system(size: 13)).foregroundStyle(Theme.slate).fixedSize(horizontal: false, vertical: true)
            }
            if kind == .arrow || kind == .pen || kind == .loupe || (kind.isShape && !model.style.filled) {
                section(tr("Épaisseur : \(Int(model.style.lineWidth)) pt")) {
                    Slider(value: Binding(get: { model.style.lineWidth }, set: { var s = model.style; s.lineWidth = $0.rounded(); model.setStyle(s, final: false) }),
                           in: 1...(kind == .pen ? 40 : 16)) { if !$0 { model.commit(tr("Modifier le style")) } }
                        .accessibilityLabel(tr("Épaisseur"))
                }
            }
            if kind == .pen, model.selected == nil {
                Text(tr("Dessinez à main levée. Tenez Maj pour un trait droit.")).font(.system(size: 13)).foregroundStyle(Theme.slate).fixedSize(horizontal: false, vertical: true)
            }
            if kind == .loupe {
                Text(model.selected == nil ? tr("Appuyez sur le détail à agrandir, puis glissez jusqu’à l’endroit de la loupe. Un détail flouté le reste dans la loupe.")
                     : tr("Glissez la loupe, ou le point au centre du détail. Tirez un coin pour l’agrandir."))
                    .font(.system(size: 13)).foregroundStyle(Theme.slate).fixedSize(horizontal: false, vertical: true)
            }
            if kind == .callout {
                Text(model.selected == nil ? tr("Appuyez sur ce que vous voulez montrer, glissez jusqu’à l’endroit de la bulle, puis écrivez.")
                     : tr("Glissez la bulle ou le bout de sa pointe. Tirez un bord ou un coin pour l’agrandir, même pendant l’écriture. Double-clic pour changer le texte."))
                    .font(.system(size: 13)).foregroundStyle(Theme.slate).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Réglages du pot de peinture. Sur un remplissage déjà posé, ils le refont depuis le même point.
    @ViewBuilder private var pouring: some View {
        section(tr("Tolérance : \(Int((model.style.strength * 100).rounded())) %")) {
            Slider(value: Binding(get: { model.style.strength }, set: { var s = model.style; s.strength = $0; model.setStyle(s, final: false) }), in: 0...0.6) { if !$0 { model.refill() } }
                .accessibilityLabel(tr("Tolérance"))
        }
        .help(tr("Plus elle est haute, plus les nuances voisines sont prises"))
        Toggle(tr("Dans toute l’image"), isOn: Binding(get: { model.style.outside }, set: { var s = model.style; s.outside = $0; model.setStyle(s, final: false); model.refill() }))
            .font(.system(size: 13)).help(tr("Change cette couleur partout, même dans des endroits séparés"))
        Text(model.selected == nil ? tr("Cliquez sur la surface à colorer. La couleur s’arrête aux bords visibles, y compris ceux de vos formes.")
             : tr("Changez la couleur ou la tolérance, ou cliquez ailleurs pour remplir une autre surface."))
            .font(.system(size: 13)).foregroundStyle(Theme.slate).fixedSize(horizontal: false, vertical: true)
    }

    private var colors: some View {
        section(tr("Couleur")) {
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
                eyedropper
            }
            if !Self.colors.contains(where: { $0.0 == model.style.color }) { code(model.style.color) }
        }
    }

    private var eyedropper: some View {
        Button { model.togglePicking() } label: {
            Image(systemName: "eyedropper").font(.system(size: 13, weight: .semibold)).frame(width: 26, height: 26)
                .foregroundStyle(model.picking ? .white : Theme.navy)
                .background(RoundedRectangle(cornerRadius: 6).fill(model.picking ? Theme.navy : .clear)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(model.shortcuts.hint(tr("Relever une couleur dans l’image"), .pickColor))
        .accessibilityLabel(tr("Relever une couleur dans l’image")).accessibilityAddTraits(model.picking ? .isSelected : [])
    }

    /// Couleur hors de la palette : son code, à copier.
    private func code(_ c: RGBA) -> some View {
        HStack(spacing: 8) {
            Circle().fill(Color(nsColor: c.nsColor)).overlay(Circle().strokeBorder(Theme.line)).frame(width: 20, height: 20)
            Text(c.hex).font(.system(size: 13, weight: .semibold, design: .monospaced)).textSelection(.enabled)
            Button(tr("Copier")) { model.copyText(c.hex) }.buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.red)
                .accessibilityLabel(tr("Copier le code \(c.hex)"))
        }
    }

    /// QR codes et codes-barres lus dans la capture.
    @ViewBuilder private var codes: some View {
        Button(model.reading ? tr("Lecture de l’image…") : tr("Lire un QR code")) { model.readCodes() }.buttonStyle(BoxButton()).disabled(model.reading)
            .help(model.shortcuts.hint(tr("Lire les QR codes et codes-barres de l’image"), .readCodes))
        ForEach(model.codes) { c in
            VStack(alignment: .leading, spacing: 8) {
                Text(c.text).font(.system(size: 13)).lineLimit(6).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 14) {
                    Button(tr("Copier")) { model.copyText(c.text) }
                    // L'adresse complète est écrite au-dessus : on sait où l'on va avant de cliquer.
                    if let u = c.link { Button(tr("Ouvrir le site")) { NSWorkspace.shared.open(u) } }
                }
                .buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.red)
            }
            .padding(10).frame(width: 214, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 7).fill(Theme.canvas)).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.line))
        }
    }

    private func choice<V: Hashable>(_ name: String, _ key: WritableKeyPath<Style, V>, _ items: [(V, String)]) -> some View {
        Picker(name, selection: Binding(get: { model.style[keyPath: key] }, set: { var s = model.style; s[keyPath: key] = $0; model.setStyle(s) })) {
            ForEach(items, id: \.0) { Text($0.1).tag($0.0) }
        }
        .pickerStyle(.segmented).labelsHidden()
    }

    private func blurButton(_ m: BlurMode, _ name: String) -> some View {
        let on = model.style.blur == m
        return Button { model.setBlur(m) } label: {
            VStack(spacing: 4) {
                Image(nsImage: Swatch.blur(m, m == .solid ? model.style.color : .black)).clipShape(RoundedRectangle(cornerRadius: 5))
                Text(name).font(.system(size: 12, weight: on ? .bold : .regular))
            }
            .padding(4).frame(width: 104)
            .background(RoundedRectangle(cornerRadius: 7).fill(Theme.canvas))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(on ? Theme.navy : Theme.line, lineWidth: on ? 2.5 : 1)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Bouton qui reste enfoncé : gras, italique, alignement.
    private func press(_ icon: String, _ name: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold)).frame(width: 49, height: 32)
                .foregroundStyle(on ? .white : Theme.navy)
                .background(RoundedRectangle(cornerRadius: 6).fill(on ? Theme.navy : .clear))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? Theme.navy : Theme.line)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(name).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func change(_ edit: (inout Style) -> Void) { var s = model.style; edit(&s); model.setStyle(s) }

    /// Police, allure des lettres et alignement.
    @ViewBuilder private func typography(_ kind: AnnotationKind) -> some View {
        let s = model.style
        section(tr("Police")) {
            Button { pickingFont = true } label: {
                HStack {
                    Text(FontList.name(s)).font(FontList.sample(s.family, s.font, 15)).lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.slate)
                }
                .padding(.horizontal, 10).frame(width: 214, height: 34)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(tr("Police : \(FontList.name(s))"))
            .popover(isPresented: $pickingFont, arrowEdge: .leading) {
                FontList(current: s) { family, font in change { $0.family = family; if let font { $0.font = font } }; pickingFont = false }
            }
            HStack(spacing: 6) {
                press("bold", model.shortcuts.hint(tr("Gras"), .bold), s.bold) { change { $0.bold.toggle() } }
                press("italic", model.shortcuts.hint(tr("Italique"), .italic), s.italic) { change { $0.italic.toggle() } }
                press("underline", model.shortcuts.hint(tr("Souligné"), .underline), s.underline) { change { $0.underline.toggle() } }
                press("strikethrough", tr("Barré"), s.strike) { change { $0.strike.toggle() } }
            }
            let align = s.align ?? (kind == .callout ? .center : .left)
            HStack(spacing: 6) {
                press("text.alignleft", tr("Aligner à gauche"), align == .left) { change { $0.align = .left } }
                press("text.aligncenter", tr("Centrer"), align == .center) { change { $0.align = .center } }
                press("text.alignright", tr("Aligner à droite"), align == .right) { change { $0.align = .right } }
            }
        }
    }

    private var textSize: some View {
        section(tr("Taille")) {
            HStack(spacing: 6) {
                small("textformat.size.smaller", tr("Plus petit"), model.style.fontSize > 8) { model.stepTextSize(up: false) }
                Menu {
                    ForEach(AppModel.textSizes, id: \.self) { n in Button("\(Int(n)) pt") { change { $0.fontSize = n } } }
                } label: { Text("\(Int(model.style.fontSize)) pt").font(.system(size: 14, weight: .semibold)) }
                    .menuStyle(.borderlessButton).frame(width: 84, height: 32).padding(.horizontal, 10)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line)).accessibilityLabel(tr("Taille du texte"))
                small("textformat.size.larger", tr("Plus grand"), model.style.fontSize < 144) { model.stepTextSize(up: true) }
            }
        }
    }

    private func opacity(_ value: CGFloat, _ set: @escaping (CGFloat) -> Void) -> some View {
        section(tr("Opacité : \(Int((value * 100).rounded())) %")) {
            Slider(value: Binding(get: { value }, set: set), in: 0.1...1) { if !$0, model.writing == nil { model.commit(tr("Modifier l’opacité")) } }
                .accessibilityLabel(tr("Opacité"))
        }
    }
    private var styleOpacity: some View { opacity(model.style.opacity) { var s = model.style; s.opacity = $0; model.setStyle(s, final: false) } }

    private func calloutButton(_ c: CalloutStyle) -> some View {
        let active = model.style.callout == c
        let name = switch c { case .bubble: tr("Pleine"); case .outline: tr("Contour"); case .leader: tr("Trait"); case .thought: tr("Pensée") }
        var sample = Annotation(kind: .callout, start: CGPoint(x: 50, y: 17), end: CGPoint(x: 16, y: 45), color: model.style.color, text: "Abc", fontSize: 11)
        sample.callout = c
        // Dessiné par le même code que l'image : l'aperçu ne peut pas mentir.
        let image = NSImage(size: NSSize(width: 88, height: 50), flipped: true) { _ in
            if let ctx = NSGraphicsContext.current?.cgContext { Renderer.draw(sample, in: ctx) }
            return true
        }
        return Button { var s = model.style; s.callout = c; model.setStyle(s) } label: {
            VStack(spacing: 2) {
                Image(nsImage: image)
                Text(name).font(.system(size: 11, weight: active ? .bold : .regular))
            }
            .padding(.vertical, 5).frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.canvas))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(active ? Theme.navy : Theme.line, lineWidth: active ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(active ? .isSelected : [])
    }

    private func section(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 12)).foregroundStyle(Theme.slate)
            content()
        }
    }
}

/// Vignette d'un style, dessinée par le même code que les captures.
@MainActor
enum Swatch {
    static let size = CGSize(width: 43, height: 32)
    private static let paper = make { ctx in ctx.setFillColor(CGColor(srgbRed: 0.93, green: 0.945, blue: 0.953, alpha: 1)); ctx.fill(CGRect(origin: .zero, size: size)) }
    /// Faux texte, pour que l'effet d'un floutage se voie.
    private static let lines = make { ctx in
        ctx.setFillColor(.white); ctx.fill(CGRect(origin: .zero, size: size))
        ctx.setFillColor(Theme.navyNS.cgColor)
        for (y, w) in [(5, 34), (12, 24), (19, 37), (26, 18)] { ctx.fill(CGRect(x: 3, y: y, width: w, height: 3)) }
    }

    private static func make(_ draw: (CGContext) -> Void) -> CGImage {
        let ctx = CGContext(data: nil, width: Int(size.width) * 2, height: Int(size.height) * 2, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: 2, y: 2)
        draw(ctx)
        return ctx.makeImage()!
    }

    /// Le même extrait sous chaque floutage, au milieu ; ses bords restent nets pour comparer.
    static func blur(_ m: BlurMode, _ color: RGBA) -> NSImage {
        let box = CGSize(width: 96, height: 50)
        let ctx = CGContext(data: nil, width: Int(box.width) * 2, height: Int(box.height) * 2, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(.white); ctx.fill(CGRect(x: 0, y: 0, width: box.width * 2, height: box.height * 2))
        var words = [("Marie Koné", RGBA.black, 14), ("06 12 34 56", .blue, 29)].map { t, c, y in
            var a = Annotation(kind: .text, start: CGPoint(x: 0, y: CGFloat(y) - 10), end: .zero, color: c, text: t, fontSize: 14)
            a.look = .plain
            return a
        }
        var zone = Annotation(kind: .pixelate, start: CGPoint(x: 22, y: 5), end: CGPoint(x: 96, y: 45), color: color)
        zone.blur = m; zone.strength = 0.3
        if m == .shade { zone.outside = true; zone.start = CGPoint(x: 4, y: 24); zone.end = CGPoint(x: 92, y: 45) }
        // Les mots font partie de l'image, comme dans une vraie capture.
        guard let blank = ctx.makeImage(), let page = Renderer.render(image: blank, scale: 2, state: EditState(annotations: words)) else { return NSImage(size: box) }
        words = [zone]
        return NSImage(cgImage: Renderer.render(image: page, scale: 2, state: EditState(annotations: words)) ?? page, size: box)
    }

    /// Aperçu d'un tampon, dessiné par le même code que l'image.
    static func stamp(_ s: Stamp, _ color: RGBA, _ size: CGSize, badge: Badge = .disc) -> NSImage {
        var a = Annotation(kind: .stamp, start: .zero, end: .zero, color: color)
        a.stamp = s; a.badge = badge
        let one = a.stamped(at: .zero, side: 1).frame, k = min((size.width - 8) / one.width, (size.height - 6) / one.height)
        let sample = a.stamped(at: CGPoint(x: size.width / 2, y: size.height / 2), side: k)
        return NSImage(size: size, flipped: true) { r in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setFillColor(CGColor(srgbRed: 0.955, green: 0.965, blue: 0.972, alpha: 1)); ctx.fill(r)
            Renderer.draw(sample, in: ctx)
            return true
        }
    }

    /// Aperçu d'un style rapide, dans la couleur en cours.
    static func quick(_ q: QuickStyle, _ style: Style) -> NSImage {
        let box = CGSize(width: 48, height: 36)
        var s = q.applied(to: style)
        s.lineWidth = q.kind == .arrow ? 2.5 : 3
        s.fontSize = s.rounded ? 13 : 14
        var a = Annotation(kind: q.kind, start: CGPoint(x: 8, y: 7), end: CGPoint(x: 40, y: 29))
        if q.kind == .arrow { a.start = CGPoint(x: 8, y: 28); a.end = CGPoint(x: 40, y: 8) }
        if q.kind == .text { a.text = "Abc" }
        a = s.applied(to: a)
        if q.kind == .text { let f = a.frame; a.start = CGPoint(x: (box.width - f.width) / 2, y: (box.height - f.height) / 2) }
        // Une couleur claire, ou des lettres bordées de blanc, se voient mieux sur un fond soutenu.
        let light = s.color.readableInk != .white
        let dark = q.kind == .text ? (s.look == .halo) != light && s.look != .label && s.look != .box || s.look == .plain && light : light
        let sample = a
        return NSImage(size: box, flipped: true) { r in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setFillColor(dark ? CGColor(srgbRed: 0.45, green: 0.54, blue: 0.60, alpha: 1) : CGColor(srgbRed: 0.955, green: 0.965, blue: 0.972, alpha: 1))
            ctx.fill(r)
            Renderer.draw(sample, in: ctx)
            return true
        }
    }

    static func image(_ kind: AnnotationKind, _ style: Style) -> NSImage {
        var s = style
        s.fontSize = max(8, min(13, style.fontSize * 0.6))
        var a = Annotation(kind: kind, start: CGPoint(x: 6, y: 6), end: CGPoint(x: 37, y: 26))
        switch kind {
        case .arrow: a.start = CGPoint(x: 7, y: 26); a.end = CGPoint(x: 36, y: 6); s.lineWidth = min(6, style.lineWidth)
        case .text: a.start = CGPoint(x: 6, y: 6); a.text = "Ab"
        case .callout: a.start = CGPoint(x: 25, y: 12); a.end = CGPoint(x: 6, y: 29); a.text = "A"
        case .number: a.start = CGPoint(x: 21.5, y: 16); a.text = "1"
        case .pen:
            s.lineWidth = max(1.5, min(9, style.lineWidth * 0.6))
            a.points = [(7, 21), (12, 10), (18, 21), (24, 10), (29, 20), (36, 11)].map { CGPoint(x: $0.0, y: $0.1) }
        case .loupe:
            s.lineWidth = min(2.5, style.lineWidth * 0.6)
            a.loupeSide = 21; a.start = CGPoint(x: 29, y: 13); a.end = CGPoint(x: 9, y: 23)
        case .pixelate where style.area == .brush:
            s.lineWidth = max(6, min(18, style.lineWidth * 0.35))
            a.points = [CGPoint(x: 9, y: 22), CGPoint(x: 18, y: 10), CGPoint(x: 26, y: 21), CGPoint(x: 35, y: 9)]
        default: break
        }
        let base = kind == .pixelate || kind == .loupe ? lines : paper
        let out = Renderer.render(image: base, scale: 2, state: EditState(annotations: [s.applied(to: a)])) ?? base
        return NSImage(cgImage: out, size: size)
    }
}

private struct Tray: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tr("Captures récentes")).font(.system(size: 13, weight: .bold)).padding(.horizontal, 14)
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

struct LibraryView: View {
    @ObservedObject var model: AppModel
    let capture: (CaptureMode) -> Void
    @ViewState private var search = ""
    @ViewState private var onlyFavorites = false
    @ViewState private var picking: Picking
    /// Captures cochées, ou `nil` hors du mode sélection.
    private var picked: Set<UUID>? { picking.ids }
    /// Captures dont on demande de confirmer la suppression.
    @ViewState private var doomed: Set<UUID>?
    @FocusState private var searching: Bool
    /// Cadre en train d'être tracé.
    @ViewState private var band: CGRect?
    @ViewState private var places = CellPlaces()
    /// Dossier montré.
    @ViewState private var place: Place
    enum Place: Hashable { case all, loose, folder(String) }
    /// Captures à mettre dans un nouveau dossier, ou dossier à renommer, pendant qu'on demande le nom.
    @ViewState private var filing: Set<UUID>?
    @ViewState private var renamed: String?
    @ViewState private var folderName = ""
    @ViewState private var guide: GuideDraft?
    private struct GuideDraft: Identifiable { let id = UUID(), steps: [UUID] }

    init(model: AppModel, capture: @escaping (CaptureMode) -> Void, picked: Set<UUID>? = nil, place: Place = .all) {
        self.model = model; self.capture = capture
        _picking = ViewState(initialValue: Picking(ids: picked)); _place = ViewState(initialValue: place)
    }

    private func delete(_ ids: Set<UUID>) { if ids.count == 1 { model.delete(ids); picking.stop() } else if !ids.isEmpty { doomed = ids } }
    static func question(favorites: Int) -> String {
        tr("Vous pourrez les retrouver dans la corbeille du Mac.") + (favorites == 0 ? "" : favorites == 1 ? tr(" L’une d’elles est un favori.") : tr(" \(favorites) d’entre elles sont des favoris."))
    }

    /// Un dossier vidé n'existe plus : on montre alors tout.
    private var here: Place { if case .folder(let f) = place, !model.folders.contains(f) { .all } else if place == .loose, model.folders.isEmpty { .all } else { place } }
    private func shows(_ r: CaptureRecord) -> Bool {
        switch here {
        case .all: true
        case .loose: r.project == nil
        case .folder(let f): r.project == f
        }
    }

    private var folderBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chip(tr("Toutes"), "square.grid.2x2", .all, model.captures.count)
                ForEach(model.folders, id: \.self) { f in
                    chip(f, "folder", .folder(f), model.captures.filter { $0.project == f }.count).contextMenu {
                        Button(tr("Renommer le dossier…")) { folderName = f; renamed = f }
                        // Les captures restent dans la bibliothèque.
                        Button(tr("Retirer le dossier, garder les captures")) { model.renameFolder(f, to: nil) }
                    }
                }
                let loose = model.captures.filter { $0.project == nil }.count
                if loose > 0 { chip(tr("Sans dossier"), "tray", .loose, loose) }
            }
            .padding(1)
        }
    }
    private func chip(_ name: String, _ icon: String, _ p: Place, _ n: Int) -> some View {
        let on = here == p
        return Button { place = p } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                Text(name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text("\(n)").font(.system(size: 12)).opacity(0.75)
            }
            .padding(.horizontal, 11).frame(height: 30).foregroundStyle(on ? .white : Theme.navy)
            .background(RoundedRectangle(cornerRadius: 6).fill(on ? Theme.navy : .clear))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? Theme.navy : Theme.line)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("\(name), \(n)").accessibilityAddTraits(on ? .isSelected : [])
    }
    private func ask(_ ids: Set<UUID>) { folderName = ""; filing = ids }

    private var days: [(Date, [CaptureRecord])] {
        let q = search.trimmingCharacters(in: .whitespaces)
        let found = model.captures.filter { shows($0) && (!onlyFavorites || $0.isFavorite) && (q.isEmpty || model.matches($0, q)) }
        return Dictionary(grouping: found) { Calendar.current.startOfDay(for: $0.createdAt) }.sorted { $0.key > $1.key }
    }

    /// Toujours visible en bas, même dans une longue bibliothèque.
    private func pickBar(_ ids: Set<UUID>) -> some View {
        HStack(spacing: 8) {
            Text(ids.isEmpty ? tr("Cliquez sur les images, ou tracez un cadre autour") : ids.count == 1 ? tr("1 image choisie") : tr("\(ids.count) images choisies"))
                .font(.system(size: 13, weight: .semibold))
            if let w = model.work { ProgressView().controlSize(.small); Text(w).font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.slate).lineLimit(1) }
            Spacer()
            Button { model.copy(ids) } label: { Label(tr("Copier"), systemImage: "doc.on.doc") }
                .buttonStyle(BoxButton()).disabled(ids.isEmpty || model.work != nil).help(tr("Copier les images choisies (⌘C)"))
            Button { model.export(ids) } label: { Label(tr("Exporter…"), systemImage: "square.and.arrow.up") }
                .buttonStyle(BoxButton()).disabled(ids.isEmpty || model.work != nil).help(tr("Exporter les images choisies dans un dossier"))
            Menu {
                FolderMenu(model: model, ids: ids, ask: ask) { picking.stop() }
            } label: { Label(tr("Dossier"), systemImage: "folder") }
                .menuStyle(.button).buttonStyle(BoxButton()).fixedSize().disabled(ids.isEmpty).help(tr("Ranger dans un dossier, par client ou par projet"))
            Menu {
                Button { guide = GuideDraft(steps: model.inOrder(ids)) } label: { Label(tr("Guide PDF, une étape par image…"), systemImage: "list.number") }
                Button { model.gather(ids); picking.stop() } label: { Label(tr("Plan de travail, de 2 à \(Montage.most) images"), systemImage: "rectangle.3.group") }
                    .disabled(!(2...Montage.most).contains(ids.count))
                Button { model.compare(ids); picking.stop() } label: { Label(tr("Avant / après, avec 2 images"), systemImage: "rectangle.split.2x1") }
                    .disabled(ids.count != 2)
            } label: { Label(tr("Réunir"), systemImage: "rectangle.3.group") }
                .menuStyle(.button).buttonStyle(BoxButton()).fixedSize().disabled(ids.isEmpty).help(tr("Guide PDF, plan de travail ou avant / après"))
            Button { delete(ids) } label: { Label(ids.count > 1 ? tr("Supprimer (\(ids.count))") : tr("Supprimer"), systemImage: "trash") }
                .buttonStyle(BoxButton(filled: true)).disabled(ids.isEmpty || model.work != nil).help(tr("Mettre à la corbeille du Mac (⌘⌫)"))
                .keyboardShortcut(searching ? nil : KeyboardShortcut(.delete))
            Button(tr("Annuler")) { picking.stop() }.buttonStyle(BoxButton()).keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 18).frame(height: 52).background(Theme.canvas).overlay(alignment: .top) { Divider() }
    }

    var body: some View {
        let days = days, order = days.flatMap { $0.1.map(\.id) }
        if model.captures.isEmpty {
            VStack(spacing: 12) {
                Text(tr("Aucune capture pour l’instant")).font(.system(size: 20, weight: .bold))
                Text(tr("Votre première capture apparaîtra ici. Les raccourcis se règlent dans Options."))
                    .foregroundStyle(Theme.slate).multilineTextAlignment(.center).frame(maxWidth: 420)
                Button { capture(.interactive) } label: { Label(tr("Faire une capture"), systemImage: "viewfinder") }.buttonStyle(BoxButton(filled: true))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            // La barre est à côté du défilement, pas dessus : un clic sur elle ne doit pas servir de départ à un cadre.
            VStack(spacing: 0) {
            GeometryReader { room in ScrollView {
                let layout = [AnyHashable(order), AnyHashable(room.size.width)].hashValue
                VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 8) {
                        TextField(tr("Rechercher un titre, une application ou un mot dans l’image"), text: $search).textFieldStyle(.roundedBorder).frame(maxWidth: 400).focused($searching)
                        Button { onlyFavorites.toggle() } label: { Label(tr("Favoris"), systemImage: onlyFavorites ? "star.fill" : "star") }
                            .buttonStyle(BoxButton()).accessibilityAddTraits(onlyFavorites ? .isSelected : [])
                        Spacer()
                        if let ids = picked {
                            let all = Set(order), full = !all.isEmpty && ids == all
                            Button { picking.ids = full ? [] : all } label: { Label(full ? tr("Ne rien choisir") : tr("Tout choisir"), systemImage: full ? "circle" : "checkmark.circle.fill") }
                                .buttonStyle(BoxButton()).disabled(all.isEmpty).help(tr("Les images montrées (⌘A)"))
                                .keyboardShortcut(searching ? nil : KeyboardShortcut("a")) // dans la recherche, ⌘A choisit le texte
                        } else {
                            Button { picking.ids = [] } label: { Label(tr("Sélectionner"), systemImage: "checkmark.circle") }.buttonStyle(BoxButton())
                                .help(tr("Choisir plusieurs images. Vous pouvez aussi tracer un cadre autour, depuis un espace vide."))
                        }
                    }
                    if !model.folders.isEmpty { folderBar }
                    if days.isEmpty {
                        Text(!search.isEmpty ? tr("Aucune capture ne correspond à « \(search) ».") : here != .all ? tr("Aucun favori ici.") : tr("Aucun favori. Survolez une capture et cliquez sur l’étoile.")).foregroundStyle(Theme.slate)
                    }
                }
                .padding([.horizontal, .top], 18)
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(days, id: \.0) { day, items in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(Self.name(day)).font(.system(size: 15, weight: .bold))
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 16)], alignment: .leading, spacing: 18) {
                                ForEach(items) { rec in
                                    Cell(model: model, rec: rec, width: 210, height: 130, inLibrary: true, picked: picked.map { $0.contains(rec.id) }, many: picked ?? [], ask: ask, delete: delete) {
                                        picking.click(rec.id, $0, order: order)
                                    }
                                    .placed(rec.id, in: places, layout: layout)
                                }
                            }
                        }
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(BandArea(places: places, layout: layout, picked: picked, band: { r, ids in band = r; picking.band(ids, done: r == nil) },
                                     click: { _ = picking.click($0, $1, order: order) }))
                .overlay(alignment: .topLeading) {
                    if let b = band {
                        Rectangle().fill(Theme.blue.opacity(0.15)).overlay(Rectangle().strokeBorder(Theme.blue, lineWidth: 1))
                            .frame(width: b.width, height: b.height).offset(x: b.minX, y: b.minY).allowsHitTesting(false)
                    }
                }
                .coordinateSpace(.named("grille"))
                }
                .frame(minHeight: room.size.height, alignment: .top)
            } }
            if let ids = picked { pickBar(ids) }
            }
            .onChange(of: order) { _, shown in picking.keep(shown) }
            .onChange(of: picked, initial: true) { _, now in model.chosen = now ?? [] }
            .onDisappear { model.chosen = [] }
            .alert(tr("Supprimer \(doomed?.count ?? 0) images ?"), isPresented: Binding(get: { doomed != nil }, set: { if !$0 { doomed = nil } })) {
                Button(tr("Supprimer"), role: .destructive) { if let ids = doomed { model.delete(ids); picking.stop() } }
                Button(tr("Annuler"), role: .cancel) {}
            } message: { Text(Self.question(favorites: model.captures.filter { $0.isFavorite && doomed?.contains($0.id) == true }.count)) }
            .alert(tr("Nouveau dossier"), isPresented: Binding(get: { filing != nil }, set: { if !$0 { filing = nil } })) {
                TextField(tr("Nom du client ou du projet"), text: $folderName)
                Button(tr("Créer")) { if let ids = filing { model.file(ids, in: folderName); picking.stop() } }
                Button(tr("Annuler"), role: .cancel) {}
            }
            .alert(tr("Renommer le dossier"), isPresented: Binding(get: { renamed != nil }, set: { if !$0 { renamed = nil } })) {
                TextField(tr("Nom du dossier"), text: $folderName)
                Button(tr("Renommer")) {
                    guard let old = renamed, !folderName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                    let one = model.captures.first { $0.project == old }?.id
                    model.renameFolder(old, to: folderName)
                    if place == .folder(old), let now = model.captures.first(where: { $0.id == one })?.project { place = .folder(now) }
                }
                Button(tr("Annuler"), role: .cancel) {}
            }
            .sheet(item: $guide) { d in GuideSheet(model: model, steps: d.steps) { guide = nil; picking.stop() } }
        }
    }

    private static func name(_ day: Date) -> String {
        let f = DateFormatter()
        f.locale = Language.locale
        f.dateStyle = .full
        f.doesRelativeDateFormatting = true
        let s = f.string(from: day)
        return s.prefix(1).uppercased() + s.dropFirst()
    }
}

/// Choix d'un dossier, dans un menu.
private struct FolderMenu: View {
    @ObservedObject var model: AppModel
    let ids: Set<UUID>
    let ask: (Set<UUID>) -> Void
    var done: () -> Void = {}

    var body: some View {
        let homes = Set(model.captures.filter { ids.contains($0.id) }.map(\.project))
        ForEach(model.folders, id: \.self) { f in
            Button { model.file(ids, in: f); done() } label: { if homes == [f] { Label(f, systemImage: "checkmark") } else { Text(f) } }
        }
        if !model.folders.isEmpty { Divider() }
        Button(tr("Nouveau dossier…")) { ask(ids) }
        if homes.contains(where: { $0 != nil }) { Button(tr("Sortir du dossier")) { model.file(ids, in: nil); done() } }
    }
}

private struct Cell: View {
    @ObservedObject var model: AppModel
    let rec: CaptureRecord
    let width: CGFloat, height: CGFloat
    var inLibrary = false
    /// Cochée ou non en mode sélection, `nil` sinon.
    var picked: Bool?
    /// Toutes les images cochées.
    var many: Set<UUID> = []
    /// Demande le nom d'un nouveau dossier.
    var ask: (Set<UUID>) -> Void = { _ in }
    var delete: (Set<UUID>) -> Void = { _ in }
    /// Clic avec ces touches ; `false` : l'image s'ouvre.
    var click: (NSEvent.ModifierFlags) -> Bool = { _ in false }
    @ViewState private var hovering = false
    @ViewState private var renaming = false
    @ViewState private var name = ""

    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private func corner(_ icon: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.navy).frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 6).fill(.white))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(name).accessibilityLabel(name)
    }

    var body: some View {
        Button { if !click(NSEvent.modifierFlags) { model.open(rec.id) } } label: {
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
        .accessibilityAddTraits(picked == true ? .isSelected : [])
        .overlay(alignment: .topTrailing) {
            if let picked {
                Image(systemName: picked ? "checkmark.circle.fill" : "circle").font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(picked ? Theme.deepRed : Theme.slate).background(Circle().fill(.white)).padding(8).allowsHitTesting(false)
            } else if inLibrary, hovering {
                HStack(spacing: 4) {
                    corner("checkmark.circle", tr("Choisir, pour en prendre plusieurs")) { _ = click(.command) }
                    corner("trash", tr("Mettre à la corbeille")) { model.delete(rec.id) }
                }
                .padding(6)
            }
        }
        .overlay(alignment: .topLeading) {
            if inLibrary, picked == nil, hovering || rec.isFavorite {
                Button { model.toggleFavorite(rec.id) } label: {
                    Image(systemName: rec.isFavorite ? "star.fill" : "star").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(rec.isFavorite ? Theme.deepRed : Theme.navy).frame(width: 28, height: 28)
                        .background(RoundedRectangle(cornerRadius: 6).fill(.white))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).padding(6).help(rec.isFavorite ? tr("Retirer des favoris") : tr("Ajouter aux favoris"))
                .accessibilityLabel(rec.isFavorite ? tr("Retirer des favoris") : tr("Ajouter aux favoris"))
            }
        }
        .onHover { hovering = $0 }
        .onDrag { model.dragItem(rec) }
        .contextMenu {
            if picked == true, many.count > 1 {
                Section(tr("\(many.count) images choisies")) {
                    Button(tr("Copier les images")) { model.copy(many) }.disabled(model.work != nil)
                    Button(tr("Exporter les images…")) { model.export(many) }.disabled(model.work != nil)
                    Button(model.allFavorites(many) ? tr("Retirer des favoris") : tr("Ajouter aux favoris")) { model.toggleFavorites(many) }
                    Menu(tr("Dossier")) { FolderMenu(model: model, ids: many, ask: ask) }
                    Button(tr("Supprimer les images"), role: .destructive) { delete(many) }.disabled(model.work != nil)
                }
            } else { menu }
        }
        .alert(tr("Renommer la capture"), isPresented: $renaming) {
            TextField(tr("Titre"), text: $name)
            Button(tr("Renommer")) { model.rename(rec.id, to: name) }
            Button(tr("Annuler"), role: .cancel) {}
        }
    }

    @ViewBuilder private var menu: some View {
            Button(tr("Ouvrir dans l’éditeur")) { model.open(rec.id) }
            Button(tr("Copier l’image")) { model.copy(rec.id) }
            Button(tr("Copier le texte")) { model.copyText(rec.id) }
            Button(rec.isFavorite ? tr("Retirer des favoris") : tr("Ajouter aux favoris")) { model.toggleFavorite(rec.id) }
            Button(tr("Exporter…")) { model.export(rec.id) }
            Button(tr("Épingler à l’écran")) { model.pin(rec.id) }
            if model.canPlace(rec.id) { Button(tr("Poser sur l’image ouverte")) { model.place(rec.id) } }
            Button(tr("Renommer…")) { name = rec.title; renaming = true }
            if inLibrary { Menu(tr("Dossier")) { FolderMenu(model: model, ids: [rec.id], ask: ask) } }
            Divider()
            if model.hides(rec) { Button(tr("Effacer l’original…")) { model.askErase(rec.id) } }
            Button(tr("Mettre à la corbeille"), role: .destructive) { model.delete(rec.id) }
    }
}

struct Thumb: View {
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
