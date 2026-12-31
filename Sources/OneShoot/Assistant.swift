import AppKit
import OneShootCore

/// Ce qu'un outil a reçu de l'assistant. Rien n'y est sûr : tout est vérifié à la lecture.
struct Asked {
    struct Refusal: Error { let why: String }
    let d: [String: Any]
    func string(_ k: String) -> String? { (d[k] as? String).map { String($0.prefix(4000)) } }
    func number(_ k: String) -> Double? { (d[k] as? NSNumber).map(\.doubleValue).flatMap { $0.isFinite ? $0 : nil } }
    func flag(_ k: String) -> Bool? { d[k] as? Bool }
    func need(_ k: String) throws -> String {
        guard let s = string(k)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { throw Refusal(why: "Missing or empty '\(k)'") }
        return s
    }
    func list(_ k: String, most: Int = 100) throws -> [Asked] {
        guard let l = d[k] as? [[String: Any]], !l.isEmpty, l.count <= most else { throw Refusal(why: "'\(k)' needs 1 to \(most) items") }
        return l.map(Asked.init)
    }
    func one<T: RawRepresentable>(_ k: String, _ t: T.Type) throws -> T where T.RawValue == String {
        guard let v = T(rawValue: try need(k)) else { throw Refusal(why: "Unknown value for '\(k)'") }
        return v
    }
}

/// Le serveur MCP de l'app : éteint tant qu'on ne l'allume pas, et joignable seulement depuis ce Mac.
@MainActor
final class Assistant: ObservableObject {
    enum Target { case choose, screen, window(String) }
    /// Une demande qui attend l'accord de la personne.
    struct Question { let title: String, text: String, yes: String, removes: Bool }
    struct Entry: Identifiable { let id = UUID(), date = Date(); let who: String, what: String, done: Bool }

    nonisolated static let key = "serveurMCP", captureKey = "mcpAccordCapture", trashKey = "mcpAlerteCorbeille"
    /// Prise locale ; déplacée dans les essais.
    nonisolated static var address: String {
        ProcessInfo.processInfo.environment["ONESHOOT_MCP"] ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("OneShoot/mcp.sock").path
    }

    private unowned let model: AppModel
    private let defaults: UserDefaults
    private var link: LocalLink.Listener?
    @Published private(set) var on: Bool
    /// Demander avant chaque capture : non, sauf si on le choisit.
    @Published var asksCapture: Bool { didSet { defaults.set(asksCapture, forKey: Self.captureKey) } }
    /// Alerte avant la corbeille : oui, sauf si on l'éteint.
    @Published var warnsTrash: Bool { didSet { defaults.set(warnsTrash, forKey: Self.trashKey) } }
    /// Ce qui a été demandé depuis l'ouverture de l'app.
    @Published private(set) var log: [Entry] = []
    /// Remplacés dans les essais, ou fournis par l'app.
    var ask: (Question) async -> Bool = Assistant.alert
    var shoot: (Target, @escaping (String) async -> Bool) async throws -> UUID? = { _, _ in nil }
    var show: () -> Void = {}
    var folder: (FileManager.SearchPathDirectory) -> URL = { FileManager.default.urls(for: $0, in: .userDomainMask)[0].appendingPathComponent("OneShoot", isDirectory: true) }
    private var asking = false

    init(model: AppModel, defaults: UserDefaults) { self.model = model; self.defaults = defaults; on = defaults.bool(forKey: Self.key)
        asksCapture = defaults.bool(forKey: Self.captureKey); warnsTrash = defaults.object(forKey: Self.trashKey) as? Bool ?? true
    }

    /// À appeler une fois l'app ouverte.
    func start(at path: String = Assistant.address) {
        guard on, link == nil else { return }
        try? FileManager.default.createDirectory(at: URL(fileURLWithPath: path).deletingLastPathComponent(), withIntermediateDirectories: true)
        link = LocalLink.Listener(path: path) { [weak self] d in
            guard let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let name = o["name"] as? String else { return MCPReply.refusal("Invalid request").data }
            return await self?.run(name, o["arguments"] as? [String: Any] ?? [:], from: MCP.tidy(o["client"] as? String)).data ?? MCPReply.refusal("OneShoot is closing").data
        }
        if link == nil { set(false); model.error = tr("Le serveur MCP n’a pas pu démarrer.") }
    }
    func stop() { link?.stop(); link = nil }
    func set(_ v: Bool) {
        on = v; defaults.set(v, forKey: Self.key)
        if v { start() } else { stop() }
    }

    // MARK: Accord

    /// Demande à l'écran. Sans réponse en 50 secondes, c'est non : un accord donné trop tard ne servirait plus à personne.
    static func alert(_ q: Question) async -> Bool { answer(to: box(q), within: 50) }
    static func box(_ q: Question) -> NSAlert {
        let a = NSAlert()
        a.messageText = q.title; a.informativeText = q.text
        a.alertStyle = q.removes ? .critical : .informational
        let no = a.addButton(withTitle: tr("Refuser")), yes = a.addButton(withTitle: q.yes)
        // Aucun bouton ne répond à Entrée : la fenêtre peut surgir pendant qu'on écrit ailleurs.
        no.keyEquivalent = "\u{1b}"; yes.keyEquivalent = ""
        yes.hasDestructiveAction = q.removes
        return a
    }
    static func answer(to a: NSAlert, within wait: TimeInterval) -> Bool {
        let before = NSWorkspace.shared.frontmostApplication
        NSApp.activate(ignoringOtherApps: true)
        let late = Timer(timeInterval: wait, repeats: false) { _ in MainActor.assumeIsolated { NSApp.abortModal() } }
        RunLoop.main.add(late, forMode: .modalPanel)
        defer { late.invalidate(); a.window.orderOut(nil); if let before, before.processIdentifier != getpid() { before.activate() } }
        return a.runModal() == .alertSecondButtonReturn
    }
    private func allowed(_ q: Question) async throws -> Bool {
        guard !asking else { throw Asked.Refusal(why: "Another request is already waiting for the user's answer") }
        asking = true
        defer { asking = false }
        return await ask(q)
    }

    // MARK: Outils

    func run(_ name: String, _ arguments: [String: Any], from who: String) async -> MCPReply {
        guard on else { return .refusal("The MCP server is off in OneShoot") }
        let r: MCPReply
        do { r = try await answer(name, Asked(d: arguments), who) } catch let e as Asked.Refusal { r = .refusal(e.why) } catch { r = .refusal(error.localizedDescription) }
        log = Array(([Entry(who: who, what: AssistantTools.label(name), done: !r.failed)] + log).prefix(30))
        return r
    }

    private static let day: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.timeZone = .current; return f }()
    private func json(_ o: Any) -> [String: Any] {
        ["type": "text", "text": (try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"]
    }
    private func round(_ v: Double) -> NSDecimalNumber { NSDecimalNumber(string: String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), v)) }
    private func capture(_ a: Asked, _ k: String = "id") throws -> CaptureRecord {
        guard let id = UUID(uuidString: try a.need(k)), let r = model.captures.first(where: { $0.id == id }) else { throw Asked.Refusal(why: "No capture with this id") }
        return r
    }
    private func video(_ a: Asked) throws -> VideoRecord {
        guard let id = UUID(uuidString: try a.need("id")), let r = model.videos.records.first(where: { $0.id == id }) else { throw Asked.Refusal(why: "No video with this id") }
        return r
    }
    private func sum(_ r: CaptureRecord) -> [String: Any] {
        var o: [String: Any] = ["id": r.id.uuidString, "title": r.title, "date": Self.day.string(from: r.createdAt), "width": r.pixelWidth, "height": r.pixelHeight, "favorite": r.isFavorite]
        o["folder"] = r.project; o["note"] = r.note
        return o
    }
    private func sum(_ r: VideoRecord) -> [String: Any] {
        ["id": r.id.uuidString, "title": r.title, "date": Self.day.string(from: r.createdAt), "width": r.width, "height": r.height, "seconds": round(r.edit.length)]
    }
    private func limit(_ a: Asked) -> Int { max(1, min(100, Int(max(1, min(100, a.number("limit") ?? 20))))) }

    /// Une image assez légère pour toutes les apps : au-delà d'environ un mégaoctet, certaines la refusent.
    static func light(_ i: CGImage) -> Data? {
        var k = min(1, 1568 / CGFloat(max(i.width, i.height)))
        while k > 0.05 {
            let w = max(1, Int(CGFloat(i.width) * k)), h = max(1, Int(CGFloat(i.height) * k))
            guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            ctx.setFillColor(.white); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.interpolationQuality = .high; ctx.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let small = ctx.makeImage(), let d = NSBitmapImageRep(cgImage: small).representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else { return nil }
            if d.count < 650_000 { return d }
            k *= 0.8
        }
        return nil
    }
    /// Un nom de fichier libre dans ce dossier : rien n'est jamais remplacé.
    private func free(_ dir: FileManager.SearchPathDirectory, _ title: String, _ ext: String) throws -> URL {
        let d = folder(dir)
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        var name = title.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.newlines).union(.controlCharacters)).joined(separator: "-").trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        name = name.isEmpty ? "OneShoot" : String(name.prefix(80))
        return (1...).lazy.map { d.appendingPathComponent($0 == 1 ? "\(name).\(ext)" : "\(name) \($0).\(ext)") }.first { !FileManager.default.fileExists(atPath: $0.path) }!
    }
    private func idle() throws {
        if model.videos.importing || model.videos.recording { throw Asked.Refusal(why: "OneShoot is busy with a video; try again in a moment") }
    }
    private func slide(_ a: Asked) throws -> (slide: Slide, seconds: Double) {
        var s = model.videos.dressed(Slide(try a.one("layout", Slide.Layout.self), title: try a.need("title"), text: a.string("text") ?? ""))
        if a.string("tint") != nil { s.tint = try a.one("tint", Backdrop.Tint.self) }
        return (s, max(1, min(60, a.number("seconds") ?? Slide.usual)))
    }

    private func answer(_ name: String, _ a: Asked, _ who: String) async throws -> MCPReply {
        let videos = model.videos
        switch name {
        case "list_captures":
            var all = model.captures.sorted { $0.createdAt > $1.createdAt }
            if let f = a.string("folder"), !f.isEmpty { all = all.filter { $0.project?.compare(f, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame } }
            if a.flag("favorites") == true { all = all.filter(\.isFavorite) }
            if let q = a.string("query"), !q.isEmpty { all = all.filter { model.finds($0, q) } }
            return MCPReply(content: [json(["found": all.count, "captures": all.prefix(limit(a)).map(sum), "folders": model.folders] as [String: Any])])
        case "get_capture":
            let r = try capture(a)
            guard let i = model.picture(r.id) else { throw Asked.Refusal(why: "This image cannot be read") }
            var o = sum(r), out: [[String: Any]] = []
            // Lu sur l'image finale : ce qui est caché n'y est pas.
            if a.flag("text") != false { o["text"] = await Task.detached { (try? Reading.read(i, scale: r.scale))?.text ?? "" }.value }
            out.append(json(o))
            if a.flag("image") != false {
                guard let d = Self.light(i) else { throw Asked.Refusal(why: "This image cannot be read") }
                out.append(MCPReply.image(d, type: "image/jpeg"))
            }
            return MCPReply(content: out)
        case "list_videos":
            var all = videos.records.sorted { $0.createdAt > $1.createdAt }
            if let q = a.string("query"), !q.isEmpty { all = all.filter { $0.title.localizedStandardContains(q) } }
            return MCPReply(content: [json(["found": all.count, "videos": all.prefix(limit(a)).map(sum)] as [String: Any])])
        case "get_video":
            let r = try video(a), e = r.edit
            var o = sum(r)
            o["clips"] = e.clips.indices.map { i -> [String: Any] in
                var c: [String: Any] = ["start": round(e.offset(i)), "end": round(e.offset(i) + e.clips[i].length)]
                if let s = r.media(e.clips[i].media)?.slide { c["slide"] = ["layout": s.layout.rawValue, "title": s.title, "text": s.text] }
                if e.clips[i].speed != 1 { c["speed"] = e.clips[i].speed }
                if e.blend(i) > 0 { c["transition"] = e.clips[i].transition.rawValue }
                return c
            }
            o["labels"] = e.spots().map { s -> [String: Any] in ["name": s.marker.label, "start": round(s.at), "end": round(s.to), "track": e.markerTracks.first { $0.id == s.marker.track }?.name ?? ""] }
            o["tracks"] = e.tracks.map { ["name": $0.name, "kind": $0.isVideo ? "video" : "sound", "on": $0.on] as [String: Any] }
            if !e.srt.isEmpty { o["captions_srt"] = e.srt }
            var out = [json(o)]
            if let t = a.number("at") {
                guard t >= 0, t < max(e.length, 0.01) else { throw Asked.Refusal(why: "'at' must be between 0 and \(round(e.length))") }
                let i = try await VideoBuilder.generator(VideoBuilder.build(r, videos.store, longest: 1568), largest: 1568).image(at: .init(seconds: t, preferredTimescale: 600)).image
                if let d = Self.light(i) { out.append(MCPReply.image(d, type: "image/jpeg")) }
            }
            return MCPReply(content: out)
        case "take_capture":
            let target: Target
            switch try a.need("target") {
            case "choose": target = .choose
            case "screen": target = .screen
            case "window": target = .window(try a.need("app"))
            default: throw Asked.Refusal(why: "Unknown value for 'target'")
            }
            var refused = false
            let id = try await shoot(target) { [self] what in
                guard asksCapture else { return true }
                let yes = (try? await allowed(Question(title: tr("\(who) demande une capture d’écran"), text: what + "\n\n" + tr("L’image ira dans votre bibliothèque, et l’assistant pourra la regarder."), yes: tr("Autoriser la capture"), removes: false))) ?? false
                refused = !yes
                return yes
            }
            if refused { throw Asked.Refusal(why: "The user refused, or did not answer") }
            guard let id else { throw Asked.Refusal(why: "The capture was cancelled") }
            if let t = a.string("title") { model.rename(id, to: t) }
            guard let r = model.captures.first(where: { $0.id == id }) else { throw Asked.Refusal(why: "The capture was not kept") }
            return MCPReply(content: [json(sum(r))])
        case "annotate_capture":
            let r = try capture(a), sheet = r.state.outer(r.size)
            var made: [Annotation] = [], number = r.state.annotations.filter { $0.kind == .number }.count
            for i in try a.list("items", most: 50) {
                let shape = try i.need("shape")
                guard AssistantTools.shapes.contains(shape), let tool = VideoTool(rawValue: shape) else { throw Asked.Refusal(why: "Unknown shape '\(shape)'") }
                func spot(_ x: String, _ y: String) throws -> CGPoint {
                    guard let u = i.number(x), let v = i.number(y), (0...1).contains(u), (0...1).contains(v) else { throw Asked.Refusal(why: "'\(shape)' needs \(x) and \(y) between 0 and 1") }
                    return CGPoint(x: sheet.minX + u * sheet.width, y: sheet.minY + v * sheet.height)
                }
                let p = try spot("x", "y"), alone = tool == .text || tool == .number, q = alone ? p : try spot("x2", "y2")
                var look = tool.sample
                if let c = i.string("color") {
                    guard let k = AssistantTools.colors.firstIndex(of: c) else { throw Asked.Refusal(why: "Unknown color '\(c)'") }
                    look.color = [RGBA.red, .orange, .yellow, .green, .blue, .black, .white][k]
                }
                if tool == .number { number += 1 }
                // La pointe d'une bulle est l'endroit d'où on la tire.
                guard var n = tool == .callout ? tool.made(look, from: q, to: p, number: number, in: r.size) : tool.made(look, from: p, to: q, number: number, in: r.size) else { throw Asked.Refusal(why: "'\(shape)' is too small") }
                if tool == .text || tool == .callout { n.text = String(try i.need("text").prefix(400)) } else if tool == .number, let t = i.string("text"), !t.isEmpty { n.text = String(t.prefix(3)) }
                made.append(n)
            }
            model.draw(made, on: r.id)
            guard let i = model.picture(r.id), let d = Self.light(i) else { return .text("Done") }
            return MCPReply(content: [["type": "text", "text": "Added \(made.count) item(s)"], MCPReply.image(d, type: "image/jpeg")])
        case "update_capture":
            let r = try capture(a)
            if let t = a.string("title") { model.rename(r.id, to: String(t.prefix(200))) }
            if let f = a.string("folder") { model.file([r.id], in: f.trimmingCharacters(in: .whitespaces).isEmpty ? nil : f) }
            if let f = a.flag("favorite"), f != r.isFavorite { model.toggleFavorite(r.id) }
            if let n = a.string("note") { model.setNote(r.id, n) }
            return MCPReply(content: [json(sum(try capture(a)))])
        case "make_guide":
            let title = try a.need("title")
            var steps: [Guide.Step] = []
            for s in try a.list("steps", most: 60) {
                let r = try capture(s)
                guard let i = model.picture(r.id), let one = Guide.Step(image: i, scale: r.scale, text: s.string("text") ?? r.note ?? "") else { throw Asked.Refusal(why: "A capture cannot be read") }
                steps.append(one)
            }
            guard let d = Guide.pdf(title: title, steps: steps, logo: Theme.logo?.cgImage(forProposedRect: nil, context: nil, hints: nil)) else { throw Asked.Refusal(why: "The guide could not be written") }
            let u = try free(.picturesDirectory, title, "pdf")
            try d.write(to: u, options: .withoutOverwriting)
            return MCPReply(content: [json(["path": u.path, "steps": steps.count])])
        case "create_video":
            try idle()
            let title = String(try a.need("title").prefix(200)), plan: [VideoModel.Page]
            if a.string("template") != nil { plan = videos.pages(try a.one("template", Starter.self)) } else {
                plan = try a.list("slides", most: 60).map { let s = try slide($0); return (s.slide, s.seconds, $0.string("film").flatMap { $0.isEmpty ? nil : String($0.prefix(200)) }) }
            }
            let id = try await videos.make(title, plan)
            return MCPReply(content: [json(sum(videos.records.first { $0.id == id }!))])
        case "add_slides":
            try idle()
            let r = try video(a), at = a.number("at") ?? r.edit.filmLength
            guard at >= 0 else { throw Asked.Refusal(why: "'at' cannot be negative") }
            let new = try a.list("slides", most: 60).map(slide)
            try await videos.insert(new.map { ($0.slide, $0.seconds, nil) }, in: r.id, at: at)
            return MCPReply(content: [json(sum(try video(a)))])
        case "add_labels":
            let r = try video(a), lines = try a.list("labels", most: 500).map { l -> LabelFile.Line in
                guard let s = l.number("start"), s >= 0 else { throw Asked.Refusal(why: "A label needs a 'start' of 0 or more") }
                return (s, max(s, l.number("end") ?? s), String(try l.need("name").prefix(200)))
            }
            var count = 0
            videos.revise(r.id, tr("Poser des étiquettes")) { count = $0.addLabels(lines, named: String((a.string("track") ?? "").prefix(60)))?.count ?? 0 }
            guard count > 0 else { throw Asked.Refusal(why: "All labels are after the end of the video") }
            return .text("Added \(count) of \(lines.count) label(s)")
        case "add_captions":
            let r = try video(a), all = try a.list("captions", most: 500).map { c -> (Double, Double, String) in
                guard let s = c.number("start"), let e = c.number("end"), s >= 0, e > s else { throw Asked.Refusal(why: "A caption needs 'start' and a later 'end'") }
                return (s, e, try c.need("text"))
            }
            var count = 0
            videos.revise(r.id, tr("Ajouter des sous-titres")) { e in for c in all where e.addCaption(from: c.0, to: c.1, c.2) { count += 1 } }
            return count > 0 ? .text("Added \(count) of \(all.count) caption(s)") : .refusal("No caption fits: they overlap others or are after the end")
        case "apply_effects":
            let r = try video(a), l = try a.one("look", Look.self)
            videos.revise(r.id, tr("Modèle d’effets")) { $0.apply(l) }
            return .text("Done")
        case "rename_video":
            let r = try video(a)
            videos.rename(r.id, to: String(try a.need("title").prefix(200)))
            return .text("Done")
        case "export_video":
            let r = try video(a), f = a.string("format") == nil ? .full : try a.one("format", VideoFormat.self)
            guard videos.progress == nil else { throw Asked.Refusal(why: "Another export is running") }
            guard f.fits(r.edit.length) else { throw Asked.Refusal(why: "A GIF can last one minute at most") }
            let u = try free(.moviesDirectory, r.title, f == .gif ? "gif" : "mp4")
            if videos.current == r.id { videos.commit(tr("Modifier")) }
            videos.export(r.id, f, to: u)
            for _ in 0..<450 where videos.progress != nil { try await Task.sleep(for: .milliseconds(100)) }
            if videos.progress != nil { return MCPReply(content: [json(["path": u.path, "status": "still writing; the file appears when it is finished"])]) }
            guard FileManager.default.fileExists(atPath: u.path) else { throw Asked.Refusal(why: "The export failed or was stopped") }
            return MCPReply(content: [json(["path": u.path, "status": "done"])])
        case "open_item":
            guard let id = UUID(uuidString: try a.need("id")) else { throw Asked.Refusal(why: "Not an id") }
            if model.captures.contains(where: { $0.id == id }) { model.open(id) } else if videos.records.contains(where: { $0.id == id }) { model.tab = .videos; videos.open(id) } else { throw Asked.Refusal(why: "Nothing with this id") }
            show()
            return .text("Done")
        case "delete_items":
            guard let raw = a.d["ids"] as? [String], !raw.isEmpty, raw.count <= 50 else { throw Asked.Refusal(why: "'ids' needs 1 to 50 ids") }
            let ids = Set(raw.compactMap(UUID.init)), shots = model.captures.filter { ids.contains($0.id) }, films = videos.records.filter { ids.contains($0.id) }
            // Tout ou rien : l'alerte montre exactement ce qui partira.
            guard ids.count == Set(raw).count, shots.count + films.count == ids.count else { throw Asked.Refusal(why: "Some ids are unknown; nothing was removed") }
            if !films.isEmpty { try idle(); guard videos.progress == nil else { throw Asked.Refusal(why: "An export is running; nothing was removed") } }
            let names = shots.map { tr("Capture : \(Self.brief($0.title))") } + films.map { tr("Vidéo : \(Self.brief($0.title))") }, shown = names.prefix(12).map { "• " + $0 }.joined(separator: "\n")
            let more = names.count > 12 ? "\n" + tr("et \(names.count - 12) de plus") : ""
            let title = names.count == 1 ? tr("\(who) veut mettre 1 élément à la corbeille") : tr("\(who) veut mettre \(names.count) éléments à la corbeille")
            if warnsTrash { guard try await allowed(Question(title: title, text: shown + more + "\n\n" + tr("Vous pourrez les reprendre dans la corbeille du Mac tant qu’elle n’est pas vidée."), yes: tr("Mettre à la corbeille"), removes: true)) else { throw Asked.Refusal(why: "The user refused, or did not answer. Nothing was removed") } }
            model.delete(Set(shots.map(\.id)))
            films.forEach { videos.delete($0.id) }
            let left = model.captures.filter { ids.contains($0.id) }.count + videos.records.filter { ids.contains($0.id) }.count
            if left > 0 { throw Asked.Refusal(why: "\(left) item(s) could not be moved to the Trash") }
            return .text("Moved \(names.count) item(s) to the Trash")
        default: throw Asked.Refusal(why: "Unknown tool")
        }
    }
    /// Un titre sur une ligne : il ne peut pas se faire passer pour le texte de l'alerte.
    private static func brief(_ t: String) -> String { let s = t.split(whereSeparator: \.isWhitespace).joined(separator: " "); return s.count > 60 ? s.prefix(60) + "…" : s }
}

/// Le petit programme que l'assistant lance : « OneShoot --mcp ». Il parle le protocole et transmet chaque outil à l'app ouverte.
enum AssistantHelper {
    static func run() -> Never {
        let d = UserDefaults.standard, version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        Language.current = d.string(forKey: "langue").flatMap(Language.init) ?? .current
        signal(SIGPIPE, SIG_IGN)
        let out = NSLock(), work = DispatchGroup()
        var who: String?
        func say(_ r: Data?) { guard var r else { return }; r.append(0x0A); out.lock(); try? FileHandle.standardOutput.write(contentsOf: r); out.unlock() }
        func take(_ line: Data) {
            guard !line.allSatisfy({ $0 == 0x20 || $0 == 0x0D || $0 == 0x09 }) else { return }
            if let c = MCP.client(in: line) { who = c }
            let me = who
            work.enter()
            Task.detached {
                say(await MCP.answer(line, version: version, guide: AssistantTools.guide, tools: AssistantTools.all) { name, args in
                    await withCheckedContinuation { c in DispatchQueue.global(qos: .userInitiated).async { c.resume(returning: pass(name, args, me)) } }
                })
                work.leave()
            }
        }
        var rest = Data()
        while let d = try? FileHandle.standardInput.read(upToCount: 1), !d.isEmpty {
            if d[d.startIndex] != 0x0A { rest.append(d); continue }
            take(rest); rest = Data()
        }
        if !rest.isEmpty { take(rest) }
        _ = work.wait(timeout: .now() + 60)
        exit(0)
    }
    private static func pass(_ name: String, _ arguments: [String: Any], _ who: String?) -> MCPReply {
        let path = Assistant.address, asked = MCP.line(["name": name, "arguments": arguments, "client": who ?? ""]), moved = ProcessInfo.processInfo.environment["ONESHOOT_MCP"] != nil
        if !moved {
            UserDefaults.standard.synchronize()
            guard UserDefaults.standard.bool(forKey: Assistant.key) else { return .refusal("The MCP server is off. The user can turn it on in OneShoot: Options > MCP.") }
        }
        if let r = LocalLink.ask(asked, at: path).flatMap(MCPReply.init) { return r }
        // L'app est fermée : on l'ouvre sans la mettre devant, puis on attend qu'elle écoute.
        guard !moved, Bundle.main.bundleURL.pathExtension == "app" else { return .refusal("OneShoot is not answering") }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open"); p.arguments = ["-g", Bundle.main.bundlePath]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try? p.run()
        for _ in 0..<60 { usleep(250_000); if LocalLink.reachable(path) { break } }
        return LocalLink.ask(asked, at: path).flatMap(MCPReply.init) ?? .refusal("OneShoot is not answering")
    }
}
