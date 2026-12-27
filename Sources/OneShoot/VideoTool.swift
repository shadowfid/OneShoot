import CoreGraphics
import OneShootCore

/// Ce qu'on peut poser sur une vidéo.
enum VideoTool: String, CaseIterable {
    case select, text, callout, arrow, rectangle, ellipse, highlight, number, blur, zoom

    init(_ a: Annotation) { self = a.kind == .pixelate ? .blur : VideoTool(rawValue: a.kind.rawValue) ?? .select }

    var kind: AnnotationKind { self == .blur ? .pixelate : AnnotationKind(rawValue: rawValue) ?? .rectangle }
    var label: String {
        switch self {
        case .select: tr("Sélection"); case .text: tr("Texte"); case .callout: tr("Bulle"); case .arrow: tr("Flèche"); case .rectangle: tr("Rectangle")
        case .ellipse: tr("Ellipse"); case .highlight: tr("Surligneur"); case .number: tr("Numéro"); case .blur: tr("Flouter"); case .zoom: tr("Zoom")
        }
    }
    var symbol: String {
        switch self {
        case .select: "cursorarrow"; case .text: "textformat"; case .callout: "text.bubble"; case .arrow: "arrow.up.right"; case .rectangle: "rectangle"
        case .ellipse: "circle"; case .highlight: "highlighter"; case .number: "1.circle.fill"; case .blur: "checkerboard.rectangle"; case .zoom: "plus.magnifyingglass"
        }
    }
    var sample: Annotation {
        var a = Annotation(kind: kind, start: .zero, end: .zero, color: self == .highlight ? .yellow : self == .blur ? .black : .red, fontSize: self == .number || self == .callout ? 18 : 24)
        a.strength = 0.6
        return a
    }

    /// Élément tracé de `a` à `b`, ou rien si le geste est trop court pour ce qu'on dessine.
    func made(_ look: Annotation, from a: CGPoint, to b: CGPoint, number: Int, in size: CGSize) -> Annotation? {
        var n = look
        n.id = .init()
        n.start = a; n.end = b
        let long = hypot(b.x - a.x, b.y - a.y) >= 6
        switch self {
        case .select, .zoom: return nil
        case .text: n.text = tr("Votre texte"); n.end = a
        case .number: n.text = String(number); n.end = a
        case .callout: // la pointe reste là où le geste a commencé
            n.text = tr("Votre texte"); n.start = b; n.end = a
            return n.settled(in: CGRect(origin: .zero, size: size))
        default: return long ? n : nil
        }
        return n
    }
}

extension Annotation {
    enum Handle: Equatable { case start, end, edge(Grip) }

    var videoHandles: [(Handle, CGPoint)] {
        switch kind {
        case .arrow: [(.start, start), (.end, end)]
        case .number: []
        case .callout: [(.end, end)] + Grip.all.filter { $0.dy == 0 }.map { (.edge($0), $0.point(in: frame)) }
        case .text: Grip.all.filter { $0.dy == 0 }.map { (.edge($0), $0.point(in: frame)) }
        default: Grip.all.map { (.edge($0), $0.point(in: frame)) }
        }
    }
    func pulled(_ h: Handle, to p: CGPoint) -> Annotation {
        var a = self
        switch h {
        case .start: a.start = p
        case .end: a.end = p
        case .edge(let g):
            if kind.isWritten { return resized(g, to: p) }
            let r = g.resize(frame, to: p)
            a.start = r.origin; a.end = CGPoint(x: r.maxX, y: r.maxY)
        }
        return a
    }
}
