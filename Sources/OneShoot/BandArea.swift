import SwiftUI

/// Places des images dans la grille. Une place notée pour une autre largeur ou un autre contenu ne compte plus :
/// la grille ne redessine pas les images hors de l'écran, et un cadre ne doit jamais prendre une image là où elle n'est plus.
@MainActor
final class CellPlaces {
    struct Place: Equatable { var frame: CGRect, layout: Int }
    private var at: [UUID: Place] = [:]
    func note(_ id: UUID, _ p: Place) { at[id] = p }
    func touched(by r: CGRect, layout: Int) -> Set<UUID> { Set(at.filter { $0.value.layout == layout && $0.value.frame.intersects(r) }.keys) }
    func under(_ p: CGPoint, layout: Int) -> UUID? { at.first { $0.value.layout == layout && $0.value.frame.contains(p) }?.key }
}

/// Cliquer puis glisser dans la bibliothèque trace un cadre, et choisit les images qu'il touche.
/// Le geste part d'un espace vide ; en mode sélection, il part aussi d'une image. Sinon, glisser une image l'emmène dans une autre app.
struct BandArea: NSViewRepresentable {
    var places: CellPlaces, layout: Int
    /// Images déjà choisies, ou `nil` hors du mode sélection.
    var picked: Set<UUID>?
    /// Images touchées par le cadre ; appelé à chaque changement, puis une dernière fois avec un cadre `nil`.
    var band: (CGRect?, Set<UUID>) -> Void
    /// Simple clic sur une image, en mode sélection.
    var click: (UUID, NSEvent.ModifierFlags) -> Void

    func makeNSView(context: Context) -> Area { let v = Area(); v.set = self; return v }
    func updateNSView(_ v: Area, context: Context) { v.set = self }
    static func dismantleNSView(_ v: Area, coordinator: ()) { v.stop() }

    final class Area: NSView {
        var set: BandArea?
        private var from: CGPoint?, moving = false
        private var last: NSEvent?, timer: Timer?, monitor: Any?

        override var isFlipped: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            // Les images sont au-dessus de cette vue : on lit les clics avant elles.
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] e in
                MainActor.assumeIsolated { self?.handle(e) == true } ? nil : e
            }
        }
        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil; timer?.invalidate(); timer = nil; from = nil; moving = false; last = nil
        }

        /// `true` si le geste est pour nous.
        func handle(_ e: NSEvent) -> Bool {
            guard let set, let window, e.window === window else { return false }
            let p = convert(e.locationInWindow, from: nil)
            switch e.type {
            case .leftMouseDown:
                from = nil; moving = false
                guard window.attachedSheet == nil, visibleRect.intersection(bounds).contains(p), // une vue sans découpe annonce plus que sa place
                      !e.modifierFlags.contains(.control) else { return false }
                guard set.picked != nil || set.places.under(p, layout: set.layout) == nil else { return false }
                from = p
                window.makeFirstResponder(nil) // quitte le champ de recherche
                return true
            case .leftMouseDragged:
                guard let from else { return false }
                guard moving || hypot(p.x - from.x, p.y - from.y) > 4 else { return true }
                moving = true; last = e
                autoscroll(with: e)
                if timer == nil { // au bord, la page continue de défiler sans bouger la souris
                    timer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] _ in
                        MainActor.assumeIsolated { if let self, let e = self.last, self.autoscroll(with: e) { self.trace(e) } }
                    }
                }
                trace(e)
                return true
            case .leftMouseUp:
                guard let from else { return false }
                if moving { set.band(nil, touched(to: p)) } else if let id = set.places.under(from, layout: set.layout) { set.click(id, e.modifierFlags) }
                self.from = nil; moving = false; last = nil; timer?.invalidate(); timer = nil
                return true
            default: return false
            }
        }
        private func rect(to p: CGPoint) -> CGRect {
            guard let from else { return .null }
            return CGRect(x: min(from.x, p.x), y: min(from.y, p.y), width: max(1, abs(p.x - from.x)), height: max(1, abs(p.y - from.y)))
        }
        private func touched(to p: CGPoint) -> Set<UUID> { set.map { $0.places.touched(by: rect(to: p), layout: $0.layout) } ?? [] }
        private func trace(_ e: NSEvent) {
            let p = convert(e.locationInWindow, from: nil)
            set?.band(rect(to: p).intersection(bounds), touched(to: p))
        }
    }
}

extension View {
    /// Note la place de l'image dans la grille.
    func placed(_ id: UUID, in places: CellPlaces, layout: Int) -> some View {
        background(GeometryReader { g in
            let p = CellPlaces.Place(frame: g.frame(in: .named("grille")), layout: layout)
            Color.clear.onAppear { places.note(id, p) }.onChange(of: p) { _, now in places.note(id, now) }
        })
    }
}
