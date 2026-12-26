// Dessine l'icône de l'app et écrit les tailles attendues par iconutil.
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])

func icon(_ px: Int) -> Data {
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let u = CGFloat(px) / 1024
    ctx.scaleBy(x: u, y: u)
    // Le dessin est décrit sur une grille de 1024, origine en haut à gauche.
    ctx.translateBy(x: 0, y: 1024); ctx.scaleBy(x: 1, y: -1)
    // Marge standard des icônes macOS autour de la plaque.
    ctx.translateBy(x: 100, y: 100); ctx.scaleBy(x: 824.0 / 1024, y: 824.0 / 1024)
    ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: 1024, height: 1024), cornerWidth: 230, cornerHeight: 230, transform: nil))
    ctx.setFillColor(CGColor(srgbRed: 14 / 255, green: 34 / 255, blue: 48 / 255, alpha: 1))
    ctx.fillPath()

    // Logo 5AB : huit lames d'obturateur, dont une rouge (départ sur le cercle, pointe intérieure, retour sur le cercle) et un point.
    let c = CGPoint(x: 512.5, y: 511), r: CGFloat = 358
    let blades: [[(CGFloat, CGFloat)]] = [
        [(296, 227), (617, 288), (527, 154)], [(556, 156), (745, 436), (779, 276)],
        [(798, 298), (733, 616), (871, 519)], [(869, 548), (590, 745), (753, 775)],
        [(731, 796), (406, 734), (498, 868)], [(468, 868), (279, 589), (246, 747)],
        [(225, 724), (290, 407), (155, 502)], [(157, 472), (436, 277), (274, 248)]]
    let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    let red = CGColor(srgbRed: 230 / 255, green: 57 / 255, blue: 70 / 255, alpha: 1)
    for (i, b) in blades.enumerated() {
        ctx.setFillColor(i == 3 ? red : white)
        let a0 = atan2(b[0].1 - c.y, b[0].0 - c.x), a1 = atan2(b[2].1 - c.y, b[2].0 - c.x)
        ctx.move(to: CGPoint(x: b[1].0, y: b[1].1))
        // Le petit arc entre les deux points du bord.
        var d = a1 - a0
        while d > .pi { d -= 2 * .pi }
        while d < -.pi { d += 2 * .pi }
        ctx.addArc(center: c, radius: r, startAngle: a0, endAngle: a0 + d, clockwise: d < 0)
        ctx.closePath(); ctx.fillPath()
    }
    ctx.setFillColor(red)
    ctx.fillEllipse(in: CGRect(x: c.x - 99, y: c.y - 99, width: 198, height: 198))
    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

for s in [16, 32, 128, 256, 512] {
    try icon(s).write(to: out.appendingPathComponent("icon_\(s)x\(s).png"))
    try icon(s * 2).write(to: out.appendingPathComponent("icon_\(s)x\(s)@2x.png"))
}
