import CoreGraphics
import Foundation
import OneShootCore
import Testing

private let film = UUID(), other = UUID()
private func note(_ a: Double, _ b: Double, _ kind: AnnotationKind = .text) -> Note {
    Note(media: film, start: a, end: b, annotation: Annotation(kind: kind, start: .zero, end: CGPoint(x: 10, y: 10)))
}

@Test func cutsKeepNotesOnTheirImages() {
    var e = VideoEdit(clips: [Clip(media: film, start: 0, end: 10)], notes: [note(4, 8)])
    #expect(e.length == 10 && e.spans(e.notes[0]) == [4...8])
    var done = e.split(at: 6)
    #expect(done && e.clips.count == 2 && e.length == 10)
    #expect(e.spans(e.notes[0]) == [4...8]) // la coupe seule ne change rien à l'écran
    done = e.split(at: 6.1)
    #expect(!done && !e.canSplit(at: 6) && !e.canSplit(at: 0) && !e.canSplit(at: 10))
    // Retirer un morceau au milieu : l'annotation reste sur les mêmes images.
    e.split(at: 2)
    let middle = e.clips[1].id
    done = e.removeClip(middle)
    #expect(done && e.length == 6)
    #expect(e.spans(e.notes[0]) == [2...4])
    #expect(e.locate(3)! == (1, 7.0))
    // Changer l'ordre et la vitesse.
    e.moveClip(e.clips[1].id, to: 0)
    #expect(e.spans(e.notes[0]) == [0...2])
    e.clips[0].speed = 2
    #expect(e.length == 4 && e.spans(e.notes[0]) == [0...1] && e.locate(1)! == (0, 8.0) && e.offset(1) == 2)
}

@Test func trimmingStaysInsideTheFile() {
    var e = VideoEdit(clips: [Clip(media: film, start: 2, end: 5)])
    let id = e.clips[0].id
    e.trim(id, start: -3, limit: 8); e.trim(id, end: 20, limit: 8)
    #expect(e.clips[0].start == 0 && e.clips[0].end == 8)
    e.trim(id, start: 9, limit: 8)
    #expect(abs(e.length - VideoEdit.least) < 0.001)
    let gone = e.removeClip(id)
    #expect(!gone) // le dernier passage reste
}

@Test func aBlurCoversItsEdgesAndOnlyItsFile() {
    let e = VideoEdit(clips: [Clip(media: film, start: 0, end: 5), Clip(media: other, start: 0, end: 5)], notes: [note(1, 2, .pixelate), note(1, 2)])
    #expect(e.notes(of: film, at: 0.97).count == 1 && e.notes(of: film, at: 2.03).count == 1 && e.notes(of: film, at: 1.5).count == 2)
    #expect(e.notes(of: other, at: 1.5).isEmpty)
}

@Test func recordingSizesAreEvenAndReadable() {
    #expect(recordingSize(CGSize(width: 801, height: 601), scale: 2) == (1602, 1202, 2))
    let big = recordingSize(CGSize(width: 2560, height: 1440), scale: 2)
    #expect(big.width == 3840 && big.height == 2160 && big.scale == 1.5)
    #expect(recordingSize(CGSize(width: 333, height: 101), scale: 1).width == 332)
    #expect(clock(65.96) == "1:05" && clock(3723) == "1:02:03" && clock(9.96, tenths: true) == "0:09,9")
}

private func tracked() -> (VideoEdit, UUID, UUID) {
    var e = VideoEdit(clips: [Clip(media: film, start: 0, end: 10)])
    e.tracks = [Track(name: "Voix", source: .mic), Track(name: "Vidéo", source: .image)]
    return (e, e.tracks[0].id, e.tracks[1].id)
}

@Test func piecesNeverOverlap() {
    var (e, voice, over) = tracked()
    let a = Piece(track: voice, media: other, at: 1, start: 0, end: 2), b = Piece(track: voice, media: other, at: 5, start: 2, end: 4)
    e.pieces = [a, b]
    #expect(e.length == 10)
    e.movePiece(b.id, to: 2)
    #expect(e.pieces[1].at == 3) // juste après l'autre
    e.movePiece(b.id, to: -4)
    #expect(e.pieces[1].at == 3)
    e.movePiece(a.id, to: 20); e.movePiece(b.id, to: 0)
    #expect(e.length == 22 && e.filmLength == 10 && e.pieces[1].at == 0)
    e.movePiece(a.id, to: 0, track: over)
    #expect(e.pieces[0].track == voice && e.pieces[0].at == 2) // un son reste sur une piste de son
    e.tracks[0].on = false
    #expect(e.length == 10)
}

@Test func piecesTrimAndSplitInTime() {
    var (e, voice, _) = tracked()
    let a = Piece(track: voice, media: other, at: 1, start: 1, end: 3), b = Piece(track: voice, media: other, at: 4, start: 0, end: 2, speed: 2)
    e.pieces = [a, b]
    e.trimPiece(a.id, left: -5, limit: 8)
    #expect(e.pieces[0].at == 0 && e.pieces[0].start == 0 && e.pieces[0].end == 3)
    e.trimPiece(a.id, right: 9, limit: 8)
    #expect(e.pieces[0].until == 4) // s'arrête au voisin
    e.trimPiece(b.id, right: 30, limit: 8)
    #expect(e.pieces[1].until == 8 && e.pieces[1].end == 8)
    let second = e.splitPiece(b.id, at: 5)
    #expect(second != nil && e.pieces[1].end == 2 && e.pieces[2].start == 2 && e.pieces[2].at == 5 && e.pieces[2].until == 8)
    #expect(!e.canSplitPiece(b.id, at: 4.1))
}

@Test func aNewTakeReplacesWhatIsUnderIt() {
    var (e, voice, over) = tracked()
    e.pieces = [Piece(track: voice, media: other, at: 0, start: 0, end: 6), Piece(track: over, media: other, at: 0, start: 0, end: 6)]
    e.lay(Piece(track: voice, media: film, at: 2, start: 0, end: 1))
    #expect(e.pieces(on: voice).map(\.at) == [0, 2, 3] && e.pieces(on: voice).map(\.start) == [0, 0, 3] && e.pieces(on: voice).map(\.until) == [2, 3, 6])
    #expect(e.pieces(on: over).count == 1)
}

@Test func soundLeavesItsClip() {
    var e = VideoEdit(clips: [Clip(media: film, start: 0, end: 4), Clip(media: film, start: 6, end: 10, speed: 2, volume: 0.5)])
    let made = e.detachSound(e.clips[1].id)
    #expect(made != nil && e.clips[1].volume == 0 && e.pieces[0].at == 4 && e.pieces[0].length == 2 && e.pieces[0].volume == 0.5)
    let first = e.detachSound(e.clips[0].id), again = e.detachSound(e.clips[0].id)
    #expect(first != nil && again == nil && e.tracks.count == 1) // la même piste, il y a la place
}

@Test func montagesFromBeforeTracksStillOpen() throws {
    let old = #"{"clips":[{"id":"\#(UUID().uuidString)","media":"\#(film.uuidString)","start":0,"end":4,"speed":1,"volume":1}],"notes":[]}"#
    let e = try JSONDecoder().decode(VideoEdit.self, from: Data(old.utf8))
    #expect(e.length == 4 && e.tracks.isEmpty && e.volume == 1 && e.clips[0].sounds == nil)
    var (n, voice, _) = tracked()
    n.pieces = [Piece(track: voice, media: other, at: 1, start: 0, end: 2, sounds: [1])]
    #expect(try JSONDecoder().decode(VideoEdit.self, from: JSONEncoder().encode(n)) == n)
}

@Test func anInsetStaysInsideTheImage() {
    for c in Corner.allCases { for m in [CGSize(width: 1600, height: 900), CGSize(width: 400, height: 1200)] {
        let b = c.box(for: m, in: CGSize(width: 1920, height: 1080))
        #expect(CGRect(x: 0, y: 0, width: 1, height: 1).contains(b) && abs(b.width * 1920 / (b.height * 1080) - m.width / m.height) < 0.001)
    } }
}

@Test func tracksFollowTheirImages() {
    var (e, voice, over) = tracked()
    e.split(at: 4); e.split(at: 6)
    let a = Piece(track: voice, media: other, at: 1, start: 0, end: 1), b = Piece(track: voice, media: other, at: 5, start: 0, end: 1), c = Piece(track: voice, media: other, at: 8, start: 0, end: 1), d = Piece(track: over, media: other, at: 11, start: 0, end: 1)
    e.pieces = [a, b, c, d]
    func at(_ x: VideoEdit) -> [Double] { x.pieces.map(\.at) }
    var n = e
    n.removeClip(n.clips[1].id); n.follow(e)
    #expect(at(n) == [1, 4, 6, 9]) // celui du milieu se pose à la coupe
    n = e; n.moveClip(n.clips[2].id, to: 0); n.follow(e)
    #expect(at(n) == [5, 9, 2, 11])
    n = e; n.clips[0].speed = 2; n.follow(e)
    #expect(at(n) == [0.5, 3, 6, 9])
    n = e; n.trim(n.clips[0].id, start: 2, limit: 10); n.follow(e)
    #expect(at(n) == [0, 3, 6, 9])
    n = e; n.clips.append(Clip(media: other, start: 0, end: 5)); n.follow(e)
    #expect(at(n) == at(e)) // un ajout à la fin ne déplace rien
    n = e; n.clips[1].volume = 0; n.follow(e)
    #expect(at(n) == at(e))
}

@Test func zoomsApproachAndStayInside() {
    let z = Zoom(media: film, start: 2, end: 6, area: CGRect(x: 0.9, y: -0.2, width: 0.3, height: 0.1))
    #expect(abs(z.area.width - 0.3) < 0.001 && z.area.width == z.area.height && abs(z.area.maxX - 1) < 0.001 && z.area.minY == 0)
    #expect(z.amount(at: 1.9, speed: 1) == 0 && z.amount(at: 2, speed: 1) == 0 && z.amount(at: 4, speed: 1) == 1 && z.amount(at: 6, speed: 1) == 0)
    #expect(abs(z.amount(at: 2.3, speed: 1) - 0.5) < 0.001 && abs(z.amount(at: 2.6, speed: 2) - 0.5) < 0.001)
    let e = { var e = VideoEdit(clips: [Clip(media: film, start: 0, end: 10)]); e.zooms = [z]; return e }()
    #expect(abs(e.view(of: film, at: 4, speed: 1).minX - z.area.minX) < 0.0001 && abs(e.view(of: film, at: 4, speed: 1).width - z.area.width) < 0.0001 && e.view(of: other, at: 4, speed: 1).width == 1 && e.spans(z) == [2...6])
}

@Test func fadesFitTheirClip() {
    let f = Fade(1, 2, length: 10), short = Fade(2, 2, length: 2)
    #expect(f.level(at: 0) == 0 && f.level(at: 0.5) == 0.5 && f.level(at: 5) == 1 && f.level(at: 9) == 0.5)
    #expect(short.into == 1 && short.out == 1 && Fade(nil, nil, length: 3).level(at: 0) == 1)
    var e = VideoEdit(clips: [Clip(media: film, start: 0, end: 10)])
    e.clips[0].fadeIn = 1; e.clips[0].fadeOut = 2
    e.split(at: 5)
    #expect(e.clips[0].fadeIn == 1 && e.clips[0].fadeOut == nil && e.clips[1].fadeIn == nil && e.clips[1].fadeOut == 2)
}

@Test func captionsKeepTheirPlaceAndText() throws {
    var e = VideoEdit(clips: [Clip(media: film, start: 0, end: 10), Clip(media: other, start: 0, end: 5, speed: 2)])
    let first = e.addCaption(at: 2), second = e.addCaption(at: 10.5), a = try #require(first), b = try #require(second)
    e.captions[0].text = "Un\n\n deux "; e.captions[1].text = "Trois"
    #expect(e.captions[0].end == 5 && e.captions[1].media == other && e.captions[1].start == 1 && e.captions[1].end == 5)
    let again = e.addCaption(at: 3), tight = e.addCaption(at: 1.95)
    #expect(again == nil && tight == nil && e.caption(at: 3)?.id == a && e.caption(at: 11)?.id == b && e.caption(at: 6) == nil)
    #expect(e.srt == "1\n00:00:02,000 --> 00:00:05,000\nUn\ndeux\n\n2\n00:00:10,500 --> 00:00:12,500\nTrois\n")
    // Un montage d'avant se relit, sans sous-titre ni transition.
    let old = try JSONDecoder().decode(VideoEdit.self, from: Data(#"{"clips":[]}"#.utf8))
    #expect(old.captions.isEmpty && old.captionLook == CaptionLook())
    let back = try JSONDecoder().decode(VideoEdit.self, from: JSONEncoder().encode(e))
    #expect(back == e)
}

@Test func effectsAreSetAndRemovedTogether() throws {
    var e = VideoEdit(clips: [Clip(media: film, start: 0, end: 4), Clip(media: other, start: 0, end: 4), Clip(media: film, start: 4, end: 8)])
    e.notes = [Note(media: film, start: 1, end: 3, annotation: Annotation(kind: .rectangle, start: .zero, end: CGPoint(x: 9, y: 9), color: .red)), Note(media: film, start: 1, end: 3, annotation: Annotation(kind: .pixelate, start: .zero, end: CGPoint(x: 9, y: 9), color: .black))]
    let plain = e
    e.apply(.lively)
    #expect(e.clips.map(\.blend) == [nil, 0.5, 0.5] && e.clips[1].transition == .push && e.clips[0].mood == .vivid && e.length == plain.length)
    #expect(e.notes[0].enter == "pop" && e.notes[1].enter == nil) // un floutage ne s'anime jamais
    #expect(e.isMoving(at: 4.2) && !e.isMoving(at: 4.6) && !e.isMoving(at: 0.1))
    e.apply(.show)
    #expect(e.frameTint == .navy)
    let back = try JSONDecoder().decode(VideoEdit.self, from: JSONEncoder().encode(e))
    #expect(back == e)
    e.apply(.plain)
    #expect(e == plain)
    // Une transition d'une version plus récente devient un fondu.
    e.clips[1].style = "inconnue"; e.clips[1].tone = "inconnue"; e.frame = "inconnue"
    #expect(e.clips[1].transition == .fade && e.clips[1].mood == nil && e.frameTint == nil)
    #expect(e.cut(near: 5) == 1 && VideoEdit(clips: [Clip(media: film, start: 0, end: 4)]).cut(near: 1) == nil)
}

@Test func motionsStartHiddenAndSettle() {
    for m in Motion.allCases {
        let first = Motion.pose(m, m, since: 0, left: 3), mid = Motion.pose(m, m, since: 1.5, left: 1.5), last = Motion.pose(m, m, since: 3, left: 0)
        #expect(first.alpha == 0 && last.alpha == 0 && mid == .still, "\(m)")
    }
    #expect(Motion.pose(nil, nil, since: 0, left: 0) == .still)
    #expect(Blend.progress(0, of: 1) == 0 && Blend.progress(0.5, of: 1) == 0.5 && Blend.progress(2, of: 1) == 1 && Blend.progress(0, of: 0) == 1)
}

@Test func slidesAreDrawnAtEveryShape() throws {
    let long = Array(repeating: "Un texte bien trop long pour tenir sur une seule ligne", count: 14).joined(separator: "\n")
    for l in Slide.Layout.allCases {
        for (w, h) in [(640, 360), (360, 640), (400, 400)] {
            for s in [Slide(l), Slide(l, title: long, text: long, tint: .light), Slide(l, title: "", text: "")] {
                let i = try #require(s.image(width: w, height: h))
                #expect(i.width == w && i.height == h)
                // Les bords restent libres : rien ne déborde.
                var p = [UInt8](repeating: 0, count: w * h * 4)
                let ctx = try #require(CGContext(data: &p, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                ctx.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
                func jump(_ a: Int, _ b: Int) -> Int { (0..<3).map { abs(Int(p[a * 4 + $0]) - Int(p[b * 4 + $0])) }.max()! }
                let top = (1..<w).map { jump(8 * w + $0, 8 * w + $0 - 1) }.max()!, low = (1..<w).map { jump((h - 6) * w + $0, (h - 6) * w + $0 - 1) }.max()!, right = (1..<h).map { jump($0 * w + w - 8, ($0 - 1) * w + w - 8) }.max()!
                #expect(max(top, low, right) < 12, "\(l) \(w)x\(h) : \(top) \(low) \(right)")
            }
        }
    }
    // Une forme ou une couleur d'une version plus récente reste lisible.
    var odd = Slide(.title); odd.kind = "inconnue"; odd.ink = "inconnue"
    #expect(odd.layout == .title && odd.tint == .navy)
    for s in Starter.allCases { let p = s.plan; #expect(p.first?.slide.layout == .title && p.last?.slide.layout == .end && p.contains { $0.film != nil }) }
}

@Test func slidesSlipIntoTheFilm() {
    var e = VideoEdit(clips: [Clip(media: film, start: 0, end: 10)])
    let card = UUID(), next = UUID()
    let at = e.insert([Clip(media: card, start: 0, end: 5), Clip(media: card, start: 0, end: 3)], at: 4)
    #expect(at == 4 && e.length == 18 && e.clips.map(\.media) == [film, card, card, film] && e.clips[3].start == 4)
    let first = e.insert([Clip(media: other, start: 0, end: 1)], at: 0), last = e.insert([Clip(media: other, start: 0, end: 1)], at: 99)
    #expect(first == 0 && last == 19 && e.clips.count == 6)
    let t = MarkerTrack(name: "À filmer")
    e.markerTracks = [t]; e.markers = [Marker(track: t.id, media: card, time: 1, name: "Ici")]
    e.captions = [Caption(media: card, start: 0, end: 2, text: "Bonjour")]
    e.swap(card, for: next)
    #expect(e.clips.filter { $0.media == next }.count == 2 && e.markers[0].media == next && e.captions[0].media == next && !e.clips.contains { $0.media == card })
}

@Test func wordsBecomeReadableCaptions() {
    var e = VideoEdit(clips: [Clip(media: film, start: 10, end: 20, speed: 2), Clip(media: other, start: 0, end: 20)]) // coupe à 5 s
    let words = [Word("Voici", 0.5, 0.8), Word(" la", 0.8, 0.9), Word(" caisse.", 0.9, 1.4), Word(" Ouvrez", 1.5, 1.9), Word(" le", 4.7, 4.8), Word(" tiroir", 4.8, 5), Word(" puis", 5.1, 5.4), Word(" ", 5.4, 5.5), Word(" fermez", 5.5, 6), Word(" fin", 40, 41)]
    let c = e.captions(from: words)
    #expect(c.map(\.text) == ["Voici la caisse.", "Ouvrez", "le tiroir", "puis fermez"])
    #expect(c.map(\.media) == [film, film, film, other])
    // Temps du fichier, vitesse comprise ; un mot seul reste une seconde.
    #expect(abs(c[0].start - 11) < 0.001 && abs(c[0].end - 13) < 0.001 && abs(c[1].end - c[1].start - 2) < 0.001)
    #expect(c[2].end <= 20 && c[3].start >= 0)
    let n = e.add(c), again = e.add(c)
    #expect(n == 4 && again == 0)
    // Une longue tirade est découpée.
    let long = (0..<60).map { Word(" mot\($0)", 6 + Double($0) * 0.2, 6.2 + Double($0) * 0.2) }, parts = e.captions(from: long)
    #expect(parts.count > 4 && parts.allSatisfy { $0.text.count <= 76 && $0.end - $0.start <= 5.1 })
}

@Test func passagesAreNamedAfterTheirStart() throws {
    var e = VideoEdit(clips: [Clip(media: UUID(), start: 0, end: 60)])
    func put(_ t: Double, _ name: String, on track: UUID? = nil) { let id = e.addMarker(at: t, on: track); e.markers[e.markers.firstIndex { $0.id == id }!].name = name }
    put(20, "Début de la voix"); put(25, "Fin de la voix"); put(30, "Début"); put(35, "Fin"); put(40, "Start of the demo"); put(45, "End of the demo"); put(50, "Début : l’accueil"); put(55, "Fin")
    let other = e.addMarkerTrack()
    put(2, "Début du ticket", on: other); put(4, "Fin du ticket", on: other)
    #expect(e.passages().map(\.name) == ["ticket", "voix", "Passage", "demo", "l’accueil"] && e.passages().map(\.from) == [2, 20, 30, 40, 50])
    #expect(e.passages(on: other).map(\.to) == [4])
    // La liste d'une seule couleur, et les couleurs présentes.
    e.markers = []
    let home = e.markerTracks[0].id
    _ = e.addMarker(at: 3, on: home, color: .blue); _ = e.addMarker(at: 6, on: home, color: .white); _ = e.addMarker(at: 9, on: home, color: .blue)
    #expect(e.colors(on: home) == [.blue, .white] && e.list(of: home, color: .blue) == "0:03 Repère\n0:09 Repère" && e.list(of: home).split(separator: "\n").count == 3)
}

@Test func markersTakeDifferentColours() throws {
    var e = VideoEdit(clips: [Clip(media: UUID(), start: 0, end: 60)])
    for i in 0..<9 { _ = e.addMarker(at: Double(i) * 2) }
    #expect(e.markers.prefix(8).map(\.color) == Marker.palette && e.markers[8].color == Marker.palette[0])
    let chosen = e.addMarker(at: 30, color: .blue)
    #expect(e.markers.last?.id == chosen && e.markers.last?.color == .blue)
    // Une fin prend la couleur de son début ; seule, elle garde la sienne.
    e.markers = []
    let a = e.addMarker(at: 5), b = e.addMarker(at: 9)
    e.markers[1].chosen = .end
    e.matchColor(b); #expect(e.markers[1].color != e.markers[0].color)
    e.markers[0].chosen = .start
    e.matchColor(b); #expect(e.markers[1].color == e.markers[0].color)
    e.matchColor(a); #expect(e.markers[0].color == Marker.palette[0])
}

@Test func regionsFollowTheCuts() throws {
    let film = UUID()
    var e = VideoEdit(clips: [Clip(media: film, start: 0, end: 10), Clip(media: film, start: 10, end: 20)])
    let a = e.addRegion(2, 6, name: "Question 1"), b = e.addRegion(6, 10, name: "Answer 1"), track = e.markerTracks[0].id
    func span(_ id: UUID) -> [Double] { e.spots().filter { $0.marker.id == id }.flatMap { [$0.at, $0.to] }.map { ($0 * 100).rounded() / 100 } }
    #expect(span(a) == [2, 6] && span(b) == [6, 10] && e.markers.map(\.kind) == [.region, .region] && e.lines(on: track) == [0, 0])
    // Une fin posée sur une coupe reste sur l'image d'avant : déplacer le passage d'après ne la change pas.
    #expect(e.markers[1].tail?.time == 10)
    #expect(e.passages().map(\.name) == ["Question 1", "Answer 1"] && e.passages().map(\.to) == [6, 10])
    // Coupée au milieu, elle rétrécit ; coupée au début, il en reste la fin ; retirée, elle revient avec son passage.
    let whole = e.clips
    e.clips = [Clip(media: film, start: 0, end: 3), Clip(media: film, start: 5, end: 20)]
    #expect(span(a) == [2, 4] && span(b) == [4, 8])
    e.clips = [Clip(media: film, start: 4, end: 20)]
    #expect(span(a) == [0, 2])
    e.clips = [Clip(media: film, start: 12, end: 20)]
    #expect(e.spots().isEmpty)
    e.clips = whole
    // Accéléré deux fois, tout se resserre.
    e.clips[0].speed = 2
    #expect(span(a) == [1, 3] && span(b) == [3, 5])
    e.clips = whole
    // Celles qui se chevauchent vont l'une sous l'autre ; un repère au milieu aussi.
    _ = e.addRegion(4, 8); let p = e.addMarker(at: 5)
    #expect(e.lines(on: track) == [0, 1, 2, 0])
    #expect(e.spots(on: track).map(\.marker.id)[2] == p)
    // Refermée, elle redevient un instant ; et l'inverse.
    e.markers[0] = e.spread(e.markers[0], 3, 3)
    #expect(e.markers[0].tail == nil && e.markers[0].kind == .point && e.markers[0].name == "Question 1")
    e.makeRegion(a, end: 5)
    #expect(span(a) == [3, 5])
    // Sur disque, et sans rien qu'une version d'avant ne sache lire.
    let data = try JSONEncoder().encode(e)
    #expect(try JSONDecoder().decode(VideoEdit.self, from: data) == e && !String(decoding: data, as: UTF8.self).contains("region"))
}

@Test func labelsGoToAudacityAndBack() throws {
    var e = VideoEdit(clips: [Clip(media: UUID(), start: 0, end: 20)])
    _ = e.addRegion(0, 7.7, name: "Question 1"); let p = e.addMarker(at: 9); e.markers[1].name = "Ici\tet là"
    #expect(p == e.markers[1].id && e.labels() == "0.000000\t7.700000\tQuestion 1\n9.000000\t9.000000\tIci et là\n")
    // Lignes de fréquences, lignes abîmées, virgules et fins de ligne de Windows.
    let read = LabelFile.lines("0.5\t2,25\tUn\r\n\\\\\t100.0\t200.0\r\n\r\nabc\n3\t1\tà l’envers\n30\t31\ttrop loin\n19\t25\tcoupé\n4\t4\t\nnan\t2\tx\n")
    #expect(read.map(\.from) == [0.5, 30, 19, 4] && read[0].to == 2.25 && read[0].name == "Un")
    let made = e.addLabels(read, named: "Repères"), new = try #require(made)
    #expect(new.count == 3 && e.markerTracks.map(\.name) == ["Repères", "Repères 2"])
    #expect(e.spots(on: new.track).map(\.at) == [0.5, 4, 19] && e.spots(on: new.track).map(\.to) == [2.25, 4, 20])
    let none = e.addLabels(LabelFile.lines("bonjour"), named: "x")
    #expect(none == nil && e.markerTracks.count == 2)
    // Un début et sa fin partent en une seule région.
    var f = VideoEdit(clips: e.clips)
    _ = f.addMarker(at: 2); _ = f.addMarker(at: 5)
    f.markers[0].name = "Début de la voix"; f.markers[1].name = "Fin de la voix"
    #expect(f.labels() == "2.000000\t5.000000\tvoix\n")
}

@Test func aStartAndItsEndBecomeOneRegion() {
    var e = VideoEdit(clips: [Clip(media: UUID(), start: 0, end: 20)])
    let a = e.addMarker(at: 2), b = e.addMarker(at: 7)
    e.markers[0].name = "Début de la voix"; e.markers[1].name = "Fin de la voix"
    e.makeRegion(b, end: 9)
    #expect(e.markers.count == 1 && e.markers[0].id == b && e.markers[0].name == "voix" && e.spots().map(\.to) == [7] && a != b)
    // Les silences retirés resserrent la région.
    let cut = e.cut([4...5, 6...9], tracks: true)
    #expect(cut && e.spots().map { ($0.to * 10).rounded() / 10 } == [5] && e.spots().map(\.at) == [2])
    let second = e.addMarkerTrack(), first = e.markerTracks[0].id
    e.moveMarkerTrack(second, by: -1); e.moveMarkerTrack(second, by: -1)
    #expect(e.markerTracks.map(\.id) == [second, first])
}

@Test func markersFollowTheCuts() throws {
    var e = VideoEdit(clips: [Clip(media: film, start: 0, end: 10), Clip(media: other, start: 0, end: 10, speed: 2)]) // 10 s, puis 5 s
    let a = e.addMarker(at: 4), b = e.addMarker(at: 12), same = e.addMarker(at: 4.01)
    #expect(same == a && e.markerTracks.count == 1 && e.spots().map(\.marker.id) == [a, b] && e.spots().map(\.at) == [4, 12])
    // Le début coupé, tout avance ; le passage retiré emporte son repère, et le ramène s'il revient.
    let whole = e.clips[0]
    e.trim(whole.id, start: 2, limit: 10)
    #expect(e.spots().map(\.at) == [2, 10])
    e.trim(whole.id, start: 5, limit: 10)
    #expect(e.spots().map(\.marker.id) == [b])
    e.trim(whole.id, start: 0, limit: 10)
    #expect(e.spots().count == 2)
    // Couper juste sur un repère ne le double pas.
    e.split(at: 4)
    #expect(e.spots().map(\.at) == [4, 12])
    // Suivant et précédent sautent les pistes éteintes.
    let more = e.addMarkerTrack(), c = e.addMarker(at: 8, on: more)
    #expect(e.markerTracks.map(\.name) == ["Repères", "Repères 2"] && e.spot(after: 4, forward: true)?.marker.id == c)
    #expect(e.markers[0].color != e.markers[2].color)
    e.markerTracks[1].on = false
    #expect(e.spot(after: 4, forward: true)?.marker.id == b && e.spot(after: 4, forward: false) == nil)
    // Tout au bout du montage, il reste visible.
    let last = e.addMarker(at: e.length)
    #expect(e.spots().last?.marker.id == last)
    e.markers[0].name = " Le ticket "
    #expect(e.list(of: e.markerTracks[0].id).hasPrefix("0:04 Le ticket\n0:12 Repère"))
    // Relu tel quel, et un montage d'avant les repères aussi.
    let data = try JSONEncoder().encode(e), back = try JSONDecoder().decode(VideoEdit.self, from: data)
    #expect(back == e)
    var old = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    old["markers"] = nil; old["markerTracks"] = nil
    let plain = try JSONDecoder().decode(VideoEdit.self, from: JSONSerialization.data(withJSONObject: old))
    #expect(plain.markers.isEmpty && plain.clips == e.clips)
}

@Test func aStartFindsItsEnd() {
    var e = VideoEdit(clips: [Clip(media: UUID(), start: 0, end: 20)])
    func put(_ t: Double, _ name: String) { let id = e.addMarker(at: t); let i = e.markers.firstIndex { $0.id == id }!; e.markers[i].name = name }
    put(1, "Début de la narration"); put(2, "Début du zoom"); put(3, "Un détail"); put(5, "Fin du zoom"); put(9, "fin de la Narration"); put(12, "DEBUT"); put(14, "Fin")
    #expect(e.markers.map(\.kind) == [.start, .start, .point, .end, .end, .start, .end])
    let r = e.stretches(on: e.markerTracks[0].id)
    #expect(r.map(\.from) == [1, 2, 12] && r.map(\.to) == [9, 5, 14])
    e.markers[2].chosen = .end // le choix à la main l'emporte sur les mots
    #expect(e.markers[2].kind == .end && Marker(track: UUID(), time: 0, name: "Finition").kind == .point)
}
@Test func anExcerptKeepsOnlyItsPart() throws {
    var e = VideoEdit(clips: [Clip(media: UUID(), start: 0, end: 4), Clip(media: UUID(), start: 10, end: 18)])
    e.clips[1].speed = 2
    let x = try #require(e.excerpt(3, 6))
    #expect(x.clips.count == 2 && abs(x.length - 3) < 0.001 && x.clips[0].start == 3 && x.clips[1].start == 10 && abs(x.clips[1].end - 14) < 0.001)
    #expect(e.excerpt(30, 40) == nil && e.excerpt(0, e.length)?.clips == e.clips)
}

/// Force du son, cinquante valeurs par seconde : forte pendant ces moments, un souffle ailleurs.
private func wave(_ long: Double, _ loud: [ClosedRange<Double>], _ force: Float = 0.3) -> [Float] {
    (0..<Int(long * 50)).map { i in loud.contains { $0.contains((Double(i) + 0.5) / 50) } ? force : 0.004 }
}
private func near(_ a: [ClosedRange<Double>], _ b: [ClosedRange<Double>]) -> Bool {
    a.count == b.count && zip(a, b).allSatisfy { abs($0.lowerBound - $1.lowerBound) < 0.03 && abs($0.upperBound - $1.upperBound) < 0.03 }
}

@Test func silencesAreFoundAgainstTheVoice() {
    let e = VideoEdit(clips: [Clip(media: film, start: 0, end: 10)])
    let talk = [film: [wave(10, [1...3, 5...6, 6.6...8])]]
    let found = e.silences(talk, rate: 50, SilenceRule(), tracks: true)
    #expect(near(found, [0...0.85, 3.15...4.85, 8.15...10]), "\(found)")
    #expect(e.silences(talk, rate: 50, SilenceRule(least: 0.5), tracks: true).count == 4)
    // Un micro faible, un clic isolé au milieu d'un silence.
    let weak = [film: [wave(10, [1...3, 4...4.03, 5...8], 0.06)]]
    #expect(near(e.silences(weak, rate: 50, SilenceRule(), tracks: true), [0...0.85, 3.15...4.85, 8.15...10]))
    // Rien à entendre, ou un son continu : rien à retirer.
    #expect(e.silences([:], rate: 50, SilenceRule(), tracks: true).isEmpty)
    #expect(e.silences([film: [wave(10, [0...10])]], rate: 50, SilenceRule(), tracks: true).isEmpty)
    // Deux fois plus vite : les moments du montage suivent.
    var fast = e
    fast.clips[0].speed = 2
    #expect(near(fast.silences(talk, rate: 50, SilenceRule(), tracks: true), [1.65...2.35, 4.15...5]))
}

@Test func silencesListenToTheOtherTracks() {
    var e = VideoEdit(clips: [Clip(media: film, start: 0, end: 10)])
    let voice = Track(name: "Voix", source: .mic), mic = UUID()
    e.tracks = [voice]
    e.pieces = [Piece(track: voice.id, media: mic, at: 4, start: 0, end: 3)]
    let w = [film: [wave(10, [0...3])], mic: [wave(3, [0...3])]]
    #expect(near(e.silences(w, rate: 50, SilenceRule(), tracks: true), [3.15...3.85, 7.15...10]))
    #expect(near(e.silences(w, rate: 50, SilenceRule(), tracks: false), [3.15...10]))
    // Une image fixe sans son reste.
    e.clips.append(Clip(media: other, start: 0, end: 4))
    #expect(near(e.silences(w, rate: 50, SilenceRule(), tracks: true), [3.15...3.85, 7.15...9.85]))
}

@Test func cuttingSilencesKeepsEverythingInStep() {
    var e = VideoEdit(clips: [Clip(media: film, start: 0, end: 10)], notes: [note(1, 9)])
    e.clips[0].fadeIn = 1; e.clips[0].fadeOut = 1
    let voice = Track(name: "Voix", source: .mic)
    e.tracks = [voice]
    e.pieces = [Piece(track: voice.id, media: other, at: 1, start: 0, end: 8)]
    var start = Marker(track: UUID(), media: film, time: 4.5, name: "Début"), end = Marker(track: start.track, media: film, time: 7.5, name: "Fin")
    start.id = UUID(); end.id = UUID()
    e.markers = [start, end]
    var still = e
    let done = e.cut([4...5, 7...8], tracks: true)
    #expect(done && e.filmLength == 8 && e.clips.map(\.start) == [0, 5, 8] && e.clips.map(\.end) == [4, 7, 10])
    #expect(e.clips.map(\.fadeIn) == [1, nil, nil] && e.clips.map(\.fadeOut) == [nil, nil, 1] && Set(e.clips.map(\.id)).count == 3)
    // La voix perd les mêmes moments, et reste en face des mêmes images.
    #expect(e.pieces.map(\.at) == [1, 4, 6] && e.pieces.map(\.start) == [0, 4, 7] && e.pieces.map(\.end) == [3, 6, 8])
    #expect(e.spans(e.notes[0]) == [1...7])
    // Les repères posés dans un silence rejoignent la parole.
    let at = e.markers.flatMap(e.moments)
    #expect(at.count == 2 && abs(at[0] - 4) < 0.02 && abs(at[1] - 6) < 0.02, "\(at)")
    let apart = still.cut([4...5, 7...8], tracks: false)
    #expect(apart && still.pieces.count == 1 && still.pieces[0].at == 1)
    let nothing = still.cut([], tracks: true), all = still.cut([0...8], tracks: true)
    #expect(!nothing && !all && still.filmLength == 8)
}

@Test func theMusicFollowsTheSpeech() {
    let d = Ducking([2...4, 4.5...6, 9...10])
    #expect(d.speech == [2...6, 9...10]) // entre deux phrases, elle ne remonte pas
    #expect(d.level(at: 1) == 1 && d.level(at: 3) == 0.25 && d.level(at: 4.2) == 0.25 && Ducking([2...4], low: 0.5).level(at: 3) == 0.5 && d.level(at: 8) == 1)
    #expect(d.level(at: 1.85) < 1 && d.level(at: 1.85) > 0.25 && d.level(at: 6.3) < 1)
    #expect(Ducking([]).level(at: 3) == 1 && Ducking([]).points(1, 2) == [1, 2])
    var e = VideoEdit(clips: [Clip(media: film, start: 0, end: 10)])
    var music = Track(name: "Musique", source: .system)
    let song = UUID()
    e.tracks = [music]; e.pieces = [Piece(track: music.id, media: song, at: 0, start: 0, end: 10)]
    let w = [film: [wave(10, [1...3])], song: [wave(10, [0...10])]]
    #expect(e.silences(w, rate: 50, SilenceRule(), tracks: true).isEmpty)
    music.ducks = true; e.tracks = [music]
    #expect(near(e.speech(w, rate: 50), [1...3]))
    #expect(near(e.silences(w, rate: 50, SilenceRule(), tracks: true), [0...0.85, 3.15...10]))
    // Les silences partent : la musique n'est pas coupée au milieu, et finit avec la vidéo.
    let done = e.cut([0...1, 4...6], tracks: true)
    #expect(done && e.filmLength == 7 && e.length == 7 && e.pieces.count == 1 && e.pieces[0].start == 0 && e.pieces[0].end == 7)
}

@Test func silencesCanBeSpedUp() {
    var e = VideoEdit(clips: [Clip(media: film, start: 0, end: 10)])
    let voice = Track(name: "Voix", source: .mic), over = Track(name: "Vidéo 2", source: .image)
    e.tracks = [voice, over]
    e.pieces = [Piece(track: voice.id, media: other, at: 0, start: 0, end: 10), Piece(track: over.id, media: other, at: 0, start: 0, end: 10)]
    let m = Marker(track: UUID(), media: film, time: 6)
    e.markers = [m]
    let done = e.cut([4...8], tracks: true, hurry: 4)
    #expect(done && e.filmLength == 7 && e.clips.map(\.speed) == [1, 4, 1] && e.clips.map(\.volume) == [1, 0, 1] && e.clips.map(\.length) == [4, 1, 2])
    #expect(e.pieces(on: voice.id).map(\.at) == [0, 5] && e.pieces(on: voice.id).map(\.start) == [0, 8])
    #expect(e.pieces(on: over.id).map(\.at) == [0, 4, 5] && e.pieces(on: over.id).map(\.speed) == [1, 4, 1])
    #expect(e.moments(e.markers[0]) == [4.5]) // le repère reste sur son image
}
