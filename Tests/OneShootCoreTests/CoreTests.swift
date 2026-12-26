import ImageIO
import PDFKit
import CoreGraphics
import Foundation
import Testing
@testable import OneShootCore

private let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

/// Image de test : moitié gauche noire, moitié droite blanche ; un pixel sur deux inversé dans `noisy`.
private func image(_ w: Int, _ h: Int, noisy: Bool = false) -> CGImage {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
    if noisy {
        for x in stride(from: 0, to: w, by: 2) { ctx.fill(CGRect(x: x, y: 0, width: 1, height: h)) }
    } else {
        ctx.fill(CGRect(x: 0, y: 0, width: w / 2, height: h))
    }
    return ctx.makeImage()!
}

/// Couleur d'un pixel, origine en haut à gauche.
private func pixel(_ img: CGImage, _ x: Int, _ y: Int) -> [Int] {
    var d = [UInt8](repeating: 0, count: 4)
    let ctx = CGContext(data: &d, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: sRGB,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(img, in: CGRect(x: -x, y: y - img.height + 1, width: img.width, height: img.height))
    return d.map(Int.init)
}

private func isRed(_ p: [Int]) -> Bool { p[0] > 200 && p[1] < 90 && p[2] < 90 }

@Test func rendersAtFullResolutionAndRightWayUp() throws {
    // Encadré en haut à gauche, sur une image Retina (2 pixels par point).
    let a = Annotation(kind: .rectangle, start: CGPoint(x: 10, y: 10), end: CGPoint(x: 60, y: 40), lineWidth: 4)
    let out = try #require(Renderer.render(image: image(400, 200), scale: 2, state: EditState(annotations: [a])))
    #expect(out.width == 400 && out.height == 200)
    #expect(isRed(pixel(out, 60, 22)))        // bord haut
    #expect(pixel(out, 60, 50)[0] < 10)       // intérieur transparent
    #expect(!isRed(pixel(out, 60, 178)))      // rien en bas : l'image n'est pas retournée
    #expect(pixel(out, 390, 100)[0] > 245)
}

@Test func cropKeepsAnnotationsInPlace() throws {
    let a = Annotation(kind: .rectangle, start: CGPoint(x: 100, y: 50), end: CGPoint(x: 150, y: 80), lineWidth: 6)
    let state = EditState(annotations: [a], crop: CGRect(x: 90, y: 40, width: 80, height: 50))
    let out = try #require(Renderer.render(image: image(400, 200), scale: 2, state: state))
    #expect(out.width == 160 && out.height == 100)
    #expect(isRed(pixel(out, 60, 24)))
}

@Test func pixelateDestroysDetail() throws {
    let src = image(400, 200, noisy: true)
    let a = Annotation(kind: .pixelate, start: CGPoint(x: 20, y: 20), end: CGPoint(x: 180, y: 80))
    let out = try #require(Renderer.render(image: src, scale: 2, state: EditState(annotations: [a])))
    let inside = (100..<120).map { pixel(out, $0, 100)[0] }
    #expect(inside.max()! - inside.min()! < 12)
    let outside = (0..<20).map { pixel(out, $0, 5)[0] }
    #expect(outside.max()! - outside.min()! > 200)
}

@Test func rectangleIsGrabbedByItsBorder() {
    let a = Annotation(kind: .rectangle, start: .zero, end: CGPoint(x: 100, y: 100), lineWidth: 4)
    #expect(a.contains(CGPoint(x: 2, y: 50), tolerance: 3))
    #expect(!a.contains(CGPoint(x: 50, y: 50), tolerance: 3))
}

@Test func arrowHitFollowsTheSegment() {
    let a = Annotation(kind: .arrow, start: .zero, end: CGPoint(x: 100, y: 100), lineWidth: 4)
    #expect(a.contains(CGPoint(x: 52, y: 48), tolerance: 3))
    #expect(!a.contains(CGPoint(x: 90, y: 10), tolerance: 3))
}

@Test func resizingPastTheOppositeSideFlips() {
    let r = Grip(1, 0).resize(CGRect(x: 10, y: 10, width: 50, height: 20), to: CGPoint(x: 0, y: 99))
    #expect(r == CGRect(x: 0, y: 10, width: 10, height: 20))
}

@Test func storeRoundTrips() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("oneshoot-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let store = try CaptureStore(root: root)
    let old = try store.add(image: image(40, 20), scale: 2, title: "Ancienne", date: Date(timeIntervalSince1970: 1000))
    var new = try store.add(image: image(80, 60), scale: 2, title: "Récente")
    new.state = EditState(annotations: [Annotation(kind: .text, start: .zero, end: .zero, text: "Été")], crop: CGRect(x: 1, y: 2, width: 3, height: 4))
    try store.save(new)
    // Un dossier abîmé ne doit pas empêcher de charger le reste.
    try FileManager.default.createDirectory(at: root.appendingPathComponent("abime"), withIntermediateDirectories: true)
    #expect(store.load() == [new, old])
    #expect(store.original(new.id)?.width == 80)
    #expect(store.thumbnail(old, maxPixels: 10)?.width == 10)
}

@Test(arguments: AnnotationKind.shapes) func shapesAreHollowOrFilled(kind: AnnotationKind) throws {
    // Sur la moitié noire de l'image ; le centre bas du cadre est dans les trois formes.
    var a = Annotation(kind: kind, start: CGPoint(x: 10, y: 10), end: CGPoint(x: 90, y: 90), lineWidth: 4)
    let middle = CGPoint(x: 50, y: 60)
    let hollow = try #require(Renderer.render(image: image(400, 200), scale: 2, state: EditState(annotations: [a])))
    #expect(pixel(hollow, 100, 120)[0] < 10)
    #expect(!a.contains(middle, tolerance: 3))
    a.filled = true
    let full = try #require(Renderer.render(image: image(400, 200), scale: 2, state: EditState(annotations: [a])))
    #expect(isRed(pixel(full, 100, 120)))
    #expect(a.contains(middle, tolerance: 3))
}

@Test func annotationsFromVersion01StillOpen() throws {
    let json = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","kind":"rectangle","start":[1,2],"end":[30,40],"color":{"r":1,"g":0,"b":0},"lineWidth":4,"text":"","fontSize":20}"#
    let a = try JSONDecoder().decode(Annotation.self, from: Data(json.utf8))
    #expect(a.filled == false && a.frame == CGRect(x: 1, y: 2, width: 29, height: 38))
}

@Test func calloutTailReachesItsTip() throws {
    let a = Annotation(kind: .callout, start: CGPoint(x: 50, y: 25), end: CGPoint(x: 50, y: 90), text: "Ici", fontSize: 12)
    let out = try #require(Renderer.render(image: image(400, 200), scale: 2, state: EditState(annotations: [a])))
    #expect(isRed(pixel(out, 100, 150)))
    #expect(!isRed(pixel(out, 100, 190)))
    #expect(a.contains(CGPoint(x: 50, y: 75), tolerance: 0))
    #expect(!a.contains(CGPoint(x: 70, y: 75), tolerance: 0))
}

@Test func calloutNeverHidesWhatItShows() {
    let bounds = CGRect(x: 0, y: 0, width: 400, height: 300)
    for tip in [CGPoint(x: 0, y: 0), CGPoint(x: 400, y: 0), CGPoint(x: 0, y: 300), CGPoint(x: 400, y: 300), CGPoint(x: 200, y: 150)] {
        for (dx, dy) in [(0, 0), (30, 0), (-30, 0), (0, 30), (0, -30), (25, -25)] as [(CGFloat, CGFloat)] {
            let a = Annotation(kind: .callout, start: CGPoint(x: tip.x + dx, y: tip.y + dy), end: tip, text: "Une remarque un peu longue\nsur deux lignes")
                .settled(in: bounds)
            #expect(bounds.contains(a.frame), "\(tip) \(dx) \(dy)")
            #expect(!a.frame.contains(tip), "\(tip) \(dx) \(dy)")
        }
    }
}

@Test(arguments: CalloutStyle.allCases) func everyCalloutShowsItsTarget(style: CalloutStyle) throws {
    var a = Annotation(kind: .callout, start: CGPoint(x: 50, y: 25), end: CGPoint(x: 50, y: 85), text: "Ici", fontSize: 12)
    a.callout = style
    let out = try #require(Renderer.render(image: image(400, 200), scale: 2, state: EditState(annotations: [a])))
    // Au bout, à quelques points près selon le dessin, on trouve la couleur de la bulle.
    #expect((156...170).contains { isRed(pixel(out, 100, $0)) }, "\(style)")
    #expect(!isRed(pixel(out, 100, 190)))
    #expect(a.contains(a.start, tolerance: 0))
    #expect(!a.contains(CGPoint(x: 90, y: 80), tolerance: 0))
}

@Test func longCalloutsWrapAndCanBeWidened() {
    let text = "Une remarque assez longue pour tenir sur plusieurs lignes dans la bulle"
    let a = Annotation(kind: .callout, start: CGPoint(x: 300, y: 200), end: .zero, text: text, fontSize: 16)
    let one = Annotation(kind: .callout, start: CGPoint(x: 300, y: 200), end: .zero, text: "Ici", fontSize: 16)
    #expect(a.frame.width <= 16 * 16 + 2 * a.padding.width && a.frame.height > one.frame.height)
    let wide = a.resized(Grip(1, 0), to: CGPoint(x: a.frame.maxX + 200, y: 0))
    #expect(abs(wide.frame.minX - a.frame.minX) < 0.01 && abs(wide.frame.minY - a.frame.minY) < 0.01)
    #expect(abs(wide.frame.maxX - (a.frame.maxX + 200)) < 0.01 && wide.frame.height < a.frame.height)
    // On ne peut pas la réduire à rien.
    #expect(a.resized(Grip(-1, 0), to: CGPoint(x: 5000, y: 0)).frame.width >= 48)
}

// « Ombre » n’en fait pas partie : elle assombrit sans rien cacher.
@Test(arguments: [BlurMode.mosaic, .soft, .solid]) func blurCoversInsideOrAround(mode: BlurMode) throws {
    // Rayures verticales d'un pixel : le moindre détail conservé se voit.
    let w = 200, h = 200
    var px = [UInt32](repeating: 0xFFFF_FFFF, count: w * h)
    for i in 0..<(w * h) where (i % w) % 2 == 0 { px[i] = 0xFF00_0000 }
    let stripes = px.withUnsafeMutableBytes {
        CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
    }
    func detail(_ i: CGImage, _ x: Int, _ y: Int) -> Int { abs(Int(pixel(i, x, y)[0]) - Int(pixel(i, x + 1, y)[0])) }
    var a = Annotation(kind: .pixelate, start: CGPoint(x: 50, y: 50), end: CGPoint(x: 150, y: 150), color: .black)
    a.blur = mode; a.strength = 0
    let inside = try #require(Renderer.render(image: stripes, scale: 1, state: EditState(annotations: [a])))
    #expect(detail(inside, 100, 100) < 40 && detail(inside, 20, 20) > 200)
    a.outside = true
    let around = try #require(Renderer.render(image: stripes, scale: 1, state: EditState(annotations: [a])))
    #expect(detail(around, 100, 100) > 200 && detail(around, 20, 20) < 40)
    a.outside = false; a.oval = true
    let oval = try #require(Renderer.render(image: stripes, scale: 1, state: EditState(annotations: [a])))
    #expect(detail(oval, 100, 100) < 40 && detail(oval, 53, 53) > 200) // le coin reste net
    // Deux zones « autour » : chacune reste nette.
    var b = a, c = a
    b.oval = false; b.outside = true; b.end = CGPoint(x: 90, y: 90)
    c.oval = false; c.outside = true; c.start = CGPoint(x: 110, y: 110)
    let two = try #require(Renderer.render(image: stripes, scale: 1, state: EditState(annotations: [b, c])))
    #expect(detail(two, 70, 70) > 200 && detail(two, 130, 130) > 200 && detail(two, 100, 100) < 40)
}

@Test func trashedCapturesLeaveTheLibrary() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("oneshoot-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let store = try CaptureStore(root: root)
    let keep = try store.add(image: image(20, 20), scale: 1, title: "À garder")
    let gone = try store.add(image: image(20, 20), scale: 1, title: "À jeter")
    let url = try #require(try store.trash(gone.id))
    // Récupérable dans la corbeille ; on y efface seulement ce que ce test vient d'y mettre.
    #expect(FileManager.default.fileExists(atPath: url.path))
    try FileManager.default.removeItem(at: url)
    #expect(store.load() == [keep])
}

@Test func brushCoversOnlyItsPath() throws {
    var a = Annotation(kind: .pixelate, start: .zero, end: .zero, color: .red, lineWidth: 20)
    a.blur = .solid
    a.points = [CGPoint(x: 20, y: 20), CGPoint(x: 80, y: 20), CGPoint(x: 80, y: 80)]
    let out = try #require(Renderer.render(image: image(400, 200), scale: 2, state: EditState(annotations: [a])))
    #expect(isRed(pixel(out, 100, 40)) && isRed(pixel(out, 160, 120)))
    #expect(!isRed(pixel(out, 80, 120))) // dans le cadre, mais hors du trait
    #expect(a.frame == CGRect(x: 10, y: 10, width: 80, height: 80))
    #expect(a.contains(CGPoint(x: 50, y: 22), tolerance: 0) && !a.contains(CGPoint(x: 30, y: 70), tolerance: 0))
    #expect(a.moved(dx: 5, dy: 0).frame.minX == 15)
    let back = try JSONDecoder().decode(Annotation.self, from: JSONEncoder().encode(a))
    #expect(back == a)
}

@Test(arguments: ExportFormat.allCases, [false, true]) func exportsEveryFormat(format: ExportFormat, reduced: Bool) throws {
    let data = try #require(Renderer.exportData(image(400, 200), scale: 2, format: format, reduced: reduced))
    if format == .pdf {
        let provider = try #require(CGDataProvider(data: data as CFData))
        let doc = try #require(CGPDFDocument(provider))
        #expect(doc.numberOfPages == 1 && doc.page(at: 1)?.getBoxRect(.mediaBox).size == CGSize(width: 200, height: 100))
        return
    }
    let src = try #require(CGImageSourceCreateWithData(data as CFData, nil))
    #expect(CGImageSourceGetType(src) as String? == format.type.identifier)
    let img = try #require(CGImageSourceCreateImageAtIndex(src, 0, nil))
    #expect(img.width == (reduced ? 200 : 400) && img.height == (reduced ? 100 : 200))
}

@Test(arguments: [
    ("Écrire à marie.dupont@exemple.fr avant lundi", ["marie.dupont@exemple.fr"]),
    ("Tél. 06 12 34 56 78 ou +225 07 08 09 10 11", ["+225 07 08 09 10 11", "06 12 34 56 78"]),
    ("IBAN FR76 3000 6000 0112 3456 7890 189", ["FR76 3000 6000 0112 3456 7890 189"]),
    ("Carte 4970 1012 3456 7890 fin 12/28", ["4970 1012 3456 7890"]),
    ("Facture 2026-118 du 26/12/2026, total 1 250,00 EUR", []),
    ("RÉUNION AVEC TOUT LE SERVICE COMMERCIAL", []),
]) func findsSensitiveData(line: String, expected: [String]) {
    #expect(Reading.sensitiveRanges(in: line).map { String(line[$0]) }.sorted() == expected.sorted())
}

@Test func readsTextInsideAnImage() throws {
    let page = Annotation(kind: .text, start: CGPoint(x: 20, y: 20), end: .zero, color: .white, text: "Bonjour Paul", fontSize: 24)
    let mail = Annotation(kind: .text, start: CGPoint(x: 20, y: 120), end: .zero, color: .white, text: "paul@exemple.fr", fontSize: 24)
    let img = try #require(Renderer.render(image: image(800, 400), scale: 2, state: EditState(annotations: [page, mail])))
    let r = try Reading.read(img, scale: 2)
    #expect(r.text.contains("Bonjour Paul") && r.text.contains("paul@exemple.fr"))
    let box = try #require(r.sensitive.first)
    #expect(r.sensitive.count == 1 && box.midY > 120 && box.midY < 155 && box.minX > 10 && box.maxX < 260)
    // Ce qui est flouté ou hors de la feuille n'est pas copié.
    var blur = Annotation(kind: .pixelate, start: box.origin, end: CGPoint(x: box.maxX, y: box.maxY))
    #expect(r.visibleText(EditState(annotations: [blur])) == "Bonjour Paul")
    blur.outside = true
    #expect(r.visibleText(EditState(annotations: [blur])) == "paul@exemple.fr")
    #expect(r.visibleText(EditState(crop: CGRect(x: 0, y: 0, width: 400, height: 80))) == "Bonjour Paul")
}

private func shade(_ img: CGImage, _ x: Int, _ y: Int) -> [Int] {
    var p = [UInt8](repeating: 0, count: 4)
    let ctx = CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(img, in: CGRect(x: -x, y: y - img.height + 1, width: img.width, height: img.height))
    return p.map(Int.init)
}
private func plain(_ w: Int, _ h: Int, _ c: RGBA = .white) -> CGImage {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(c.cgColor()); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    return ctx.makeImage()!
}

@Test func spotlightDarkensAroundAndNeverUncovers() throws {
    var spot = Annotation(kind: .pixelate, start: CGPoint(x: 20, y: 20), end: CGPoint(x: 60, y: 60))
    spot.blur = .shade; spot.outside = true
    var hide = Annotation(kind: .pixelate, start: CGPoint(x: 30, y: 30), end: CGPoint(x: 50, y: 50), color: .red)
    hide.blur = .solid
    let out = try #require(Renderer.render(image: plain(100, 100), scale: 1, state: EditState(annotations: [hide, spot])))
    #expect(shade(out, 25, 25)[0] == 255)                    // la zone garde ses couleurs
    #expect((80...160).contains(shade(out, 5, 5)[0]))        // le reste est assombri, pas noir
    #expect(shade(out, 40, 40)[1] < 80)                      // ce qui est caché le reste
    // Un flou « autour » reste entier sous un projecteur posé après lui.
    var around = Annotation(kind: .pixelate, start: CGPoint(x: 60, y: 60), end: CGPoint(x: 90, y: 90), color: .red)
    around.blur = .solid; around.outside = true
    let both = try #require(Renderer.render(image: plain(100, 100), scale: 1, state: EditState(annotations: [around, spot])))
    #expect(shade(both, 40, 40)[1] < 80)
}

@Test func backdropAddsAMarginAndKeepsTheImage() throws {
    var s = EditState()
    s.backdrop = Backdrop(tint: .red, margin: 30)
    let out = try #require(Renderer.render(image: plain(400, 200), scale: 2, state: s))
    #expect(out.width == 520 && out.height == 320)
    #expect(shade(out, 260, 160) == [255, 255, 255, 255])
    let corner = shade(out, 2, 2)
    #expect(corner[0] > 200 && corner[1] < 120 && corner[3] == 255)
    // Avec un recadrage, la marge entoure la partie gardée.
    s.crop = CGRect(x: 50, y: 20, width: 100, height: 50)
    let cut = try #require(Renderer.render(image: plain(400, 200), scale: 2, state: s))
    #expect(cut.width == 320 && cut.height == 220)
    // Une capture d'avant cette version se relit sans fond.
    #expect(try JSONDecoder().decode(EditState.self, from: Data(#"{"annotations":[]}"#.utf8)).backdrop == nil)
    #expect(try JSONDecoder().decode(EditState.self, from: JSONEncoder().encode(s)) == s)
}

@Test func montageKeepsProportions() throws {
    let m = try #require(Montage.sideBySide((plain(400, 200, .red), 2), (plain(300, 300, .blue), 1), titles: ("Avant", "Après")))
    // Hauteur commune : 100 points, celle de la première image.
    #expect(m.scale == 2 && m.image.width == 2 * (24 + 200 + 24 + 100 + 24) && m.image.height == 2 * (60 + 100 + 24))
    #expect(m.annotations.map(\.text) == ["Avant", "Après"])
    #expect(shade(m.image, 200, 200)[0] > 200 && shade(m.image, 600, 200)[2] > 200)
}

@Test func guideFlowsOverPages() throws {
    let long = String(repeating: "Vérifiez chaque ligne avant de valider. ", count: 300)
    let steps = ["Ouvrez le menu Factures.", "", long, "Cliquez sur Envoyer."].compactMap { Guide.Step(image: plain(1200, 800), scale: 2, text: $0) }
    let data = try #require(Guide.pdf(title: "Envoyer une facture", steps: steps))
    let doc = try #require(PDFDocument(data: data))
    let text = try #require(doc.string)
    #expect(doc.pageCount >= 3 && doc.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 595, height: 842))
    #expect(text.contains("Envoyer une facture") && text.contains("Ouvrez le menu Factures.") && text.contains("Cliquez sur Envoyer."))
    #expect(text.contains("Page 1 sur \(doc.pageCount)"))
    #expect(Guide.pdf(title: "Vide", steps: []) == nil)
}

@Test func shadedTextIsStillCopied() {
    var r = Reading()
    r.lines = [.init(text: "haut", box: CGRect(x: 10, y: 10, width: 20, height: 10)), .init(text: "bas", box: CGRect(x: 10, y: 80, width: 20, height: 10))]
    var a = Annotation(kind: .pixelate, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 50, y: 30)), b = Annotation(kind: .pixelate, start: CGPoint(x: 0, y: 70), end: CGPoint(x: 50, y: 100))
    a.outside = true; b.outside = true
    #expect(r.visibleText(EditState(annotations: [a, b])) == "haut\nbas") // les deux zones restent nettes
    a.blur = .shade
    #expect(r.visibleText(EditState(annotations: [a])) == "haut\nbas")
}
