import AppKit
import OneShootCore

/// Pointeurs de l'éditeur : chaque geste a le sien, pour savoir ce qu'on va faire avant de cliquer.
@MainActor
enum EditCursor {
    /// Double flèche dans le sens où le bord ou le coin se tire.
    static func resize(_ g: Grip) -> NSCursor {
        g.dx == 0 ? upDown : g.dy == 0 ? leftRight : g.dx == g.dy ? falling : rising
    }
    static let leftRight = arrows([0])
    static let upDown = arrows([.pi / 2])
    /// Du haut à gauche au bas à droite, puis l'autre diagonale.
    static let falling = arrows([-.pi / 4])
    static let rising = arrows([.pi / 4])
    /// Quatre flèches : le bout d'une flèche ou d'une bulle se pose n'importe où.
    static let anywhere = arrows([0, .pi / 2])

    private static func arrows(_ angles: [CGFloat]) -> NSCursor {
        let side: CGFloat = 28, image = NSImage(size: NSSize(width: side, height: side), flipped: false) { box in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let p = CGMutablePath(), r: CGFloat = 11, h: CGFloat = 4.5
            for a in angles {
                let t = CGAffineTransform(translationX: box.midX, y: box.midY).rotated(by: a)
                p.move(to: CGPoint(x: -r, y: 0), transform: t); p.addLine(to: CGPoint(x: r, y: 0), transform: t)
                for s in [CGFloat(-1), 1] {
                    p.move(to: CGPoint(x: s * (r - h), y: h), transform: t)
                    p.addLine(to: CGPoint(x: s * r, y: 0), transform: t)
                    p.addLine(to: CGPoint(x: s * (r - h), y: -h), transform: t)
                }
            }
            ctx.setLineCap(.round); ctx.setLineJoin(.round)
            for (w, c) in [(CGFloat(5), CGColor(gray: 1, alpha: 1)), (2.2, Theme.navyNS.cgColor)] {
                ctx.addPath(p); ctx.setLineWidth(w); ctx.setStrokeColor(c); ctx.strokePath()
            }
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: side / 2, y: side / 2))
    }
}
