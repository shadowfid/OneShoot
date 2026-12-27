import AppKit
import AVFoundation
import OneShootCore
import UniformTypeIdentifiers

/// Vidéos enregistrées ou importées, et leur montage.
@MainActor
final class VideoModel: ObservableObject {
    let store: VideoStore
    private let defaults: UserDefaults
    @Published private(set) var records: [VideoRecord] = []
    /// Vidéo ouverte ; sinon la liste est affichée.
    @Published private(set) var current: UUID?
    @Published private(set) var thumbs: [UUID: NSImage] = [:]
    @Published var options: RecordOptions { didSet { options.save(defaults) } }
    /// Un enregistrement est en cours.
    @Published var recording = false
    /// Avancement d'un export, de 0 à 1.
    @Published private(set) var progress: Double?
    @Published private(set) var importing = false
    private var exportTask: Task<Void, Never>?
    let undo = UndoManager()
    /// Montage de la vidéo ouverte, tel qu'on le voit. `commit` l'enregistre.
    @Published var state = VideoEdit()
    private var committed = VideoEdit()
    enum Pick: Equatable { case clip(UUID), note(UUID) }
    @Published var pick: Pick?
    @Published var tool = VideoTool.select
    /// Couleur, épaisseur et taille des prochains éléments, par outil.
    private var looks: [VideoTool: Annotation] = [:]
    var fail: (String) -> Void = { _ in }
    /// Met une vidéo à la corbeille ; remplacé dans les essais.
    var bin: (UUID) throws -> Void

    init(store: VideoStore, defaults: UserDefaults) {
        self.store = store; self.defaults = defaults
        options = RecordOptions.saved(defaults)
        bin = { try store.trash($0) }
        records = store.load()
        undo.levelsOfUndo = 200
    }

    var record: VideoRecord? { records.first { $0.id == current } }

    // MARK: Liste

    static func title(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "d MMMM 'à' HH'h'mm"
        return "Vidéo du \(f.string(from: d))"
    }

    /// Range un enregistrement terminé, déjà écrit dans son dossier.
    func add(_ id: UUID, file: String, scale: CGFloat?, title: String? = nil, date: Date = Date()) async {
        do {
            let m = try await VideoBuilder.inspect(store.folder(id).appendingPathComponent(file), scale: scale)
            let r = VideoRecord(id: id, title: title ?? Self.title(date), createdAt: date, media: m)
            try store.save(r)
            records.append(r)
            records.sort { $0.createdAt > $1.createdAt }
            draw(id)
        } catch { fail("La vidéo n’a pas pu être ouverte. Son fichier reste dans le dossier de OneShoot. \(error.localizedDescription)") }
    }

    /// Reprend ce qui a été filmé avant un arrêt brutal. À appeler à l'ouverture, jamais pendant un enregistrement.
    func recover() async {
        for o in store.orphans() {
            guard (try? await VideoBuilder.inspect(store.folder(o.id).appendingPathComponent(o.file), scale: nil)) != nil else { continue } // illisible : laissé en place
            await add(o.id, file: o.file, scale: nil, title: "Vidéo reprise du \(Self.title(o.date).dropFirst("Vidéo du ".count))", date: o.date)
        }
    }

    func open(_ id: UUID?) {
        guard id != current else { return }
        commit("Modifier") // un texte en cours de saisie
        undo.removeAllActions()
        pick = nil; tool = .select
        current = id
        state = record?.edit ?? VideoEdit()
        committed = state
    }

    func rename(_ id: UUID, to title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let i = records.firstIndex(where: { $0.id == id }) else { return }
        records[i].title = t
        save(records[i])
    }

    func delete(_ id: UUID) {
        if current == id { open(nil) } // avant : son montage s'enregistre dans son dossier
        do { try bin(id) } catch { fail("La vidéo n’a pas pu être mise à la corbeille. \(error.localizedDescription)"); return }
        records.removeAll { $0.id == id }
        thumbs[id] = nil
    }

    private func save(_ r: VideoRecord) {
        do { try store.save(r) } catch { fail("Les modifications n’ont pas pu être enregistrées. \(error.localizedDescription)") }
    }

    /// Image de la vidéo dans la liste, floutages compris.
    func draw(_ id: UUID) {
        guard let r = records.first(where: { $0.id == id }) else { return }
        let store = store
        Task { [weak self] in
            guard let b = try? await VideoBuilder.build(r, store, longest: 640) else { return }
            let t = CMTime(seconds: min(0.5, r.edit.length / 2), preferredTimescale: 600)
            guard let i = try? await VideoBuilder.generator(b, largest: 480).image(at: t).image, let self, self.records.first(where: { $0.id == id })?.edit == r.edit else { return }
            self.thumbs[id] = NSImage(cgImage: i, size: .zero)
        }
    }

    // MARK: Montage

    func commit(_ name: String) {
        guard state != committed, let i = records.firstIndex(where: { $0.id == current }) else { return }
        let old = committed
        undo.registerUndo(withTarget: self) { m in MainActor.assumeIsolated { m.state = old; m.commit(name) } }
        undo.setActionName(name)
        committed = state
        switch pick { // ce qui est choisi a pu disparaître
        case .clip(let id) where !state.clips.contains { $0.id == id }: pick = nil
        case .note(let id) where !state.notes.contains { $0.id == id }: pick = nil
        default: break
        }
        records[i].edit = state
        save(records[i])
        draw(records[i].id)
    }

    var pickedClip: Clip? { if case .clip(let id) = pick { state.clips.first { $0.id == id } } else { nil } }
    var pickedNote: Note? { if case .note(let id) = pick { state.notes.first { $0.id == id } } else { nil } }

    func split(at t: Double) {
        guard let i = state.locate(t)?.index, state.split(at: t) else { return }
        pick = .clip(state.clips[i + 1].id)
        commit("Couper")
    }
    func removePicked() {
        switch pick {
        case .clip(let id): if state.removeClip(id) { commit("Supprimer le passage") }
        case .note(let id): state.notes.removeAll { $0.id == id }; commit("Supprimer")
        case nil: break
        }
    }
    func update(_ c: Clip) { if let i = state.clips.firstIndex(where: { $0.id == c.id }) { state.clips[i] = c } }
    func update(_ n: Note) { if let i = state.notes.firstIndex(where: { $0.id == n.id }) { state.notes[i] = n } }

    /// Allure du prochain élément de cet outil.
    func look(_ t: VideoTool) -> Annotation { looks[t] ?? t.sample }
    /// Change l'allure de l'élément choisi, et des suivants du même outil.
    func restyle(_ n: Note, _ change: (inout Annotation) -> Void) {
        var n = n
        change(&n.annotation)
        update(n)
        var next = look(VideoTool(n.annotation))
        change(&next)
        looks[VideoTool(n.annotation)] = next
    }

    /// Pose un élément sur l'image montrée au moment `t` du montage.
    func add(_ a: Annotation, at t: Double) {
        guard let (i, now) = state.locate(t) else { return }
        let c = state.clips[i]
        // Un floutage couvre tout le fichier : mieux vaut le raccourcir ensuite que d'oublier un moment, même si on rallonge le passage.
        let hides = a.kind == .pixelate, whole = record?.media(c.media)?.duration ?? c.end
        let end = hides ? whole : min(c.end, now + 3), start = hides ? 0 : max(c.start, min(now, end - 0.5))
        state.notes.append(Note(media: c.media, start: start, end: end, annotation: a))
        pick = .note(a.id)
        tool = .select
        commit("Ajouter")
    }

    /// Ajoute à la suite une autre vidéo, avec ses coupes, ses annotations et ses floutages. L'autre ne change pas.
    func append(_ other: VideoRecord) async {
        guard !importing, let home = current else { return }
        importing = true
        defer { importing = false }
        var new: [Media] = [], ids: [UUID: UUID] = [:]
        do {
            for m in other.media where other.edit.clips.contains(where: { $0.media == m.id }) {
                var copy = m
                copy.id = UUID(); copy.file = "\(copy.id.uuidString).\((m.file as NSString).pathExtension)"
                let from = store.url(m, of: other.id), to = store.url(copy, of: home)
                try await Task.detached { try FileManager.default.copyItem(at: from, to: to) }.value
                ids[m.id] = copy.id
                new.append(copy)
            }
        } catch { fail("La vidéo n’a pas pu être ajoutée. \(error.localizedDescription)"); return }
        join(new, clips: other.edit.clips.compactMap { c in ids[c.media].map { Clip(media: $0, start: c.start, end: c.end, speed: c.speed, volume: c.volume) } },
             notes: other.edit.notes.compactMap { n in
                 guard let m = ids[n.media] else { return nil }
                 var a = n.annotation
                 a.id = UUID()
                 return Note(media: m, start: n.start, end: n.end, annotation: a)
             }, home: home)
    }
    /// Ajoute à la suite un fichier du Mac.
    func append(file url: URL) async {
        guard !importing, let home = current else { return }
        importing = true
        defer { importing = false }
        do {
            var m = try await VideoBuilder.inspect(url, scale: nil)
            m.file = "\(m.id.uuidString).\(url.pathExtension.lowercased())"
            let to = store.url(m, of: home)
            try await Task.detached { try FileManager.default.copyItem(at: url, to: to) }.value
            join([m], clips: [Clip(media: m.id, start: 0, end: m.duration)], notes: [], home: home)
        } catch { fail("« \(url.lastPathComponent) » n’a pas pu être ajouté. \(error.localizedDescription)") }
    }
    private func join(_ media: [Media], clips: [Clip], notes: [Note], home: UUID) {
        guard current == home, let i = records.firstIndex(where: { $0.id == home }), let first = clips.first else { return }
        records[i].media += media
        state.clips += clips
        state.notes += notes
        pick = .clip(first.id)
        commit("Ajouter une vidéo")
    }

    // MARK: Importation

    static let types: [UTType] = [.mpeg4Movie, .quickTimeMovie]

    func chooseFile() -> URL? {
        let p = NSOpenPanel()
        p.allowedContentTypes = Self.types
        p.message = "Choisissez une vidéo MP4 ou MOV"
        p.prompt = "Importer"
        return p.runModal() == .OK ? p.url : nil
    }

    /// Copie un fichier vidéo dans la bibliothèque ; celui de départ ne change pas.
    func bring(_ url: URL) async {
        guard !importing else { return }
        importing = true
        defer { importing = false }
        let id = UUID(), file = "\(UUID().uuidString).\(url.pathExtension.lowercased())"
        do {
            _ = try await VideoBuilder.inspect(url, scale: nil) // avant de copier un fichier inutile
            let to = try store.prepare(id, file: file)
            try await Task.detached { try FileManager.default.copyItem(at: url, to: to) }.value
        } catch {
            try? FileManager.default.removeItem(at: store.folder(id)) // rien d'autre que cette copie inachevée
            fail("« \(url.lastPathComponent) » n’a pas pu être importé. \(error.localizedDescription)")
            return
        }
        await add(id, file: file, scale: nil, title: url.deletingPathExtension().lastPathComponent)
    }

    // MARK: Export

    func export(_ id: UUID, _ format: VideoFormat) {
        commit("Modifier")
        guard progress == nil, let r = records.first(where: { $0.id == id }) else { return }
        let p = NSSavePanel()
        p.allowedContentTypes = [format.type]
        p.nameFieldStringValue = r.title.components(separatedBy: CharacterSet(charactersIn: "/:\\\n")).joined(separator: "-")
        guard p.runModal() == .OK, let url = p.url else { return }
        export(id, format, to: url) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
    func export(_ id: UUID, _ format: VideoFormat, to url: URL, done: @escaping () -> Void = {}) {
        guard progress == nil, let r = records.first(where: { $0.id == id }) else { return }
        progress = 0
        let store = store
        exportTask = Task { [weak self] in
            do {
                try await VideoExport.write(r, store, format, to: url) { v in Task { @MainActor in if self?.progress != nil { self?.progress = v } } }
                self?.progress = nil
                done()
            } catch {
                self?.progress = nil
                if !Task.isCancelled { self?.fail("L’export a échoué. \(error.localizedDescription)") }
            }
        }
    }
    func cancelExport() { exportTask?.cancel() }
    /// Pour les tests.
    func finishExport() async { await exportTask?.value }
}
