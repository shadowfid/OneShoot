import AppKit
import OneShootCore

/// Style prêt à l'emploi : un clic change toute l'allure, sans toucher à la couleur ni à la taille.
struct QuickStyle: Identifiable {
    let name: String
    let kind: AnnotationKind
    private let change: (inout Style) -> Void
    var id: String { "\(kind.rawValue)-\(name)" }

    func applied(to s: Style) -> Style { var s = s; change(&s); return s }
    func matches(_ kind: AnnotationKind, _ s: Style) -> Bool { kind == self.kind && applied(to: s) == s }

    static func all(for kind: AnnotationKind) -> [QuickStyle] {
        kind.isShape ? shapes : kind == .arrow ? arrows : kind == .text ? texts : []
    }

    private static func shape(_ name: String, _ kind: AnnotationKind, filled: Bool = false, rounded: Bool = false, dashed: Bool = false, tinted: Bool = false) -> QuickStyle {
        QuickStyle(name: name, kind: kind) { s in
            s.filled = filled; s.dashed = dashed; s.tinted = tinted
            if kind == .rectangle { s.rounded = rounded } // les autres formes n'ont pas de coins à arrondir
        }
    }
    static let shapes: [QuickStyle] = [
        shape(tr("Rectangle"), .rectangle), shape(tr("Rectangle arrondi"), .rectangle, rounded: true),
        shape(tr("Ellipse"), .ellipse), shape(tr("Triangle"), .triangle),
        shape(tr("Rectangle plein"), .rectangle, filled: true), shape(tr("Rectangle arrondi plein"), .rectangle, filled: true, rounded: true),
        shape(tr("Ellipse pleine"), .ellipse, filled: true), shape(tr("Triangle plein"), .triangle, filled: true),
        shape(tr("Rectangle en pointillé"), .rectangle, dashed: true), shape(tr("Rectangle arrondi en pointillé"), .rectangle, rounded: true, dashed: true),
        shape(tr("Ellipse en pointillé"), .ellipse, dashed: true), shape(tr("Triangle en pointillé"), .triangle, dashed: true),
        shape(tr("Rectangle teinté"), .rectangle, tinted: true), shape(tr("Rectangle arrondi teinté"), .rectangle, rounded: true, tinted: true),
        shape(tr("Ellipse teintée"), .ellipse, tinted: true), shape(tr("Triangle teinté"), .triangle, tinted: true),
    ]
    static let arrows: [QuickStyle] = [
        (tr("Flèche"), ArrowStyle.classic), (tr("Pointe fine"), .open), (tr("Double pointe"), .double), (tr("Effilée"), .taper),
        (tr("Courbe"), .curve), (tr("Pointillée"), .dashed), (tr("Départ rond"), .dot), (tr("Trait simple"), .line),
    ].map { name, a in QuickStyle(name: name, kind: .arrow) { $0.arrow = a } }

    private static func text(_ name: String, _ look: TextLook, _ font: FontStyle, rounded: Bool = false) -> QuickStyle {
        QuickStyle(name: name, kind: .text) { $0.look = look; $0.font = font; $0.rounded = rounded; $0.family = nil }
    }
    static let texts: [QuickStyle] = [
        text(tr("Étiquette"), .label, .system), text(tr("Encadré"), .box, .system), text(tr("Bord blanc"), .halo, .system), text(tr("Simple"), .plain, .system),
        text(tr("Étiquette ronde"), .label, .rounded, rounded: true), text(tr("Titre classique"), .halo, .serif), text(tr("Manuscrit"), .halo, .hand), text(tr("Code"), .box, .mono),
    ]
}
