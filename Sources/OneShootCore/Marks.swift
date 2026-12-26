import CoreGraphics

/// Symbole rond, dans la couleur choisie.
public enum Mark: String, Codable, CaseIterable, Sendable {
    case check, cross, question, warning, star, heart
    case thumbUp, thumbDown, happy, neutral, sad, idea
    case up, down, left, right, target, pin
    case waiting, calendar, flag, gear, bug, bolt
    case lock, unlock, shield, forbidden, eye, hidden
    case plus, minus, info, refresh, search, play
    case person, mail, phone, chat, home, web
    case euro, dollar, percent, cart, document, chart

    /// Une rangée par thème, dans l'ordre où elles sont proposées.
    public static let rows: [[Mark]] = stride(from: 0, to: allCases.count, by: 6).map { Array(allCases[$0..<min($0 + 6, allCases.count)]) }

    /// Les trois premières rangées, qui suffisent le plus souvent, et celle du symbole en cours.
    public static func fewRows(with current: Mark?) -> [[Mark]] {
        rows.enumerated().filter { i, row in i < 3 || current.map(row.contains) == true }.map(\.element)
    }

    public var label: String { look.0 }
    /// Couleur proposée avec le symbole.
    public var tint: RGBA { look.1 }

    private var look: (String, RGBA) {
        switch self {
        case .check: return ("Oui", .green)
        case .cross: return ("Non", .red)
        case .question: return ("Question", .blue)
        case .warning: return ("Attention", .orange)
        case .star: return ("Étoile", .yellow)
        case .heart: return ("Cœur", .red)
        case .thumbUp: return ("J’aime", .green)
        case .thumbDown: return ("Je n’aime pas", .red)
        case .happy: return ("Content", .green)
        case .neutral: return ("Neutre", .orange)
        case .sad: return ("Mécontent", .red)
        case .idea: return ("Idée", .yellow)
        case .up: return ("Vers le haut", .blue)
        case .down: return ("Vers le bas", .blue)
        case .left: return ("Vers la gauche", .blue)
        case .right: return ("Vers la droite", .blue)
        case .target: return ("Objectif", .red)
        case .pin: return ("Lieu", .red)
        case .waiting: return ("En attente", .orange)
        case .calendar: return ("Date limite", .blue)
        case .flag: return ("Étape", .green)
        case .gear: return ("En cours", .blue)
        case .bug: return ("Anomalie", .red)
        case .bolt: return ("Rapide", .yellow)
        case .lock: return ("Verrouillé", .red)
        case .unlock: return ("Déverrouillé", .green)
        case .shield: return ("Protégé", .blue)
        case .forbidden: return ("Interdit", .red)
        case .eye: return ("À voir", .blue)
        case .hidden: return ("Masqué", .black)
        case .plus: return ("Ajouter", .green)
        case .minus: return ("Enlever", .red)
        case .info: return ("Information", .blue)
        case .refresh: return ("À refaire", .orange)
        case .search: return ("Rechercher", .blue)
        case .play: return ("Lecture", .black)
        case .person: return ("Personne", .blue)
        case .mail: return ("E-mail", .orange)
        case .phone: return ("Téléphone", .green)
        case .chat: return ("Message", .blue)
        case .home: return ("Accueil", .black)
        case .web: return ("Site web", .blue)
        case .euro: return ("Euro", .green)
        case .dollar: return ("Dollar", .green)
        case .percent: return ("Pourcentage", .orange)
        case .cart: return ("Achat", .blue)
        case .document: return ("Document", .black)
        case .chart: return ("Graphique", .blue)
        }
    }

    /// Dans un cercle de rayon 1 autour de l'origine, l'axe vertical vers le bas.
    /// `ink` est la couleur du dessin, `color` celle du fond : elle sert aussi à y faire des trous.
    func draw(_ ctx: CGContext, ink: CGColor, color: CGColor) {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        func path(_ pts: [(CGFloat, CGFloat)], closed: Bool = false) { ctx.addLines(between: pts.map { p($0.0, $0.1) }); if closed { ctx.closePath() } }
        func use(_ c: CGColor) { ctx.setFillColor(c); ctx.setStrokeColor(c) }
        func stroke(_ w: CGFloat) { ctx.setLineWidth(w); ctx.strokePath() }
        func line(_ w: CGFloat, _ pts: (CGFloat, CGFloat)...) { path(pts); stroke(w) }
        func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) { ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
        func ring(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ w: CGFloat) { ctx.setLineWidth(w); ctx.strokeEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat = 0.05) {
            ctx.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil)); ctx.fillPath()
        }
        /// Forme pleine, aux angles un peu adoucis.
        func solid(_ pts: (CGFloat, CGFloat)...) { path(pts, closed: true); ctx.setLineWidth(0.08); ctx.drawPath(using: .fillStroke) }
        /// Arc parcouru dans le sens des aiguilles d'une montre, en degrés ; 0 est à droite, 90 en bas.
        func arc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ from: CGFloat, _ to: CGFloat) {
            ctx.addArc(center: p(x, y), radius: r, startAngle: from * .pi / 180, endAngle: to * .pi / 180, clockwise: false)
        }

        use(ink); dot(0, 0, 1)
        use(color); dot(0, 0, 0.92)
        use(ink); ctx.setLineCap(.round); ctx.setLineJoin(.round)
        switch self {
        case .check: line(0.24, (-0.44, 0.04), (-0.12, 0.36), (0.46, -0.32))
        case .cross: line(0.24, (-0.34, -0.34), (0.34, 0.34)); line(0.24, (0.34, -0.34), (-0.34, 0.34))
        case .warning: line(0.24, (0, -0.5), (0, 0.1)); dot(0, 0.5, 0.14)
        case .question:
            arc(0, -0.24, 0.28, 180, 75.6)
            ctx.addQuadCurve(to: p(0, 0.24), control: p(0, 0.1)); stroke(0.21)
            dot(0, 0.55, 0.13)
        case .star:
            path((0..<10).map { i in
                let a = CGFloat(i) * .pi / 5 - .pi / 2, r: CGFloat = i % 2 == 0 ? 0.66 : 0.29
                return (cos(a) * r, sin(a) * r + 0.04)
            }, closed: true)
            ctx.fillPath()
        case .heart:
            ctx.move(to: p(0, 0.56))
            ctx.addCurve(to: p(0, -0.24), control1: p(-0.95, -0.05), control2: p(-0.42, -0.78))
            ctx.addCurve(to: p(0, 0.56), control1: p(0.42, -0.78), control2: p(0.95, -0.05))
            ctx.closePath(); ctx.fillPath()

        case .thumbUp, .thumbDown:
            if self == .thumbDown { ctx.scaleBy(x: 1, y: -1) }
            box(-0.56, -0.08, 0.2, 0.56)
            ctx.move(to: p(-0.24, -0.04))
            ctx.addLine(to: p(-0.04, -0.5))
            ctx.addCurve(to: p(0.12, -0.14), control1: p(0.2, -0.56), control2: p(0.18, -0.3))
            ctx.addLine(to: p(0.42, -0.14))
            ctx.addCurve(to: p(0.5, 0.04), control1: p(0.52, -0.14), control2: p(0.54, -0.06))
            ctx.addLine(to: p(0.38, 0.38))
            ctx.addCurve(to: p(0.26, 0.46), control1: p(0.36, 0.44), control2: p(0.32, 0.46))
            ctx.addLine(to: p(-0.08, 0.46)); ctx.addLine(to: p(-0.24, 0.38))
            ctx.closePath(); ctx.setLineWidth(0.08); ctx.drawPath(using: .fillStroke)
        case .happy, .neutral, .sad:
            dot(-0.27, -0.2, 0.12); dot(0.27, -0.2, 0.12)
            switch self {
            case .happy: arc(0, 0.02, 0.44, 25, 155); stroke(0.15)
            case .sad: arc(0, 0.62, 0.38, 212, 328); stroke(0.15)
            default: line(0.15, (-0.32, 0.3), (0.32, 0.3))
            }
        case .idea:
            dot(0, -0.18, 0.38); box(-0.17, 0.06, 0.34, 0.22)
            line(0.1, (-0.13, 0.41), (0.13, 0.41)); line(0.1, (-0.05, 0.57), (0.05, 0.57))

        case .up, .down, .left, .right:
            ctx.rotate(by: self == .right ? .pi / 2 : self == .down ? .pi : self == .left ? -.pi / 2 : 0)
            line(0.22, (0, 0.46), (0, -0.44)); line(0.22, (-0.36, -0.1), (0, -0.46), (0.36, -0.1))
        case .target: ring(0, 0, 0.5, 0.14); dot(0, 0, 0.22)
        case .pin:
            ctx.move(to: p(0, 0.64))
            ctx.addCurve(to: p(-0.38, -0.18), control1: p(-0.1, 0.4), control2: p(-0.38, 0.14))
            arc(0, -0.18, 0.38, 180, 360)
            ctx.addCurve(to: p(0, 0.64), control1: p(0.38, 0.14), control2: p(0.1, 0.4))
            ctx.closePath(); ctx.fillPath()
            use(color); dot(0, -0.18, 0.15)

        case .waiting: ring(0, 0, 0.5, 0.14); line(0.13, (0, -0.26), (0, 0.03), (0.2, 0.15))
        case .calendar:
            box(-0.48, -0.42, 0.96, 0.88, 0.1); line(0.12, (-0.24, -0.54), (-0.24, -0.4)); line(0.12, (0.24, -0.54), (0.24, -0.4))
            use(color); box(-0.36, -0.14, 0.72, 0.48, 0.03)
            use(ink); line(0.1, (-0.15, 0.1), (-0.04, 0.2), (0.17, -0.01))
        case .flag: line(0.13, (-0.28, -0.52), (-0.28, 0.58)); solid((-0.26, -0.48), (0.46, -0.19), (-0.26, 0.1))
        case .gear:
            ctx.setLineCap(.butt)
            for i in 0..<8 { let a = CGFloat(i) * .pi / 4; line(0.2, (cos(a) * 0.3, sin(a) * 0.3), (cos(a) * 0.58, sin(a) * 0.58)) }
            dot(0, 0, 0.42); use(color); dot(0, 0, 0.17)
        case .bug:
            for s: CGFloat in [-1, 1] {
                line(0.09, (s * 0.2, 0.02), (s * 0.5, -0.16)); line(0.09, (s * 0.2, 0.18), (s * 0.56, 0.18)); line(0.09, (s * 0.2, 0.34), (s * 0.48, 0.52))
                line(0.08, (s * 0.08, -0.4), (s * 0.2, -0.58))
            }
            dot(0, -0.32, 0.18); ctx.fillEllipse(in: CGRect(x: -0.29, y: -0.22, width: 0.58, height: 0.8))
            use(color); line(0.07, (-0.24, -0.12), (0.24, -0.12)); line(0.07, (0, -0.12), (0, 0.6))
        case .bolt: solid((0.12, -0.6), (-0.36, 0.1), (-0.04, 0.1), (-0.12, 0.6), (0.36, -0.14), (0.04, -0.14))

        case .lock, .unlock:
            let lift: CGFloat = self == .lock ? 0 : 0.14
            ctx.move(to: p(-0.24, self == .lock ? 0 : -0.2)); ctx.addLine(to: p(-0.24, -0.16 - lift))
            arc(0, -0.16 - lift, 0.24, 180, 360)
            ctx.addLine(to: p(0.24, 0)); stroke(0.13)
            box(-0.38, -0.06, 0.76, 0.58, 0.09)
            use(color); dot(0, 0.17, 0.09); line(0.08, (0, 0.2), (0, 0.32))
        case .shield:
            ctx.move(to: p(0, -0.6))
            ctx.addQuadCurve(to: p(0.46, -0.4), control: p(0.22, -0.42))
            ctx.addCurve(to: p(0, 0.62), control1: p(0.5, 0.16), control2: p(0.26, 0.46))
            ctx.addCurve(to: p(-0.46, -0.4), control1: p(-0.26, 0.46), control2: p(-0.5, 0.16))
            ctx.addQuadCurve(to: p(0, -0.6), control: p(-0.22, -0.42))
            ctx.closePath(); ctx.fillPath()
            use(color); line(0.12, (-0.2, 0), (-0.04, 0.16), (0.22, -0.16))
        case .forbidden: ring(0, 0, 0.48, 0.17); line(0.17, (-0.33, -0.33), (0.33, 0.33))
        case .eye, .hidden:
            ctx.move(to: p(-0.64, 0)); ctx.addQuadCurve(to: p(0.64, 0), control: p(0, -0.8)); ctx.addQuadCurve(to: p(-0.64, 0), control: p(0, 0.8)); ctx.fillPath()
            use(color); dot(0, 0, 0.25); use(ink); dot(0, 0, 0.12)
            if self == .hidden { use(color); line(0.32, (-0.42, 0.42), (0.42, -0.42)); use(ink); line(0.13, (-0.42, 0.42), (0.42, -0.42)) }

        case .plus: line(0.24, (-0.42, 0), (0.42, 0)); line(0.24, (0, -0.42), (0, 0.42))
        case .minus: line(0.24, (-0.42, 0), (0.42, 0))
        case .info: dot(0, -0.42, 0.14); line(0.22, (0, -0.04), (0, 0.48))
        case .refresh:
            arc(0, 0, 0.42, 20, 305); stroke(0.15)
            solid((0.44, -0.2), (0.14, -0.2), (0.4, -0.52))
        case .search: ring(-0.1, -0.1, 0.32, 0.15); line(0.19, (0.17, 0.17), (0.46, 0.46))
        case .play: solid((-0.22, -0.4), (0.46, 0), (-0.22, 0.4))

        case .person:
            dot(0, -0.26, 0.25)
            ctx.move(to: p(-0.48, 0.48)); ctx.addCurve(to: p(0.48, 0.48), control1: p(-0.44, -0.04), control2: p(0.44, -0.04)); ctx.closePath()
            ctx.setLineWidth(0.06); ctx.drawPath(using: .fillStroke)
        case .mail:
            box(-0.54, -0.38, 1.08, 0.76, 0.09)
            use(color); line(0.09, (-0.42, -0.24), (0, 0.1), (0.42, -0.24))
        case .phone:
            ctx.move(to: p(-0.38, -0.32)); ctx.addCurve(to: p(0.32, 0.38), control1: p(-0.36, 0.06), control2: p(-0.06, 0.36)); stroke(0.19)
            line(0.25, (-0.36, -0.36), (-0.27, -0.24)); line(0.25, (0.36, 0.36), (0.24, 0.27))
        case .chat:
            box(-0.54, -0.44, 1.08, 0.72, 0.18); solid((-0.28, 0.2), (-0.28, 0.52), (0.04, 0.22))
            use(color); for x: CGFloat in [-0.26, 0, 0.26] { dot(x, -0.08, 0.08) }
        case .home:
            solid((0, -0.52), (-0.54, -0.04), (0.54, -0.04)); box(-0.38, -0.06, 0.76, 0.54, 0.05)
            use(color); box(-0.11, 0.14, 0.22, 0.36, 0.03)
        case .web:
            ring(0, 0, 0.5, 0.11); ctx.setLineWidth(0.09); ctx.strokeEllipse(in: CGRect(x: -0.21, y: -0.5, width: 0.42, height: 1)); line(0.09, (-0.5, 0), (0.5, 0))

        case .euro: arc(0.1, 0, 0.4, 48, 312); stroke(0.16); line(0.1, (-0.5, -0.1), (0.14, -0.1)); line(0.1, (-0.5, 0.1), (0.14, 0.1))
        case .dollar:
            ctx.move(to: p(0.28, -0.24))
            ctx.addCurve(to: p(-0.28, -0.2), control1: p(0.2, -0.48), control2: p(-0.28, -0.48))
            ctx.addCurve(to: p(0.28, 0.2), control1: p(-0.28, 0.1), control2: p(0.28, -0.1))
            ctx.addCurve(to: p(-0.28, 0.24), control1: p(0.28, 0.48), control2: p(-0.2, 0.48)); stroke(0.15)
            line(0.11, (0, -0.6), (0, 0.6))
        case .percent: line(0.14, (0.3, -0.42), (-0.3, 0.42)); ring(-0.3, -0.26, 0.15, 0.12); ring(0.3, 0.26, 0.15, 0.12)
        case .cart:
            line(0.12, (-0.58, -0.38), (-0.42, -0.38), (-0.24, 0.2), (0.38, 0.2)); solid((-0.32, -0.24), (0.5, -0.24), (0.38, 0.04), (-0.24, 0.04))
            dot(-0.14, 0.42, 0.1); dot(0.3, 0.42, 0.1)
        case .document:
            solid((-0.34, -0.5), (0.12, -0.5), (0.36, -0.26), (0.36, 0.5), (-0.34, 0.5))
            use(color); for (y, x): (CGFloat, CGFloat) in [(-0.1, 0.2), (0.1, 0.2), (0.3, 0.04)] { line(0.08, (-0.18, y), (x, y)) }
        case .chart: box(-0.45, 0.06, 0.24, 0.38); box(-0.12, -0.18, 0.24, 0.62); box(0.21, -0.44, 0.24, 0.88)
        }
    }
}
