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
        undo.removeAllActions()
        current = id
    }

    func rename(_ id: UUID, to title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let i = records.firstIndex(where: { $0.id == id }) else { return }
        records[i].title = t
        save(records[i])
    }

    func delete(_ id: UUID) {
        do { try bin(id) } catch { fail("La vidéo n’a pas pu être mise à la corbeille. \(error.localizedDescription)"); return }
        if current == id { open(nil) }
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
