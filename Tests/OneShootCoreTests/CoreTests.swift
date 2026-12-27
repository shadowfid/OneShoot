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

/// Si une façon de lire échoue, la suivante prend le relais ; si toutes échouent, l'erreur remonte.
@Test func readingSurvivesAFailure() throws {
    let t = Annotation(kind: .text, start: CGPoint(x: 20, y: 20), end: .zero, color: .white, text: "Bonjour Paul", fontSize: 24)
    let img = try #require(Renderer.render(image: image(800, 400), scale: 2, state: EditState(annotations: [t])))
    var tried: [Reading.Way] = []
    let r = try Reading.recognize(img) { _, way in tried.append(way); if way != .fast { throw CocoaError(.featureUnsupported) } }
    #expect(tried == [.processor, .system, .fast] && r.results?.isEmpty == false)
    tried = []
    _ = try Reading.recognize(img) { _, way in tried.append(way) }
    #expect(tried == [.processor])
    var failed = false
    do { _ = try Reading.recognize(img) { _, _ in throw CocoaError(.featureUnsupported) } } catch { failed = true }
    #expect(failed)
}

private func words(_ list: [(String, CGFloat, CGFloat, CGFloat, CGFloat)]) -> Reading {
    var r = Reading()
    r.lines = list.map { .init(text: $0.0, box: CGRect(x: $0.1, y: $0.2, width: $0.3, height: $0.4)) }
    return r
}

@Test func textOfAnAreaOnly() {
    let r = words([("Titre", 40, 20, 400, 20), ("gauche", 40, 100, 100, 14), ("droite", 300, 100, 100, 14), ("bas", 40, 200, 100, 14)])
    #expect(r.visibleText(EditState(), in: CGRect(x: 30, y: 90, width: 120, height: 40)) == "gauche")
    #expect(r.visibleText(EditState(), in: CGRect(x: 30, y: 90, width: 400, height: 40)) == "gauche\ndroite")
    // Un bout de ligne seul donne la ligne ; un endroit vide ne donne rien.
    #expect(r.visibleText(EditState(), in: CGRect(x: 30, y: 10, width: 60, height: 40)) == "Titre")
    #expect(r.visibleText(EditState(), in: CGRect(x: 30, y: 140, width: 400, height: 30)).isEmpty)
}

@Test func readsATable() throws {
    // Des textes sur plusieurs lignes, avec des colonnes de hauteurs différentes.
    let airy = words([("Où", 40, 20, 20, 14), ("Français", 190, 20, 60, 14), ("Anglais", 420, 20, 90, 14),
                      ("Aide du réglage 1,", 40, 60, 90, 11), ("Quand la liste est repliée, à", 190, 60, 180, 14), ("When the list is hidden", 420, 60, 170, 14),
                      ("ordinateur", 40, 74, 50, 11), ("l’ordinateur.", 190, 77, 180, 14),
                      ("Réglage 2", 40, 120, 50, 11), ("Ouvrir", 190, 120, 80, 14), ("Open the list", 420, 120, 150, 14), ("sentence", 420, 137, 60, 14)])
    #expect(airy.table(EditState()) == [["Où", "Français", "Anglais"], ["Aide du réglage 1, ordinateur", "Quand la liste est repliée, à l’ordinateur.", "When the list is hidden"],
                                        ["Réglage 2", "Ouvrir", "Open the list sentence"]])
    // Deux rangées seulement, l'une de trois lignes.
    let few = words([("Aide 1", 40, 60, 90, 11), ("Quand la liste", 190, 60, 180, 14), ("ordinateur", 40, 74, 50, 11), ("est repliée,", 190, 77, 180, 14), ("seul.", 190, 94, 40, 14),
                     ("Aide 2", 40, 134, 90, 11), ("Pour le", 190, 134, 180, 14), ("téléphone", 40, 148, 50, 11), ("reste.", 190, 151, 60, 14)])
    #expect(few.table(EditState()) == [["Aide 1 ordinateur", "Quand la liste est repliée, seul."], ["Aide 2 téléphone", "Pour le reste."]])
    // Un tableur serré : chaque ligne reste une ligne, et une case vide garde sa place.
    let tight = words([("Mois", 10, 10, 40, 14), ("Total", 100, 10, 40, 14), ("Mai", 10, 28, 30, 14), ("12", 124, 28, 16, 14), ("Juin", 10, 46, 30, 14), ("Juillet", 10, 64, 40, 14), ("150", 116, 64, 24, 14)])
    #expect(tight.table(EditState()) == [["Mois", "Total"], ["Mai", "12"], ["Juin", ""], ["Juillet", "150"]])
    let plain = words([("une ligne", 10, 10, 200, 14), ("deux lignes", 10, 28, 220, 14), ("trois lignes", 10, 46, 210, 14), ("quatre", 10, 64, 90, 14)])
    #expect(plain.table(EditState()) == nil && Reading().table(EditState()) == nil)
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

/// Page factice : des lignes de texte toutes différentes, avec des blancs entre elles.
private func longPage(_ w: Int, _ h: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(.white); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    var seed: UInt64 = 7
    func next(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int(seed >> 33) % n }
    ctx.setFillColor(CGColor(gray: 0.1, alpha: 1))
    for y in stride(from: 10, to: h - 20, by: 26) where next(6) > 0 {
        var x = 80
        while x < w - 60 { let n = 6 + next(40); ctx.fill(CGRect(x: x, y: y + next(3), width: n, height: 11)); x += n + 5 + next(9) }
    }
    return ctx.makeImage()!
}
/// Ce que montre la fenêtre à la position `y`, avec en option un en-tête, un pied et un menu fixes.
private func view(_ page: CGImage, _ y: Int, _ h: Int, bars: Bool = false) -> CGImage {
    let ctx = CGContext(data: nil, width: page.width, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(page, in: CGRect(x: 0, y: y + h - page.height, width: page.width, height: page.height))
    if bars {
        ctx.setFillColor(CGColor(srgbRed: 0.8, green: 0.1, blue: 0.1, alpha: 1)); ctx.fill(CGRect(x: 0, y: h - 40, width: page.width, height: 40))
        ctx.setFillColor(CGColor(srgbRed: 0.1, green: 0.1, blue: 0.8, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: page.width, height: 30))
        ctx.setFillColor(CGColor(gray: 0.3, alpha: 1)); ctx.fill(CGRect(x: 10, y: 60, width: 50, height: h - 140))
    }
    return ctx.makeImage()!
}
private func bytes(_ i: CGImage) -> [UInt8] {
    var p = [UInt8](repeating: 0, count: i.width * i.height * 4)
    CGContext(data: &p, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        .draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
    return p
}

@Test func scrollingRebuildsThePageExactly() throws {
    let page = longPage(700, 2000)
    var s = try #require(Stitcher(first: view(page, 0, 500)))
    #expect(s.add(view(page, 0, 500)) == .still)
    // Petits et grands pas, un retour en arrière, puis on repart.
    for y in [3, 40, 210, 500, 430, 260, 480, 700, 1050, 1300, 1499, 1500] { #expect(s.add(view(page, y, 500)) == .moved, "\(y)") }
    let out = try #require(s.finish())
    #expect(out.height == 2000 && bytes(out) == bytes(page))
}

@Test func scrollingKeepsFixedBarsOnce() throws {
    let page = longPage(700, 1800)
    var s = try #require(Stitcher(first: view(page, 0, 500, bars: true)))
    for y in stride(from: 150, through: 1200, by: 150) { #expect(s.add(view(page, y, 500, bars: true)) == .moved, "\(y)") }
    let out = try #require(s.finish())
    #expect(out.height == 1700)
    func strong(_ y: Int, _ channel: Int) -> Bool { let p = shade(out, 680, y); return p[channel] > 180 && p[(channel + 1) % 3] < 80 }
    #expect((0..<1700).filter { strong($0, 0) }.count == 40)  // un seul en-tête
    #expect((0..<1700).filter { strong($0, 2) }.count == 30 && strong(1690, 2)) // un seul pied, à la fin
}

@Test func scrollingTooFastAddsNothingAndRecovers() throws {
    let page = longPage(700, 3000)
    var s = try #require(Stitcher(first: view(page, 0, 500)))
    #expect(s.add(view(page, 200, 500)) == .moved)
    #expect(s.add(view(page, 1500, 500)) == .lost && s.height == 700)
    #expect(s.add(view(page, 420, 500)) == .moved && s.height == 920)
    let out = try #require(s.finish())
    #expect(bytes(out) == bytes(view(page, 0, 920)))
    #expect(s.add(blankSized(600, 500)) == .lost) // la zone a changé de taille
}
private func blankSized(_ w: Int, _ h: Int) -> CGImage { plain(w, h) }

@Test func longPagesAreReadInParts() throws {
    let marks = stride(from: 40, to: 3900, by: 350).enumerated().map { i, y in
        Annotation(kind: .text, start: CGPoint(x: 20, y: CGFloat(y)), end: .zero, color: .white, text: "Paragraphe numéro \(i + 101)", fontSize: 22)
    }
    let img = try #require(Renderer.render(image: plain(700, 4000), scale: 1, state: EditState(annotations: marks)))
    let r = try Reading.read(img, scale: 1)
    for (i, m) in marks.enumerated() {
        let hits = r.lines.filter { $0.text.contains("\(i + 101)") }
        #expect(hits.count == 1 && abs(hits[0].box.midY - m.frame.midY) < 12, "\(i)")
    }
}

@Test(arguments: ArrowStyle.allCases) func everyArrowReachesItsTarget(style: ArrowStyle) throws {
    var a = Annotation(kind: .arrow, start: CGPoint(x: 30, y: 150), end: CGPoint(x: 170, y: 50), color: .red, lineWidth: 5)
    a.arrow = style
    let out = try #require(Renderer.render(image: plain(200, 200), scale: 1, state: EditState(annotations: [a])))
    func red(_ p: CGPoint) -> Bool { let c = shade(out, Int(p.x), Int(p.y)); return c[0] > 180 && c[1] < 140 }
    // Juste avant la pointe et juste après le départ, le trait est là ; loin de lui, rien.
    #expect(red(a.bent(0.97)), "pointe")
    #expect(red(a.bent(0.02)), "départ")
    #expect(!red(CGPoint(x: 20, y: 20)) && !red(CGPoint(x: 180, y: 180)))
    #expect(a.contains(a.bent(0.5), tolerance: 1))
    if style == .curve { #expect(!a.contains(CGPoint(x: 100, y: 100), tolerance: 1)) } // on saisit la courbe, pas la corde
    #expect(try JSONDecoder().decode(Annotation.self, from: JSONEncoder().encode(a)) == a)
}

@Test func shapeAndTextLooks() throws {
    var a = Annotation(kind: .rectangle, start: CGPoint(x: 20, y: 20), end: CGPoint(x: 180, y: 180), color: .red, lineWidth: 6)
    func render(_ a: Annotation) throws -> CGImage { try #require(Renderer.render(image: plain(200, 200, .blue), scale: 1, state: EditState(annotations: [a]))) }
    func line(_ i: CGImage) -> Int { (40..<160).filter { shade(i, $0, 23)[0] > 180 }.count }
    #expect(line(try render(a)) == 120)
    a.dashed = true
    #expect((40...100).contains(line(try render(a)))) // des trous réguliers
    a.dashed = false; a.tinted = true
    let mid = shade(try render(a), 100, 100), base = shade(plain(200, 200, .blue), 100, 100)
    #expect(mid[0] > base[0] + 20 && mid[2] > 120) // teinté, mais l'image se voit encore
    #expect(a.contains(CGPoint(x: 100, y: 100), tolerance: 1))
    a.tinted = false; a.rounded = true
    #expect(shade(try render(a), 21, 21)[0] < 100) // le coin est dégagé

    var t = Annotation(kind: .text, start: CGPoint(x: 20, y: 20), end: .zero, color: .red, text: "MMMM", fontSize: 40)
    func corner(_ l: TextLook) throws -> [Int] { t.look = l; return shade(try render(t), 28, 28) }
    let blue = shade(plain(4, 4, .blue), 1, 1)
    #expect(try corner(.label)[0] > 180)
    #expect(try corner(.box) == [255, 255, 255, 255])
    #expect(try corner(.plain) == blue && corner(.halo) == blue) // pas de fond
    for look in [TextLook.plain, .halo] {
        t.look = look
        let i = try render(t), white = (20..<180).contains { x in (20..<70).contains { y in shade(i, x, y).allSatisfy { $0 > 245 } } }
        #expect(white == (look == .halo) && t.ink == .red)
    }
    t.look = .label; t.rounded = true
    #expect(shade(try render(t), 22, 22) == blue) // étiquette ronde : le coin est dégagé
    #expect(Set(FontStyle.allCases.map { $0.font(20).fontName }).count == FontStyle.allCases.count)
}

@Test func arrangeAlignsAndSpreads() {
    let boxes = [CGRect(x: 10, y: 10, width: 20, height: 20), CGRect(x: 100, y: 50, width: 40, height: 10), CGRect(x: 40, y: 90, width: 10, height: 30)]
    func moved(_ a: Arrange) -> [CGRect] { zip(boxes, a.moves(boxes)).map { $0.offsetBy(dx: $1.dx, dy: $1.dy) } }
    #expect(moved(.left).allSatisfy { $0.minX == 10 } && moved(.right).allSatisfy { $0.maxX == 140 } && moved(.center).allSatisfy { $0.midX == 75 })
    #expect(moved(.top).allSatisfy { $0.minY == 10 } && moved(.bottom).allSatisfy { $0.maxY == 120 } && moved(.middle).allSatisfy { $0.midY == 65 })
    let across = moved(.spreadAcross) // de gauche à droite : 1er, 3e, 2e ; les extrêmes ne bougent pas
    #expect(across[0] == boxes[0] && across[1] == boxes[1])
    #expect(across[2].minX - across[0].maxX == across[1].minX - across[2].maxX)
    let down = moved(.spreadDown)
    #expect(down[1].minY - down[0].maxY == down[2].minY - down[1].maxY)
    #expect(Arrange.spreadAcross.moves(Array(boxes.prefix(2))) == [.zero, .zero])
}

@Test func snapCatchesOnlyWhatIsNear() {
    let other = CGRect(x: 100, y: 100, width: 50, height: 50)
    let s = Snap(CGRect(x: 103, y: 10, width: 14, height: 20), to: [other], within: 5)
    #expect(s.offset == CGVector(dx: -3, dy: 0) && s.xs == [100] && s.ys.isEmpty)
    let far = Snap(CGRect(x: 10, y: 10, width: 20, height: 20), to: [other], within: 5)
    #expect(far.offset == .zero && far.xs.isEmpty && far.ys.isEmpty)
    // Le plus proche l'emporte, et tous les repères touchés s'affichent.
    #expect(Snap(CGRect(x: 101, y: 0, width: 50, height: 5), to: [other], within: 5).xs == [100, 125, 150])
}

@Test func highlighterFollowsLinesOfText() throws {
    let text = [CGRect(x: 20, y: 20, width: 200, height: 14), CGRect(x: 20, y: 44, width: 120, height: 14), CGRect(x: 20, y: 68, width: 200, height: 14)]
    func trace(_ a: CGPoint, _ b: CGPoint) -> Annotation { Annotation(kind: .highlight, start: a, end: b, color: .yellow).following(text) }
    // Un trait presque plat dans une ligne ne prend qu'elle.
    #expect(trace(CGPoint(x: 60, y: 28), CGPoint(x: 110, y: 30)).lines == [CGRect(x: 60, y: 19, width: 50, height: 16)])
    // Un cadre sur deux lignes : chacune s'arrête à la fin de son texte.
    let two = trace(CGPoint(x: 0, y: 15), CGPoint(x: 300, y: 60))
    #expect(two.lines.map(\.maxX) == [222, 142] && two.frame == CGRect(x: 18, y: 19, width: 204, height: 40))
    // Loin du texte : un simple rectangle.
    #expect(trace(CGPoint(x: 300, y: 200), CGPoint(x: 340, y: 230)).lines.isEmpty)
    // Entre les lignes, on ne la saisit pas ; déplacée ou relue, elle garde ses lignes.
    #expect(two.contains(CGPoint(x: 30, y: 27), tolerance: 0) && !two.contains(CGPoint(x: 200, y: 50), tolerance: 0))
    #expect(two.moved(dx: 5, dy: 3).frame == two.frame.offsetBy(dx: 5, dy: 3))
    #expect(try JSONDecoder().decode(Annotation.self, from: JSONEncoder().encode(two)) == two)
}

/// Rouge, vert puis bleu, de haut en bas.
private func stripes() -> CGImage {
    let ctx = CGContext(data: nil, width: 200, height: 600, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    for (i, c) in [CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1), CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1), CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)].enumerated() {
        ctx.setFillColor(c); ctx.fill(CGRect(x: 0, y: i * 200, width: 200, height: 200))
    }
    return ctx.makeImage()!
}

@Test func cutBandJoinsTopAndBottom() throws {
    func box(_ y0: CGFloat, _ y1: CGFloat) -> Annotation { Annotation(kind: .rectangle, start: CGPoint(x: 10, y: y0), end: CGPoint(x: 50, y: y1)) }
    let above = box(10, 40), inside = box(120, 180), across = box(80, 250), below = box(220, 260)
    let state = EditState(annotations: [above, inside, across, below], crop: CGRect(x: 0, y: 20, width: 100, height: 270))
    // À 2 pixels par point : le vert va de 100 à 200 points.
    let r = try #require(Cut.band(image: stripes(), scale: 2, state: state, from: 200, to: 100))
    #expect(r.image.width == 200 && r.image.height == 400)
    #expect(pixel(r.image, 100, 199) == [255, 0, 0, 255] && pixel(r.image, 100, 200) == [0, 0, 255, 255])
    #expect(r.state.annotations.map(\.id) == [above.id, across.id, below.id])
    #expect(r.state.annotations.map(\.frame.minY) == [10, 80, 120] && r.state.annotations.map(\.frame.maxY) == [40, 150, 160])
    #expect(r.state.crop == CGRect(x: 0, y: 20, width: 100, height: 170))
    #expect(Cut.band(image: stripes(), scale: 2, state: EditState(), from: 0, to: 298) == nil)
    #expect(Cut.band(image: stripes(), scale: 2, state: EditState(), from: 50, to: 50) == nil)
}

@Test func cutBandNeverUncoversABlur() throws {
    var oval = Annotation(kind: .pixelate, start: CGPoint(x: 0, y: 20), end: CGPoint(x: 100, y: 180), color: .black)
    oval.oval = true; oval.blur = .solid
    let r = try #require(Cut.band(image: stripes(), scale: 2, state: EditState(annotations: [oval]), from: 100, to: 200))
    // L'ovale est inscrit dans l'image : à sa plus grande largeur, le bord reste noir.
    #expect(r.state.annotations.isEmpty && pixel(r.image, 6, 196).prefix(3).allSatisfy { $0 < 40 })
    // Un cache rectangulaire garde son sens et reste modifiable.
    oval.oval = false
    let s = try #require(Cut.band(image: stripes(), scale: 2, state: EditState(annotations: [oval]), from: 100, to: 200))
    #expect(s.state.annotations.first?.frame == CGRect(x: 0, y: 20, width: 100, height: 80))
}

@Test(arguments: ArrowStyle.allCases) func bentArrowPassesThroughItsPoints(style: ArrowStyle) throws {
    var a = Annotation(kind: .arrow, start: CGPoint(x: 20, y: 100), end: CGPoint(x: 280, y: 100), color: .red, lineWidth: 6)
    a.arrow = style
    a.via = [CGPoint(x: 90, y: 40), CGPoint(x: 200, y: 160)]
    let out = try #require(Renderer.render(image: plain(300, 200), scale: 1, state: EditState(annotations: [a])))
    func red(_ p: CGPoint) -> Bool { let c = shade(out, Int(p.x), Int(p.y)); return c[0] > 180 && c[1] < 140 }
    let path = a.spine
    // Le trajet passe par chaque point ; le trait est là, sauf dans les blancs du pointillé.
    for v in a.via {
        #expect(path.contains { hypot($0.x - v.x, $0.y - v.y) < 0.01 } && a.contains(v, tolerance: 1))
        #expect(style == .dashed || red(v))
    }
    #expect(red(Polyline.trimmed(path, end: 4).last!), "pointe")
    #expect(!a.contains(CGPoint(x: 90, y: 100), tolerance: 1) && !red(CGPoint(x: 90, y: 100))) // plus rien sur la ligne droite
    // Le cadre contient la courbe, qui reste sage : elle ne part pas loin de ses points.
    #expect(path.allSatisfy { a.frame.insetBy(dx: -0.01, dy: -0.01).contains($0) } && a.frame.height < 160)
    #expect(a.moved(dx: 7, dy: 9).via == a.via.map { CGPoint(x: $0.x + 7, y: $0.y + 9) })
    #expect(try JSONDecoder().decode(Annotation.self, from: JSONEncoder().encode(a)) == a)
}

@Test func bendingStartsFromTheShapeOnScreen() {
    var a = Annotation(kind: .arrow, start: CGPoint(x: 20, y: 100), end: CGPoint(x: 220, y: 60), color: .red)
    for style in [ArrowStyle.classic, .curve] {
        a.arrow = style
        // Poser le premier point là où la flèche passe déjà ne la change pas.
        let b = a.bending(at: 0, to: a.bendSpots[0])
        #expect(b.via.count == 1 && b.bendSpots.count == 2)
        for q in b.spine { #expect(a.contains(q, tolerance: -a.lineWidth + 0.6), "\(style) \(q)") }
    }
    // Des points confondus ne donnent jamais de valeur absurde.
    a.via = [a.start, a.start, a.end]
    #expect(a.spine.allSatisfy { $0.x.isFinite && $0.y.isFinite })
    for _ in 0..<20 { a = a.bending(at: 1, to: CGPoint(x: 50, y: 50)) }
    #expect(a.via.count == Annotation.maxBends)
}

private func stamp(_ s: Stamp, _ color: RGBA = .red) -> Annotation {
    var a = Annotation(kind: .stamp, start: .zero, end: .zero, color: color)
    a.stamp = s
    return a
}

/// Logo d'essai, deux fois plus large que haut : bleu à gauche, transparent à droite.
private func logoData() throws -> Data {
    let ctx = CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
    return try #require(Renderer.pngData(ctx.makeImage()!, scale: 1))
}

@Test func stampsKeepTheirProportions() throws {
    let logo = try logoData()
    for s in [Stamp.words("Validé"), .mark(.star), .picture(logo)] {
        let a = stamp(s).stamped(at: CGPoint(x: 200, y: 150), side: 60), f = a.frame
        #expect(abs(a.stampSide - 60) < 0.01 && abs(f.midX - 200) < 0.01 && abs(f.midY - 150) < 0.01)
        for g in Grip.all where g.dx != 0 && g.dy != 0 {
            let p = g.point(in: f), b = a.resizedStamp(g, to: CGPoint(x: p.x + CGFloat(g.dx) * 30, y: p.y + CGFloat(g.dy) * 30))
            let fixed = Grip(-g.dx, -g.dy)
            #expect(abs(b.frame.width / b.frame.height - f.width / f.height) < 0.001 && b.frame.width > f.width)
            #expect(hypot(fixed.point(in: b.frame).x - fixed.point(in: f).x, fixed.point(in: b.frame).y - fixed.point(in: f).y) < 0.001)
            // Tiré au-delà du coin opposé, il reste petit au lieu de se retourner.
            #expect(a.resizedStamp(g, to: fixed.point(in: f)).frame.height == 12)
        }
        let sheet = CGRect(x: 10, y: 20, width: 400, height: 300)
        #expect(a.inCorner(Grip(1, 1), of: sheet).frame.maxX == 401 && a.inCorner(Grip(-1, -1), of: sheet).frame.minY == 29)
        #expect(try JSONDecoder().decode(Annotation.self, from: JSONEncoder().encode(a)) == a)
    }
    #expect(stamp(.picture(logo)).stamped(at: .zero, side: 10).frame.width == 2 * stamp(.picture(logo)).stamped(at: .zero, side: 10).frame.height)
}

@Test func stampsAreDrawn() throws {
    func draw(_ a: Annotation) throws -> CGImage { try #require(Renderer.render(image: plain(200, 200), scale: 1, state: EditState(annotations: [a]))) }
    let c = CGPoint(x: 100, y: 100)
    // Un logo : son bleu à gauche, l'image derrière à droite ; à moitié transparent, il s'éclaircit.
    var logo = stamp(.picture(try logoData())).stamped(at: c, side: 80)
    let full = try draw(logo), bare = pixel(plain(200, 200), 130, 100)
    #expect(pixel(full, 70, 100)[2] > 240 && pixel(full, 70, 100)[0] < 40 && pixel(full, 130, 100) == bare)
    logo.opacity = 0.5
    #expect((90...180).contains(pixel(try draw(logo), 70, 100)[0]))
    // Chaque symbole a son fond de couleur et son dessin blanc.
    for m in Mark.allCases {
        let i = try draw(stamp(.mark(m)).stamped(at: c, side: 100))
        var white = 0, red = 0
        for y in stride(from: 60, through: 140, by: 2) { for x in stride(from: 60, through: 140, by: 2) {
            let p = pixel(i, x, y)
            if p[0] > 200, p[1] > 200 { white += 1 } else if p[0] > 180, p[1] < 90 { red += 1 }
        } }
        #expect(white > 60 && red > 400, "\(m) \(white) \(red)")
    }
    // Aucun ne déborde de son rond, et chacun a son propre dessin.
    var seen = Set<Data>()
    for m in Mark.allCases {
        let i = try draw(stamp(.mark(m), .black).stamped(at: c, side: 100))
        for d in 0..<72 {
            let a = CGFloat(d) * .pi / 36, q = pixel(i, Int(100 + cos(a) * 42), Int(100 + sin(a) * 42))
            #expect(q[0] < 60, "\(m) touche le bord")
        }
        seen.insert(try #require(Renderer.pngData(i, scale: 1)))
    }
    #expect(seen.count == Mark.allCases.count)
    #expect(Mark.rows.flatMap { $0 } == Mark.allCases && Mark.rows.allSatisfy { $0.count == 6 } && Set(Mark.allCases.map(\.label)).count == Mark.allCases.count)
    #expect(Mark.fewRows(with: nil) == Array(Mark.rows[0..<3]) && Mark.fewRows(with: .heart) == Mark.fewRows(with: nil))
    #expect(Mark.fewRows(with: .cart) == Array(Mark.rows[0..<3]) + [Mark.rows[7]])
    // Les noms écrits dans les captures déjà faites ne changent pas.
    #expect(Mark.rows[0].map(\.rawValue) == ["check", "cross", "question", "warning", "star", "heart"])
    // Des mots, penchés ou droits, restent dans leur cadre.
    for tilted in [true, false] {
        var w = stamp(.words("Validé"))
        w.tilted = tilted
        w = w.stamped(at: c, side: 80)
        let i = try draw(w), f = w.frame
        var inside = 0, outside = 0
        for y in 0..<200 { for x in 0..<200 where isRed(pixel(i, x, y)) { if f.insetBy(dx: -1, dy: -1).contains(CGPoint(x: x, y: y)) { inside += 1 } else { outside += 1 } } }
        #expect(inside > 500 && outside == 0)
    }
}

@Test func logosAreKeptAndRemoved() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("oneshoot-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let store = try CaptureStore(root: root), data = try logoData()
    let file = root.appendingPathComponent("source.png")
    try data.write(to: file)
    let kept = try #require(Stamp.picture(from: file))
    try store.addLogo(kept); try store.addLogo(kept)
    #expect(store.logos().map(\.data) == [kept] && store.load().isEmpty) // pas deux fois, et pas pris pour une capture
    // Une grande image est réduite, transparence gardée.
    try #require(Renderer.pngData(plain(3000, 1500), scale: 1)).write(to: file)
    let small = try #require(Stamp.picture(from: file).flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }.flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
    #expect(small.width == 1000 && small.height == 500)
    try Data("pas une image".utf8).write(to: file)
    #expect(Stamp.picture(from: file) == nil)
    try FileManager.default.removeItem(at: store.logos()[0].url)
    #expect(store.logos().isEmpty)
}

private func text(_ s: String, _ size: CGFloat = 20) -> Annotation {
    Annotation(kind: .text, start: CGPoint(x: 20, y: 20), end: .zero, color: .red, text: s, fontSize: size)
}

@Test func lettersTakeTheChosenLook() throws {
    var a = text("Abc")
    #expect(a.font == FontStyle.system.font(20)) // l'allure des captures déjà faites ne change pas
    a.bold = false
    #expect(a.font == NSFont.systemFont(ofSize: 20, weight: .regular))
    for style in FontStyle.allCases { // italique, vrai ou penché au dessin, pour chaque police
        a.fontStyle = style; a.italic = true
        let at = a.textAttributes
        #expect((at[.font] as? NSFont)?.fontDescriptor.symbolicTraits.contains(.italic) == true || at[.obliqueness] != nil, "\(style)")
    }
    a.fontStyle = .system
    a.family = "Georgia"; a.bold = true
    #expect(a.font.familyName == "Georgia" && a.font.fontDescriptor.symbolicTraits.isSuperset(of: [.bold, .italic]))
    a.bold = false; a.italic = false
    #expect(a.font.familyName == "Georgia" && a.font.fontDescriptor.symbolicTraits.isDisjoint(with: [.bold, .italic]))
    a.family = "Police Inconnue 42"
    #expect(a.font == NSFont.systemFont(ofSize: 20, weight: .regular))
    a.underline = true; a.strike = true; a.align = .right
    #expect(a.textAttributes[.underlineStyle] != nil && a.textAttributes[.strikethroughStyle] != nil)
    #expect(try JSONDecoder().decode(Annotation.self, from: JSONEncoder().encode(a)) == a)
}

@Test func textFillsTheChosenArea() throws {
    let long = text("Un texte assez long pour passer à la ligne plusieurs fois")
    var a = long
    a.textWidth = 120; a.textHeight = 200
    #expect(a.frame == CGRect(x: 20, y: 20, width: 136, height: 208))
    a.textHeight = nil
    #expect(a.frame.width == 136 && a.frame.height > long.frame.height * 3)
    // Tiré par la gauche, le bord droit reste ; plus bas que son texte, il reprend sa hauteur.
    let b = a.resized(Grip(-1, 1), to: CGPoint(x: 0, y: 21))
    #expect(b.frame.minX == 0 && b.frame.maxX == a.frame.maxX && b.frame.minY == 20 && b.textHeight == nil)
    // Aligné à droite, le texte touche le bord droit de sa zone et pas le gauche.
    var r = text("Fin")
    r.look = .plain; r.textWidth = 150
    for (align, side) in [(TextAlign.left, 0), (.right, 1)] {
        r.align = align
        let i = try #require(Renderer.render(image: plain(200, 80), scale: 1, state: EditState(annotations: [r])))
        let halves = [28..<103, 103..<178].map { xs in xs.reduce(0) { n, x in n + (20..<60).filter { isRed(pixel(i, x, $0)) }.count } }
        #expect(halves[side] > 20 && halves[1 - side] == 0, "\(align) \(halves)")
    }
}

@Test func opacityLightensEverythingButBlurs() throws {
    var shape = Annotation(kind: .rectangle, start: CGPoint(x: 10, y: 10), end: CGPoint(x: 90, y: 90), color: .black, filled: true)
    func shown(_ a: Annotation) throws -> Int { pixel(try #require(Renderer.render(image: plain(100, 100), scale: 1, state: EditState(annotations: [a]))), 50, 50)[0] }
    let back = pixel(plain(100, 100), 50, 50)[0], solid = try shown(shape)
    shape.opacity = 0.5
    #expect(abs(try shown(shape) - (back + solid) / 2) < 6)
    // Un cache reste entier : le rendre transparent montrerait ce qu'il cache.
    var hide = Annotation(kind: .pixelate, start: CGPoint(x: 10, y: 10), end: CGPoint(x: 90, y: 90), color: .black)
    hide.blur = .solid; hide.opacity = 0.2
    #expect(try shown(hide) == solid)
}

@Test func samplesTheColourUnderAPoint() throws {
    // Image Retina : deux pixels par point.
    let shape = Annotation(kind: .rectangle, start: CGPoint(x: 10, y: 10), end: CGPoint(x: 30, y: 20), color: .blue, filled: true)
    var state = EditState(annotations: [shape])
    let image = plain(200, 100)
    func color(_ x: CGFloat, _ y: CGFloat) -> RGBA? { Sample.around(CGPoint(x: x, y: y), side: 11, image: image, scale: 2, state: state)?.color }
    let back = pixel(image, 0, 0)
    #expect(color(20, 15)?.hex == RGBA.blue.hex)
    #expect(color(20, 35)?.hex == String(format: "#%02X%02X%02X", back[0], back[1], back[2])) // pas de haut et bas inversés
    #expect(color(300, 15) == nil)
    state.crop = CGRect(x: 0, y: 0, width: 25, height: 50)
    #expect(color(20, 15) != nil && color(28, 15) == nil)
    #expect(RGBA(1, 0.5, 0).hex == "#FF8000" && RGBA(-1, 2, 0).hex == "#00FF00")
}

private func qr(_ s: String) throws -> CGImage {
    let f = try #require(CIFilter(name: "CIQRCodeGenerator", parameters: ["inputMessage": Data(s.utf8)]))
    let out = try #require(f.outputImage).transformed(by: CGAffineTransform(scaleX: 6, y: 6))
    let page = CIImage(color: .white).cropped(to: out.extent.insetBy(dx: -40, dy: -40))
    return try #require(CIContext().createCGImage(out.composited(over: page), from: page.extent))
}

@Test func readsQRCodes() throws {
    let image = try qr("https://exemple.test/menu?table=4")
    let found = try ReadCode.find(in: image)
    #expect(found == [ReadCode("https://exemple.test/menu?table=4")] && found.first?.link != nil)
    #expect(try ReadCode.find(in: plain(200, 200)).isEmpty)
    // Un code caché ne se lit plus.
    var hide = Annotation(kind: .pixelate, start: .zero, end: CGPoint(x: image.width, y: image.height), color: .black)
    hide.blur = .solid
    let hidden = try #require(Renderer.render(image: image, scale: 1, state: EditState(annotations: [hide])))
    #expect(try ReadCode.find(in: hidden).isEmpty)
    // Seules les adresses web s'ouvrent.
    for t in ["file:///etc/hosts", "javascript:alert(1)", "WIFI:S:Bureau;;", "https://", "voir https://exemple.test", "tel:0612345678"] { #expect(ReadCode(t).link == nil, "\(t)") }
}

private func loupe(at c: CGPoint, on t: CGPoint, side: CGFloat = 60, zoom: CGFloat = 2) -> Annotation {
    var a = Annotation(kind: .loupe, start: c, end: t, color: .red, lineWidth: 2)
    a.loupeSide = side; a.zoom = zoom
    return a
}
/// Image grise avec un carré noir de 10 points, de (20, 20) à (30, 30).
private func marked() -> CGImage {
    let mark = Annotation(kind: .rectangle, start: CGPoint(x: 20, y: 20), end: CGPoint(x: 30, y: 30), color: .black, filled: true)
    return Renderer.render(image: plain(200, 100), scale: 1, state: EditState(annotations: [mark]))!
}

@Test func loupeEnlargesItsTarget() throws {
    let image = marked(), a = loupe(at: CGPoint(x: 140, y: 50), on: CGPoint(x: 25, y: 25))
    func shown(_ list: [Annotation], crop: CGRect? = nil) throws -> CGImage { try #require(Renderer.render(image: image, scale: 1, state: EditState(annotations: list, crop: crop))) }
    let back = pixel(image, 80, 80)[0], out = try shown([a])
    // Le carré fait maintenant 20 points : noir à 8 du centre, plus à 14.
    for (dx, dy) in [(0, 0), (8, 0), (-8, 0), (0, 8), (0, -8)] { #expect(pixel(out, 140 + dx, 50 + dy)[0] < 40, "\(dx) \(dy)") }
    for (dx, dy) in [(14, 0), (0, -14)] { #expect(abs(pixel(out, 140 + dx, 50 + dy)[0] - back) < 8, "\(dx) \(dy)") }
    var big = a
    big.zoom = 4 // 40 points
    #expect(pixel(try shown([big]), 154, 50)[0] < 40)
    #expect(a.frame == CGRect(x: 110, y: 20, width: 60, height: 60))
    #expect(try JSONDecoder().decode(Annotation.self, from: JSONEncoder().encode(big)) == big)
}

@Test func loupeNeverUncoversWhatIsHidden() throws {
    let image = marked(), a = loupe(at: CGPoint(x: 140, y: 50), on: CGPoint(x: 25, y: 25)), area = (CGPoint(x: 5, y: 5), CGPoint(x: 45, y: 45))
    func centre(_ list: [Annotation], crop: CGRect? = nil, dx: Int = 0) throws -> [Int] {
        pixel(try #require(Renderer.render(image: image, scale: 1, state: EditState(annotations: list, crop: crop))), 140 + dx - Int(crop?.minX ?? 0), 50)
    }
    var hide = Annotation(kind: .pixelate, start: area.0, end: area.1, color: .blue)
    hide.blur = .solid
    let cover = Annotation(kind: .rectangle, start: area.0, end: area.1, color: .blue, filled: true)
    // Un cache, une forme pleine dessous, et une forme pleine posée après la loupe.
    for list in [[hide, a], [cover, a], [a, cover]] {
        let c = try centre(list)
        #expect(c[2] > 200 && c[0] < 80, "\(c)")
    }
    // Ce que le recadrage retire ne revient pas : la loupe montre du papier.
    #expect(try centre([a], crop: CGRect(x: 60, y: 0, width: 140, height: 100))[0] > 250)
}

@Test func loupeMovesAndResizes() {
    let a = loupe(at: CGPoint(x: 140, y: 50), on: CGPoint(x: 25, y: 25))
    #expect(a.moved(dx: 10, dy: 5).start == CGPoint(x: 150, y: 55) && a.moved(dx: 10, dy: 5).end == a.end)
    let b = a.resizedLoupe(Grip(1, 1), to: CGPoint(x: 190, y: 90))
    #expect(b.frame == CGRect(x: 110, y: 20, width: 80, height: 80))
    let c = a.resizedLoupe(Grip(-1, -1), to: CGPoint(x: 169, y: 79))
    #expect(c.loupeSide == Annotation.smallestLoupe && c.frame.maxX == 170 && c.frame.maxY == 80)
    #expect(a.contains(CGPoint(x: 140, y: 30), tolerance: 2) && a.contains(CGPoint(x: 40, y: 25), tolerance: 2)) // la loupe et le tour du détail
    #expect(!a.contains(CGPoint(x: 25, y: 25), tolerance: 2) && !a.contains(CGPoint(x: 80, y: 90), tolerance: 2))
    // Toujours dans la feuille quand elle est posée d'un clic.
    let sheet = CGRect(x: 0, y: 0, width: 400, height: 300)
    for t in [CGPoint(x: 5, y: 5), CGPoint(x: 395, y: 5), CGPoint(x: 5, y: 295), CGPoint(x: 395, y: 295)] {
        #expect(sheet.contains(loupe(at: t, on: t, side: 90).beside(in: sheet).frame), "\(t)")
    }
}

@Test func penFollowsItsPath() throws {
    var a = Annotation(kind: .pen, start: CGPoint(x: 10, y: 50), end: CGPoint(x: 10, y: 50), color: .red, lineWidth: 6)
    a.points = stride(from: 10, through: 90, by: 4).map { CGPoint(x: CGFloat($0), y: 50) }
    let out = try #require(Renderer.render(image: plain(100, 100), scale: 1, state: EditState(annotations: [a])))
    #expect(isRed(pixel(out, 12, 50)) && isRed(pixel(out, 50, 50)) && isRed(pixel(out, 88, 50)) && !isRed(pixel(out, 50, 60)))
    #expect(a.contains(CGPoint(x: 50, y: 52), tolerance: 1) && !a.contains(CGPoint(x: 50, y: 60), tolerance: 1))
    #expect(a.moved(dx: 0, dy: 10).points.first == CGPoint(x: 10, y: 60))
}

@Test func bandKeepsLoupesInShape() throws {
    func after(_ a: Annotation) throws -> [Annotation] { try #require(Cut.band(image: plain(200, 400), scale: 1, state: EditState(annotations: [a]), from: 100, to: 200)).state.annotations }
    let kept = try #require(try after(loupe(at: CGPoint(x: 100, y: 300), on: CGPoint(x: 50, y: 250))).first)
    #expect(kept.start == CGPoint(x: 100, y: 200) && kept.end == CGPoint(x: 50, y: 150) && kept.loupeSide == 60)
    #expect(try after(loupe(at: CGPoint(x: 100, y: 300), on: CGPoint(x: 50, y: 150))).isEmpty) // son détail a disparu
}

@Test func hiddenPartsAreErasedForGood() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("oneshoot-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let store = try CaptureStore(root: root)
    // Un carré noir secret sous un cache bleu, et un autre hors du cadre.
    let marks = [CGRect(x: 60, y: 30, width: 20, height: 20), CGRect(x: 2, y: 2, width: 10, height: 10)].map {
        Annotation(kind: .rectangle, start: $0.origin, end: CGPoint(x: $0.maxX, y: $0.maxY), color: .black, filled: true)
    }
    let image = try #require(Renderer.render(image: plain(400, 200), scale: 2, state: EditState(annotations: marks)))
    var rec = try store.add(image: image, scale: 2, title: "Secret")
    var hide = Annotation(kind: .pixelate, start: CGPoint(x: 50, y: 20), end: CGPoint(x: 90, y: 60), color: .blue)
    hide.blur = .solid
    var bubble = Annotation(kind: .callout, start: CGPoint(x: 140, y: 40), end: CGPoint(x: 120, y: 80), color: .red, text: "Ici", fontSize: 12)
    bubble.textWidth = 30
    rec.state = EditState(annotations: [hide, bubble, loupe(at: CGPoint(x: 150, y: 75), on: CGPoint(x: 100, y: 80), side: 30)], crop: CGRect(x: 20, y: 10, width: 160, height: 85))
    rec.favorite = true; rec.project = "Banque"
    try store.save(rec)
    _ = store.read(rec)
    #expect(store.reading(rec.id) != nil && rec.state.hidesSomething(size: rec.size))
    let before = try #require(store.rendered(rec))

    let new = try store.eraseHidden(rec)
    #expect(new.id == rec.id && new.createdAt == rec.createdAt && new.isFavorite && new.project == "Banque" && new.size == CGSize(width: 160, height: 85))
    #expect(new.state.crop == nil && new.state.annotations.map(\.kind) == [.callout, .loupe] && !new.state.hidesSomething(size: new.size))
    #expect(new.state.annotations[0].end == CGPoint(x: 100, y: 70) && new.state.annotations[1].end == CGPoint(x: 80, y: 70))
    // Ce qu'on voit n'a pas changé…
    let after = try #require(store.rendered(new))
    #expect(after.width == before.width && after.height == before.height)
    for (x, y) in [(5, 5), (100, 50), (240, 60), (200, 140), (300, 160)] { #expect(zip(pixel(after, x, y), pixel(before, x, y)).allSatisfy { abs($0 - $1) < 6 }, "\(x) \(y)") }
    // … et l'original ne garde plus rien : le carré noir est devenu bleu, le texte lu a disparu.
    let kept = try #require(store.original(rec.id))
    #expect(kept.width == 320 && pixel(kept, 100, 60)[2] > 200)
    #expect(store.reading(rec.id) == nil && store.load() == [new])
    #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == [rec.id.uuidString])
}

@Test func shadesAndPlainCapturesHideNothing() {
    var shade = Annotation(kind: .pixelate, start: .zero, end: CGPoint(x: 10, y: 10))
    shade.blur = .shade
    let size = CGSize(width: 100, height: 100)
    #expect(!EditState(annotations: [shade]).hidesSomething(size: size))
    #expect(!EditState(crop: CGRect(x: -20, y: -20, width: 140, height: 140)).hidesSomething(size: size)) // feuille agrandie
    #expect(EditState(crop: CGRect(x: 0, y: 0, width: 50, height: 100)).hidesSomething(size: size))
}

@Test func cleanupSparesWhatMatters() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("oneshoot-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let store = try CaptureStore(root: root), now = Date()
    func add(_ days: Double) throws -> CaptureRecord { try store.add(image: plain(10, 10), scale: 1, title: "\(days)", date: now.addingTimeInterval(-days * 86_400)) }
    let recent = try add(29), old = try add(31)
    var star = try add(400), filed = try add(400)
    star.favorite = true; filed.project = "Client"
    let all = [recent, old, star, filed]
    #expect(Cleanup.old(all, days: 30, now: now).map(\.id) == [old.id])
    #expect(Cleanup.old(all, days: 90, now: now).isEmpty && Cleanup.old(all, days: 0, now: now).isEmpty)
}

/// Bibliothèque d'essai avec une page blanche de 200 × 100 et une capture noire à poser.
private func board() throws -> (store: CaptureStore, rec: CaptureRecord, file: UUID) {
    let store = try CaptureStore(root: FileManager.default.temporaryDirectory.appendingPathComponent("oneshoot-\(UUID().uuidString)"))
    let rec = try store.add(image: plain(200, 100), scale: 1, title: "Page")
    return (store, rec, try store.addPicture(plain(80, 80, .black), scale: 1, to: rec.id))
}

@Test func placedCapturesAreHiddenByBlurs() throws {
    var (store, rec, file) = try board()
    defer { try? FileManager.default.removeItem(at: store.root) }
    let pic = Annotation.picture(file, in: CGRect(x: 60, y: 20, width: 40, height: 40))
    func shown(_ list: [Annotation], crop: CGRect? = nil) throws -> CGImage {
        rec.state = EditState(annotations: list, crop: crop)
        return try #require(store.rendered(rec))
    }
    let plainly = try shown([pic])
    #expect(pixel(plainly, 80, 40)[0] < 20 && pixel(plainly, 20, 40)[0] > 240)
    // Un cache couvre la capture, qu'il soit posé avant ou après elle.
    var hide = Annotation(kind: .pixelate, start: CGPoint(x: 50, y: 10), end: CGPoint(x: 110, y: 70), color: .blue)
    hide.blur = .solid
    for list in [[pic, hide], [hide, pic]] { #expect(pixel(try shown(list), 80, 40)[2] > 200) }
    // Les pavés mélangent la capture et la page : ni noir ni blanc sur son bord.
    hide.blur = .mosaic; hide.strength = 1
    let soft = pixel(try shown([pic, hide]), 61, 21)[0]
    #expect(soft > 20 && soft < 240, "\(soft)")
    // Même chose là où la feuille dépasse de l'image.
    let out = Annotation.picture(file, in: CGRect(x: 210, y: 20, width: 40, height: 40))
    var cover = Annotation(kind: .pixelate, start: CGPoint(x: 205, y: 10), end: CGPoint(x: 260, y: 70), color: .blue)
    cover.blur = .solid
    let wide = CGRect(x: 0, y: 0, width: 300, height: 100)
    #expect(pixel(try shown([out], crop: wide), 230, 40)[0] < 20)
    #expect(pixel(try shown([out, cover], crop: wide), 230, 40)[2] > 200)
    // Et dans une loupe.
    #expect(pixel(try shown([pic, loupe(at: CGPoint(x: 160, y: 50), on: CGPoint(x: 80, y: 40), side: 40)]), 160, 50)[0] < 20)
}

@Test func erasingMeltsPlacedCaptures() throws {
    var (store, rec, file) = try board()
    defer { try? FileManager.default.removeItem(at: store.root) }
    // Une partie de la capture dépasse de la page, et un cache en couvre une autre.
    var hide = Annotation(kind: .pixelate, start: CGPoint(x: 150, y: 20), end: CGPoint(x: 180, y: 50), color: .blue)
    hide.blur = .solid
    let mark = Annotation(kind: .rectangle, start: CGPoint(x: 10, y: 10), end: CGPoint(x: 40, y: 40), color: .red, filled: true)
    rec.state = EditState(annotations: [.picture(file, in: CGRect(x: 140, y: 20, width: 80, height: 60)), mark])
    #expect(rec.state.hidesSomething(size: rec.size)) // ce qui dépasse
    rec.state.annotations.append(hide)
    try store.save(rec)
    // Un autre lancement de l'app retrouve l'image posée.
    #expect(try CaptureStore(root: store.root).load() == [rec])
    let before = try #require(store.rendered(rec)), new = try store.eraseHidden(rec), after = try #require(store.rendered(new))
    #expect(new.state.annotations == [mark] && new.size == rec.size && !new.state.hidesSomething(size: new.size))
    for (x, y) in [(5, 5), (25, 25), (165, 35), (190, 60), (199, 70)] { #expect(zip(pixel(after, x, y), pixel(before, x, y)).allSatisfy { abs($0 - $1) < 6 }, "\(x) \(y)") }
    #expect(try Set(FileManager.default.contentsOfDirectory(atPath: store.folder(rec.id).path)) == ["original.png", "capture.json"])
}

@Test func placedCapturesFollowTheCutAndTheirFiles() throws {
    var (store, rec, file) = try board()
    defer { try? FileManager.default.removeItem(at: store.root) }
    let pic = Annotation.picture(file, in: CGRect(x: 60, y: 20, width: 40, height: 60))
    let cut = try #require(Cut.band(image: plain(200, 100), scale: 1, state: EditState(annotations: [pic]), from: 40, to: 60))
    #expect(cut.image.height == 80 && cut.state.annotations.isEmpty && pixel(cut.image, 80, 50)[0] < 20 && pixel(cut.image, 80, 70)[0] > 240)
    // Le texte lu ne vaut que pour la place des captures à ce moment-là.
    rec.state = EditState(annotations: [pic])
    _ = store.read(rec)
    #expect(store.reading(rec) != nil)
    var moved = rec
    moved.state.annotations[0] = pic.moved(dx: 5, dy: 0)
    #expect(store.reading(moved) == nil)
    // Un fichier utilisé reste ; il part quand plus rien ne le montre.
    let images = store.folder(rec.id).appendingPathComponent("images").path
    store.dropUnusedPictures(rec)
    #expect(try FileManager.default.contentsOfDirectory(atPath: images).count == 1)
    rec.state.annotations = []
    store.dropUnusedPictures(rec)
    #expect(try FileManager.default.contentsOfDirectory(atPath: images).isEmpty)
}

@Test func pageHoldsEveryCapture() {
    let sizes = [CGSize(width: 1440, height: 900), CGSize(width: 300, height: 200), CGSize(width: 700, height: 4000), CGSize(width: 20, height: 20), CGSize(width: 2560, height: 1440)]
    for n in 1...5 {
        let list = Array(sizes.prefix(n)), g = Montage.grid(list, scale: 2)
        let page = CGRect(origin: .zero, size: g.size)
        #expect(g.frames.count == n && g.frames.allSatisfy { page.contains($0) } && g.size.width * 2 <= 7001)
        for (f, s) in zip(g.frames, list) { #expect(f.width <= s.width && abs(f.width / f.height - s.width / s.height) < 0.05 * s.width / s.height) }
        for i in 0..<n { for j in 0..<i { #expect(!g.frames[i].intersects(g.frames[j])) } }
    }
}

// MARK: 0.19

@Test func fillStopsAtWhatIsSeen() throws {
    // Un rectangle vide dessiné par-dessus l'image arrête la couleur.
    let img = plain(200, 160), frame = Annotation(kind: .rectangle, start: CGPoint(x: 20, y: 20), end: CGPoint(x: 60, y: 50), color: .black, lineWidth: 2)
    var state = EditState(annotations: [frame])
    var pot = Annotation(kind: .fill, start: .zero, end: .zero, color: .red)
    pot.strength = 0.15
    let inside = try #require(pot.filled(from: CGPoint(x: 40, y: 35), image: img, scale: 2, state: state))
    #expect(inside.maskCovers(CGPoint(x: 40, y: 35)) && inside.contains(CGPoint(x: 25, y: 25), tolerance: 5) && !inside.contains(CGPoint(x: 10, y: 10), tolerance: 5))
    #expect(CGRect(x: 19, y: 19, width: 42, height: 32).contains(inside.frame))
    state.annotations.append(inside)
    let out = try #require(Renderer.render(image: img, scale: 2, state: state))
    #expect(isRed(pixel(out, 80, 70)) && !isRed(pixel(out, 10, 10)) && !isRed(pixel(out, 160, 70)))
    // Partout : les deux côtés du cadre, mais pas son trait.
    pot.outside = true
    let all = try #require(pot.filled(from: CGPoint(x: 40, y: 35), image: img, scale: 2, state: EditState(annotations: [frame])))
    #expect(all.maskCovers(CGPoint(x: 5, y: 5)) && all.maskCovers(CGPoint(x: 40, y: 35)) && !all.maskCovers(CGPoint(x: 20, y: 35)))
    // Hors de la feuille, rien ; avec un recadrage, la forme reste à sa place.
    #expect(pot.filled(from: CGPoint(x: 150, y: 10), image: img, scale: 2, state: state) == nil)
    pot.outside = false
    let cropped = try #require(pot.filled(from: CGPoint(x: 40, y: 35), image: img, scale: 2, state: EditState(annotations: [frame], crop: CGRect(x: 30, y: 10, width: 50, height: 60))))
    #expect(cropped.frame.minX == 30 && cropped.maskCovers(CGPoint(x: 32, y: 35)))
    #expect(try JSONDecoder().decode(Annotation.self, from: JSONEncoder().encode(inside)) == inside)
}

@Test func fillToleranceAndEdges() {
    // Trois colonnes : blanc, gris presque blanc, noir ; puis un pixel gris moyen au bord d'une lettre noire.
    func run(_ row: [UInt8], _ tolerance: Int, _ x: Int = 0, everywhere: Bool = false) -> [UInt8] {
        let px: [UInt8] = row.flatMap { v -> [UInt8] in [v, v, v, 255] }
        return px.withUnsafeBufferPointer { Flood.run($0.baseAddress!, width: row.count, height: 1, x: x, y: 0, tolerance: tolerance, everywhere: everywhere) }.mask
    }
    #expect(run([255, 240, 0, 255], 5) == [255, 239]) // le gris clair, au bord, est presque couvert
    #expect(run([255, 240, 0, 255], 20) == [255, 255, 0])
    #expect(run([255, 240, 0, 255], 20, everywhere: true) == [255, 255, 0, 255])
    let edge = run([255, 128, 0, 0], 20)
    #expect(edge.count == 2 && (120...135).contains(edge[1]))
}

@Test func fillFollowsTheCut() throws {
    let img = plain(200, 400)
    var pot = Annotation(kind: .fill, start: .zero, end: .zero, color: .red)
    pot.strength = 0.1
    let bar = Annotation(kind: .rectangle, start: CGPoint(x: 0, y: 100), end: CGPoint(x: 100, y: 110), color: .black, filled: true)
    let f = try #require(pot.filled(from: CGPoint(x: 50, y: 50), image: img, scale: 2, state: EditState(annotations: [bar])))
    let r = try #require(Cut.band(image: img, scale: 2, state: EditState(annotations: [bar, f]), from: 40, to: 60))
    let cut = try #require(r.state.annotations.first { $0.kind == .fill })
    #expect(cut.frame.minY == 0 && abs(cut.frame.height - (f.frame.height - 20)) < 0.6 && cut.maskCovers(CGPoint(x: 50, y: 78)) && !cut.maskCovers(CGPoint(x: 50, y: 85)))
}

@Test func badgesKeepTheirPlace() throws {
    let c = CGPoint(x: 100, y: 100)
    func draw(_ b: Badge, _ m: Mark) throws -> CGImage {
        var a = stamp(.mark(m), .red); a.badge = b
        return try #require(Renderer.render(image: plain(200, 200, .blue), scale: 1, state: EditState(annotations: [a.stamped(at: c, side: 100)])))
    }
    var seen = Set<Data>()
    for b in Badge.allCases {
        let i = try draw(b, .check)
        seen.insert(try #require(Renderer.pngData(i, scale: 1)))
        let bare = pixel(plain(200, 200, .blue), 0, 0)
        for m in Mark.allCases { // rien ne sort du carré du tampon
            let i = try draw(b, m)
            for v in stride(from: 40, through: 160, by: 4) { for (x, y) in [(47, v), (153, v), (v, 47), (v, 153)] { #expect(pixel(i, x, y) == bare, "\(b) \(m)") } }
        }
    }
    #expect(seen.count == Badge.allCases.count)
    // Sans fond, le trou d'un symbole laisse voir l'image.
    let hole = try draw(.bare, .target), blue = pixel(plain(200, 200, .blue), 0, 0)
    #expect(isRed(pixel(hole, 100, 100)) && pixel(hole, 100, 122) == blue)
    // Une capture d'avant les fonds se lit encore.
    let old = try JSONEncoder().encode(stamp(.mark(.check)))
    var json = try #require(JSONSerialization.jsonObject(with: old) as? [String: Any]); json["badge"] = nil
    #expect(try JSONDecoder().decode(Annotation.self, from: JSONSerialization.data(withJSONObject: json)).badge == .disc)
}

@Test func stampsAreFoundInBothLanguages() {
    #expect(StampSearch.matches("warning sign", "attention") && StampSearch.matches("Attention", "warn") && StampSearch.matches("Trophée", "trophee"))
    #expect(StampSearch.matches("winner cup", "coupe") && !StampSearch.matches("home", "trophée") && StampSearch.matches("red stop hand", "sto han"))
    #expect(StampSearch.matches("Cœur", "coeur") && StampSearch.matches("tout", "") && !StampSearch.matches("check", "x"))
}

@Test func stampsAreImported() throws {
    let fm = FileManager.default, root = fm.temporaryDirectory.appendingPathComponent("oneshoot-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: root) }
    let store = try CaptureStore(root: root.appendingPathComponent("Captures")), pack = root.appendingPathComponent("12-road_signs")
    for d in ["png", "svg", "Trophées/512", "license"] { try fm.createDirectory(at: pack.appendingPathComponent(d), withIntermediateDirectories: true) }
    func png(_ c: RGBA, _ side: Int = 40) throws -> Data { try #require(Renderer.pngData(plain(side, side, c), scale: 1)) }
    try png(.red).write(to: pack.appendingPathComponent("png/001-warning.png"))
    try Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"><rect width="24" height="24" fill="red"/></svg>"#.utf8).write(to: pack.appendingPathComponent("svg/001-warning.svg"))
    try Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"><circle cx="12" cy="12" r="10" fill="blue"/></svg>"#.utf8).write(to: pack.appendingPathComponent("svg/002-stop_hand.svg"))
    try png(.yellow, 1200).write(to: pack.appendingPathComponent("Trophées/512/cup.png"))
    try Data("rien".utf8).write(to: pack.appendingPathComponent("png/casse.png"))
    try Data("%PDF".utf8).write(to: pack.appendingPathComponent("license/license.pdf"))
    let r = try store.importStamps([pack])
    #expect(r.added == 3 && r.unreadable == 1 && r.known == 0)
    let all = store.stamps()
    #expect(all.map(\.name).sorted() == ["cup", "stop hand", "warning"] && Set(all.map(\.category)) == ["12 road signs", "Trophées"])
    let cup = try #require(all.first { $0.name == "cup" }), big = try #require(NSBitmapImageRep(data: Data(contentsOf: cup.url)))
    #expect(big.pixelsWide == 512) // réduite
    // Une deuxième fois, rien de plus ; une image seule va dans sa propre catégorie.
    #expect(try store.importStamps([pack]).known == 3 && store.stamps().count == 3)
    let one = root.appendingPathComponent("logo.png"); try png(.green).write(to: one)
    #expect(try store.importStamps([one]).added == 1 && store.stamps().contains { $0.name == "logo" && $0.category == "Importés" })
    #expect(store.load().isEmpty) // pas pris pour des captures
}

/// Lettres noires sur fond blanc : le remplissage du fond en garde le contour.
@Test func fillDoesNotRevealWhatIsHidden() throws {
    let word = Annotation(kind: .rectangle, start: CGPoint(x: 40, y: 40), end: CGPoint(x: 60, y: 50), color: .black, filled: true)
    let img = try #require(Renderer.render(image: plain(200, 160), scale: 2, state: EditState(annotations: [word])))
    var pot = Annotation(kind: .fill, start: .zero, end: .zero, color: .red); pot.strength = 0.1
    let fill = try #require(pot.filled(from: CGPoint(x: 5, y: 5), image: img, scale: 2, state: EditState()))
    var cover = Annotation(kind: .pixelate, start: CGPoint(x: 30, y: 30), end: CGPoint(x: 70, y: 60), color: .blue); cover.blur = .solid
    // Quel que soit l'ordre, la zone cachée est unie, et le reste est rempli.
    for list in [[fill, cover], [cover, fill]] {
        let state = EditState(annotations: list), out = try #require(Renderer.render(image: img, scale: 2, state: state))
        let inside = pixel(out, 70, 70)
        for (x, y) in [(66, 66), (100, 90), (120, 100), (134, 114)] { #expect(pixel(out, x, y) == inside) }
        #expect(!isRed(inside) && isRed(pixel(out, 20, 20)))
        // Une fois l'original effacé, la forme gardée ne dit plus rien de la zone, ni de ce qui est recadré.
        let done = try #require(state.burnt(into: img, scale: 2)), kept = try #require(done.state.annotations.first { $0.kind == .fill })
        for (x, y) in [(33, 33), (50, 45), (67, 57)] { #expect(!kept.maskCovers(CGPoint(x: x, y: y))) }
        #expect(kept.maskCovers(CGPoint(x: 10, y: 10)))
        let again = try #require(Renderer.render(image: done.image, scale: 2, state: done.state))
        #expect(pixel(again, 100, 90) == pixel(out, 100, 90) && isRed(pixel(again, 20, 20)))
    }
    let cropped = try #require(EditState(annotations: [fill], crop: CGRect(x: 0, y: 0, width: 30, height: 30)).burnt(into: img, scale: 2))
    let kept = try #require(cropped.state.annotations.first), bytes = try #require(kept.mask.flatMap(Mask.of))
    #expect(kept.maskCovers(CGPoint(x: 10, y: 10)) && !kept.maskCovers(CGPoint(x: 80, y: 60)))
    #expect(!bytes.bytes[(70 * bytes.width)...].contains { $0 > 0 })
}

// MARK: 0.20

@Test func titlesStayUnderTheirCapture() throws {
    var (store, rec, file) = try board()
    defer { try? FileManager.default.removeItem(at: store.root) }
    var pic = Annotation.picture(file, in: CGRect(x: 40, y: 10, width: 100, height: 40))
    #expect(pic.titleFrame == nil && pic.pictureArea == pic.frame)
    pic.text = "Un titre bien trop long pour tenir sous cette capture"; pic.fontSize = 13
    let t = try #require(pic.titleFrame)
    #expect(t.minY >= pic.frame.maxY && t.minX >= 40 && t.maxX <= 140 && t.maxY <= pic.frame.maxY + Annotation.titleRoom(13))
    func dark(_ i: CGImage, _ r: CGRect) -> Bool { stride(from: Int(r.minX), to: Int(r.maxX), by: 1).contains { x in stride(from: Int(r.minY), to: Int(r.maxY), by: 1).contains { pixel(i, x, $0)[0] < 120 } } }
    rec.state = EditState(annotations: [pic])
    #expect(dark(try #require(store.rendered(rec)), t))
    // Un cache le couvre aussi, même quand il dépasse de l'image.
    for dy in [0.0, 48.0] {
        let moved = pic.moved(dx: 0, dy: dy), r = try #require(moved.titleFrame)
        var hide = Annotation(kind: .pixelate, start: CGPoint(x: r.minX - 2, y: r.minY - 2), end: CGPoint(x: r.maxX + 2, y: r.maxY + 2), color: .blue)
        hide.blur = .solid
        rec.state = EditState(annotations: [moved, hide], crop: CGRect(x: 0, y: 0, width: 200, height: 150))
        let i = try #require(store.rendered(rec)), c = pixel(i, Int(r.midX), Int(r.midY))
        for x in stride(from: Int(r.minX) + 1, to: Int(r.maxX) - 1, by: 1) { #expect(pixel(i, x, Int(r.midY)) == c && c[2] > 200) }
    }
    // Sur une page, les titres ne touchent aucune capture.
    let g = Montage.grid(Array(repeating: CGSize(width: 300, height: 200), count: 5), scale: 1, title: 16)
    for (n, f) in g.frames.enumerated() {
        let under = CGRect(x: f.minX, y: f.maxY, width: f.width, height: Annotation.titleRoom(16))
        #expect(under.maxY <= g.size.height)
        for (k, o) in g.frames.enumerated() where k != n { #expect(!o.intersects(under)) }
    }
}
