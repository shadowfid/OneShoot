import Foundation
import Testing
@testable import OneShootCore

@Test func phrasesTranslateWithTheirValues() {
    let p: Phrase = "\(3) images sur \(8) n’ont pas pu être écrites. Les autres sont prêtes."
    #expect(p.text(.fr) == "3 images sur 8 n’ont pas pu être écrites. Les autres sont prêtes.")
    #expect(p.text(.en) == "3 images of 8 could not be written. The others are ready.")
    // Une valeur qui ressemble à une place n'est pas remplacée à son tour.
    let odd: Phrase = "« \("{2}") » n’a pas pu être ajouté. \("raison")"
    #expect(odd.text(.en) == "“{2}” could not be added. raison")
}
@Test func theFirstLanguageFollowsTheMac() {
    #expect(Language.initial(saved: nil, mac: ["fr-CI"], known: false) == .fr)
    #expect(Language.initial(saved: nil, mac: ["de-DE", "fr-FR"], known: false) == .en)
    #expect(Language.initial(saved: nil, mac: ["en-US"], known: true) == .fr) // déjà installée : rien ne change
    #expect(Language.initial(saved: "en", mac: ["fr-FR"], known: true) == .en)
}
/// Chaque texte de l'app a sa traduction, avec les mêmes valeurs, et rien ne traîne dans la table.
@Test func everyTextIsTranslated() throws {
    let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
    var used = Set<String>()
    for f in try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)) {
        guard let u = f as? URL, u.pathExtension == "swift", u.lastPathComponent != "English.swift" else { continue }
        let s = Array(try String(contentsOf: u, encoding: .utf8))
        for i in s.indices.dropLast(4) where s[i] == "t" && s[i + 1] == "r" && s[i + 2] == "(" && s[i + 3] == "\"" && (i == 0 || !s[i - 1].isLetter) { used.insert(key(s, i + 4)) }
    }
    let places = { (t: String) in Set(t.matches(of: #/\{\d+\}/#).map { String($0.output) }) }
    let missing = used.filter { English.words[$0] == nil }, wrong = English.words.filter { places($0.key) != places($0.value) }.map(\.key), unused = English.words.keys.filter { !used.contains($0) }
    #expect(used.count > 900 && missing.isEmpty && wrong.isEmpty && unused.isEmpty)
}
/// La phrase telle que `Phrase` la garde : chaque valeur devient {1}, {2}…
private func key(_ s: [Character], _ from: Int) -> String {
    var i = from, n = 0, out = ""
    while s[i] != "\"" {
        guard s[i] == "\\" else { out.append(s[i]); i += 1; continue }
        if s[i + 1] == "(" { n += 1; out += "{\(n)}"; i = after(s, i + 2) } else { out.append(s[i + 1] == "n" ? "\n" : s[i + 1]); i += 2 }
    }
    return out
}
/// Passe une valeur, avec ses parenthèses et ses textes.
private func after(_ s: [Character], _ from: Int) -> Int {
    var i = from, depth = 1
    while depth > 0 {
        if s[i] == "\"" {
            i += 1
            while s[i] != "\"" { if s[i] == "\\" { i = s[i + 1] == "(" ? after(s, i + 2) : i + 2 } else { i += 1 } }
        } else if s[i] == "(" { depth += 1 } else if s[i] == ")" { depth -= 1 }
        i += 1
    }
    return i
}
