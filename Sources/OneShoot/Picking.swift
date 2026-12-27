import AppKit

/// Images choisies dans la bibliothèque. Les gestes sont ceux du Finder : ⌘ ajoute ou retire une image, ⇧ prend toutes celles jusqu'à elle.
struct Picking: Equatable {
    /// `nil` hors du mode sélection.
    var ids: Set<UUID>?
    /// Dernière image choisie, d'où part un choix avec ⇧.
    private(set) var anchor: UUID?

    /// `order` : images montrées, dans l'ordre de l'écran. Rend `false` si le clic doit ouvrir l'image.
    mutating func click(_ id: UUID, _ keys: NSEvent.ModifierFlags, order: [UUID]) -> Bool {
        guard ids != nil || keys.contains(.command) || keys.contains(.shift) else { return false }
        var now = ids ?? []
        if keys.contains(.shift), let anchor, let a = order.firstIndex(of: anchor), let b = order.firstIndex(of: id) {
            now.formUnion(order[min(a, b)...max(a, b)])
        } else if now.remove(id) == nil { now.insert(id) }
        ids = now
        anchor = id
        return true
    }

    /// Images choisies avant le cadre en cours.
    private var before: Set<UUID>??
    /// Le cadre ajoute les images qu'il touche ; s'il rétrécit, elles repartent. `done` : la souris est relâchée.
    mutating func band(_ touched: Set<UUID>, done: Bool) {
        let start: Set<UUID>? = before ?? ids
        before = done ? nil : .some(start)
        let now = (start ?? []).union(touched)
        ids = start == nil && now.isEmpty ? nil : now
    }

    /// Une image cochée qui ne se voit plus n'est plus choisie : « Supprimer » la prendrait sans qu'on le sache.
    mutating func keep(_ shown: [UUID]) {
        ids?.formIntersection(shown)
        if let a = anchor, !shown.contains(a) { anchor = nil }
    }
    mutating func stop() { ids = nil; anchor = nil }
}
