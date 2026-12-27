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
