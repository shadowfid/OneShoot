import AppKit
import Combine
import OneShootCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private var model: AppModel!
    private var window: NSWindow!
    private var statusItem: NSStatusItem!
    private var capturing = false
    private var scroll: ScrollCapture?
    private var recorder: Recorder?
    /// Vidéo en cours d'écriture, et ses fenêtres.
    private var film: (id: UUID, file: String, date: Date)?
    /// Pistes du montage où ira ce qu'on enregistre ; aucune pour une nouvelle vidéo.
    private var take: (at: VideoModel.Take, options: RecordOptions, skip: Double)?
    private var filmPanels: [NSPanel] = []
    private var filmClock: Timer?
    private var stopping: Task<Void, Never>?
    private let vignette = Vignette()
    private let panel = CapturePanel()
    private var statusMenu = NSMenu()
    /// Réglages de la capture en cours.
    private var recipe = Recipe()
    private var changes: AnyCancellable?

    func applicationDidFinishLaunching(_ n: Notification) {
        _ = ScreenCapture.launched
        let d = UserDefaults.standard
        // La place de la fenêtre est gardée dès la première fois : elle dit si OneShoot a déjà servi ici.
        Language.current = .initial(saved: d.string(forKey: "langue"), mac: Locale.preferredLanguages, known: d.object(forKey: "NSWindow Frame Principale") != nil)
        d.set(Language.current.rawValue, forKey: "langue")
        let used = d.object(forKey: "NSWindow Frame Principale") != nil
        do { model = AppModel(store: try CaptureStore(root: CaptureStore.defaultRoot), pasteboard: .general); model.cleanUp() } catch {
            let a = NSAlert()
            a.messageText = tr("La bibliothèque n’a pas pu être ouverte.")
            a.informativeText = error.localizedDescription
            a.runModal()
            NSApp.terminate(nil)
            return
        }
        NSApp.appearance = NSAppearance(named: .aqua) // l'interface est dessinée en clair
        buildMenu()
        buildWindow()
        buildStatusItem()
        listenToShortcuts()
        model.relabel = { [weak self] in
            guard let self else { return }
            buildMenu(); fillStatusMenu()
            statusItem.button?.toolTip = recorder != nil ? tr("Clic : terminer la vidéo") : tr("Clic : panneau de capture. Clic droit : menu.")
        }
        Task { await model.videos.recover() }
        model.updater.start()
        model.assistant.show = { [weak self] in self?.showWindow() }
        model.assistant.shoot = { [weak self] in try await self?.capture(for: $0, agree: $1) }
        model.assistant.start()
        model.askedBefore = ScreenPermission.askedBefore(d, used: used)
        // Après une réparation, l'accord est redemandé tout de suite.
        if ScreenPermission.justRepaired(d) {
            DispatchQueue.main.async { [model] in do { try ScreenCapture.ensureAllowed() } catch { model?.refused() } }
        }
        if !LoginItem.openedAtLogin { window.makeKeyAndOrderFront(nil) } // sans forcer le premier plan : `open -g` reste discret
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { showWindow(); return true }
    func applicationWillTerminate(_ n: Notification) { model?.endTextEditing(); model?.videos.commit(tr("Modifier")); model?.updater.finish(); model?.assistant.stop() }
    /// Quitter pendant qu'on filme termine d'abord la vidéo.
    func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply {
        guard recorder != nil || stopping != nil else { return .terminateNow }
        Task { await stopFilming(); NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
    func windowWillReturnUndoManager(_ w: NSWindow) -> UndoManager? { model.tab == .videos ? model.videos.undo : model.undo }

    private func buildWindow() {
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1240, height: 820),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "OneShoot"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentViewController = NSHostingController(rootView: RootView(model: model, widget: { [weak self] in self?.toggleWidget() }, record: { [weak self] in self?.film($0, fromWindow: true) }) { [weak self] in self?.capture($0, fromWindow: true) })
        window.setContentSize(NSSize(width: 1240, height: 820))
        window.center()
        window.setFrameAutosaveName("Principale")
    }

    @objc private func showWindow() {
        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "camera.aperture", accessibilityDescription: "OneShoot")
        statusItem.button?.toolTip = tr("Clic : panneau de capture. Clic droit : menu.")
        statusItem.button?.target = self
        statusItem.button?.action = #selector(clickIcon)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        fillStatusMenu()
    }

    /// Un clic ouvre le panneau ; un clic droit, ou avec ⌃, le menu.
    @objc private func clickIcon() {
        guard let b = statusItem.button, let w = b.window else { return }
        if let e = NSApp.currentEvent, e.type == .rightMouseUp || e.modifierFlags.contains(.control) {
            panel.closeIfAttached()
            statusItem.menu = statusMenu
            b.performClick(nil)
            statusItem.menu = nil // sinon le clic simple ouvrirait aussi le menu
            return
        }
        if let scroll { scroll.finish(); return }
        if recorder != nil { Task { await stopFilming() }; return }
        guard !capturing else { return }
        let screen = (w.screen ?? NSScreen.main)?.frame ?? .zero
        panel.toggle(model: model, under: w.convertToScreen(b.convert(b.bounds, to: nil)), on: screen, actions: panelActions)
    }
    private var panelActions: CapturePanelView.Actions {
        .init(capture: { [weak self] in self?.capture($0.mode, fromWindow: true, with: $0) }, open: { [weak self] in self?.showWindow() }, quit: { NSApp.terminate(nil) }, record: { [weak self] in self?.film($0, fromWindow: true) })
    }

    /// Bouton « Widget » de la fenêtre, et menus.
    @objc private func toggleWidget() {
        guard !capturing, scroll == nil else { return }
        let screen = (window.screen ?? NSScreen.main)?.frame ?? .zero
        // Sa place sous l'icône, pour le bouton qui l'y ramène.
        let icon = statusItem.button.flatMap { b in b.window.map { ($0.convertToScreen(b.convert(b.bounds, to: nil)), $0.screen?.frame ?? screen) } }
        panel.launch(model: model, over: window.isVisible ? window.frame : screen, under: icon?.0 ?? CGRect(x: screen.midX, y: screen.maxY - 24, width: 24, height: 24), on: icon?.1 ?? screen, actions: panelActions)
    }

    private func fillStatusMenu() {
        let m = NSMenu()
        captureItems().forEach(m.addItem)
        m.addItem(.separator())
        m.addItem(item(tr("Ouvrir OneShoot"), #selector(showWindow)))
        m.addItem(NSMenuItem(title: tr("Quitter OneShoot"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""))
        statusMenu = m
    }

    /// Le raccourci global est écrit dans le titre : macOS l'intercepte avant les menus.
    private func captureItems() -> [NSMenuItem] {
        let k = model.shortcuts
        func title(_ c: Command) -> String { k.label(c).map { "\(c.label)  (\($0))" } ?? c.label }
        return [item(title(.captureRegion), #selector(captureInteractive)), item(title(.captureScreen), #selector(captureFullScreen)),
                item(title(.captureAgain), #selector(captureSameRegion)), item(title(.captureScroll), #selector(captureScrolling)), item(title(.captureSelf), #selector(captureItself)), item(title(.record), #selector(toggleFilm)), item(tr("Widget de capture"), #selector(toggleWidget)), item(tr("Minuteur"), #selector(toggleTimer)), item(tr("Inclure OneShoot"), #selector(toggleSelf))]
    }

    // MARK: Raccourcis

    private func listenToShortcuts() {
        let keys = model.shortcuts
        keys.declare = { [weak self] wanted in
            HotKeys.unregisterAll()
            let modes: [(Command, CaptureMode)] = [(.captureRegion, .interactive), (.captureScreen, .fullScreen), (.captureAgain, .sameRegion), (.captureScroll, .scrolling), (.captureSelf, .itself)]
            var refused = Set<Command>()
            for (i, (command, mode)) in modes.enumerated() {
                guard let s = wanted[command] else { continue }
                if !HotKeys.register(id: UInt32(i + 1), keyCode: s.key, modifiers: s.carbonModifiers, handler: { self?.capture(mode) }) { refused.insert(command) }
            }
            if let s = wanted[.record], !HotKeys.register(id: 1000, keyCode: s.key, modifiers: s.carbonModifiers, handler: { self?.film(.interactive) }) { refused.insert(.record) }
            var next = UInt32(modes.count + 1)
            for p in self?.model.presets ?? [] {
                guard let s = wanted[.preset(p.id)] else { continue }
                // Le préréglage a pu changer depuis la déclaration : ses réglages sont relus au moment de l'appui.
                let ok = HotKeys.register(id: next, keyCode: s.key, modifiers: s.carbonModifiers) {
                    if let r = self?.model.presets.first(where: { $0.id == p.id })?.recipe { self?.capture(r.mode, with: r) }
                }
                if !ok { refused.insert(.preset(p.id)) }
                next += 1
            }
            return refused
        }
        let refused = keys.declareGlobals().compactMap(keys.label).sorted()
        if !refused.isEmpty {
            model.error = tr("Raccourci déjà pris par une autre app : \(refused.joined(separator: ", ")). Vous pouvez en choisir un autre dans Options > Raccourcis.")
        }
        changes = keys.$map.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.buildMenu()
            self?.fillStatusMenu()
        }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            MainActor.assumeIsolated { self?.handles(e) == true } ? nil : e
        }
    }

    private func handles(_ e: NSEvent) -> Bool {
        let keys = model.shortcuts, s = Shortcut(e)
        if keys.recording != nil { keys.receive(s); return true }
        guard NSApp.modalWindow == nil, window.attachedSheet == nil, window.isKeyWindow else { return false }
        // Pendant la saisie, une touche avec ⌥ écrit un caractère.
        if window.firstResponder is NSText, s.modifiers.isDisjoint(with: [.command, .control]), !s.isFunctionKey { return false }
        return keys.command(for: s).map(model.perform) ?? false
    }

    // MARK: Capture

    @objc private func captureInteractive() { capture(.interactive) }
    @objc private func captureFullScreen() { capture(.fullScreen) }
    @objc private func captureSameRegion() { capture(.sameRegion) }
    @objc private func captureScrolling() { capture(.scrolling) }
    @objc private func captureItself() { capture(.itself) }
    @objc private func toggleTimer() { model.timer.on.toggle() }
    @objc private func toggleSelf() { model.includeSelf.toggle() }

    private func capture(_ mode: CaptureMode, fromWindow: Bool = false, with chosen: Recipe? = nil) {
        // Pendant un défilement, n'importe quel raccourci de capture le termine.
        if let scroll { scroll.finish(); return }
        guard !capturing else { return }
        capturing = true
        vignette.close()
        panel.suspend()
        model.endTextEditing()
        recipe = chosen ?? model.recipe
        let previous = NSWorkspace.shared.frontmostApplication
        let timer = recipe.timer, itself = mode == .itself, shown = itself || model.includeSelf
        Task {
            defer { capturing = false; panel.resume() }
            do {
                try ScreenCapture.ensureAllowed()
                // Le temps que la fenêtre arrive devant, ou que le volet Options, d'où part le clic, ait fini de se fermer.
                if itself { showWindow() }
                if shown, fromWindow || itself { try await Task.sleep(for: .milliseconds(300)) }
                let shots = try await ScreenCapture.grabScreens(includingSelf: shown, pointer: recipe.pointer)
                let choice: Selection?
                if mode == .fullScreen {
                    let p = NSEvent.mouseLocation
                    choice = (shots.first { $0.screen.frame.contains(p) } ?? shots.first).map(Selection.screen)
                } else if mode == .sameRegion, let again = LastRegion.load()?.selection(in: shots) {
                    choice = again
                } else {
                    let windows = ScreenCapture.windows(includingSelf: shown)
                    NSApp.activate(ignoringOtherApps: true) // sinon le curseur en croix ne s'affiche pas
                    choice = await SelectionOverlay().run(shots: shots, windows: windows, reticle: model.reticle, hint: mode == .scrolling ? tr("Glissez autour de la partie qui défile, ou cliquez sur une fenêtre   ·   Échap : annuler") : itself ? tr("Cliquez sur la fenêtre de OneShoot, ou glissez pour choisir une zone   ·   Échap : annuler") : nil) { self.model.reticle = $0 }
                }
                let mine = itself || previous?.processIdentifier == getpid()
                guard var choice else {
                    if !mine { previous?.activate() }
                    return
                }
                if mode == .scrolling {
                    try await self.scrollPage(choice, back: mine ? nil : previous, shown: shown)
                    return
                }
                if timer.on {
                    // La fenêtre de OneShoot s'efface, sauf si on veut la montrer, et l'app de départ reprend la main.
                    if !shown { NSApp.hide(nil) }
                    if !mine { previous?.activate() }
                    guard await Countdown().run(seconds: timer.seconds, around: choice.area, on: choice.shot.screen) else {
                        if mine { showWindow() } else { NSApp.unhideWithoutActivation() }
                        return
                    }
                    choice = try await fresh(choice, shown: shown)
                }
                try await store(choice)
                present(on: choice.shot.screen, back: mine ? nil : previous)
            } catch CaptureError.notAllowed {
                showWindow()
                model.refused()
            } catch CaptureError.replaced {
                showWindow()
                model.needsRelaunch = true
            } catch {
                showWindow()
                model.error = tr("La capture a échoué. \(error.localizedDescription)")
            }
        }
    }

    /// Capture demandée par un assistant. Si la personne a choisi d'être consultée, rien n'est pris avant son accord.
    private func capture(for target: Assistant.Target, agree: (String) async -> Bool) async throws -> UUID? {
        guard !capturing, scroll == nil, recorder == nil, stopping == nil else { throw Asked.Refusal(why: "OneShoot is already capturing or recording") }
        capturing = true
        defer { capturing = false }
        let previous = NSWorkspace.shared.frontmostApplication
        var window: WindowInfo?
        let what: String
        switch target {
        case .choose: what = tr("Vous choisirez ensuite la zone ou la fenêtre.")
        case .screen: what = tr("Tout l’écran sera pris, avec ce qui s’y voit.")
        case .window(let app):
            window = ScreenCapture.windows(includingSelf: false).first { $0.app.localizedStandardContains(app) }
            guard let window else { throw Asked.Refusal(why: "No visible window for this app") }
            what = tr("Fenêtre qui sera prise : \(window.app).")
        }
        guard await agree(what) else { return nil }
        vignette.close(); panel.suspend()
        defer { panel.resume(); if let previous, previous.processIdentifier != getpid() { previous.activate() } }
        do { try ScreenCapture.ensureAllowed() } catch CaptureError.replaced {
            model.needsRelaunch = true
            throw Asked.Refusal(why: "OneShoot was updated and must be reopened by the user")
        } catch { model.refused(); throw Asked.Refusal(why: "macOS does not allow OneShoot to record the screen yet; the user must allow it") }
        try await Task.sleep(for: .milliseconds(300)) // la fenêtre d'accord finit de s'effacer
        // Le presse-papiers de la personne n'est pas touché.
        recipe = Recipe(copies: .none)
        let shots = try await ScreenCapture.grabScreens(includingSelf: false), before = Set(model.captures.map(\.id))
        let choice: Selection?
        switch target {
        case .screen: choice = (shots.first { $0.screen.frame.contains(NSEvent.mouseLocation) } ?? shots.first).map(Selection.screen)
        case .window:
            guard let window, let shot = shots.first(where: { $0.bounds.intersects(window.frame) }) else { throw Asked.Refusal(why: "This window is not visible any more") }
            choice = .window(shot, window)
        case .choose:
            let windows = ScreenCapture.windows(includingSelf: false)
            NSApp.activate(ignoringOtherApps: true)
            choice = await SelectionOverlay().run(shots: shots, windows: windows, reticle: model.reticle, hint: nil) { self.model.reticle = $0 }
        }
        guard let choice else { return nil }
        try await store(choice)
        return model.captures.first { !before.contains($0.id) }?.id
    }

    // MARK: Vidéo

    @objc private func toggleFilm() { film(.interactive) }

    /// Commence à filmer, ou termine la vidéo en cours.
    private func film(_ mode: CaptureMode, fromWindow: Bool = false) {
        if recorder != nil { Task { await stopFilming() }; return }
        guard !capturing, scroll == nil, stopping == nil else { return }
        capturing = true
        vignette.close()
        panel.suspend()
        model.endTextEditing()
        let previous = NSWorkspace.shared.frontmostApplication, shown = model.includeSelf, take = model.videos.take, options = model.videos.options(for: take)
        let onlySound = take != nil && take?.image == nil
        let mine = previous?.processIdentifier == getpid()
        Task {
            defer { capturing = false; panel.resume() }
            do {
                if !onlySound || options.system { try ScreenCapture.ensureAllowed() }
                if options.mic { try await Recorder.allowMicrophone() }
                if onlySound, let screen = window.screen ?? NSScreen.main {
                    // Une voix sur le montage : OneShoot reste là, la vidéo défile pendant qu'on parle.
                    model.videos.playback?.pause()
                    if options.countdown { guard await Countdown().run(seconds: 3, around: nil, on: screen) else { return } }
                    try await startFilming(nil, options, shown: shown, on: screen, take: take)
                    return
                }
                if shown, fromWindow { try await Task.sleep(for: .milliseconds(300)) }
                let shots = try await ScreenCapture.grabScreens(includingSelf: shown)
                var choice: Selection?
                if mode == .fullScreen {
                    let p = NSEvent.mouseLocation
                    choice = (shots.first { $0.screen.frame.contains(p) } ?? shots.first).map(Selection.screen)
                } else {
                    NSApp.activate(ignoringOtherApps: true)
                    choice = await SelectionOverlay().run(shots: shots, windows: ScreenCapture.windows(includingSelf: shown), reticle: model.reticle,
                                                          hint: tr("Glisser : zone à filmer   ·   Cliquer : fenêtre   ·   Espace : tout l’écran   ·   Échap : annuler")) { self.model.reticle = $0 }
                }
                guard let choice else { if !mine { previous?.activate() }; return }
                if !shown { NSApp.hide(nil) }
                if !mine { previous?.activate() }
                if options.countdown {
                    guard await Countdown().run(seconds: 3, around: choice.area, on: choice.shot.screen) else {
                        if mine { showWindow() } else { NSApp.unhideWithoutActivation() }
                        return
                    }
                }
                try await startFilming(choice, options, shown: shown, on: choice.shot.screen, take: take)
            } catch CaptureError.notAllowed {
                showWindow()
                model.refused()
            } catch CaptureError.replaced {
                showWindow()
                model.needsRelaunch = true
            } catch {
                showWindow()
                model.error = tr("L’enregistrement n’a pas pu commencer. \(error.localizedDescription)")
            }
        }
    }

    private func startFilming(_ choice: Selection?, _ options: RecordOptions, shown: Bool, on screen: NSScreen, take: VideoModel.Take?) async throws {
        // La barre est affichée avant le départ : le filtre de l'enregistrement peut ainsi l'exclure.
        let area = screen.visibleFrame, size = RecordBar.size
        let place = choice?.area.map { Countdown.place(beside: $0, in: area, size: size) } ?? CGPoint(x: area.midX - size.width / 2, y: area.maxY - size.height - 12)
        let bar = Countdown.panel(CGRect(origin: place, size: size))
        let view = RecordBar(pause: { [weak self] in
            guard let self, let r = self.recorder else { return }
            r.togglePause()
            if self.take != nil, choice == nil { if r.paused { self.model.videos.playback?.pause() } else { self.model.videos.playback?.resume() } }
            self.tick()
        }, stop: { [weak self] in Task { await self?.stopFilming() } })
        bar.contentView = view
        filmPanels = [bar]
        if case .region(_, _)? = choice, let r = choice?.area { filmPanels.insert(Countdown.outline(r), at: 0) } // une fenêtre peut bouger, pas un cadre
        filmPanels.forEach { $0.orderFrontRegardless() }
        try await Task.sleep(for: .milliseconds(150))
        let id = take?.home ?? UUID(), file = "\(take == nil ? "" : VideoStore.take)\(UUID().uuidString).mov"
        self.take = take.map { ($0, options, 0) }
        do {
            let url = try model.videos.store.prepare(id, file: file)
            film = (id, file, Date())
            recorder = try await Recorder(choice, options: options, includingSelf: shown, to: url) { [weak self] e in
                Task { await self?.stopFilming(e) }
            }
        } catch {
            closeFilmPanels()
            film = nil
            self.take = nil
            // Vide : rien n'a été filmé. Pour une prise, le dossier est celui du montage : seul son fichier part.
            let folder = model.videos.store.folder(id)
            try? FileManager.default.removeItem(at: take == nil ? folder : folder.appendingPathComponent(file))
            throw error
        }
        model.videos.recording = true
        if choice == nil, let r = recorder, let began = await r.began(), let start = model.videos.playback?.playAlong() { self.take?.skip = start.seconds - began.seconds }
        statusItem.button?.image = NSImage(systemSymbolName: "stop.circle.fill", accessibilityDescription: tr("Terminer la vidéo"))
        statusItem.button?.toolTip = tr("Clic : terminer la vidéo")
        filmClock = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
    }
    private func tick() {
        guard let recorder else { return }
        (filmPanels.last?.contentView as? RecordBar)?.show(recorder.elapsed, paused: recorder.paused)
    }
    private func closeFilmPanels() { filmPanels.forEach { $0.orderOut(nil) }; filmPanels = [] }

    /// `problem` : l'enregistrement s'est arrêté seul, ce qui est déjà filmé est gardé.
    private func stopFilming(_ problem: Error? = nil) async {
        if let stopping { await stopping.value; return }
        guard let r = recorder, let f = film else { return }
        let work = Task {
            let onto = take
            recorder = nil; film = nil; take = nil
            if onto != nil { model.videos.playback?.pause() }
            filmClock?.invalidate(); filmClock = nil
            closeFilmPanels()
            statusItem.button?.image = NSImage(systemSymbolName: "camera.aperture", accessibilityDescription: "OneShoot")
            statusItem.button?.toolTip = tr("Clic : panneau de capture. Clic droit : menu.")
            do {
                _ = try await r.finish()
                if let onto {
                    await model.videos.lay(onto.at, file: f.file, scale: r.size.scale, options: onto.options, skip: onto.skip)
                } else { await model.videos.add(f.id, file: f.file, scale: r.size.scale, date: f.date) }
                model.tab = .videos
                if model.videos.records.contains(where: { $0.id == f.id }) { model.videos.open(f.id) }
                if let problem { model.error = tr("L’enregistrement s’est arrêté. Ce qui était filmé est gardé. \(problem.localizedDescription)") }
            } catch { model.error = tr("La vidéo n’a pas pu être terminée. \(error.localizedDescription)") }
            model.videos.recording = false
            showWindow()
        }
        stopping = work
        await work.value
        stopping = nil
    }

    /// Ouvre l'éditeur, ou montre la vignette et rend la main à l'app de départ (`back`, si ce n'était pas OneShoot).
    private func present(on screen: NSScreen, back: NSRunningApplication?) {
        // Le compte rendu du texte copié s'affiche dans la fenêtre.
        guard recipe.vignette, recipe.copies != .text, let back, let rec = model.record, model.error == nil else { showWindow(); return }
        NSApp.unhideWithoutActivation()
        vignette.show(rec, model: model, on: screen) { [weak self] in
            self?.model.open(rec.id)
            self?.showWindow()
        }
        vignette.reveal()
        back.activate()
    }

    private func scrollPage(_ choice: Selection, back: NSRunningApplication?, shown: Bool) async throws {
        let shot = choice.shot, f = shot.screen.frame
        // Une fenêtre peut dépasser de l'écran : seule sa partie visible peut défiler sous nos yeux.
        let area = (choice.area ?? f).intersection(f)
        guard area.width >= 40, area.height >= 80 else {
            showWindow()
            model.notice = tr("Cette zone est trop petite pour une page longue. Choisissez toute la partie qui défile.")
            return
        }
        let rect = CGRect(x: area.minX - f.minX, y: f.maxY - area.maxY, width: area.width, height: area.height).integral
        if !shown { NSApp.hide(nil) }
        back?.activate()
        let s = ScrollCapture()
        scroll = s
        defer { scroll = nil }
        guard let page = try await s.run(shot: shot, rect: rect, area: area, includingSelf: shown) else {
            if back == nil { showWindow() } else { NSApp.unhideWithoutActivation() }
            return
        }
        model.add(image: page.image, scale: page.scale, title: tr("Page longue"), recipe: recipe)
        present(on: shot.screen, back: back)
        if page.full { model.notice = tr("La page est très longue : la capture s’est arrêtée à la hauteur maximale.") }
    }

    /// Même choix, sur l'écran tel qu'il est après le décompte.
    private func fresh(_ choice: Selection, shown: Bool) async throws -> Selection {
        let old = choice.shot
        guard let now = try await ScreenCapture.grabScreens(includingSelf: shown, pointer: recipe.pointer).first(where: { $0.display == old.display }) else { throw CaptureError.noScreen }
        switch choice {
        case .screen: return .screen(now)
        case .region(_, let r): return .region(now, r)
        // Prise sur l'écran, et non la fenêtre seule : un menu ouvert par-dessus doit être dans l'image.
        case .window(_, let w), .framed(_, let w): return .framed(now, ScreenCapture.windows(includingSelf: shown).first { $0.id == w.id } ?? w)
        }
    }

    private func store(_ choice: Selection) async throws {
        switch choice {
        case .screen(let s):
            model.add(image: s.image, scale: s.scale, title: tr("Plein écran"), pointer: s.pointer?.annotation(in: s.bounds), recipe: recipe)
        case .region(let s, let r):
            guard let img = crop(s, r) else { return }
            model.add(image: img, scale: s.scale, title: tr("Zone"), pointer: s.pointer?.annotation(in: r.offsetBy(dx: s.bounds.minX, dy: s.bounds.minY)), recipe: recipe)
            LastRegion(display: s.display, rect: r).save()
        case .window(let s, let w):
            // La fenêtre a pu se fermer entre-temps : on se rabat sur l'image figée.
            if let (img, scale) = try? await ScreenCapture.grabWindow(w.id) {
                model.add(image: img, scale: scale, title: w.label, pointer: s.pointer?.annotation(in: w.frame), recipe: recipe)
            } else { try await store(.framed(s, w)) }
        case .framed(let s, let w):
            guard let img = crop(s, w.frame.offsetBy(dx: -s.bounds.minX, dy: -s.bounds.minY)) else { return }
            model.add(image: img, scale: s.scale, title: w.label, pointer: s.pointer?.annotation(in: w.frame), recipe: recipe)
        }
    }

    private func crop(_ s: ScreenShot, _ r: CGRect) -> CGImage? {
        s.image.cropping(to: CGRect(x: r.minX * s.scale, y: r.minY * s.scale, width: r.width * s.scale, height: r.height * s.scale).integral)
    }

    // MARK: Menus

    private func item(_ title: String, _ action: Selector, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.keyEquivalentModifierMask = mods
        i.target = self
        return i
    }

    private func buildMenu() {
        let bar = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) {
            let holder = NSMenuItem(), m = NSMenu(title: title)
            items.forEach(m.addItem)
            holder.submenu = m
            bar.addItem(holder)
        }
        func set(_ c: Command, _ s: Selector) -> NSMenuItem {
            let k = model.shortcuts.map[c]
            return item(c.label, s, k?.menuKey ?? "", k?.modifiers ?? [])
        }
        // Sans cible : ces actions vont à l'élément actif (champ de texte, fenêtre).
        func free(_ t: String, _ s: Selector, _ k: String, _ m: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: t, action: s, keyEquivalent: k)
            i.keyEquivalentModifierMask = m
            return i
        }
        menu("OneShoot", [item(tr("À propos de OneShoot"), #selector(showAbout), ""), item(tr("Rechercher une mise à jour…"), #selector(update), ""), .separator(),
                          free(tr("Masquer OneShoot"), #selector(NSApplication.hide(_:)), "h"),
                          free(tr("Quitter OneShoot"), #selector(NSApplication.terminate(_:)), "q")])
        menu(tr("Capture"), captureItems() + [.separator(),
                         set(.export, #selector(exportCurrent)), set(.pin, #selector(pinCurrent)), set(.copyText, #selector(copyCurrentText)), set(.readCodes, #selector(readCurrentCodes)),
                         item(tr("Mettre la capture à la corbeille"), #selector(trashCurrent), "\u{8}"), .separator(),
                         free(tr("Fermer la fenêtre"), #selector(NSWindow.performClose(_:)), "w")])
        menu(tr("Édition"), [free(undoTitle, Selector(("undo:")), "z"), free(tr("Rétablir"), Selector(("redo:")), "z", [.command, .shift]), .separator(),
                         free(tr("Couper"), #selector(NSText.cut(_:)), "x"), free(tr("Copier"), #selector(NSText.copy(_:)), "c"),
                         free(tr("Coller"), #selector(NSText.paste(_:)), "v"), free(tr("Tout sélectionner"), #selector(NSText.selectAll(_:)), "a"), .separator(),
                         set(.duplicate, #selector(duplicateItem)), set(.copyItem, #selector(copyItems)), set(.front, #selector(bringToFront)), set(.back, #selector(sendToBack)), .separator(),
                         set(.copyStyle, #selector(copyItemStyle)), set(.pasteStyle, #selector(pasteItemStyle)), .separator(),
                         set(.bold, #selector(toggleBold)), set(.italic, #selector(toggleItalic)), set(.underline, #selector(toggleUnderline)), .separator(),
                         set(.pickColor, #selector(pickAColor))])
        menu(tr("Outils"), Tool.allCases.enumerated().map { i, t in
            let m = set(.tool(t), #selector(pickTool(_:)))
            m.tag = i
            return m
        })
        menu(tr("Présentation"), [set(.fit, #selector(zoomFit)), set(.actual, #selector(zoomActual)),
                              item(tr("Agrandir"), #selector(zoomIn), "+"), item(tr("Réduire"), #selector(zoomOut), "-"), .separator()] + Language.allCases.map { l in
            let i = item(l.name, #selector(pickLanguage(_:)), "") // chacune dans sa langue
            i.representedObject = l.rawValue
            return i
        })
        let windows = NSMenuItem(title: tr("Fenêtre"), action: nil, keyEquivalent: "")
        let wm = NSMenu(title: tr("Fenêtre"))
        wm.addItem(free(tr("Placer dans le Dock"), #selector(NSWindow.performMiniaturize(_:)), "m"))
        windows.submenu = wm
        bar.addItem(windows)
        NSApp.windowsMenu = wm
        NSApp.mainMenu = bar
    }

    /// Dernier maillon de la chaîne : ⌘C copie l'image quand aucun texte n'est en cours de saisie.
    @objc func copy(_ sender: Any?) { model.copy() }
    /// ⌘X retire les éléments choisis, à coller ailleurs.
    @objc func cut(_ sender: Any?) { model.cutItems() }
    @objc private func copyItems() { model.copyItems() }
    /// De même, ⌘V colle une image dans la capture ouverte.
    @objc func paste(_ sender: Any?) { model.paste() }
    @objc private func update() { showWindow(); Task { await model.updater.run() } }
    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [.credits: Self.credits])
    }
    /// Sous le nom et la version ; le copyright vient d'Info.plist.
    static var credits: NSAttributedString {
        let p = NSMutableParagraphStyle()
        p.alignment = .center; p.paragraphSpacing = 4
        let base: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor, .paragraphStyle: p]
        let out = NSMutableAttributedString(string: tr("Logiciel gratuit et libre, sous licence MIT.\n"), attributes: base)
        let site = "https://github.com/shadowfid/OneShoot"
        for (i, (name, url)) in [(tr("Texte de la licence"), "\(site)/blob/main/LICENSE"), (tr("Code de l’app"), site)].enumerated() {
            if i > 0 { out.append(NSAttributedString(string: "  ·  ", attributes: base)) }
            out.append(NSAttributedString(string: name, attributes: base.merging([.link: URL(string: url)!]) { $1 }))
        }
        return out
    }
    @objc private func exportCurrent() { model.export() }
    @objc private func copyCurrentText() { model.copyText() }
    @objc private func pinCurrent() { model.pin() }
    @objc private func trashCurrent() { if let id = model.current { model.delete(id) } }
    @objc private func pickTool(_ i: NSMenuItem) { model.pick(Tool.allCases[i.tag]) }
    @objc private func duplicateItem() { model.duplicateSelection() }
    @objc private func readCurrentCodes() { model.readCodes() }
    @objc private func pickAColor() { model.togglePicking() }
    @objc private func toggleBold() { _ = model.perform(.bold) }
    @objc private func toggleItalic() { _ = model.perform(.italic) }
    @objc private func toggleUnderline() { _ = model.perform(.underline) }
    @objc private func copyItemStyle() { model.copyStyle() }
    @objc private func pasteItemStyle() { model.pasteStyle() }
    @objc private func bringToFront() { model.reorder(front: true) }
    @objc private func sendToBack() { model.reorder(front: false) }
    @objc private func pickLanguage(_ i: NSMenuItem) { if let l = (i.representedObject as? String).flatMap(Language.init) { model.language = l } }
    @objc private func zoomFit() { model.zoom(.fit) }
    @objc private func zoomActual() { model.zoom(.actual) }
    @objc private func zoomIn() { model.zoom(.zoomIn) }
    @objc private func zoomOut() { model.zoom(.zoomOut) }

    func validateMenuItem(_ i: NSMenuItem) -> Bool {
        switch i.action {
        case #selector(copy(_:)), #selector(exportCurrent): return model.tab != .videos && (model.current != nil || !model.targets.isEmpty)
        case #selector(cut(_:)), #selector(copyItems): return model.canCopyItems
        case #selector(paste(_:)): return model.canPaste
        case #selector(pinCurrent), #selector(copyCurrentText): return model.current != nil && model.tab != .videos
        case #selector(readCurrentCodes): return model.tab == .editor && model.current != nil && !model.reading
        case #selector(pickAColor): return model.tab == .editor && model.current != nil && model.tool != .crop
        case #selector(toggleBold), #selector(toggleItalic), #selector(toggleUnderline): return model.tab == .editor && model.styledKind?.isWritten == true
        case #selector(duplicateItem): return model.tab == .editor && !model.picked.isEmpty
        case #selector(copyItemStyle): return model.tab == .editor && model.selected != nil
        case #selector(pasteItemStyle): return model.tab == .editor && model.canPasteStyle
        case #selector(bringToFront): return model.tab == .editor && model.canReorder(front: true)
        case #selector(sendToBack): return model.tab == .editor && model.canReorder(front: false)
        case #selector(pickTool(_:)):
            i.state = model.tab == .editor && model.tool == Tool.allCases[i.tag] ? .on : .off
            return model.current != nil && model.tab == .editor
        case #selector(toggleFilm):
            i.title = recorder != nil ? tr("Terminer la vidéo") : model.shortcuts.label(.record).map { "\(Command.record.label)  (\($0))" } ?? Command.record.label
            return !capturing
        case #selector(captureSameRegion): return LastRegion.load() != nil
        case #selector(toggleTimer):
            i.title = tr("Minuteur (\(model.timer.seconds) s)")
            i.state = model.timer.on ? .on : .off
            return true
        case #selector(toggleWidget):
            i.state = model.widgetOpen ? .on : .off
            return !capturing
        case #selector(pickLanguage(_:)):
            i.state = i.representedObject as? String == model.language.rawValue ? .on : .off
            return true
        case #selector(toggleSelf):
            i.state = model.includeSelf ? .on : .off
            return true
        case #selector(trashCurrent), #selector(zoomFit), #selector(zoomActual), #selector(zoomIn), #selector(zoomOut):
            return model.current != nil && model.tab == .editor
        default: return true
        }
    }
}
