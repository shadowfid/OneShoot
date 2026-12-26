import AppKit
import Carbon.HIToolbox
import OneShootCore
import SwiftUI

enum CaptureMode: Equatable {
    case interactive, fullScreen, sameRegion
    /// Attend ce nombre de secondes, fige l'écran, puis laisse choisir.
    case delayed(Int)
    static let delays = [3, 5, 10]
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private var model: AppModel!
    private var window: NSWindow!
    private var statusItem: NSStatusItem!
    private var capturing = false

    func applicationDidFinishLaunching(_ n: Notification) {
        do { model = AppModel(store: try CaptureStore(root: CaptureStore.defaultRoot)) } catch {
            let a = NSAlert()
            a.messageText = "La bibliothèque n’a pas pu être ouverte."
            a.informativeText = error.localizedDescription
            a.runModal()
            NSApp.terminate(nil)
            return
        }
        NSApp.appearance = NSAppearance(named: .aqua) // l'interface est dessinée en clair
        buildMenu()
        buildWindow()
        buildStatusItem()
        let mods = controlKey | shiftKey
        let ok4 = HotKeys.register(id: 1, keyCode: kVK_ANSI_4, modifiers: mods) { [weak self] in self?.capture(.interactive) }
        let ok3 = HotKeys.register(id: 2, keyCode: kVK_ANSI_3, modifiers: mods) { [weak self] in self?.capture(.fullScreen) }
        let ok5 = HotKeys.register(id: 3, keyCode: kVK_ANSI_5, modifiers: mods) { [weak self] in self?.capture(.sameRegion) }
        if !ok3 || !ok4 || !ok5 { model.error = "Un raccourci de capture (⌃⇧3, ⌃⇧4 ou ⌃⇧5) est déjà pris par une autre app. Les boutons fonctionnent quand même." }
        window.makeKeyAndOrderFront(nil) // sans forcer le premier plan : `open -g` reste discret
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { showWindow(); return true }
    func applicationWillTerminate(_ n: Notification) { model?.endTextEditing() }
    func windowWillReturnUndoManager(_ w: NSWindow) -> UndoManager? { model.undo }

    private func buildWindow() {
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1240, height: 820),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "OneShoot"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentViewController = NSHostingController(rootView: RootView(model: model) { [weak self] in self?.capture($0) })
        window.setContentSize(NSSize(width: 1240, height: 820))
        window.center()
        window.setFrameAutosaveName("Principale")
    }

    @objc private func showWindow() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "camera.aperture", accessibilityDescription: "OneShoot")
        let m = NSMenu()
        m.addItem(item("Zone ou fenêtre  (⌃⇧4)", #selector(captureInteractive)))
        m.addItem(item("Plein écran  (⌃⇧3)", #selector(captureFullScreen)))
        m.addItem(item("Même zone  (⌃⇧5)", #selector(captureSameRegion)))
        m.addItem(delayMenu())
        m.addItem(.separator())
        m.addItem(item("Ouvrir OneShoot", #selector(showWindow)))
        m.addItem(NSMenuItem(title: "Quitter OneShoot", action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""))
        statusItem.menu = m
    }

    // MARK: Capture

    @objc private func captureInteractive() { capture(.interactive) }
    @objc private func captureFullScreen() { capture(.fullScreen) }
    @objc private func captureSameRegion() { capture(.sameRegion) }
    @objc private func captureDelayed(_ i: NSMenuItem) { capture(.delayed(i.tag)) }

    private func delayMenu() -> NSMenuItem {
        let holder = NSMenuItem(title: "Avec un délai", action: nil, keyEquivalent: ""), m = NSMenu()
        for s in CaptureMode.delays {
            let i = item("\(s) secondes", #selector(captureDelayed))
            i.tag = s
            m.addItem(i)
        }
        holder.submenu = m
        return holder
    }

    private func capture(_ mode: CaptureMode) {
        guard !capturing else { return }
        capturing = true
        model.endTextEditing()
        let previous = NSWorkspace.shared.frontmostApplication
        Task {
            defer { capturing = false }
            do {
                try ScreenCapture.ensureAllowed()
                if case .delayed(let s) = mode, await !Countdown().run(seconds: s) { return }
                let shots = try await ScreenCapture.grabScreens()
                let choice: Selection?
                if mode == .fullScreen {
                    let p = NSEvent.mouseLocation
                    choice = (shots.first { $0.screen.frame.contains(p) } ?? shots.first).map(Selection.screen)
                } else if mode == .sameRegion, let again = LastRegion.load()?.selection(in: shots) {
                    choice = again
                } else {
                    let windows = ScreenCapture.windows()
                    NSApp.activate(ignoringOtherApps: true) // sinon le curseur en croix ne s'affiche pas
                    choice = await SelectionOverlay().run(shots: shots, windows: windows)
                }
                guard let choice else {
                    if let previous, previous.processIdentifier != getpid() { previous.activate() }
                    return
                }
                try await store(choice)
                showWindow()
            } catch CaptureError.notAllowed {
                showWindow()
                model.needsPermission = true
            } catch {
                showWindow()
                model.error = "La capture a échoué. \(error.localizedDescription)"
            }
        }
    }

    private func store(_ choice: Selection) async throws {
        switch choice {
        case .screen(let s):
            model.add(image: s.image, scale: s.scale, title: "Plein écran")
        case .region(let s, let r):
            guard let img = crop(s, r) else { return }
            model.add(image: img, scale: s.scale, title: "Zone")
            LastRegion(display: s.display, rect: r).save()
        case .window(let s, let w):
            // La fenêtre a pu se fermer entre-temps : on se rabat sur l'image figée.
            if let (img, scale) = try? await ScreenCapture.grabWindow(w.id) {
                model.add(image: img, scale: scale, title: w.label)
            } else if let img = crop(s, w.frame.offsetBy(dx: -s.bounds.minX, dy: -s.bounds.minY)) {
                model.add(image: img, scale: s.scale, title: w.label)
            }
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
        // Sans cible : ces actions vont à l'élément actif (champ de texte, fenêtre).
        func free(_ t: String, _ s: Selector, _ k: String, _ m: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: t, action: s, keyEquivalent: k)
            i.keyEquivalentModifierMask = m
            return i
        }
        menu("OneShoot", [free("À propos de OneShoot", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""), .separator(),
                          free("Masquer OneShoot", #selector(NSApplication.hide(_:)), "h"),
                          free("Quitter OneShoot", #selector(NSApplication.terminate(_:)), "q")])
        menu("Capture", [item("Zone ou fenêtre  (⌃⇧4)", #selector(captureInteractive)),
                         item("Plein écran  (⌃⇧3)", #selector(captureFullScreen)),
                         item("Même zone  (⌃⇧5)", #selector(captureSameRegion)), delayMenu(), .separator(),
                         item("Exporter…", #selector(exportCurrent), "e"),
                         item("Mettre la capture à la corbeille", #selector(trashCurrent), "\u{8}"), .separator(),
                         free("Fermer la fenêtre", #selector(NSWindow.performClose(_:)), "w")])
        menu("Édition", [free("Annuler", Selector(("undo:")), "z"), free("Rétablir", Selector(("redo:")), "z", [.command, .shift]), .separator(),
                         free("Couper", #selector(NSText.cut(_:)), "x"), free("Copier", #selector(NSText.copy(_:)), "c"),
                         free("Coller", #selector(NSText.paste(_:)), "v"), free("Tout sélectionner", #selector(NSText.selectAll(_:)), "a")])
        menu("Présentation", [item("Ajuster à la fenêtre", #selector(zoomFit), "0"), item("Taille réelle", #selector(zoomActual), "1"),
                              item("Agrandir", #selector(zoomIn), "+"), item("Réduire", #selector(zoomOut), "-")])
        let windows = NSMenuItem(title: "Fenêtre", action: nil, keyEquivalent: "")
        let wm = NSMenu(title: "Fenêtre")
        wm.addItem(free("Placer dans le Dock", #selector(NSWindow.performMiniaturize(_:)), "m"))
        windows.submenu = wm
        bar.addItem(windows)
        NSApp.windowsMenu = wm
        NSApp.mainMenu = bar
    }

    /// Dernier maillon de la chaîne : ⌘C copie l'image quand aucun texte n'est en cours de saisie.
    @objc func copy(_ sender: Any?) { model.copy() }
    @objc private func exportCurrent() { model.export() }
    @objc private func trashCurrent() { if let id = model.current { model.delete(id) } }
    @objc private func zoomFit() { model.zoom(.fit) }
    @objc private func zoomActual() { model.zoom(.actual) }
    @objc private func zoomIn() { model.zoom(.zoomIn) }
    @objc private func zoomOut() { model.zoom(.zoomOut) }

    func validateMenuItem(_ i: NSMenuItem) -> Bool {
        switch i.action {
        case #selector(copy(_:)), #selector(exportCurrent): return model.current != nil
        case #selector(captureSameRegion): return LastRegion.load() != nil
        case #selector(trashCurrent), #selector(zoomFit), #selector(zoomActual), #selector(zoomIn), #selector(zoomOut):
            return model.current != nil && model.tab == .editor
        default: return true
        }
    }
}
