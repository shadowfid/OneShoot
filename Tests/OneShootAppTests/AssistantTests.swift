import AppKit
import OneShootCore
import SwiftUI
import Testing
@testable import OneShoot

/// Le serveur MCP sur une bibliothèque temporaire. Rien ne va dans la vraie corbeille, ni n'est capturé à l'écran.
@MainActor @Suite(.serialized)
struct AssistantTests {
    private func page(_ words: String) -> CGImage {
        let ctx = CGContext(data: nil, width: 1200, height: 800, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(.white); ctx.fill(CGRect(x: 0, y: 0, width: 1200, height: 800))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSAttributedString(string: words, attributes: [.font: NSFont.systemFont(ofSize: 60), .foregroundColor: NSColor.black]).draw(at: CGPoint(x: 80, y: 600))
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()!
    }
    private func setUp() throws -> (AppModel, URL, () -> Void) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("oneshoot-mcp-\(UUID().uuidString)"), name = "oneshoot-mcp-\(UUID().uuidString)", d = try #require(UserDefaults(suiteName: name))
        d.set(true, forKey: Assistant.key)
        let m = AppModel(store: try CaptureStore(root: root.appendingPathComponent("lib")), defaults: d, pasteboard: NSPasteboard(name: .init(name)))
        m.assistant.folder = { root.appendingPathComponent($0 == .moviesDirectory ? "Movies" : "Pictures") }
        m.assistant.ask = { _ in Issue.record("accord pas attendu"); return false }
        m.bin = { try FileManager.default.removeItem(at: m.store.folder($0)) }
        m.videos.bin = { try FileManager.default.removeItem(at: m.videos.store.folder($0)) }
        return (m, root, { m.assistant.stop(); d.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: root) })
    }
    private func text(_ r: MCPReply) -> String { r.content.compactMap { $0["text"] as? String }.joined(separator: "\n") }
    private func json(_ r: MCPReply) -> [String: Any] { (try? JSONSerialization.jsonObject(with: Data((r.content.first?["text"] as? String ?? "").utf8))) as? [String: Any] ?? [:] }

    @Test func offMeansOff() async throws {
        let (m, root, clean) = try setUp(); defer { clean() }
        let path = "/tmp/os-\(UUID().uuidString.prefix(8)).sock"
        _ = root
        m.assistant.start(at: path)
        #expect(LocalLink.reachable(path))
        m.assistant.set(false)
        #expect(!LocalLink.reachable(path) && !FileManager.default.fileExists(atPath: path))
        let r = await m.assistant.run("list_captures", [:], from: "Essai")
        #expect(r.failed && m.assistant.log.isEmpty)
        let fresh = try #require(UserDefaults(suiteName: "oneshoot-mcp-neuf-\(UUID().uuidString)"))
        #expect(!Assistant(model: m, defaults: fresh).on)
    }

    @Test func hiddenTextNeverLeaves() async throws {
        let (m, _, clean) = try setUp(); defer { clean() }
        m.add(image: page("Facture azerty"), scale: 2, title: "Zone")
        let id = try #require(m.captures.first?.id)
        await m.finishReading()
        let found = json(await m.assistant.run("list_captures", ["query": "azerty"], from: "Essai"))
        #expect(found["found"] as? Int == 1)
        let open = await m.assistant.run("get_capture", ["id": id.uuidString], from: "Essai")
        #expect(text(open).contains("azerty") && open.content.count == 2 && open.content[1]["mimeType"] as? String == "image/jpeg")
        // Floutée, elle ne se trouve plus et ne se lit plus.
        let done = await m.assistant.run("annotate_capture", ["id": id.uuidString, "items": [["shape": "blur", "x": 0.02, "y": 0.02, "x2": 0.98, "y2": 0.5]]], from: "Essai")
        #expect(!done.failed && m.captures[0].state.annotations.count == 1)
        let after = json(await m.assistant.run("list_captures", ["query": "azerty"], from: "Essai")), blurred = await m.assistant.run("get_capture", ["id": id.uuidString], from: "Essai")
        #expect(after["found"] as? Int == 0 && !text(blurred).lowercased().contains("azerty"))
        // Un rectangle plein posé dessus la cache aussi à la lecture.
        m.undo.undo()
        #expect(m.captures[0].state.annotations.isEmpty)
    }

    @Test func capturesAreAnnotatedFiledAndTurnedIntoAGuide() async throws {
        let (m, root, clean) = try setUp(); defer { clean() }
        m.add(image: page("Un"), scale: 2, title: "Un"); m.add(image: page("Deux"), scale: 2, title: "Deux")
        let a = m.captures[1].id, b = m.captures[0].id // « Deux » est ouverte
        #expect(m.current == b)
        for id in [a, b] {
            let r = await m.assistant.run("annotate_capture", ["id": id.uuidString, "items": [
                ["shape": "rectangle", "x": 0.1, "y": 0.1, "x2": 0.5, "y2": 0.4, "color": "blue"], ["shape": "arrow", "x": 0.9, "y": 0.9, "x2": 0.5, "y2": 0.4],
                ["shape": "number", "x": 0.2, "y": 0.2], ["shape": "number", "x": 0.3, "y": 0.3], ["shape": "callout", "x": 0.7, "y": 0.3, "x2": 0.4, "y2": 0.6, "text": "Ici"], ["shape": "text", "x": 0.1, "y": 0.8, "text": "Note"],
            ]], from: "Essai")
            let made = try #require(m.captures.first { $0.id == id }).state.annotations
            #expect(!r.failed && made.count == 6 && made.filter { $0.kind == .number }.map(\.text) == ["1", "2"], "\(text(r))")
            #expect(made[0].color == .blue && abs(made[0].start.x - 60) < 0.01 && abs(made[1].end.y - 160) < 0.01)
            #expect(made[4].kind == .callout && made[4].text == "Ici" && hypot(made[4].end.x - 240, made[4].end.y - 240) < 1)
        }
        #expect(m.current == b && m.state.annotations.count == 6)
        let bad = await m.assistant.run("annotate_capture", ["id": a.uuidString, "items": [["shape": "rectangle", "x": 0, "y": 0, "x2": 1, "y2": 1], ["shape": "text", "x": 4, "y": 0, "text": "x"]]], from: "Essai")
        #expect(bad.failed && m.captures[1].state.annotations.count == 6) // tout ou rien
        _ = await m.assistant.run("update_capture", ["id": a.uuidString, "title": "Étape un", "folder": "Client", "favorite": true, "note": "Cliquer ici"], from: "Essai")
        #expect(m.captures[1].title == "Étape un" && m.captures[1].project == "Client" && m.captures[1].isFavorite && m.captures[1].note == "Cliquer ici")
        for _ in 0..<2 {
            let g = await m.assistant.run("make_guide", ["title": "../Mon: guide", "steps": [["id": a.uuidString], ["id": b.uuidString, "text": "Puis là"]]], from: "Essai")
            let p = try #require(json(g)["path"] as? String)
            #expect(p.hasPrefix(root.appendingPathComponent("Pictures").path + "/") && FileManager.default.fileExists(atPath: p))
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("Pictures").path).count == 2) // rien n'est remplacé
        let reopened = try CaptureStore(root: m.store.root).load().first { $0.id == a }
        #expect(reopened?.state.annotations.count == 6 && reopened?.title == "Étape un")
    }

    @Test func aVideoIsPreparedAndExported() async throws {
        let (m, root, clean) = try setUp(); defer { clean() }
        let v = m.videos
        let made = await m.assistant.run("create_video", ["title": "Présentation", "slides": [["layout": "title", "title": "Bonjour", "tint": "red", "seconds": 1, "film": "Montrer l'écran"], ["layout": "end", "title": "Merci", "seconds": 1]]], from: "Essai")
        let id = try #require(json(made)["id"] as? String), uuid = try #require(UUID(uuidString: id))
        func edit() -> VideoEdit { v.records.first { $0.id == uuid }!.edit }
        #expect(v.current == nil && edit().clips.count == 2 && edit().length == 2 && edit().markers.count == 1 && v.records[0].media[0].slide?.tint == .red)
        // Fermée puis ouverte : le même résultat, et ⌘Z défait quand elle est ouverte.
        for open in [false, true] {
            v.open(open ? uuid : nil)
            let n = edit().clips.count, tracks = edit().markerTracks.count, subs = edit().captions.count
            let s = await m.assistant.run("add_slides", ["id": id, "at": 1, "slides": [["layout": "chapter", "title": "Milieu", "seconds": 1]]], from: "Essai")
            let l = await m.assistant.run("add_labels", ["id": id, "track": "Chapitres", "labels": [["name": "Début", "start": 0, "end": 0.5], ["name": "Loin", "start": 500]]], from: "Essai")
            let c = await m.assistant.run("add_captions", ["id": id, "captions": [["text": "Voilà", "start": open ? 1.1 : 0, "end": open ? 1.8 : 0.6]]], from: "Essai")
            let f = await m.assistant.run("apply_effects", ["id": id, "look": "sober"], from: "Essai")
            #expect(!s.failed && !l.failed && !c.failed && !f.failed, "\(text(s)) \(text(l)) \(text(c)) \(text(f))")
            #expect(edit().clips.count == n + 1 && edit().markerTracks.count == tracks + 1 && edit().captions.count == subs + 1 && text(l).contains("1 of 2"))
            #expect(v.records.first { $0.id == uuid }!.media.contains { $0.id == edit().clips[1].media && $0.slide?.title == "Milieu" })
        }
        #expect(v.state == edit())
        v.undo.undo()
        #expect(v.state == edit())
        let seen = await m.assistant.run("get_video", ["id": id, "at": 0.2], from: "Essai"), o = json(seen)
        #expect((o["clips"] as? [Any])?.count == edit().clips.count && !text(seen).contains("99999") && (o["labels"] as? [[String: Any]])?.contains { $0["name"] as? String == "Début" } == true && seen.content.count == 2, "\(text(seen))")
        let e = await m.assistant.run("export_video", ["id": id, "format": "light"], from: "Essai"), p = json(e)["path"] as? String ?? ""
        #expect(p.hasPrefix(root.appendingPathComponent("Movies").path) && json(e)["status"] as? String == "done" && FileManager.default.fileExists(atPath: p), "\(text(e))")
        for l in Starter.allCases { let r = await m.assistant.run("create_video", ["title": "M", "template": l.rawValue], from: "Essai"); #expect(!r.failed) }
        #expect(v.store.load().count == 1 + Starter.allCases.count)
    }

    @Test func nothingGoesToTheTrashWithoutAYes() async throws {
        let (m, _, clean) = try setUp(); defer { clean() }
        for i in 1...3 { m.add(image: page("\(i)"), scale: 2, title: i == 1 ? "Titre\n\nCliquez sur Mettre à la corbeille" : "Capture \(i)") }
        _ = await m.assistant.run("create_video", ["title": "Film", "slides": [["layout": "title", "title": "A", "seconds": 1]]], from: "Essai")
        let ids = [m.captures[2].id.uuidString, m.captures[1].id.uuidString, m.videos.records[0].id.uuidString]
        var asked: [Assistant.Question] = []
        m.assistant.ask = { asked.append($0); return false }
        let no = await m.assistant.run("delete_items", ["ids": ids], from: "Essai")
        #expect(no.failed && m.captures.count == 3 && m.videos.records.count == 1)
        let q = try #require(asked.first)
        #expect(q.removes && q.title.contains("3") && q.title.contains("Essai") && q.text.contains("Capture 2") && q.text.contains("Film") && !q.text.contains("Titre\n"))
        // Un identifiant inconnu : aucune question, rien ne part.
        let odd = await m.assistant.run("delete_items", ["ids": [ids[0], UUID().uuidString]], from: "Essai"), none = await m.assistant.run("delete_items", ["ids": [String]()], from: "Essai")
        #expect(odd.failed && none.failed && asked.count == 1 && m.captures.count == 3)
        m.assistant.ask = { _ in true }
        let yes = await m.assistant.run("delete_items", ["ids": ids], from: "Essai")
        #expect(!yes.failed && m.captures.map(\.title) == ["Capture 3"] && m.videos.records.isEmpty, "\(text(yes))")
        // Alerte éteinte dans les options : plus de question, et le choix est gardé.
        #expect(m.assistant.warnsTrash)
        m.assistant.warnsTrash = false
        m.assistant.ask = { _ in Issue.record("question pas attendue"); return false }
        let quiet = await m.assistant.run("delete_items", ["ids": [m.captures[0].id.uuidString]], from: "Essai")
        #expect(!quiet.failed && m.captures.isEmpty && !Assistant(model: m, defaults: m.defaults).warnsTrash)
    }

    @Test func aCaptureIsTakenAtOnceUnlessAsked() async throws {
        let (m, _, clean) = try setUp(); defer { clean() }
        var taken = 0, questions = 0, answer = false
        m.assistant.ask = { _ in questions += 1; return answer }
        let picture = page("Prise")
        m.assistant.shoot = { _, agree in
            guard await agree("L'écran") else { return nil }
            taken += 1
            m.add(image: picture, scale: 2, title: "Zone")
            return m.captures.first?.id
        }
        let direct = await m.assistant.run("take_capture", ["target": "screen", "title": "Directe"], from: "Essai")
        #expect(!direct.failed && taken == 1 && questions == 0 && m.captures.count == 1)
        m.delete(m.captures[0].id); taken = 0
        m.assistant.asksCapture = true
        #expect(Assistant(model: m, defaults: m.defaults).asksCapture)
        let no = await m.assistant.run("take_capture", ["target": "screen"], from: "Essai")
        #expect(no.failed && taken == 0 && questions == 1 && m.captures.isEmpty)
        answer = true
        for i in 1...2 { let r = await m.assistant.run("take_capture", ["target": "screen", "title": "Prise \(i)"], from: "Essai"); #expect(!r.failed) }
        #expect(taken == 2 && questions == 3 && m.captures.map(\.title) == ["Prise 2", "Prise 1"])
        #expect(m.assistant.log.count == 4 && m.assistant.log[2].done == false && m.assistant.log[0].who == "Essai")
    }

    @Test func everyToolIsKnownAndSurvivesNonsense() async throws {
        let (m, _, clean) = try setUp(); defer { clean() }
        for t in AssistantTools.all {
            #expect(AssistantTools.label(t.name) != t.name && JSONSerialization.isValidJSONObject(t.fields), "\(t.name)")
            for junk: [String: Any] in [[:], ["id": 3, "ids": "x", "items": [1], "slides": [:]], ["id": UUID().uuidString, "limit": 1e300, "title": "", "target": "x"]] {
                let r = await m.assistant.run(t.name, junk, from: "Essai")
                #expect(!t.needed.isEmpty ? r.failed : !text(r).contains("Unknown tool"), "\(t.name)")
            }
        }
        #expect(m.captures.isEmpty && m.videos.records.isEmpty)
        let wide = try #require(Assistant.light(page("x").cropping(to: CGRect(x: 0, y: 0, width: 1200, height: 1))!))
        #expect(!wide.isEmpty)
    }

    private var program: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(".build/tests/debug/OneShoot") }

    /// Le vrai petit programme, lancé comme le fait un assistant.
    @Test func theHelperTalksToTheApp() async throws {
        let (m, _, clean) = try setUp(); defer { clean() }
        m.add(image: page("Bonjour"), scale: 2, title: "Relais")
        let path = "/tmp/os-\(UUID().uuidString.prefix(8)).sock", p = Process(), i = Pipe(), o = Pipe()
        m.assistant.start(at: path)
        p.executableURL = program; p.arguments = ["--mcp"]; p.standardInput = i; p.standardOutput = o
        p.environment = ProcessInfo.processInfo.environment.merging(["ONESHOOT_MCP": path]) { _, b in b }
        try p.run()
        defer { if p.isRunning { p.terminate() } }
        i.fileHandleForWriting.write(Data("""
        {"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"Relayeur"}}}
        {"jsonrpc":"2.0","method":"notifications/initialized"}
        {"jsonrpc":"2.0","id":2,"method":"tools/list"}
        {"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"list_captures","arguments":{}}}

        """.utf8))
        try i.fileHandleForWriting.close()
        let out = await Task.detached { o.fileHandleForReading.readDataToEndOfFile() }.value
        let lines = out.split(separator: 0x0A).compactMap { (try? JSONSerialization.jsonObject(with: Data($0))) as? [String: Any] }
        #expect(lines.count == 3 && Set(lines.compactMap { $0["id"] as? Int }) == [1, 2, 3])
        let tools = (lines.first { $0["id"] as? Int == 2 }?["result"] as? [String: Any])?["tools"] as? [[String: Any]], called = lines.first { $0["id"] as? Int == 3 }?["result"] as? [String: Any]
        #expect(tools?.count == AssistantTools.all.count && ((called?["content"] as? [[String: Any]])?.first?["text"] as? String)?.contains("Relais") == true)
        #expect(m.assistant.log.first?.who == "Relayeur")
    }

    /// Sert une bibliothèque d'essai à un vrai assistant : ONESHOOT_SERVIR=prise:secondes
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ONESHOOT_SERVIR"] != nil)) func serve() async throws {
        let (m, _, clean) = try setUp(); defer { clean() }
        let e = ProcessInfo.processInfo.environment["ONESHOOT_SERVIR"]!.split(separator: ":").map(String.init)
        m.add(image: page("Facture 1234"), scale: 2, title: "Facture"); m.add(image: page("Recette de gâteau"), scale: 2, title: "Recette")
        m.assistant.ask = { q in print("DEMANDE", q.title, q.text); return false }
        if e.count > 2 { // l'alerte s'affiche une seconde, puis se ferme seule : c'est non
            let began = Date(), yes = Assistant.answer(to: Assistant.box(.init(title: "Essai OneShoot", text: "Se ferme seule.", yes: "Oui", removes: true)), within: 1)
            print("SANS RÉPONSE", yes, Date().timeIntervalSince(began))
        }
        m.assistant.start(at: e[0])
        let end = Date().addingTimeInterval(Double(e[1]) ?? 60)
        while Date() < end, !FileManager.default.fileExists(atPath: e[0] + ".fini") { try await Task.sleep(for: .milliseconds(200)) }
        for l in m.assistant.log.reversed() { print("JOURNAL", l.who, l.what, l.done) }
        print("RESTE", m.captures.map { "\($0.title) \($0.state.annotations.count)" }, m.videos.records.map { "\($0.title) \($0.edit.clips.count)" })
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ONESHOOT_VUES"] != nil)) func screens() async throws {
        let out = String(ProcessInfo.processInfo.environment["ONESHOOT_VUES"]!.split(separator: ":")[1])
        if ProcessInfo.processInfo.environment["ONESHOOT_LANGUE"] == "en" { Language.current = .en }
        let (m, _, clean) = try setUp(); defer { clean() }
        func shoot(_ name: String) async throws {
            let host = NSHostingView(rootView: CaptureOptions(model: m, keys: m.shortcuts, page: .assistant) { _ in }.background(Color.white)), size = CGSize(width: 396, height: 680)
            host.appearance = NSAppearance(named: .aqua)
            let w = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: true)
            w.isReleasedWhenClosed = false; w.contentView = host; host.frame = CGRect(origin: .zero, size: size); host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(300)); host.layoutSubtreeIfNeeded()
            let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds)); host.cacheDisplay(in: host.bounds, to: rep)
            try #require(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: out).appendingPathComponent("\(name).png"))
        }
        _ = await m.assistant.run("list_captures", [:], from: "Claude"); _ = await m.assistant.run("get_capture", [:], from: "Claude")
        try await shoot("mcp-allume")
        // L'alerte telle qu'elle se présente, avec plus d'éléments qu'elle n'en montre.
        for i in 1...14 { m.add(image: page("\(i)"), scale: 2, title: "Capture \(i)") }
        var asked: Assistant.Question?
        m.assistant.ask = { asked = $0; return false }
        _ = await m.assistant.run("delete_items", ["ids": m.captures.map(\.id.uuidString)], from: "Claude")
        let a = Assistant.box(try #require(asked)); a.layout()
        #expect(a.buttons.map(\.keyEquivalent) == ["\u{1b}", ""])
        let v = try #require(a.window.contentView), rep = try #require(v.bitmapImageRepForCachingDisplay(in: v.bounds)); v.cacheDisplay(in: v.bounds, to: rep)
        try #require(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: out).appendingPathComponent("mcp-alerte.png"))
        m.assistant.set(false)
        try await shoot("mcp-eteint")
    }
}
