import AppKit
import OneShootCore
import SwiftUI

/// Panneau sous l'icône de la barre de menus. Il ne passe pas OneShoot au premier plan : l'app en cours reste devant, prête à être capturée.
/// Une fois déplacé, il devient un widget : il reste ouvert, revient après chaque capture et se rouvre à la même place.
@MainActor
final class CapturePanel: NSObject, NSWindowDelegate, ObservableObject {
    static let size = CGSize(width: 580, height: 484)
    private static let key = "placeWidget"
    private(set) var panel: NSPanel?
    /// Vrai une fois déplacé par l'utilisateur.
    @Published private(set) var free: Bool
    private var icon = CGRect.zero, screen = CGRect.zero
    private var outside: Any?
    private var closed: () -> Void = {}
    private var changed: (Bool) -> Void = { _ in }
    private let defaults: UserDefaults
    /// Remplacé dans les essais, pour ne rien afficher.
    var reveal: (NSPanel, _ key: Bool) -> Void = { p, key in if key { p.makeKeyAndOrderFront(nil) } else { p.orderFrontRegardless() } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        free = defaults.string(forKey: Self.key) != nil
    }

    private final class KeyPanel: NSPanel {
        override var canBecomeKey: Bool { true }
        var escape: () -> Void = {}
        override func cancelOperation(_ sender: Any?) { escape() }
    }

    /// Centré sous l'icône, sans dépasser de l'écran.
    static func place(under icon: CGRect, on screen: CGRect) -> CGRect {
        CGRect(origin: CGPoint(x: max(screen.minX + 8, min(screen.maxX - size.width - 8, icon.midX - size.width / 2)), y: icon.minY - size.height - 6), size: size)
    }
    /// Ramené en entier dans l'écran où il est le plus visible, ou le plus proche si son écran a été débranché.
    static func inside(_ f: CGRect, screens: [CGRect]) -> CGRect {
        func shared(_ s: CGRect) -> CGFloat { let i = s.intersection(f); return i.isNull ? 0 : i.width * i.height }
        func far(_ s: CGRect) -> CGFloat { hypot(s.midX - f.midX, s.midY - f.midY) }
        guard let s = screens.max(by: { (shared($0), -far($0)) < (shared($1), -far($1)) }) else { return f }
        return CGRect(x: max(s.minX, min(s.maxX - f.width, f.minX)), y: min(s.maxY - f.height, max(s.minY, f.minY)), width: f.width, height: f.height)
    }

    /// Depuis la fenêtre de OneShoot : ouvert, il se ferme ; sinon il s'ouvre en widget, à sa dernière place ou en haut de la fenêtre.
    func launch(model: AppModel, over window: CGRect, under icon: CGRect, on screen: CGRect, actions: CapturePanelView.Actions) {
        if panel == nil, !free {
            let f = Self.inside(CGRect(x: window.minX + 14, y: window.maxY - 90 - Self.size.height, width: Self.size.width, height: Self.size.height), screens: NSScreen.screens.map(\.visibleFrame))
            defaults.set(NSStringFromPoint(f.origin), forKey: Self.key)
            free = true
        }
        toggle(model: model, under: icon, on: screen, actions: actions)
    }

    func toggle(model: AppModel, under icon: CGRect, on screen: CGRect, actions: CapturePanelView.Actions) {
        if panel != nil { close(); return }
        self.icon = icon; self.screen = screen
        let p = KeyPanel(contentRect: startFrame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true
        p.isReleasedWhenClosed = false; p.hidesOnDeactivate = false
        p.canHide = false // il reste là quand la fenêtre de OneShoot s'efface
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.appearance = NSAppearance(named: .aqua)
        p.escape = { [weak self] in self?.close() }
        p.delegate = self
        p.contentView = FirstClickView(rootView: CapturePanelView(model: model, keys: model.shortcuts, holder: self, actions: actions.closing { [weak self] in self?.closeIfAttached() }))
        panel = p
        settle()
        reveal(p, true)
        // Tant qu'un raccourci s'enregistre, aucun raccourci de capture ne marche : fermer le panneau y met fin.
        closed = { model.shortcuts.stopRecording() }
        closed()
        changed = { model.widgetOpen = $0 }
        changed(true)
    }
    private var startFrame: CGRect {
        guard free, let t = defaults.string(forKey: Self.key) else { return Self.place(under: icon, on: screen) }
        return Self.inside(CGRect(origin: NSPointFromString(t), size: Self.size), screens: NSScreen.screens.map(\.visibleFrame))
    }

    /// Attaché, il se ferme au premier clic ailleurs ; libre, il reste au-dessus des fenêtres.
    private func settle() {
        panel?.level = free ? .floating : .statusBar
        if let outside { NSEvent.removeMonitor(outside) }
        outside = free ? nil : NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeIfAttached() }
        }
    }

    /// Lâché après un déplacement : sa place est gardée.
    func dropped() {
        guard let p = panel else { return }
        p.setFrame(Self.inside(p.frame, screens: NSScreen.screens.map(\.visibleFrame)), display: true)
        defaults.set(NSStringFromPoint(p.frame.origin), forKey: Self.key)
        guard !free else { return }
        free = true
        settle()
    }
    /// Retour sous l'icône, comme au départ.
    func attach() {
        defaults.removeObject(forKey: Self.key)
        free = false
        panel?.setFrame(startFrame, display: true)
        settle()
    }

    /// Le temps d'une capture, le widget s'efface ; le panneau attaché se ferme.
    func suspend() {
        guard free, let p = panel else { close(); return }
        closed()
        p.orderOut(nil)
    }
    func resume() { if free, let p = panel, !p.isVisible { reveal(p, false) } }

    func closeIfAttached() { if !free { close() } }
    func close() {
        guard let p = panel else { return }
        panel = nil
        if let outside { NSEvent.removeMonitor(outside) }
        outside = nil
        p.orderOut(nil)
        closed()
        changed(false)
    }

    func windowDidResignKey(_ n: Notification) { if free { closed() } else { close() } }
}

/// Barre du haut : la tenir déplace le widget.
private struct DragHandle: NSViewRepresentable {
    let dropped: () -> Void
    final class Grip: NSView {
        var dropped: () -> Void = {}
        private var from = CGPoint.zero, origin = CGPoint.zero, moved = false
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func mouseDown(with e: NSEvent) { from = NSEvent.mouseLocation; origin = window?.frame.origin ?? .zero; moved = false }
        override func mouseDragged(with e: NSEvent) {
            let p = NSEvent.mouseLocation
            // Un clic qui tremble ne détache pas le panneau.
            guard moved || hypot(p.x - from.x, p.y - from.y) > 4 else { return }
            moved = true
            window?.setFrameOrigin(CGPoint(x: origin.x + p.x - from.x, y: origin.y + p.y - from.y))
        }
        override func mouseUp(with e: NSEvent) { if moved { moved = false; dropped() } }
    }
    func makeNSView(context: Context) -> Grip { let v = Grip(); v.dropped = dropped; return v }
    func updateNSView(_ v: Grip, context: Context) { v.dropped = dropped }
}

struct CapturePanelView: View {
    struct Actions {
        var capture: (Recipe) -> Void
        var open: () -> Void
        var quit: () -> Void
        var record: (CaptureMode) -> Void = { _ in }

        /// Chaque action referme d'abord le panneau.
        func closing(_ close: @escaping () -> Void) -> Actions {
            Actions(capture: { close(); capture($0) }, open: { close(); open() }, quit: { close(); quit() }, record: { close(); record($0) })
        }
    }
    @ObservedObject var model: AppModel
    @ObservedObject var keys: Shortcuts
    @ObservedObject var holder: CapturePanel
    let actions: Actions
    /// Préréglage dont on écrit le nom.
    @ViewState var renaming: UUID?
    @ViewState private var name = ""
    @FocusState private var naming: Bool

    /// Poignée, fermeture, et retour sous l'icône une fois déplacé.
    private var bar: some View {
        ZStack {
            DragHandle { holder.dropped() }.help(tr("Glissez pour déplacer le widget"))
            Capsule().fill(Theme.slate.opacity(0.45)).frame(width: 44, height: 5).allowsHitTesting(false)
            HStack {
                Button { holder.close() } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).frame(width: 28, height: 28).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help(tr("Fermer")).accessibilityLabel(tr("Fermer le widget"))
                Spacer()
                if holder.free {
                    Button { holder.attach() } label: { Label(tr("Remettre sous l’icône"), systemImage: "menubar.arrow.up.rectangle").font(.system(size: 12, weight: .semibold)).frame(height: 28).contentShape(Rectangle()) }
                        .buttonStyle(.plain).help(tr("Le widget reprend sa place sous la barre de menus"))
                }
            }
            .padding(.horizontal, 10)
        }
        .frame(height: 28).background(Theme.canvas)
    }

    /// Réglages d'une capture d'image.
    private var photo: some View {
        HStack(alignment: .center, spacing: 22) {
            VStack(alignment: .leading, spacing: 12) {
                row(tr("Capturer")) { Picker(tr("Capturer"), selection: $model.mode) { ForEach(CaptureMode.allCases, id: \.self) { Text($0.label).tag($0) } } }
                row(tr("Copier")) { Picker(tr("Copier"), selection: $model.copies) { ForEach(Copies.allCases, id: \.self) { Text($0.label).tag($0) } } }
                row(tr("Fond")) {
                    Picker(tr("Fond"), selection: $model.effect) {
                        Text(tr("Aucun")).tag(Backdrop.Tint?.none)
                        ForEach(Backdrop.Tint.allCases, id: \.self) { Text($0.label).tag(Backdrop.Tint?.some($0)) }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 13) {
                toggle(tr("Ouvrir l’éditeur"), Binding(get: { !model.useVignette }, set: { model.useVignette = !$0 }))
                    .help(tr("Sinon, une petite vignette s’affiche en bas de l’écran"))
                toggle(tr("Pointeur de la souris"), $model.showPointer)
                HStack(spacing: 6) {
                    Menu(tr("Minuteur : \(model.timer.seconds) s")) { ForEach(CaptureTimer.choices, id: \.self) { n in Button(tr("\(n) secondes")) { model.timer = CaptureTimer(on: true, seconds: n) } } }
                        .menuStyle(.borderlessButton).tint(Theme.navy).fixedSize()
                    Spacer(minLength: 0)
                    Toggle(tr("Minuteur"), isOn: $model.timer.on).toggleStyle(.switch).controlSize(.small).labelsHidden()
                }
            }
            .frame(width: 180)
            VStack(spacing: 6) {
                Button { actions.capture(model.recipe) } label: {
                    VStack(spacing: 3) {
                        Image(systemName: model.timer.on ? "timer" : "camera.viewfinder").font(.system(size: 24, weight: .medium))
                        Text(tr("Capturer")).font(.system(size: 13, weight: .bold))
                    }
                    .foregroundStyle(.white).frame(width: 92, height: 92).background(Circle().fill(Theme.deepRed))
                        .overlay(Circle().strokeBorder(Theme.blue, lineWidth: 2)).contentShape(Circle())
                }
                .buttonStyle(.plain).keyboardShortcut(renaming == nil && keys.recording == nil ? .defaultAction : nil)
                Text(keys.label(model.mode.command) ?? " ").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.slate)
            }
        }
        .padding(.horizontal, 18).frame(height: 146)
    }

    var body: some View {
        VStack(spacing: 0) {
            bar
            PanelTop(videos: model.videos, keys: keys, record: actions.record, typing: renaming != nil) { photo }
            Divider()
            HStack(spacing: 8) {
                Text(tr("Préréglages d’image")).font(.system(size: 14, weight: .bold))
                Button { if let p = model.addPreset() { edit(p) } } label: { Label(tr("Garder ces réglages"), systemImage: "plus") }.buttonStyle(BoxButton())
                    .disabled(model.presets.count >= Preset.most).help(tr("Enregistre les choix du haut sous un nom"))
                Spacer()
                Button(action: actions.open) { Label(tr("Ouvrir OneShoot"), systemImage: "macwindow") }.buttonStyle(BoxButton())
                Button(action: actions.quit) { Image(systemName: "power") }.buttonStyle(BoxButton()).help(tr("Quitter OneShoot")).accessibilityLabel(tr("Quitter OneShoot"))
            }
            .padding(.horizontal, 18).frame(height: 52)
            if let m = keys.message ?? (keys.recording == nil ? nil : tr("Appuyez sur la nouvelle combinaison. ⌫ retire le raccourci, Échap annule.")) {
                Text(m).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.deepRed).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18).padding(.bottom, 8)
            }
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(model.presets) { p in line(p) }
                    if model.presets.isEmpty {
                        Text(tr("Choisissez vos réglages en haut, puis « Garder ces réglages » pour les retrouver ici."))
                            .font(.system(size: 13)).foregroundStyle(Theme.slate).padding(.top, 24)
                    }
                }
                .padding(.horizontal, 18).padding(.vertical, 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.canvas)
        }
        .frame(width: CapturePanel.size.width, height: CapturePanel.size.height)
        .foregroundStyle(Theme.navy).tint(Theme.deepRed).background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line))
        .environment(\.colorScheme, .light)
        .onDisappear { keys.stopRecording() }
    }

    private func row(_ name: String, @ViewBuilder _ picker: () -> some View) -> some View {
        HStack(spacing: 8) {
            Text(name).font(.system(size: 13)).frame(width: 62, alignment: .leading)
            picker().labelsHidden().pickerStyle(.menu).frame(width: 160, alignment: .leading)
        }
    }
    private func toggle(_ name: String, _ on: Binding<Bool>) -> some View {
        HStack(spacing: 6) {
            Text(name).font(.system(size: 13))
            Spacer(minLength: 0)
            Toggle(name, isOn: on).toggleStyle(.switch).controlSize(.small).labelsHidden()
        }
    }

    private func edit(_ p: Preset) { name = p.name; renaming = p.id }
    private func endRenaming() { if let renaming { model.renamePreset(renaming, to: name) }; renaming = nil }

    private func line(_ p: Preset) -> some View {
        let command = Command.preset(p.id), active = keys.recording == command
        return HStack(spacing: 10) {
            if renaming == p.id {
                TextField(tr("Nom"), text: $name).textFieldStyle(.roundedBorder).focused($naming).onSubmit(endRenaming).onAppear { naming = true }
                Button("OK", action: endRenaming).buttonStyle(BoxButton())
            } else {
                Button { actions.capture(p.recipe) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: p.recipe.copies == .text ? "text.viewfinder" : p.recipe.mode.symbol).font(.system(size: 15, weight: .medium)).frame(width: 22)
                        Text(p.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .frame(maxHeight: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(tr("Capturer avec ce préréglage"))
                Button { active ? keys.stopRecording() : keys.record(command) } label: {
                    Text(active ? tr("Appuyez…") : keys.label(command) ?? tr("+ Raccourci")).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        .foregroundStyle(active ? .white : keys.label(command) == nil ? Theme.slate : Theme.navy).frame(width: 96, height: 26)
                        .background(RoundedRectangle(cornerRadius: 5).fill(active ? Theme.navy : Theme.canvas)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(tr("Raccourci pour \(p.name) : \(keys.label(command) ?? tr("aucun"))"))
                Menu {
                    Button(tr("Renommer")) { edit(p) }
                    Button(tr("Remplacer par les réglages du haut")) { model.replacePreset(p.id) }
                    Button(tr("Reprendre ces réglages en haut")) { model.recipe = p.recipe }
                    Divider()
                    Button(tr("Supprimer")) { model.removePreset(p.id) }
                } label: { Image(systemName: "ellipsis.circle").font(.system(size: 15)) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).tint(Theme.navy).frame(width: 26).accessibilityLabel(tr("Actions pour \(p.name)"))
            }
        }
        .padding(.horizontal, 10).frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 7).fill(.white)).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.line))
    }
}

/// Haut du widget : image ou vidéo, chacune avec ses réglages.
private struct PanelTop<Photo: View>: View {
    @ObservedObject var videos: VideoModel
    @ObservedObject var keys: Shortcuts
    let record: (CaptureMode) -> Void
    let typing: Bool
    @ViewBuilder let photo: Photo
    private var take: VideoModel.Take? { videos.take }
    private var onlySound: Bool { take != nil && take?.image == nil }

    var body: some View {
        VStack(spacing: 0) {
            Picker(tr("Capturer"), selection: Binding(get: { videos.options.widget == true }, set: { videos.options.widget = $0 })) { Text(tr("Image")).tag(false); Text(tr("Vidéo")).tag(true) }
                .pickerStyle(.segmented).labelsHidden().frame(width: 220).padding(.top, 8)
            if videos.options.widget == true { film } else { photo }
        }
        .frame(height: 182)
    }

    private var film: some View {
        HStack(alignment: .center, spacing: 22) {
            VStack(alignment: .leading, spacing: 12) {
                row(tr("Filmer")) {
                    Picker(tr("Filmer"), selection: Binding(get: { videos.options.whole == true }, set: { videos.options.whole = $0 })) { Text(tr("Zone ou fenêtre")).tag(false); Text(tr("Écran entier")).tag(true) }
                        .pickerStyle(.menu).labelsHidden()
                }
                .disabled(onlySound)
                row(tr("Images")) {
                    Picker(tr("Images par seconde"), selection: $videos.options.fps) { Text(tr("30 par seconde")).tag(30); Text(tr("60 par seconde")).tag(60) }.pickerStyle(.menu).labelsHidden()
                }
                .disabled(onlySound)
                row(tr("Sur")) { if videos.record == nil { Text(tr("Une nouvelle vidéo")).font(.system(size: 13)).padding(.leading, 8) } else { TargetMenu(videos: videos) } }
            }
            VStack(alignment: .leading, spacing: 11) {
                option(tr("Son du Mac"), take?.system != nil || onlySound ? .constant(take?.system != nil) : $videos.options.system).disabled(take?.system != nil || onlySound)
                option(tr("Micro"), take?.mic != nil || onlySound ? .constant(take?.mic != nil) : $videos.options.mic).disabled(take?.mic != nil || onlySound)
                option(tr("Pointeur et clics"), Binding(get: { videos.options.pointer }, set: { videos.options.pointer = $0; videos.options.clicks = $0 })).disabled(onlySound)
                option(tr("Décompte de 3 s"), $videos.options.countdown)
            }
            .frame(width: 180)
            VStack(spacing: 6) {
                Button { record(videos.options.mode) } label: {
                    VStack(spacing: 3) {
                        Image(systemName: videos.recording ? "stop.fill" : onlySound ? "mic.fill" : "record.circle").font(.system(size: 24, weight: .medium))
                        Text(videos.recording ? tr("Terminer") : tr("Enregistrer")).font(.system(size: 12, weight: .bold))
                    }
                    .foregroundStyle(.white).frame(width: 92, height: 92).background(Circle().fill(Theme.deepRed))
                    .overlay(Circle().strokeBorder(Theme.blue, lineWidth: 2)).contentShape(Circle())
                }
                .buttonStyle(.plain).keyboardShortcut(!typing && keys.recording == nil ? .defaultAction : nil)
                Text(keys.label(.record) ?? " ").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.slate)
            }
        }
        .padding(.horizontal, 18).frame(height: 146)
    }
    private func row(_ name: String, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 8) {
            Text(name).font(.system(size: 13)).frame(width: 62, alignment: .leading)
            content().frame(width: 160, alignment: .leading)
        }
    }
    private func option(_ name: String, _ on: Binding<Bool>) -> some View {
        HStack(spacing: 6) {
            Text(name).font(.system(size: 13))
            Spacer(minLength: 0)
            Toggle(name, isOn: on).toggleStyle(.switch).controlSize(.small).labelsHidden()
        }
    }
}
