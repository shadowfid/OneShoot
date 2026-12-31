import AppKit
import AVFoundation
import OneShootCore
import UniformTypeIdentifiers

/// Vidéos enregistrées ou importées, et leur montage.
@MainActor
final class VideoModel: ObservableObject {
    let store: VideoStore
    private let defaults: UserDefaults
    /// Couleur des prochains repères ; aucune : une différente à chaque fois.
    @Published var markerInk: RGBA? { didSet { defaults.set(markerInk.flatMap { Marker.palette.firstIndex(of: $0) }.map { $0 + 1 } ?? 0, forKey: "couleurRepere") } }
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
    /// La voix est en train d'être écrite.
    @Published private(set) var listening = false
    /// Écoute un fichier de son, dans cette langue ; remplacé dans les essais.
    var listen: (URL, String) async throws -> [Word] = Listener.words
    private var exportTask: Task<Void, Never>?
    /// Ce qu'on cherche comme silences, et ceux du montage montré ; rien tant que le son n'a pas été écouté.
    @Published var silence = SilenceRule()
    /// Passe les silences en accéléré au lieu de les retirer.
    @Published var hurry = false
    @Published var hurrySpeed: Double { didSet { defaults.set(hurrySpeed, forKey: "vitesseSilences") } }
    static let hurrySpeeds = [2.0, 4, 8]
    @Published private(set) var quiet: [ClosedRange<Double>]?
    private var sounds: [UUID: [[Float]]] = [:]
    /// Range une image dans la bibliothèque, avec son échelle et son titre.
    var keep: (CGImage, CGFloat, String) -> Void = { _, _, _ in }
    let undo = UndoManager()
    /// Montage de la vidéo ouverte, tel qu'on le voit. `commit` l'enregistre.
    @Published var state = VideoEdit()
    private var committed = VideoEdit()
    /// `track` peut être `VideoEdit.main` : le son de la vidéo principale.
    enum Pick: Equatable { case clip(UUID), note(UUID), piece(UUID), track(UUID), zoom(UUID), caption(UUID), marker(UUID), markers(UUID), silences }
    @Published var pick: Pick?
    @Published var tool = VideoTool.select
    @Published var draft: Draft?
    /// Repère dont on va écrire le nom.
    @Published var naming: UUID?
    /// Plage choisie dans la frise, en temps du montage.
    @Published var range: ClosedRange<Double>?
    /// Pistes où ira le prochain enregistrement. Aucune : il fait une nouvelle vidéo.
    @Published private(set) var armed: Set<UUID> = []
    /// Lecture en cours dans le studio, s'il est ouvert.
    weak var playback: Playback?
    /// Couper la vidéo principale déplace aussi ce qui est sur les autres pistes.
    @Published var follows: Bool { didSet { defaults.set(!follows, forKey: "pistesFixes") } }
    /// Dernières captures de la bibliothèque, et l'image de l'une d'elles, annotations comprises.
    var captures: () -> [(id: UUID, title: String)] = { [] }
    var picture: (UUID) -> (image: CGImage, scale: CGFloat)? = { _ in nil }
    /// Couleur, épaisseur et taille des prochains éléments, par outil.
    private var looks: [VideoTool: Annotation] = [:]
    var fail: (String) -> Void = { _ in }
    /// Met une vidéo à la corbeille ; remplacé dans les essais.
    var bin: (UUID) throws -> Void

    init(store: VideoStore, defaults: UserDefaults) {
        self.store = store; self.defaults = defaults
        options = RecordOptions.saved(defaults)
        let pace = defaults.double(forKey: "vitesseSilences")
        hurrySpeed = Self.hurrySpeeds.contains(pace) ? pace : 4
        let ink = defaults.integer(forKey: "couleurRepere")
        markerInk = Marker.palette.indices.contains(ink - 1) ? Marker.palette[ink - 1] : nil
        follows = !defaults.bool(forKey: "pistesFixes")
        bin = { try store.trash($0) }
        records = store.load()
        undo.levelsOfUndo = 200
    }

    var record: VideoRecord? { records.first { $0.id == current } }

    // MARK: Liste

    static func title(_ d: Date) -> String { tr("Vidéo du \(moment(d))") }
    private static func moment(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Language.locale; f.dateFormat = Language.current == .fr ? "d MMMM 'à' HH'h'mm" : "MMMM d 'at' h.mm a"
        return f.string(from: d)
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
        } catch { fail(tr("La vidéo n’a pas pu être ouverte. Son fichier reste dans le dossier de OneShoot. \(error.localizedDescription)")) }
    }

    /// Reprend ce qui a été filmé avant un arrêt brutal. À appeler à l'ouverture, jamais pendant un enregistrement.
    func recover() async {
        for o in store.orphans() {
            guard (try? await VideoBuilder.inspect(store.folder(o.id).appendingPathComponent(o.file), scale: nil)) != nil else { continue } // illisible : laissé en place
            await add(o.id, file: o.file, scale: nil, title: tr("Vidéo reprise du \(Self.moment(o.date))"), date: o.date)
        }
        for r in records { for file in store.strays(r) { await regain(file, of: r.id) } }
    }
    /// Une prise jamais posée revient sur une piste éteinte : le montage ne change pas tant qu'on ne l'allume pas.
    private func regain(_ file: String, of id: UUID) async {
        let url = store.folder(id).appendingPathComponent(file)
        var m = try? await VideoBuilder.inspect(url, scale: nil)
        if m == nil { m = try? await VideoBuilder.inspectSound(url) }
        guard let m, id != current, let i = records.firstIndex(where: { $0.id == id }) else { return }
        var t = Track(name: records[i].edit.freshName(tr("Prise retrouvée")), source: m.hasImage ? .image : .mic)
        t.on = false
        records[i].media.append(m)
        records[i].edit.tracks.append(t)
        records[i].edit.pieces.append(Piece(track: t.id, media: m.id, at: 0, start: 0, end: m.duration))
        save(records[i])
    }

    func open(_ id: UUID?) {
        guard id != current else { return }
        commit(tr("Modifier")) // un texte en cours de saisie
        undo.removeAllActions()
        pick = nil; range = nil; tool = .select; armed = []; quiet = nil; sounds = [:]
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
        do { try bin(id) } catch { fail(tr("La vidéo n’a pas pu être mise à la corbeille. \(error.localizedDescription)")); return }
        records.removeAll { $0.id == id }
        thumbs[id] = nil
    }

    private func save(_ r: VideoRecord) {
        do { try store.save(r) } catch { fail(tr("Les modifications n’ont pas pu être enregistrées. \(error.localizedDescription)")) }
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

    /// `back` : retour en arrière, tout est déjà à sa place.
    func commit(_ name: String, back: Bool = false) {
        guard state != committed, let i = records.firstIndex(where: { $0.id == current }) else { return }
        // Seule la vidéo principale a changé : les pistes suivent.
        if follows, !back, state.pieces == committed.pieces { state.follow(committed) }
        let old = committed
        if state.clips != old.clips || state.pieces != old.pieces || state.tracks != old.tracks || state.volume != old.volume { quiet = nil }
        if state.clips != old.clips || state.length != old.length { range = nil } // elle ne montre plus la même chose
        undo.registerUndo(withTarget: self) { m in MainActor.assumeIsolated { m.state = old; m.commit(name, back: true) } }
        undo.setActionName(name)
        committed = state
        switch pick { // ce qui est choisi a pu disparaître
        case .clip(let id) where !state.clips.contains { $0.id == id }: pick = nil
        case .note(let id) where !state.notes.contains { $0.id == id }: pick = nil
        case .zoom(let id) where !state.zooms.contains { $0.id == id }: pick = nil
        case .caption(let id) where !state.captions.contains { $0.id == id }: pick = nil
        case .marker(let id) where !state.markers.contains { $0.id == id }: pick = nil
        case .markers(let id) where !state.markerTracks.contains { $0.id == id }: pick = nil
        case .piece(let id) where !state.pieces.contains { $0.id == id }: pick = nil
        case .track(let id) where id != VideoEdit.main && state.track(id) == nil: pick = nil
        default: break
        }
        armed = armed.filter { $0 == VideoEdit.main || state.track($0) != nil }
        records[i].edit = state
        save(records[i])
        draw(records[i].id)
    }

    var pickedClip: Clip? { if case .clip(let id) = pick { state.clips.first { $0.id == id } } else { nil } }
    var pickedNote: Note? { if case .note(let id) = pick { state.notes.first { $0.id == id } } else { nil } }

    var pickedZoom: Zoom? { if case .zoom(let id) = pick { state.zooms.first { $0.id == id } } else { nil } }
    var pickedCaption: Caption? { if case .caption(let id) = pick { state.captions.first { $0.id == id } } else { nil } }
    var pickedMarker: Marker? { if case .marker(let id) = pick { state.markers.first { $0.id == id } } else { nil } }
    var pickedPiece: Piece? { if case .piece(let id) = pick { state.pieces.first { $0.id == id } } else { nil } }

    /// Le morceau choisi s'il est sous la tête de lecture, sinon la vidéo principale.
    func canSplit(at t: Double) -> Bool { pickedPiece.map { state.canSplitPiece($0.id, at: t) } ?? state.canSplit(at: t) }
    func split(at t: Double) {
        if let p = pickedPiece {
            if let new = state.splitPiece(p.id, at: t) { pick = .piece(new); commit(tr("Couper")) }
            return
        }
        guard let i = state.locate(t)?.index, state.split(at: t) else { return }
        pick = .clip(state.clips[i + 1].id)
        commit(tr("Couper"))
    }
    func removePicked() {
        switch pick {
        case .clip(let id): if state.removeClip(id) { commit(tr("Supprimer le passage")) }
        case .note(let id): state.notes.removeAll { $0.id == id }; commit(tr("Supprimer"))
        case .zoom(let id): state.zooms.removeAll { $0.id == id }; commit(tr("Supprimer le zoom"))
        case .caption(let id): state.captions.removeAll { $0.id == id }; commit(tr("Supprimer le sous-titre"))
        case .marker(let id): state.markers.removeAll { $0.id == id }; commit(tr("Supprimer le repère"))
        case .markers(let id): state.removeMarkerTrack(id); commit(tr("Supprimer la piste de repères"))
        case .piece(let id): state.pieces.removeAll { $0.id == id }; commit(tr("Supprimer le morceau"))
        case .track(let id): if id != VideoEdit.main { removeTrack(id) }
        case .silences, nil: break
        }
    }
    var canRemovePicked: Bool {
        switch pick { case .silences, nil: false; case .clip: state.clips.count > 1; case .track(let id): id != VideoEdit.main; default: true }
    }
    func update(_ c: Caption) { if let i = state.captions.firstIndex(where: { $0.id == c.id }) { state.captions[i] = c } }
    func update(_ m: Marker) { if let i = state.markers.firstIndex(where: { $0.id == m.id }) { state.markers[i] = m } }
    func update(_ t: MarkerTrack) { if let i = state.markerTracks.firstIndex(where: { $0.id == t.id }) { state.markerTracks[i] = t } }
    func update(_ z: Zoom) { if let i = state.zooms.firstIndex(where: { $0.id == z.id }) { state.zooms[i] = z } }
    func update(_ p: Piece) { if let i = state.pieces.firstIndex(where: { $0.id == p.id }) { state.pieces[i] = p } }
    func update(_ t: Track) { if let i = state.tracks.firstIndex(where: { $0.id == t.id }) { state.tracks[i] = t } }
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

    /// Lit ou arrête. Un zoom en réglage est relâché, pour le voir jouer.
    func play(_ p: Playback) {
        if pickedZoom != nil, !p.head.playing { pick = nil }
        if let range, !p.head.playing { p.play(range) } else { p.toggle() }
    }

    /// Zoome sur cette zone de l'image montrée, pendant quatre secondes.
    func zoom(_ area: CGRect, at t: Double) {
        guard t < state.filmLength + 0.001, let (i, now) = state.locate(t) else { return }
        let c = state.clips[i], end = min(c.end, now + 4 * c.speed)
        let z = Zoom(media: c.media, start: max(c.start, min(now, end - 1.5 * c.speed)), end: end, area: area)
        state.zooms.append(z)
        pick = .zoom(z.id); tool = .select
        commit(tr("Zoomer"))
    }

    /// Pose un repère, sur la piste de repères choisie s'il y en a une. `name` : on écrit aussitôt son étiquette.
    /// `ink` : la couleur voulue ; sinon celle du menu, ou une nouvelle à chaque fois.
    func addMarker(at t: Double, on track: UUID? = nil, _ kind: Marker.Kind? = nil, ink: RGBA? = nil, name: Bool = true) {
        commit(tr("Modifier"))
        var home = track ?? pickedMarker?.track
        if home == nil, case .markers(let id) = pick { home = id }
        let known = Set(state.markers.map(\.id)), wanted = ink ?? markerInk, id = state.addMarker(at: t, on: home, color: wanted)
        if var m = state.markers.first(where: { $0.id == id }) {
            if let kind { m.chosen = kind }
            if let ink { m.color = ink } // il y en avait déjà un ici : il change de couleur
            update(m)
        }
        if wanted == nil, !known.contains(id) { freeInks.insert(id) } else if ink != nil { freeInks.remove(id) }
        matchInk(id)
        pick = .marker(id); tool = .select
        commit(tr("Poser un repère"))
        if name { naming = id }
    }
    /// Pose une étiquette sur toute une plage.
    func addRegion(_ a: Double, _ b: Double, on track: UUID? = nil, name: Bool = true) {
        commit(tr("Modifier"))
        var home = track ?? pickedMarker?.track
        if home == nil, case .markers(let id) = pick { home = id }
        let id = state.addRegion(a, b, on: home, color: markerInk)
        pick = .marker(id); tool = .select
        commit(tr("Poser une région"))
        if name { naming = id }
    }
    /// Étiquette la plage choisie ; sans plage, pose un repère à la tête de lecture.
    func label(at t: Double, name: Bool = true) {
        // La plage d'une région déjà choisie est déjà étiquetée.
        let taken = pickedMarker.map { m in state.ranges(m).contains { $0 == range } } ?? false
        if let range, !taken { addRegion(range.lowerBound, range.upperBound, name: name) } else { addMarker(at: t, name: name) }
    }
    /// Choisit un repère, et la plage de sa région.
    func choose(_ m: Marker, _ a: Double, _ b: Double) { pick = .marker(m.id); range = b > a ? a...b : nil }
    /// Étiquette suivante ou précédente, en boucle, à partir de celle-ci.
    func label(after id: UUID, forward: Bool) -> (marker: Marker, at: Double, to: Double)? {
        let all = state.spots()
        guard let i = all.firstIndex(where: { $0.marker.id == id }) else { return nil }
        return all[(i + (forward ? 1 : all.count - 1)) % all.count]
    }
    /// Retire une plage du montage, ou ne garde qu'elle.
    func cut(_ r: ClosedRange<Double>, keep: Bool = false) {
        commit(tr("Modifier"))
        let out = keep ? [0...r.lowerBound, r.upperBound...max(r.upperBound, state.filmLength)].filter { $0.upperBound - $0.lowerBound > 0.01 } : [r]
        guard state.cut(out, tracks: follows) else { fail(tr("Il ne resterait rien de la vidéo principale.")); return }
        playback?.pause()
        range = nil
        commit(keep ? tr("Garder la plage") : tr("Retirer la plage"))
        playback?.seek(keep ? 0 : r.lowerBound)
    }

    // MARK: Étiquettes en fichier texte

    func exportLabels(_ track: UUID? = nil) {
        commit(tr("Modifier"))
        let text = state.labels(on: track)
        guard !text.isEmpty else { fail(tr("Il n’y a pas d’étiquette à exporter.")); return }
        let p = NSSavePanel()
        p.allowedContentTypes = [.plainText]
        p.nameFieldStringValue = Self.fileName("\(record?.title ?? tr("Vidéo")) - \(state.markerTracks.first { $0.id == track }?.name ?? tr("Repères"))") + ".txt"
        guard p.runModal() == .OK, let url = p.url else { return }
        do { try Data(text.utf8).write(to: url, options: .atomic) } catch { fail(tr("Les étiquettes n’ont pas pu être exportées. \(error.localizedDescription)")) }
    }
    func importLabels() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.plainText]
        p.message = tr("Choisissez un fichier d’étiquettes : une par ligne, début, fin et nom, comme ceux d’Audacity")
        p.prompt = tr("Importer")
        guard p.runModal() == .OK, let url = p.url else { return }
        importLabels(url)
    }
    func importLabels(_ url: URL) {
        commit(tr("Modifier"))
        guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
              let new = state.addLabels(LabelFile.lines(text), named: url.deletingPathExtension().lastPathComponent) else {
            fail(tr("« \(url.lastPathComponent) » n’a pas d’étiquette lisible dans la durée de cette vidéo.")); return
        }
        pick = .markers(new.track)
        commit(tr("Importer des étiquettes"))
    }
    /// Longueur d'une région posée d'un clic : un dixième de la vidéo, entre une demi-seconde et cinq.
    var usualRegion: Double { min(5, max(0.5, state.length / 10)) }
    func change(_ m: Marker, to k: Marker.Kind) {
        if k == .region { state.makeRegion(m.id, end: min(state.length, (state.moments(m).first ?? 0) + usualRegion)) } else {
            var n = m
            n.tail = nil; n.chosen = k
            update(n)
        }
        commit(tr("Changer le repère"))
    }
    /// Change la transition au début d'un passage ; sa durée, si elle n'en avait pas, est d'une seconde.
    func transition(_ c: Clip, _ s: Blend?) {
        var n = c
        if let s { n.style = s == .fade ? nil : s.rawValue; n.blend = c.blend ?? 1 } else { n.style = nil; n.blend = nil }
        update(n); commit(tr("Transition"))
        // On montre ce qu'on vient de choisir.
        if let i = state.clips.firstIndex(where: { $0.id == c.id }), s != nil { playback?.pause(); playback?.seek(state.offset(i) + state.blend(i) * 0.4) }
    }
    /// À la coupe la plus proche de la tête de lecture.
    func transitionHere(_ s: Blend) {
        guard let i = state.cut(near: playback?.head.time ?? 0) else { fail(tr("Il n’y a qu’un seul passage. Coupez la vidéo, ou ajoutez-en une autre, pour mettre une transition entre les deux.")); return }
        pick = .clip(state.clips[i].id); tool = .select
        transition(state.clips[i], s)
    }
    func moveTrack(_ id: UUID, up: Bool) { commit(tr("Modifier")); state.moveTrack(id, up: up); commit(tr("Déplacer la piste")) }
    func moveMarkerTrack(_ id: UUID, by d: Int) { commit(tr("Modifier")); state.moveMarkerTrack(id, by: d); commit(tr("Déplacer la piste")) }
    /// Repères dont la couleur est venue toute seule : une fin peut alors prendre celle de son début.
    private var freeInks: Set<UUID> = []
    private func matchInk(_ id: UUID) { if freeInks.contains(id) { state.matchColor(id) } }
    /// L'étiquette est écrite : « Fin de la voix » prend la couleur de « Début de la voix ».
    func named(_ id: UUID) { matchInk(id); commit(tr("Nommer le repère")) }
    func paint(_ m: Marker, _ c: RGBA) {
        var m = m
        m.color = c
        freeInks.remove(m.id)
        update(m); commit(tr("Changer la couleur"))
    }
    /// Pose la fin d'un passage à ce moment, avec l'étiquette et la couleur de son début.
    func closeStretch(_ start: Marker, at t: Double) {
        commit(tr("Modifier"))
        let id = state.addMarker(at: t, on: start.track)
        guard id != start.id, var m = state.markers.first(where: { $0.id == id }) else { return }
        m.chosen = .end; m.color = start.color
        let words = start.name.split(separator: " ", omittingEmptySubsequences: false)
        if m.name.isEmpty, let first = words.first { m.name = Marker(track: start.track, time: 0, name: String(first)).kind == .start ? ([["start", "begin", "beginning"].contains(first.lowercased()) ? "End" : "Fin"] + words.dropFirst().map(String.init)).joined(separator: " ") : start.name }
        update(m)
        pick = .marker(id)
        commit(tr("Poser une fin"))
    }
    func addMarkerTrack() { commit(tr("Modifier")); pick = .markers(state.addMarkerTrack()); commit(tr("Ajouter une piste de repères")) }
    /// Va au repère suivant ou précédent. Renvoie faux s'il n'y en a pas.
    func goToMarker(_ p: Playback, forward: Bool) -> Bool {
        guard let s = state.spot(after: p.head.time, forward: forward) else { return false }
        p.pause(); p.seek(s.at); choose(s.marker, s.at, s.to)
        return true
    }

    /// Ajoute un sous-titre à ce moment, ou choisit celui qui s'y trouve.
    func addCaption(at t: Double) {
        if let c = state.caption(at: t) { pick = .caption(c.id); return }
        commit(tr("Modifier le texte"))
        guard let id = state.addCaption(at: t) else { fail(tr("Il n’y a pas la place pour un sous-titre à cet endroit. Avancez ou reculez le trait rouge.")); return }
        pick = .caption(id); tool = .select
        commit(tr("Ajouter un sous-titre"))
    }
    /// Écrit les sous-titres d'après la voix. Ceux qui sont déjà là restent ; ⌘Z retire tous les nouveaux d'un coup.
    func hearCaptions(_ language: String) async {
        commit(tr("Modifier"))
        guard !importing, let r = record else { return }
        importing = true; listening = true
        defer { importing = false; listening = false }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("OneShoot-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            guard try await VideoExport.sound(r, store, to: file) else { fail(tr("Cette vidéo n’a pas de son.")); return }
            let words = try await listen(file, language)
            guard current == r.id else { return }
            // D'après le montage écouté : une coupe faite entre-temps ne décale rien.
            let new = r.edit.captions(from: words)
            guard !new.isEmpty else { fail(tr("Aucune parole n’a été reconnue. Vérifiez la langue choisie, et que la voix s’entend bien.")); return }
            guard state.add(new) > 0 else { fail(tr("Il y a déjà des sous-titres à tous ces endroits.")); return }
            commit(tr("Sous-titres automatiques"))
            if let first = new.first(where: { c in state.captions.contains { $0.id == c.id } }) { pick = .caption(first.id) }
        } catch { fail(tr("La voix n’a pas pu être écrite. \(error.localizedDescription)")) }
    }
    /// Passe au sous-titre suivant, ou en ajoute un à la fin de celui-ci. Renvoie le moment à montrer.
    func nextCaption(after c: Caption) -> Double? {
        guard let end = state.lines.first(where: { $0.caption.id == c.id })?.to, end < state.filmLength - VideoEdit.least else { return nil }
        // Un dixième plus loin : la fin de l'un n'est pas encore le début de l'autre.
        let at = state.lines.first { $0.from >= end - 0.001 && $0.from < end + VideoEdit.least }?.from ?? end
        addCaption(at: at + 0.001)
        return at + 0.02
    }
    func exportCaptions() {
        commit(tr("Modifier le texte"))
        let text = state.srt
        guard !text.isEmpty else { fail(tr("Aucun sous-titre n’a de texte.")); return }
        let p = NSSavePanel()
        p.allowedContentTypes = [UTType(filenameExtension: "srt") ?? .plainText]
        p.nameFieldStringValue = "\((record?.title ?? tr("Vidéo")).replacingOccurrences(of: "/", with: "-")).srt"
        guard p.runModal() == .OK, let url = p.url else { return }
        do { try Data(text.utf8).write(to: url, options: .atomic) } catch { fail(tr("Les sous-titres n’ont pas pu être exportés. \(error.localizedDescription)")) }
    }

    /// Pose un élément sur l'image montrée au moment `t` du montage.
    func add(_ a: Annotation, at t: Double) {
        guard t < state.filmLength + 0.001, let (i, now) = state.locate(t) else { return }
        let c = state.clips[i]
        // Un floutage couvre tout le fichier : mieux vaut le raccourcir ensuite que d'oublier un moment, même si on rallonge le passage.
        let hides = a.kind == .pixelate, whole = record?.media(c.media)?.duration ?? c.end
        let end = hides ? whole : min(c.end, now + 3), start = hides ? 0 : max(c.start, min(now, end - 0.5))
        state.notes.append(Note(media: c.media, start: start, end: end, annotation: a))
        pick = .note(a.id)
        tool = .select
        commit(tr("Ajouter"))
    }

    /// Ajoute à la suite une autre vidéo, avec ses coupes, ses annotations et ses floutages. L'autre ne change pas.
    /// `track` : sur cette piste, à partir de la tête de lecture, au lieu d'être à la suite.
    func append(_ other: VideoRecord, onto track: UUID? = nil) async {
        guard !importing, let home = current else { return }
        importing = true
        defer { importing = false }
        var new: [Media] = [], ids: [UUID: UUID] = [:]
        do {
            for m in other.media where other.edit.clips.contains(where: { $0.media == m.id }) || other.edit.pieces.contains(where: { $0.media == m.id }) {
                var copy = m
                copy.id = UUID(); copy.file = "\(copy.id.uuidString).\((m.file as NSString).pathExtension)"
                let from = store.url(m, of: other.id), to = store.url(copy, of: home)
                try await Task.detached { try FileManager.default.copyItem(at: from, to: to) }.value
                ids[m.id] = copy.id
                new.append(copy)
            }
        } catch { fail(tr("La vidéo n’a pas pu être ajoutée. \(error.localizedDescription)")); return }
        join(new, clips: other.edit.clips.compactMap { c in ids[c.media].map { var n = c; n.id = UUID(); n.media = $0; n.volume *= other.edit.volume; return n } },
             notes: other.edit.notes.compactMap { n in
                 guard let m = ids[n.media] else { return nil }
                 var a = n.annotation
                 a.id = UUID()
                 var copy = n
                 copy.media = m; copy.annotation = a
                 return copy
             }, zooms: other.edit.zooms.compactMap { z in ids[z.media].map { Zoom(media: $0, start: z.start, end: z.end, area: z.area) } },
                captions: other.edit.captions.compactMap { c in ids[c.media].map { Caption(media: $0, start: c.start, end: c.end, text: c.text) } },
                marks: track != nil ? [] : other.edit.markers.compactMap { m in
                    guard let t = other.edit.markerTracks.first(where: { $0.id == m.track }) else { return nil }
                    var n = m
                    n.id = UUID()
                    if let old = m.media { guard let new = ids[old] else { return nil }; n.media = new }
                    if let old = m.tail?.media { if let new = ids[old] { n.tail?.media = new } else { n.tail = nil } }
                    return (t.name, n)
                }, tracks: other.edit.tracks, pieces: other.edit.pieces.compactMap { p in
                 guard let m = ids[p.media] else { return nil }
                 var q = p
                 q.id = UUID(); q.media = m
                 return q
             }, onto: track, home: home)
    }
    /// Ajoute à la suite un fichier du Mac.
    /// Un son va forcément sur une piste ; elle est créée si rien n'est précisé.
    func append(file url: URL, onto track: UUID? = nil, here: Bool = false) async {
        guard !importing, let home = current else { return }
        importing = true
        defer { importing = false }
        do {
            let sound = (UTType(filenameExtension: url.pathExtension)?.conforms(to: .audio) ?? false) || track.flatMap(state.track)?.isVideo == false
            var m = sound ? try await VideoBuilder.inspectSound(url) : try await VideoBuilder.inspect(url, scale: nil)
            m.file = "\(m.id.uuidString).\(url.pathExtension.lowercased())"
            let to = store.url(m, of: home)
            try await Task.detached { try FileManager.default.copyItem(at: url, to: to) }.value
            join([m], clips: [Clip(media: m.id, start: 0, end: m.duration)], notes: [], onto: track, here: here, home: home)
        } catch { fail(tr("« \(url.lastPathComponent) » n’a pas pu être ajouté. \(error.localizedDescription)")) }
    }
    private func join(_ media: [Media], clips: [Clip], notes: [Note], zooms: [Zoom] = [], captions: [Caption] = [], marks: [(String, Marker)] = [], tracks: [Track] = [], pieces: [Piece] = [], onto track: UUID? = nil, here: Bool = false, home: UUID) {
        guard current == home, let i = records.firstIndex(where: { $0.id == home }), let first = clips.first else { return }
        records[i].media += media
        state.notes += notes
        state.zooms += zooms
        state.captions += captions
        var at = state.filmLength
        if track != nil || media.contains(where: { $0.id == first.media && !$0.hasImage }) {
            let onto = track.flatMap(state.track) ?? newTrack(.mic, tr("Son"))
            // À la tête de lecture, ou après ce qui s'y trouve déjà.
            at = state.room(on: onto.id, near: playback?.head.time ?? 0, length: clips.reduce(0) { $0 + $1.length })
            var next = at
            for c in clips {
                let m = records[i].media(c.media)
                var p = Piece(track: onto.id, media: c.media, at: next, start: c.start, end: c.end, speed: c.speed, volume: c.volume, sounds: c.sounds, box: onto.isVideo ? inset(m) : CGRect(x: 0, y: 0, width: 1, height: 1))
                p.fadeIn = c.fadeIn; p.fadeOut = c.fadeOut
                state.pieces.append(p)
                pick = .piece(p.id)
                next = p.until
            }
        } else {
            if here { at = state.insert(clips, at: playback?.head.time ?? 0) } else { state.clips += clips }
            pick = .clip(first.id)
        }
        // Ses repères vont sur la piste du même nom, s'il y en a une.
        for (name, m) in marks {
            var n = m
            if let t = state.markerTracks.first(where: { $0.name == name }) { n.track = t.id } else { let t = MarkerTrack(name: name); state.markerTracks.append(t); n.track = t.id }
            if n.media == nil { n.time += at }
            if let t = n.tail, t.media == nil { n.tail?.time += at }
            state.markers.append(n)
        }
        // Les pistes de l'autre vidéo suivent, au même endroit.
        for t in tracks {
            var new = t
            new.id = UUID(); new.name = state.freshName(t.name)
            state.tracks.append(new)
            state.pieces += pieces.filter { $0.track == t.id }.map { var p = $0; p.track = new.id; p.at += at; return p }
        }
        commit(clips.count == 1 && media.first?.hasImage == false ? tr("Ajouter un son") : tr("Ajouter une vidéo"))
    }
    /// Ajoute une image fixe : dans la vidéo à la tête de lecture, ou par-dessus sur sa piste.
    func append(image: CGImage, scale: CGFloat, over: Bool) async {
        guard !importing, let home = current else { return }
        importing = true
        defer { importing = false }
        let file = "\(UUID().uuidString).mov", url = store.folder(home).appendingPathComponent(file)
        do {
            let kept = try await Still.write(image, scale: scale, to: url)
            let m = try await VideoBuilder.inspect(url, scale: kept)
            guard current == home, let i = records.firstIndex(where: { $0.id == home }) else { return }
            commit(tr("Modifier"))
            records[i].media.append(m)
            let t = playback?.head.time ?? 0, end = min(Still.usual, m.duration)
            if over {
                let track = state.tracks.first { $0.isVideo && abs(state.room(on: $0.id, near: t, length: end) - t) < 0.001 } ?? newTrack(.image, tr("Images"))
                let p = Piece(track: track.id, media: m.id, at: t, start: 0, end: end, box: inset(m))
                state.pieces.append(p)
                pick = .piece(p.id)
            } else {
                let c = Clip(media: m.id, start: 0, end: end)
                state.insert(c, at: t)
                pick = .clip(c.id)
            }
            commit(tr("Ajouter une image"))
        } catch { fail(tr("L’image n’a pas pu être ajoutée. \(error.localizedDescription)")) }
    }

    // MARK: Diapositives

    enum Place: Hashable { case start, here, end }
    /// Une diapositive qu'on prépare, ou celle d'un passage qu'on modifie.
    struct Draft: Identifiable { let id = UUID(); var slide: Slide, length: Double, place: Place; var clip: UUID? }

    /// Couleur et logo de la dernière diapositive : les suivantes leur ressemblent.
    func dressed(_ s: Slide) -> Slide {
        var n = s
        if let t = defaults.string(forKey: "diapoTeinte").flatMap(Backdrop.Tint.init) { n.tint = t }
        n.logo = defaults.data(forKey: "diapoLogo")
        return n
    }
    private func remember(_ s: Slide) { defaults.set(s.ink, forKey: "diapoTeinte"); defaults.set(s.logo, forKey: "diapoLogo") }

    func prepare(_ l: Slide.Layout) {
        playback?.pause()
        draft = Draft(slide: dressed(Slide(l)), length: Slide.usual, place: l == .title ? .start : l == .end ? .end : .here)
    }
    func slide(of c: Clip) -> Slide? { record?.media(c.media)?.slide }
    func edit(slideOf c: Clip) {
        guard let s = slide(of: c) else { return }
        playback?.pause()
        draft = Draft(slide: s, length: c.length, place: .here, clip: c.id)
    }

    /// Écrit une image dans le dossier de cette vidéo.
    private func write(_ i: CGImage, _ slide: Slide?, scale: CGFloat, home: UUID) async throws -> Media {
        let file = "\(UUID().uuidString).mov", url = store.folder(home).appendingPathComponent(file)
        let kept = try await Still.write(i, scale: scale, to: url)
        var m = try await VideoBuilder.inspect(url, scale: kept)
        m.slide = slide
        return m
    }
    private func write(_ s: Slide, _ width: Int, _ height: Int, scale: CGFloat, home: UUID) async throws -> Media {
        guard let i = s.image(width: width, height: height) else { throw VideoBuilder.Failure.missing }
        return try await write(i, s, scale: scale, home: home)
    }
    private func time(_ p: Place) -> Double { switch p { case .start: 0; case .here: playback?.head.time ?? 0; case .end: state.filmLength } }

    func keep(_ d: Draft) async {
        guard !importing, let r = record else { return }
        importing = true
        defer { importing = false }
        remember(d.slide)
        do {
            let m = try await write(d.slide, r.width, r.height, scale: r.media.first?.scale ?? 2, home: r.id)
            guard current == r.id, let i = records.firstIndex(where: { $0.id == r.id }) else { return }
            commit(tr("Modifier"))
            records[i].media.append(m)
            if let id = d.clip {
                guard let c = state.clips.first(where: { $0.id == id }) else { return }
                state.swap(c.media, for: m.id)
                if var n = state.clips.first(where: { $0.id == id }), abs(n.length - d.length) > 0.01 { n.end = min(m.duration, n.start + d.length * n.speed); update(n) }
                commit(tr("Modifier la diapositive"))
            } else {
                let c = Clip(media: m.id, start: 0, end: min(d.length, m.duration)), at = state.insert([c], at: time(d.place))
                pick = .clip(c.id); tool = .select
                commit(tr("Ajouter une diapositive"))
                playback?.seek(at + 0.01)
            }
        } catch { fail(tr("La diapositive n’a pas pu être écrite. \(error.localizedDescription)")) }
    }

    /// Les pages d'une présentation, l'une après l'autre.
    func append(deck url: URL, place: Place) async {
        guard !importing, let r = record else { return }
        guard let d = CGPDFDocument(url as CFURL), d.isUnlocked, d.numberOfPages > 0 else { fail(tr("« \(url.lastPathComponent) » n’est pas un PDF lisible, ou il demande un mot de passe.")); return }
        importing = true
        defer { importing = false }
        let at = time(place), room = CGSize(width: r.width, height: r.height)
        do {
            var new: [Media] = []
            for n in 1...min(d.numberOfPages, Deck.most) {
                guard current == r.id else { return }
                guard let i = Deck.page(n, of: d, in: room) else { continue }
                new.append(try await write(i, nil, scale: r.media.first?.scale ?? 2, home: r.id))
            }
            guard current == r.id, !new.isEmpty, let i = records.firstIndex(where: { $0.id == r.id }) else { return }
            commit(tr("Modifier"))
            records[i].media += new
            let clips = new.map { Clip(media: $0.id, start: 0, end: min(Slide.usual, $0.duration)) }
            state.insert(clips, at: at)
            pick = .clip(clips[0].id); tool = .select
            commit(tr("Ajouter une présentation"))
            if d.numberOfPages > Deck.most { fail(tr("Seules les \(Deck.most) premières pages ont été ajoutées.")) }
        } catch { fail(tr("La présentation n’a pas pu être ajoutée. \(error.localizedDescription)")) }
    }
    func chooseDeck() -> URL? {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.pdf]
        p.message = tr("Choisissez une présentation en PDF. PowerPoint et Keynote savent l’enregistrer ainsi.")
        p.prompt = tr("Ajouter")
        return p.runModal() == .OK ? p.url : nil
    }

    /// Un titre avant la vidéo ouverte, un remerciement après.
    func dress() async {
        guard !importing, let r = record else { return }
        importing = true
        defer { importing = false }
        do {
            let scale = r.media.first?.scale ?? 2
            let first = try await write(dressed(Slide(.title, title: r.title)), r.width, r.height, scale: scale, home: r.id), last = try await write(dressed(Slide(.end)), r.width, r.height, scale: scale, home: r.id)
            guard current == r.id, let i = records.firstIndex(where: { $0.id == r.id }) else { return }
            commit(tr("Modifier"))
            records[i].media += [first, last]
            let a = Clip(media: first.id, start: 0, end: Slide.usual)
            var b = Clip(media: last.id, start: 0, end: Slide.usual)
            b.blend = 0.5
            if !state.clips.isEmpty { state.clips[0].blend = 0.5 }
            state.insert([a], at: 0); state.clips.append(b)
            pick = .clip(a.id); tool = .select
            commit(tr("Titre et fin"))
            playback?.seek(0)
        } catch { fail(tr("La diapositive n’a pas pu être écrite. \(error.localizedDescription)")) }
    }

    /// Une nouvelle vidéo faite de diapositives, avec un repère partout où il reste à filmer.
    typealias Page = (slide: Slide, seconds: Double, film: String?)
    func pages(_ s: Starter) -> [Page] { s.plan.map { (dressed($0.slide), Slide.usual, $0.film) } }

    func begin(_ s: Starter, title: String) async {
        guard !importing else { return }
        do { open(try await make(title, pages(s))) } catch { fail(tr("La vidéo n’a pas pu être préparée. \(error.localizedDescription)")) }
    }
    /// Écrit une nouvelle vidéo faite de diapositives, avec un repère là où il reste à filmer. Elle n'est pas ouverte.
    func make(_ title: String, _ plan: [Page]) async throws -> UUID {
        importing = true
        defer { importing = false }
        let id = UUID()
        do {
            _ = try store.prepare(id, file: "")
            var media: [Media] = [], e = VideoEdit()
            let t = MarkerTrack(name: tr("À filmer"))
            for p in plan {
                let m = try await write(p.slide, 1920, 1080, scale: 2, home: id)
                media.append(m); e.clips.append(Clip(media: m.id, start: 0, end: min(p.seconds, m.duration)))
                if let f = p.film { e.markers.append(Marker(track: t.id, media: m.id, time: e.clips.last!.end - 0.05, name: f, color: .red)) }
            }
            guard let first = media.first else { throw VideoBuilder.Failure.missing }
            if !e.markers.isEmpty { e.markerTracks = [t] }
            e.setTransitions(.fade, 0.5)
            var r = VideoRecord(id: id, title: title, createdAt: Date(), media: first)
            r.media = media; r.edit = e
            try store.save(r)
            records.append(r)
            records.sort { $0.createdAt > $1.createdAt }
            draw(id)
            return id
        } catch {
            try? FileManager.default.removeItem(at: store.folder(id)) // rien d'autre n'y était
            throw error
        }
    }
    /// Change le montage d'une vidéo, ouverte ou non.
    func revise(_ id: UUID, _ name: String, _ change: (inout VideoEdit) -> Void) {
        guard let i = records.firstIndex(where: { $0.id == id }) else { return }
        if id == current {
            commit(tr("Modifier")); change(&state); commit(name)
        } else {
            let old = records[i].edit
            change(&records[i].edit)
            guard records[i].edit != old else { return }
            if records[i].edit.pieces == old.pieces { records[i].edit.follow(old) }
            save(records[i]); draw(id)
        }
    }
    /// Glisse des diapositives dans une vidéo, ouverte ou non.
    func insert(_ plan: [Page], in id: UUID, at t: Double) async throws {
        guard let r = records.first(where: { $0.id == id }) else { throw VideoBuilder.Failure.missing }
        importing = true
        defer { importing = false }
        var new: [Media] = []
        for p in plan { new.append(try await write(p.slide, r.width, r.height, scale: r.media.first?.scale ?? 2, home: id)) }
        guard let i = records.firstIndex(where: { $0.id == id }) else { throw VideoBuilder.Failure.missing } // supprimée entre-temps
        if id == current { commit(tr("Modifier")) }
        records[i].media += new
        let clips = zip(new, plan).map { Clip(media: $0.id, start: 0, end: min($1.seconds, $0.duration)) }
        revise(id, tr("Ajouter une diapositive")) { _ = $0.insert(clips, at: t) }
    }

    func append(capture id: UUID, over: Bool) async {
        guard let p = picture(id) else { fail(tr("Cette capture n’a pas pu être lue.")); return }
        await append(image: p.image, scale: p.scale, over: over)
    }
    func append(imageFile url: URL, over: Bool) async {
        guard let d = try? Data(contentsOf: url), let i = Renderer.open(d) else { fail(tr("« \(url.lastPathComponent) » n’est pas une image lisible.")); return }
        await append(image: i.image, scale: i.scale, over: over)
    }
    func chooseImage() -> URL? {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image]
        p.message = tr("Choisissez une image")
        p.prompt = tr("Ajouter")
        return p.runModal() == .OK ? p.url : nil
    }
    private func inset(_ m: Media?) -> CGRect {
        guard let m, let r = record else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        return Corner.bottomRight.box(for: CGSize(width: m.width, height: m.height), in: CGSize(width: r.width, height: r.height))
    }

    // MARK: Pistes

    private func newTrack(_ s: Track.Source, _ base: String) -> Track {
        let t = Track(name: state.freshName(base), source: s)
        state.tracks.append(t)
        return t
    }
    static func name(_ s: Track.Source) -> String { switch s { case .image: tr("Vidéo"); case .mic: tr("Voix"); case .system: tr("Son du Mac") } }
    /// Une piste neuve est prête à recevoir l'enregistrement : c'est pour cela qu'on l'ajoute.
    @discardableResult func addTrack(_ s: Track.Source, named: String? = nil, armed ready: Bool = true) -> UUID {
        let t = newTrack(s, named ?? Self.name(s)), ready = ready && named == nil
        commit(tr("Ajouter une piste"))
        pick = .track(t.id)
        if ready { arm(t.id) }
        return t.id
    }
    func disarm() { armed = [] }
    func removeTrack(_ id: UUID) { state.removeTrack(id); commit(tr("Supprimer la piste")) }

    private func source(_ id: UUID) -> Track.Source? { id == VideoEdit.main ? .image : state.track(id)?.source }
    /// Allume ou éteint l'enregistrement sur une piste. Une seule à la fois reçoit l'image, une seule le micro, une seule le son du Mac.
    func arm(_ id: UUID) {
        if armed.contains(id) { armed.remove(id); return }
        guard let s = source(id) else { return }
        armed = armed.filter { source($0) != s }.union([id])
    }

    /// Où ira un enregistrement.
    struct Take: Equatable {
        var home: UUID, at: Double
        /// Piste de l'image (ou `VideoEdit.main` : à la suite), du son du Mac et du micro.
        var image: UUID?, system: UUID?, mic: UUID?
    }
    var take: Take? {
        guard let home = current, !armed.isEmpty else { return nil }
        func on(_ s: Track.Source) -> UUID? { armed.first { source($0) == s } }
        let image = on(.image)
        return Take(home: home, at: image == VideoEdit.main ? state.filmLength : playback?.head.time ?? 0, image: image, system: on(.system), mic: on(.mic))
    }
    /// « Voix, Vidéo 2 »
    var target: String? {
        take.map { t in [t.image, t.system, t.mic].compactMap { $0 }.map { $0 == VideoEdit.main ? tr("à la suite de la vidéo") : state.track($0)?.name ?? "" }.joined(separator: ", ") }
    }

    /// Réglages pour cette prise : les pistes choisies décident des sons.
    func options(for t: Take?) -> RecordOptions {
        var o = options
        guard let t else { return o }
        o.system = t.system != nil || (t.image != nil && o.system)
        o.mic = t.mic != nil || (t.image != nil && o.mic)
        return o
    }

    /// Pose un enregistrement terminé sur ses pistes. `skip` : ce qui a été enregistré avant le départ de la lecture.
    func lay(_ t: Take, file: String, scale: CGFloat?, options o: RecordOptions, skip: Double = 0) async {
        let url = store.folder(t.home).appendingPathComponent(file)
        do {
            let m = t.image != nil ? try await VideoBuilder.inspect(url, scale: scale) : try await VideoBuilder.inspectSound(url)
            guard records.contains(where: { $0.id == t.home }) else { throw CocoaError(.fileNoSuchFile) }
            if current != t.home { open(t.home) }
            guard let i = records.firstIndex(where: { $0.id == t.home }) else { return }
            commit(tr("Modifier"))
            records[i].media.append(m)
            let start = min(max(0, skip), max(0, m.duration - VideoEdit.least))
            // L'ordre des sons dans le fichier : le Mac, puis le micro.
            let order = (o.system ? [t.system] : []) + (o.mic ? [t.mic] : [])
            let kept = order.indices.filter { order[$0] == nil }
            if t.image == VideoEdit.main {
                let c = Clip(media: m.id, start: start, end: m.duration, sounds: kept)
                state.clips.append(c)
                pick = .clip(c.id)
            } else if let id = t.image {
                let track = state.track(id) ?? newTrack(.image, Self.name(.image)) // supprimée pendant la prise
                let p = Piece(track: track.id, media: m.id, at: t.at, start: start, end: m.duration, sounds: kept, box: inset(m))
                state.lay(p)
                pick = .piece(p.id)
            }
            for (k, id) in order.enumerated() {
                guard let id else { continue }
                let s: Track.Source = id == t.mic ? .mic : .system
                let track = state.track(id) ?? newTrack(s, Self.name(s))
                let p = Piece(track: track.id, media: m.id, at: t.at, start: start, end: m.duration, sounds: [k])
                state.lay(p)
                if t.image == nil { pick = .piece(p.id) }
            }
            commit(tr("Enregistrer sur les pistes"))
        } catch { fail(tr("La prise n’a pas pu être posée dans le montage. Son fichier reste dans le dossier de OneShoot. \(error.localizedDescription)")) }
    }

    // MARK: Silences et images

    /// Cherche les silences du montage. Le son de chaque fichier n'est lu qu'une fois.
    func findSilences() async {
        guard let r = record else { return }
        let used = Set(state.clips.map(\.media) + state.pieces.map(\.media))
        for m in r.media where used.contains(m.id) && sounds[m.id] == nil {
            let w = await Waves.cached(store.url(m, of: r.id))
            guard !Task.isCancelled, current == r.id else { return }
            sounds[m.id] = w
        }
        let e = state, rule = silence, sounds = sounds, tracks = follows
        let found = await Task.detached { e.silences(sounds, rate: Waves.rate, rule, tracks: tracks) }.value
        guard !Task.isCancelled, current == r.id, state == e, silence == rule, follows == tracks else { return }
        quiet = found
    }
    /// Retire d'un coup les silences montrés dans la frise, ou les accélère.
    func removeSilences() {
        guard let quiet, state.cut(quiet, tracks: follows, hurry: hurry ? hurrySpeed : nil) else { return }
        commit(hurry ? tr("Accélérer les silences") : tr("Retirer les silences"))
    }

    /// Range dans la bibliothèque l'image montrée à ce moment, avec ses annotations et ses floutages.
    func snapshot(at t: Double) async {
        commit(tr("Modifier"))
        guard !importing, let r = record else { return }
        importing = true
        defer { importing = false }
        do {
            // Tout à la fin il n'y a plus d'image : on prend la dernière.
            let at = CMTime(seconds: max(0, min(t, r.edit.length - 0.02)), preferredTimescale: 600)
            let image = try await VideoBuilder.generator(VideoBuilder.build(r, store), largest: CGFloat(max(r.width, r.height))).image(at: at).image
            keep(image, r.media.first?.scale ?? 1, tr("\(r.title) à \(clock(t, tenths: true))"))
        } catch { fail(tr("L’image n’a pas pu être prise. \(error.localizedDescription)")) }
    }

    func detachSound(_ c: UUID) { if let p = state.detachSound(c) { pick = .piece(p); commit(tr("Détacher le son")) } }

    // MARK: Importation

    static let types: [UTType] = [.mpeg4Movie, .quickTimeMovie]

    static let sounds: [UTType] = [.mp3, .mpeg4Audio, .wav, .aiff]

    func chooseFile(sound: Bool = false) -> URL? {
        let p = NSOpenPanel()
        p.allowedContentTypes = sound ? Self.sounds + Self.types : Self.types
        p.message = sound ? tr("Choisissez un son : MP3, M4A, WAV, AIFF, ou une vidéo dont prendre le son") : tr("Choisissez une vidéo MP4 ou MOV")
        p.prompt = tr("Importer")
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
            fail(tr("« \(url.lastPathComponent) » n’a pas pu être importé. \(error.localizedDescription)"))
            return
        }
        await add(id, file: file, scale: nil, title: url.deletingPathExtension().lastPathComponent)
    }

    // MARK: Export

    /// `part` : seulement ce passage du montage.
    func export(_ id: UUID, _ format: VideoFormat, part: ClosedRange<Double>? = nil) {
        commit(tr("Modifier"))
        guard progress == nil, let r = records.first(where: { $0.id == id }) else { return }
        let p = NSSavePanel()
        p.allowedContentTypes = [format.type]
        p.nameFieldStringValue = Self.fileName(r.title)
        guard p.runModal() == .OK, let url = p.url else { return }
        export(id, format, part: part, to: url) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
    func export(_ id: UUID, _ format: VideoFormat, part: ClosedRange<Double>? = nil, to url: URL, done: @escaping () -> Void = {}) {
        guard progress == nil, let whole = records.first(where: { $0.id == id }) else { return }
        var r = whole
        if let part {
            guard let e = whole.edit.excerpt(part.lowerBound, part.upperBound) else { fail(tr("Ce passage est après la fin de la vidéo principale.")); return }
            r.edit = e
        }
        progress = 0
        let store = store
        exportTask = Task { [weak self] in
            do {
                try await VideoExport.write(r, store, format, to: url) { v in Task { @MainActor in if self?.progress != nil { self?.progress = v } } }
                self?.progress = nil
                done()
            } catch {
                self?.progress = nil
                if !Task.isCancelled { self?.fail(tr("L’export a échoué. \(error.localizedDescription)")) }
            }
        }
    }
    static func fileName(_ s: String) -> String { String(s.components(separatedBy: CharacterSet(charactersIn: "/:\\\n")).joined(separator: "-").prefix(120)) }

    /// Un fichier par passage, dans un dossier choisi.
    func exportPassages(_ id: UUID, _ format: VideoFormat, on track: UUID? = nil) {
        commit(tr("Modifier"))
        guard progress == nil else { return }
        let p = NSOpenPanel()
        p.canChooseFiles = false; p.canChooseDirectories = true; p.canCreateDirectories = true
        p.message = tr("Choisissez le dossier où écrire les passages")
        p.prompt = tr("Exporter ici")
        guard p.runModal() == .OK, let dir = p.url else { return }
        exportPassages(id, format, on: track, to: dir) { NSWorkspace.shared.activateFileViewerSelecting($0) }
    }
    func exportPassages(_ id: UUID, _ format: VideoFormat, on track: UUID? = nil, to dir: URL, done: @escaping ([URL]) -> Void = { _ in }) {
        guard progress == nil, let whole = records.first(where: { $0.id == id }) else { return }
        // Un passage après la fin de la vidéo principale n'a pas d'image à écrire.
        let parts = whole.edit.passages(on: track).compactMap { p in whole.edit.excerpt(p.from, p.to).map { (p.name, $0) } }
        guard !parts.isEmpty else { fail(tr("Ce passage est après la fin de la vidéo principale.")); return }
        progress = 0
        let store = store, count = Double(parts.count)
        exportTask = Task { [weak self] in
            var written: [URL] = []
            do {
                for (i, part) in parts.enumerated() {
                    try Task.checkCancellation()
                    var r = whole
                    r.edit = part.1
                    // Rien n'est remplacé dans le dossier : un nom déjà pris reçoit un numéro.
                    let base = Self.fileName("\(i < 9 ? "0" : "")\(i + 1) - \(part.0)"), ext = format == .gif ? "gif" : "mp4"
                    var url = dir.appendingPathComponent("\(base).\(ext)"), n = 2
                    while FileManager.default.fileExists(atPath: url.path) { url = dir.appendingPathComponent("\(base) \(n).\(ext)"); n += 1 }
                    try await VideoExport.write(r, store, format, to: url) { v in Task { @MainActor in if self?.progress != nil { self?.progress = (Double(i) + v) / count } } }
                    written.append(url)
                }
                self?.progress = nil
                done(written)
            } catch {
                self?.progress = nil
                if !Task.isCancelled { self?.fail(tr("L’export a échoué. \(error.localizedDescription)")) }
            }
        }
    }
    func cancelExport() { exportTask?.cancel() }
    /// Pour les tests.
    func finishExport() async { await exportTask?.value }
}
