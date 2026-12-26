import AppKit

/// Pot de peinture penché, avec sa goutte. macOS n'a pas ce symbole.
enum Bucket {
    static let icon: NSImage = {
        let i = NSImage(size: NSSize(width: 20, height: 18), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setLineWidth(1.6); ctx.setLineJoin(.round); ctx.setLineCap(.round)
            ctx.addLines(between: [CGPoint(x: 8.2, y: 2.6), CGPoint(x: 15, y: 9.4), CGPoint(x: 8.6, y: 15.8), CGPoint(x: 1.8, y: 9)]); ctx.closePath(); ctx.strokePath()
            ctx.addLines(between: [CGPoint(x: 1.9, y: 9.3), CGPoint(x: 14.9, y: 9.3), CGPoint(x: 8.6, y: 15.7)]); ctx.closePath(); ctx.fillPath()
            ctx.move(to: CGPoint(x: 5.4, y: 1)); ctx.addLine(to: CGPoint(x: 9.6, y: 5.2)); ctx.strokePath()
            ctx.move(to: CGPoint(x: 17.4, y: 10.6))
            ctx.addCurve(to: CGPoint(x: 17.4, y: 16.4), control1: CGPoint(x: 20.4, y: 14.4), control2: CGPoint(x: 19.4, y: 16.4))
            ctx.addCurve(to: CGPoint(x: 17.4, y: 10.6), control1: CGPoint(x: 15.4, y: 16.4), control2: CGPoint(x: 14.4, y: 14.4))
            ctx.fillPath()
            return true
        }
        i.isTemplate = true
        return i
    }()
}
