import CoreGraphics
import Foundation

/// Façon de passer d'un passage au suivant.
public enum Blend: String, CaseIterable, Sendable {
    case fade, black, white, push, slide, wipe, iris, zoom, blur
    /// Avancée à l'œil, de 0 à 1 : lente au départ et à l'arrivée.
    public static func progress(_ t: Double, of length: Double) -> Double {
        let k = length > 0 ? min(1, max(0, t / length)) : 1
        return k * k * (3 - 2 * k)
    }
}

/// Entrée ou sortie animée d'une annotation, ou d'une vidéo posée par-dessus.
public enum Motion: String, CaseIterable, Sendable {
    case fade, rise, slide, pop
    /// Durée de l'animation, en secondes du montage.
    public static let time = 0.4
    /// Où en est l'élément. Les déplacements sont des parts de l'image, vers la droite et vers le bas.
    public struct Pose: Equatable, Sendable {
        public var alpha = 1.0, dx = 0.0, dy = 0.0, scale = 1.0
        public static let still = Pose()
    }
    /// `since` : temps depuis l'apparition ; `left` : temps avant la disparition.
    public static func pose(_ enter: Motion?, _ leave: Motion?, since: Double, left: Double) -> Pose {
        let time = min(Self.time, max(0.01, (since + left) / 3))
        var p = Pose()
        for (m, t) in [(enter, since), (leave, left)] {
            guard let m, t < time else { continue }
            let k = min(1, max(0, t / time)), e = 1 - pow(1 - k, 3)
            switch m {
            case .fade: p.alpha *= k
            case .rise: p.alpha *= e; p.dy += (1 - e) * 0.06
            case .slide: p.alpha *= e; p.dx -= (1 - e) * 0.12
            case .pop: p.alpha *= min(1, k * 2.5); p.scale *= 1 + 2.4 * pow(k - 1, 3) + 1.4 * pow(k - 1, 2) // dépasse un peu, puis se pose
            }
        }
        p.scale = max(0.01, p.scale)
        return p
    }
}

/// Ambiance de couleur d'un passage.
public enum Tone: String, CaseIterable, Sendable { case vivid, warm, cool, faded, mono }

extension Clip {
    public var transition: Blend { style.flatMap(Blend.init) ?? .fade }
    public var mood: Tone? { tone.flatMap(Tone.init) }
}
extension Note {
    public func pose(at t: Double, speed: Double) -> Motion.Pose { Motion.pose(enter.flatMap(Motion.init), leave.flatMap(Motion.init), since: (t - start) / speed, left: (end - t) / speed) }
}
extension Piece {
    public func pose(at t: Double) -> Motion.Pose { Motion.pose(enter.flatMap(Motion.init), leave.flatMap(Motion.init), since: t - at, left: until - t) }
}
extension VideoEdit {
    /// Une transition fait bouger l'image : les annotations attendent qu'elle se pose.
    public func isMoving(at t: Double) -> Bool {
        guard t < filmLength, let i = locate(t)?.index else { return false }
        return clips[i].transition != .fade && t - offset(i) < blend(i)
    }
    /// La même transition à toutes les coupes ; aucune si `length` est nul.
    public mutating func setTransitions(_ s: Blend, _ length: Double) {
        for i in clips.indices.dropFirst() { clips[i].style = s == .fade ? nil : s.rawValue; clips[i].blend = length > 0 ? length : nil }
    }
    /// Passage qui commence à la coupe la plus proche de ce moment.
    public func cut(near t: Double) -> Int? { clips.indices.dropFirst().min { abs(offset($0) - t) < abs(offset($1) - t) } }
    /// Place de la vidéo principale quand elle est encadrée.
    public static let framed = CGRect(x: 0.06, y: 0.06, width: 0.88, height: 0.88)
    public var frameTint: Backdrop.Tint? { frame.flatMap(Backdrop.Tint.init) }
}

/// Modèle d'effets : transitions, animations, couleurs et cadre réglés d'un seul coup.
public enum Look: String, CaseIterable, Sendable {
    case plain, sober, lively, show, story
    var blend: (Blend, Double) { switch self { case .plain: (.fade, 0); case .sober: (.fade, 0.5); case .lively: (.push, 0.5); case .show: (.slide, 0.5); case .story: (.black, 1) } }
    var enter: Motion? { switch self { case .plain: nil; case .sober, .story: .fade; case .lively: .pop; case .show: .rise } }
    var leave: Motion? { self == .plain ? nil : .fade }
    var tone: Tone? { self == .story ? .warm : self == .lively ? .vivid : nil }
    var frame: Backdrop.Tint? { self == .show ? .navy : nil }
}
extension VideoEdit {
    /// Règle tout le montage. Ce qui est écrit, coupé ou placé ne bouge pas.
    public mutating func apply(_ l: Look) {
        setTransitions(l.blend.0, l.blend.1)
        for i in clips.indices { clips[i].tone = l.tone?.rawValue }
        for i in notes.indices where !notes[i].hides { notes[i].enter = l.enter?.rawValue; notes[i].leave = l.leave?.rawValue }
        for i in pieces.indices where track(pieces[i].track)?.isVideo == true { pieces[i].enter = l.enter?.rawValue; pieces[i].leave = l.leave?.rawValue }
        frame = l.frame?.rawValue
    }
}
