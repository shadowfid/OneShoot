import AppKit
import OneShootCore
import UniformTypeIdentifiers

enum Tool: String, CaseIterable, Identifiable {
    case select, shape, arrow, text, callout, number, highlight, pixelate, crop, stamp, pen, loupe, fill
    var id: String { rawValue }

    var label: String {
        switch self {
        case .select: return tr("Sélection")
        case .shape: return tr("Formes")
        case .arrow: return tr("Flèche")
        case .text: return tr("Texte")
        case .callout: return tr("Bulle")
        case .number: return tr("Numéro")
        case .highlight: return tr("Surligneur")
        case .pixelate: return tr("Flouter")
        case .crop: return tr("Recadrer")
        case .stamp: return tr("Tampon")
        case .pen: return tr("Crayon")
        case .loupe: return tr("Loupe")
        case .fill: return tr("Remplir")
        }
    }
    var symbol: String {
        switch self {
        case .select: return "cursorarrow"
        case .shape: return "square.on.circle"
        case .arrow: return "arrow.up.right"
        case .text: return "textformat"
        case .callout: return "text.bubble"
        case .number: return "1.circle.fill"
        case .highlight: return "highlighter"
        case .pixelate: return "checkerboard.rectangle"
        case .crop: return "crop"
        case .stamp: return "seal"
        case .pen: return "scribble.variable"
        case .loupe: return "plus.magnifyingglass"
        case .fill: return "" // dessiné par Bucket
        }
    }
}

extension AnnotationKind {
    var tool: Tool { isShape ? .shape : Tool(rawValue: rawValue) ?? .select }
    /// Les formes partagent couleur, épaisseur et remplissage.
    /// Fait d'un trait dont l'épaisseur se règle.
    var isDrawn: Bool { isShape || self == .arrow || self == .pen || self == .loupe }
    var styleKey: AnnotationKind { isShape ? .rectangle : self }
}

enum BlurArea: String, Codable { case rectangle, oval, brush }

struct Style: Equatable, Codable {
    var color = RGBA.red
    var lineWidth: CGFloat = 4
    var fontSize: CGFloat = 20
    var filled = false
    var callout = CalloutStyle.bubble
    var blur = BlurMode.mosaic
    var area = BlurArea.rectangle
    var outside = false
    var strength: CGFloat = 0.4
    var dashed = false, tinted = false, rounded = false
    var arrow = ArrowStyle.classic
    var look = TextLook.label
    var font = FontStyle.system
    var stamp = Stamp.words(tr("Validé"))
    var opacity: CGFloat = 1
    var tilted = true
    var badge = Badge.disc
    var family: String?
    var bold = true, italic = false, underline = false, strike = false
    var align: TextAlign?
    var zoom: CGFloat = 2
}

extension Style {
    /// Un style enregistré par une version plus ancienne n'a pas tous les réglages : les absents gardent leur valeur d'origine.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        func read<T: Decodable>(_ key: CodingKeys, _ into: inout T) throws { if let v = try c.decodeIfPresent(T.self, forKey: key) { into = v } }
        try read(.color, &color); try read(.lineWidth, &lineWidth); try read(.fontSize, &fontSize); try read(.filled, &filled)
        try read(.callout, &callout); try read(.blur, &blur); try read(.area, &area); try read(.outside, &outside); try read(.strength, &strength)
        try read(.dashed, &dashed); try read(.tinted, &tinted); try read(.rounded, &rounded)
        try read(.arrow, &arrow); try read(.look, &look); try read(.font, &font)
        try read(.stamp, &stamp); try read(.opacity, &opacity); try read(.tilted, &tilted); try read(.badge, &badge); try read(.zoom, &zoom)
        try read(.bold, &bold); try read(.italic, &italic); try read(.underline, &underline); try read(.strike, &strike)
        family = try c.decodeIfPresent(String.self, forKey: .family); align = try c.decodeIfPresent(TextAlign.self, forKey: .align)
    }

    init(_ a: Annotation) {
        self.init(color: a.color, lineWidth: a.lineWidth, fontSize: a.fontSize, filled: a.filled,
                  callout: a.callout, blur: a.blur, area: a.points.isEmpty || a.kind != .pixelate ? (a.oval ? .oval : .rectangle) : .brush, outside: a.outside, strength: a.strength,
                  dashed: a.dashed, tinted: a.tinted, rounded: a.rounded, arrow: a.arrow, look: a.look, font: a.fontStyle,
                  stamp: a.stamp ?? .words(tr("Validé")), opacity: a.opacity, tilted: a.tilted, badge: a.badge,
                  family: a.family, bold: a.bold, italic: a.italic, underline: a.underline, strike: a.strike, align: a.align, zoom: a.zoom)
    }

    /// Style pris sur un élément `kind` et posé sur `a`. Entre deux sortes d'éléments, seul ce qu'elles ont en commun passe.
    /// Le contenu d'un tampon et la zone d'un floutage ne changent jamais.
    func pasted(on a: Annotation, from kind: AnnotationKind) -> Annotation {
        let own = Style(a)
        var s = own
        if kind.styleKey == a.kind.styleKey {
            s = self
            s.stamp = own.stamp; s.tilted = own.tilted; s.area = own.area
            if kind == .fill { s.strength = own.strength; s.outside = own.outside } // la forme déjà remplie ne change pas
            if kind == .pixelate, area != .brush || own.area != .brush { s.lineWidth = own.lineWidth } // la taille du pinceau
        } else {
            s.color = color
            if kind != .pixelate { s.opacity = opacity }
            if kind.isDrawn, a.kind.isDrawn { s.lineWidth = lineWidth }
            if kind.isWritten, a.kind.isWritten {
                s.fontSize = fontSize; s.font = font; s.family = family; s.align = align
                s.bold = bold; s.italic = italic; s.underline = underline; s.strike = strike
            }
        }
        return s.applied(to: a)
    }

    func applied(to a: Annotation) -> Annotation {
        var a = a
        a.color = color; a.lineWidth = lineWidth; a.fontSize = fontSize; a.filled = filled
        a.callout = callout; a.blur = blur; a.oval = area == .oval; a.outside = outside; a.strength = strength
        a.dashed = dashed; a.tinted = tinted; a.rounded = rounded; a.arrow = arrow; a.look = look; a.fontStyle = font
        a.family = family; a.bold = bold; a.italic = italic; a.underline = underline; a.strike = strike; a.align = align; a.zoom = zoom
        if a.kind != .pixelate { a.opacity = opacity }
        if a.kind == .stamp {
            let side = a.stampSide, center = CGPoint(x: a.frame.midX, y: a.frame.midY), changed = a.stamp != stamp || a.tilted != tilted
            a.stamp = stamp; a.tilted = tilted; a.badge = badge
            if changed, side > 0 { a = a.stamped(at: center, side: side) } // un autre contenu a d'autres proportions
        }
        return a
    }
}

@MainActor
final class AppModel: ObservableObject {
    enum Tab { case library, editor, videos }

    let store: CaptureStore
    let undo = UndoManager()
    @Published var tab = Tab.library
    @Published private(set) var captures: [CaptureRecord]
    @Published private(set) var current: UUID? { didSet { if zone != nil { zone = nil } } }
    /// Zone tracée avec l'outil Sélection : « Copier » ne prend qu'elle.
    @Published private(set) var zone: CGRect?
    @Published private(set) var image: CGImage?
    /// État affiché ; il devient définitif (et annulable) à l'appel de `commit`.
    @Published var state = EditState()
    @Published var selection: UUID? { didSet { if !group.isEmpty { group = [] } } }
    /// Au moins deux éléments choisis ensemble ; `selection` est alors vide.
    @Published private(set) var group: Set<UUID> = []
    @Published var pendingCrop: CGRect?
    /// Choix d'une bande à retirer, dans l'outil Recadrer : hauteurs de début et de fin.
    @Published private(set) var cutting = false
    /// Pipette en main : le prochain clic relève la couleur sous le pointeur.
    @Published private(set) var picking = false
    /// Dernière couleur relevée.
    @Published private(set) var pickedColor: RGBA?
    /// Codes lus dans la capture ouverte.
    @Published private(set) var codes: [ReadCode] = []
    @Published var band: ClosedRange<CGFloat>?
    /// Espace montré pendant le réglage de la feuille : elle et de la place autour.
    @Published private(set) var workspace = CGRect.zero
    @Published private(set) var tool = Tool.shape
    @Published private(set) var shape = AnnotationKind.rectangle
    @Published private var styles: [AnnotationKind: Style] = [
        .highlight: Style(color: .yellow), .callout: Style(fontSize: 16), .pixelate: Style(color: .black, lineWidth: 32),
        .stamp: Style(color: .green), .loupe: Style(lineWidth: 3), .fill: Style(color: .orange, strength: 0.15)]
    @Published private(set) var logos: [Logo] = []
    /// Tampons importés.
    @Published private(set) var stampFiles: [StampFile] = []
    @Published private(set) var importing = false
    /// Le widget de capture est à l'écran.
    @Published var widgetOpen = false
    /// Style copié, avec la sorte d'élément d'où il vient ; il reste d'une capture à l'autre.
    @Published private(set) var copiedStyle: (Style, AnnotationKind)?
    /// Taille du dernier tampon réglé à la main : le suivant la reprend.
    var stampSide: CGFloat?
    /// Taille de la dernière loupe réglée à la main.
    var loupeSide: CGFloat?
    @Published var error: String?
    /// Information à montrer, sans gravité.
    @Published var notice: String?
    /// Images choisies dans la bibliothèque, tant qu'elle est affichée.
    @Published var chosen: Set<UUID> = []
    /// Avancement d'une copie ou d'un export de plusieurs images.
    @Published private(set) var work: String?
    private var workTask: Task<Void, Never>?
    /// Dossier temporaire des images copiées ensemble.
    private var copied: URL?
    /// Texte des captures déjà lues.
    @Published private(set) var texts: [UUID: String] = [:]
    @Published private(set) var reading = false
    private var readingTask: Task<Void, Never>?
    private var lineCache: (id: UUID, lines: [CGRect])?
    /// Capture dont on demande s'il faut effacer l'original pour de bon.
    @Published var erasing: UUID?
    /// Âge choisi pour le nettoyage, en jours, tant qu'il attend la réponse de l'utilisateur.
    @Published var askedDays: Int?
    /// Les captures plus vieilles vont à la corbeille ; zéro : jamais.
    @Published private(set) var keepDays: Int { didSet { defaults.set(keepDays, forKey: "garderJours") } }
    /// Met un dossier de capture à la corbeille ; les essais le remplacent pour ne pas remplir celle de l'utilisateur.
    var bin: (UUID) throws -> Void
    @Published var needsPermission = false
    /// Fixé à l'ouverture : le refus peut venir d'un ancien accord.
    var askedBefore = false
    func refused() {
        defaults.set(true, forKey: ScreenPermission.askedKey)
        needsPermission = true
    }
    @Published var needsRelaunch = false
    @Published var timer: CaptureTimer { didSet { timer.save(defaults) } }
    /// Copie l'image dès qu'elle est prise.
    @Published var autoCopy: Bool { didSet { defaults.set(autoCopy, forKey: "copieAuto") } }
    /// Copie le texte lu dans l'image, à la place de l'image.
    @Published var copiesText: Bool { didSet { defaults.set(copiesText, forKey: "copieTexte") } }
    var copies: Copies {
        get { copiesText ? .text : autoCopy ? .image : .none }
        set { copiesText = newValue == .text; if newValue != .text { autoCopy = newValue == .image } }
    }
    /// Sorte de capture lancée par le panneau de la barre de menus.
    @Published var mode: CaptureMode { didSet { defaults.set(mode.rawValue, forKey: "modeCapture") } }
    /// Fond posé d'office sur chaque nouvelle capture.
    @Published var effect: Backdrop.Tint? { didSet { defaults.set(effect?.rawValue, forKey: "fondCapture") } }
    @Published private(set) var presets: [Preset] { didSet { defaults.set(try? JSONEncoder().encode(presets), forKey: "prereglages") } }
    /// Réglages de capture en cours.
    var recipe: Recipe {
        get { Recipe(mode: mode, vignette: useVignette, pointer: showPointer, copies: copies, timer: timer, backdrop: effect) }
        set { mode = newValue.mode; useVignette = newValue.vignette; showPointer = newValue.pointer; copies = newValue.copies; timer = newValue.timer; effect = newValue.backdrop }
    }
    /// OneShoot est dans les captures, au lieu de s'effacer.
    @Published var includeSelf: Bool { didSet { defaults.set(includeSelf, forKey: "inclureOneShoot") } }
    /// Le pointeur de la souris est posé sur la capture, là où il était.
    @Published var showPointer: Bool { didSet { defaults.set(showPointer, forKey: "pointeur") } }
    /// Toutes les rangées de symboles sont montrées dans l'outil Tampon.
    @Published var allMarks: Bool { didSet { defaults.set(allMarks, forKey: "tousLesSymboles") } }
    @Published var useVignette: Bool { didSet { defaults.set(useVignette, forKey: "vignette") } }
    /// Le surligneur se cale sur les lignes de texte.
    @Published var followText: Bool { didSet { defaults.set(followText, forKey: "surligneurTexte") } }
    /// Mire affichée pendant le choix d'une zone.
    @Published var reticle: Reticle { didSet { reticle.save(defaults) } }
    let shortcuts: Shortcuts
    let videos: VideoModel
    /// Outil survolé dans la barre : son infobulle s'affiche.
    @Published var hinted: Tool?
    let defaults: UserDefaults
    /// Styles enregistrés par l'utilisateur, rangés par outil.
    @Published private(set) var myStyles: [String: [Style]] { didSet { defaults.set(try? JSONEncoder().encode(myStyles), forKey: Self.stylesKey) } }
    private static let stylesKey = "mesStyles"
    static let maxStyles = 8

    private var committed = EditState()
    /// Renseignés par le canevas.
    var endTextEditing: () -> Void = {}
    /// Change l'allure du texte en cours de saisie, sans la terminer. Renvoie le texte ainsi habillé.
    var restyleWriting: (Style) -> Annotation? = { _ in nil }
    /// Texte, bulle ou numéro en cours de saisie : les réglages le concernent.
    @Published var writing: Annotation?
    var zoom: (ZoomAction) -> Void = { _ in }
    enum ZoomAction { case fit, actual, zoomIn, zoomOut }

    let pasteboard: NSPasteboard

    /// Le presse-papiers est toujours donné : un essai ne doit jamais écrire dans celui de l'utilisateur.
    let updater: Updater
    /// Langue de l'interface. Les panneaux de macOS (ouvrir, enregistrer) la suivent à la prochaine ouverture.
    @Published var language = Language.current {
        didSet {
            guard language != oldValue else { return }
            endTextEditing(); videos.commit(tr("Modifier"))
            Language.current = language
            defaults.set(language.rawValue, forKey: "langue"); defaults.set([language.rawValue], forKey: "AppleLanguages")
            relabel()
        }
    }
    /// Refait les menus dans la nouvelle langue.
    var relabel: () -> Void = {}

    init(store: CaptureStore, defaults: UserDefaults = .standard, pasteboard: NSPasteboard) {
        self.pasteboard = pasteboard
        self.store = store
        self.defaults = defaults
        bin = { try store.trash($0) }
        keepDays = defaults.integer(forKey: "garderJours")
        shortcuts = Shortcuts(defaults: defaults)
        videos = VideoModel(store: VideoStore(root: store.root.appendingPathComponent("videos", isDirectory: true)), defaults: defaults)
        updater = Updater(defaults: defaults)
        timer = CaptureTimer.saved(defaults)
        reticle = Reticle.saved(defaults)
        showPointer = defaults.bool(forKey: "pointeur")
        useVignette = defaults.bool(forKey: "vignette")
        allMarks = defaults.bool(forKey: "tousLesSymboles")
        copiesText = defaults.bool(forKey: "copieTexte")
        mode = defaults.string(forKey: "modeCapture").flatMap(CaptureMode.init) ?? .interactive
        effect = defaults.string(forKey: "fondCapture").flatMap(Backdrop.Tint.init)
        presets = defaults.data(forKey: "prereglages").flatMap { try? JSONDecoder().decode([Preset].self, from: $0) } ?? Preset.starters
        includeSelf = defaults.bool(forKey: "inclureOneShoot")
        followText = defaults.object(forKey: "surligneurTexte") as? Bool ?? true
        autoCopy = defaults.object(forKey: "copieAuto") as? Bool ?? true // allumée tant qu'on ne l'a pas éteinte
        myStyles = defaults.data(forKey: Self.stylesKey).flatMap { try? JSONDecoder().decode([String: [Style]].self, from: $0) } ?? [:]
        captures = store.load()
        logos = store.logos()
        stampFiles = store.stamps()
        undo.levelsOfUndo = 200
        videos.fail = { [weak self] in self?.error = $0 }
        updater.fail = { [weak self] in self?.error = $0 }
        updater.tell = { [weak self] in self?.notice = $0 }
        updater.busy = { [weak self] in self.map { $0.videos.recording || $0.videos.importing || $0.videos.progress != nil } ?? false }
        videos.captures = { [weak self] in self?.captures.sorted { $0.createdAt > $1.createdAt }.prefix(12).map { ($0.id, $0.title) } ?? [] }
        videos.picture = { [weak self] id in self?.rendered(id).map { ($0.0, $0.1.scale) } }
        videos.keep = { [weak self] i, k, title in self?.add(image: i, scale: k, title: title) }
        readTexts()
    }

    /// Serveur MCP, pour les assistants.
    private(set) lazy var assistant = Assistant(model: self, defaults: defaults)

    var record: CaptureRecord? { captures.first { $0.id == current } }
    var scale: CGFloat { record?.scale ?? 2 }
    /// Partie visible hors réglage : l'image, recadrée ou agrandie.
    var sheet: CGRect { state.crop ?? fullRect }
    /// Ce qui est exporté : la feuille et la marge de son fond.
    var outer: CGRect { state.outer(fullRect.size) }
    var fullRect: CGRect { CGRect(origin: .zero, size: record?.size ?? .zero) }
    var selected: Annotation? { state.annotations.first { $0.id == selection } }
    /// Tout ce qui est choisi, un élément ou plusieurs.
    var picked: [Annotation] { state.annotations.filter { $0.id == selection || group.contains($0.id) } }

    func choose(_ ids: Set<UUID>) {
        selection = ids.count == 1 ? ids.first : nil
        if ids.count > 1 { group = ids }
    }
    /// Ajoute un élément au choix, ou l'en retire.
    func toggle(_ id: UUID) { choose(Set(picked.map(\.id)).symmetricDifference([id])) }
    func chooseAll() {
        guard !state.annotations.isEmpty else { return }
        pick(.select)
        choose(Set(state.annotations.map(\.id)))
    }

    func arrange(_ how: Arrange) {
        let list = picked.filter { !$0.isFixed }
        guard list.count >= how.minimum else { return }
        for (a, d) in zip(list, how.moves(list.map(\.frame))) { update(a.moved(dx: d.dx, dy: d.dy)) }
        commit(how.minimum == 3 ? tr("Répartir") : tr("Aligner"))
    }
    /// Opacité commune des éléments choisis ; un floutage reste toujours opaque.
    var groupOpacity: CGFloat { picked.first { $0.kind != .pixelate }?.opacity ?? 1 }
    func setGroupOpacity(_ v: CGFloat) { for var a in picked where a.kind != .pixelate { a.opacity = v; update(a) } }
    func colorGroup(_ c: RGBA) {
        for var a in picked { a.color = c; update(a) }
        commit(tr("Changer la couleur"))
    }

    // MARK: Bibliothèque

    func add(image: CGImage, scale: CGFloat, title: String, annotations: [Annotation] = [], state: EditState? = nil, pointer: Annotation? = nil, recipe: Recipe? = nil) {
        do {
            var rec = try store.add(image: image, scale: scale, title: title, annotations: annotations + [pointer].compactMap { $0 })
            if let state { rec.state = state; try store.save(rec) }
            if let t = recipe?.backdrop { rec.state.backdrop = Backdrop(tint: t); try store.save(rec) }
            captures.insert(rec, at: 0)
            open(rec.id)
            if annotations.isEmpty, state == nil { // un montage n'est pas une nouvelle prise
                switch recipe?.copies ?? copies {
                case .none: break
                case .image: copy()
                case .text: copyText(rec.id)
                }
            }
            readTexts()
            cleanUp()
        } catch { self.error = tr("La capture n’a pas pu être enregistrée. \(error.localizedDescription)") }
    }

    func open(_ id: UUID) {
        endTextEditing()
        tab = .editor
        guard id != current, let rec = captures.first(where: { $0.id == id }) else { return }
        guard let img = store.original(id) else {
            error = tr("L’image de cette capture est introuvable ou illisible.")
            return
        }
        undo.removeAllActions()
        selection = nil
        lastNumber = nil
        stampSide = nil; loupeSide = nil
        pendingCrop = nil
        stopCut()
        stopPicking()
        store.dropUnusedPictures(rec) // plus rien à annuler ici : les images enlevées ne reviendront pas
        current = id
        committed = rec.state
        state = rec.state
        image = img
        codes = []
        if tool == .crop { tool = .select }
    }

    func delete(_ id: UUID) {
        do { try bin(id) } catch {
            self.error = tr("La capture n’a pas pu être mise à la corbeille. \(error.localizedDescription)")
            return
        }
        captures.removeAll { $0.id == id }
        texts[id] = nil
        guard id == current else { return }
        stopCut()
        stopPicking()
        undo.removeAllActions()
        current = nil; image = nil; selection = nil; pendingCrop = nil
        state = EditState(); committed = state
        if let next = captures.first, tab == .editor { open(next.id) } else { tab = .library }
    }

    func delete(_ ids: Set<UUID>) { ids.forEach { delete($0) } }

    func rename(_ id: UUID, to title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let i = captures.firstIndex(where: { $0.id == id }) else { return }
        captures[i].title = t
        save(captures[i])
    }

    func toggleFavorite(_ id: UUID) {
        guard let i = captures.firstIndex(where: { $0.id == id }) else { return }
        captures[i].favorite = captures[i].isFavorite ? nil : true
        save(captures[i])
    }

    // MARK: Confidentialité

    func hides(_ rec: CaptureRecord) -> Bool { (rec.id == current ? state : rec.state).hidesSomething(size: rec.size) }

    func askErase(_ id: UUID) {
        endTextEditing()
        guard let rec = captures.first(where: { $0.id == id }), hides(rec) else { return }
        erasing = id
    }

    /// Efface pour de bon ce qui est flouté ou recadré dans l'original. Rien ne permet de revenir en arrière.
    func eraseOriginal(_ id: UUID) async {
        endTextEditing()
        if id == current, tool == .crop { pick(.select) } // garde la feuille réglée
        // Une lecture en cours porte sur l'ancienne image : son texte ne doit pas être écrit après coup.
        while let t = readingTask { await t.value; if readingTask == t { break } }
        guard !reading else { notice = tr("OneShoot lit encore l’image. Réessayez dans un instant."); return }
        guard let i = captures.firstIndex(where: { $0.id == id }), hides(captures[i]) else { return }
        if id == current { captures[i].state = state }
        do { captures[i] = try store.eraseHidden(captures[i]) } catch {
            self.error = tr("L’original n’a pas pu être effacé. Rien n’a changé. \(error.localizedDescription)")
            return
        }
        texts[id] = nil
        if lineCache?.id == id { lineCache = nil }
        if id == current { // l'annulation ramènerait des floutages sur une image qui n'en a plus besoin
            let place = tab
            current = nil
            open(id)
            tab = place
        }
        readTexts()
        notice = tr("Ce qui était caché est effacé de cette capture. Les copies déjà exportées et vos sauvegardes ne changent pas.")
    }

    /// Choisit l'âge du nettoyage. S'il faut mettre des captures à la corbeille tout de suite, on demande d'abord.
    func setKeepDays(_ days: Int) {
        if old(days).isEmpty { keepDays = days } else { askedDays = days }
    }
    func confirmKeepDays(_ days: Int) { keepDays = days; cleanUp() }
    /// Captures que ce réglage enverrait à la corbeille ; jamais celle qui est ouverte.
    func old(_ days: Int) -> [CaptureRecord] { Cleanup.old(captures, days: days).filter { $0.id != current } }
    func cleanUp() { delete(Set(old(keepDays).map(\.id))) }

    // MARK: Dossiers

    /// Dossiers de la bibliothèque, dans l'ordre alphabétique.
    var folders: [String] { Set(captures.compactMap(\.project)).sorted { $0.localizedStandardCompare($1) == .orderedAscending } }

    /// Range les captures dans un dossier, ou les en sort avec `nil`.
    func file(_ ids: Set<UUID>, in name: String?) {
        var to = name.map { String($0.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(60)) }
        if to?.isEmpty == true { return }
        // « devis koné » rejoint « Devis Koné » au lieu de créer un dossier presque pareil.
        if let t = to, let same = folders.first(where: { $0.compare(t, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) { to = same }
        for i in captures.indices where ids.contains(captures[i].id) && captures[i].project != to {
            captures[i].project = to
            save(captures[i])
        }
    }

    /// Renomme un dossier. Le nom d'un autre dossier les réunit ; `nil` retire le dossier et garde ses captures.
    func renameFolder(_ old: String, to new: String?) {
        let ids = Set(captures.filter { $0.project == old }.map(\.id))
        if let new, new.compare(old, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame {
            // Seuls les accents ou les majuscules changent : `file` garderait l'ancien nom.
            let t = new.trimmingCharacters(in: .whitespaces)
            for i in captures.indices where ids.contains(captures[i].id) { captures[i].project = t; save(captures[i]) }
        } else { file(ids, in: new) }
    }

    // MARK: Texte des images

    /// Lit en arrière-plan, une par une, les captures qui ne l'ont pas encore été.
    private func readTexts() {
        let before = readingTask, store = store
        readingTask = Task { [weak self] in
            await before?.value
            while let self, let rec = self.captures.first(where: { self.texts[$0.id] == nil }) {
                let r = await Task.detached(priority: .utility) { store.read(rec) }.value
                // Une capture posée a pu bouger pendant la lecture : on recommence alors avec sa nouvelle place.
                if let now = self.captures.first(where: { $0.id == rec.id }), now.state.pictures == rec.state.pictures { self.texts[rec.id] = r?.text ?? "" }
            }
        }
    }
    private var rereading: Task<Void, Never>?
    /// Une capture posée a changé : le texte est relu un peu plus tard, pas à chaque mouvement.
    private func rereadSoon(_ id: UUID) {
        lineCache = nil
        rereading?.cancel()
        rereading = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self else { return }
            self.texts[id] = nil
            self.readTexts()
        }
    }
    /// Lignes de texte de la capture ouverte ; vide tant qu'elle n'est pas lue.
    func textLines() -> [CGRect] {
        guard let id = current else { return [] }
        if let l = lineCache, l.id == id { return l.lines }
        guard let rec = record, let r = store.reading(rec) else { return [] }
        let lines = r.lines.map(\.box)
        lineCache = (id, lines)
        return lines
    }

    private var codeTask: Task<Void, Never>?
    /// Pour les tests : attend la fin de la lecture.
    func finishReading() async { await readingTask?.value }

    func matches(_ rec: CaptureRecord, _ q: String) -> Bool {
        rec.title.localizedStandardContains(q) || texts[rec.id]?.localizedStandardContains(q) == true || rec.note?.localizedStandardContains(q) == true
            || rec.project?.localizedStandardContains(q) == true
    }

    private func withReading(_ id: UUID?, _ use: @escaping (Reading, CaptureRecord) -> Void) {
        guard !reading, let rec = captures.first(where: { $0.id == id }) else { return }
        reading = true
        let store = store
        Task {
            let r = await Task.detached(priority: .userInitiated) { store.read(rec) }.value
            reading = false
            guard let r else { error = tr("Le texte de cette capture n’a pas pu être lu."); return }
            // L'état a pu changer pendant la lecture.
            if let now = captures.first(where: { $0.id == rec.id }) { use(r, now) }
        }
    }

    /// Avec une zone tracée, seul son texte est copié.
    func copyText(_ id: UUID? = nil) {
        endTextEditing()
        let area = id == nil ? zone : nil
        withReading(id ?? current) { [weak self] r, rec in
            let text = r.visibleText(rec.state, in: area)
            guard !text.isEmpty else { self?.notice = area == nil ? tr("Aucun texte n’a été trouvé dans cette capture.") : tr("Aucun texte n’a été trouvé dans cette zone."); return }
            self?.pasteboard.clearContents()
            self?.pasteboard.setString(text, forType: .string)
            let n = text.split(separator: "\n").count
            self?.notice = n == 1 ? tr("1 ligne de texte copiée.") : tr("\(n) lignes de texte copiées.")
        }
    }

    /// Copie le texte en lignes et colonnes, à coller dans Numbers ou Excel.
    func copyTable() {
        endTextEditing()
        let area = zone
        withReading(current) { [weak self] r, rec in
            guard let t = r.table(rec.state, in: area) else { self?.notice = tr("Aucun tableau n’a été trouvé. Tracez un cadre autour du tableau, sans son titre, puis recommencez."); return }
            self?.copyText(t.map { $0.joined(separator: "\t") }.joined(separator: "\n"))
            self?.notice = tr("Tableau copié : \(t.count) lignes, \(t[0].count) colonnes. Collez-le dans Numbers ou Excel.")
        }
    }

    /// Floute les e-mails, téléphones, IBAN et numéros de carte, avec le mode choisi dans l'outil Flouter.
    func blurSensitive() {
        endTextEditing()
        withReading(current) { [weak self] r, rec in
            guard let self, rec.id == self.current else { return }
            self.addBlurs(r.sensitive)
        }
    }

    func addBlurs(_ boxes: [CGRect]) {
        let blurs = state.annotations.filter { $0.kind == .pixelate && !$0.outside && $0.blur != .shade }
        let new = boxes.filter { b in !blurs.contains { $0.frame.contains(b.insetBy(dx: 2, dy: 2)) } }
        guard !new.isEmpty else {
            notice = boxes.isEmpty ? tr("Aucun e-mail, téléphone, IBAN ou numéro de carte n’a été trouvé. Regardez tout de même l’image avant de l’envoyer.")
                : tr("Les données trouvées sont déjà floutées.")
            return
        }
        var s = style(for: .pixelate)
        s.area = .rectangle; s.outside = false
        if s.blur == .shade { s.blur = .solid } // une ombre ne cache rien
        state.annotations += new.map { s.applied(to: Annotation(kind: .pixelate, start: $0.origin, end: CGPoint(x: $0.maxX, y: $0.maxY))) }
        selection = nil
        commit(tr("Flouter les données"))
        notice = (new.count == 1 ? tr("1 donnée floutée.") : tr("\(new.count) données floutées.")) + tr(" Vérifiez l’image avant de l’envoyer : la lecture peut en manquer.")
    }

    private func save(_ rec: CaptureRecord) {
        do { try store.save(rec) } catch {
            self.error = tr("Les modifications n’ont pas pu être enregistrées. \(error.localizedDescription)")
        }
    }

    // MARK: Édition

    func commit(_ name: String) {
        guard state != committed else { return }
        let old = committed
        undo.registerUndo(withTarget: self) { m in
            MainActor.assumeIsolated {
                m.state = old
                m.commit(name)
            }
        }
        undo.setActionName(name)
        committed = state
        if old.pictures != state.pictures, let id = current { rereadSoon(id) }
        if !group.isEmpty {
            let left = Set(picked.map(\.id))
            if left != group { choose(left) }
        } else if selection != nil, selected == nil { selection = nil }
        guard let i = captures.firstIndex(where: { $0.id == current }) else { return }
        captures[i].state = state
        save(captures[i])
    }

    func pick(_ t: Tool) {
        endTextEditing()
        stopCut()
        stopPicking()
        if tool == .crop, t != .crop { keepSheet() } // changer d'outil garde la feuille réglée ; ⌘Z l'annule
        tool = t
        if zone != nil { zone = nil }
        if t != .select { selection = nil }
        pendingCrop = t == .crop ? sheet : nil
        if t == .crop { makeRoom(around: sheet) }
    }

    /// Lance l'action d'un raccourci. `false` si elle n'a pas de sens ici : la touche garde alors son effet habituel.
    func perform(_ c: Command) -> Bool {
        let editing = tab == .editor && current != nil
        switch c {
        case .captureRegion, .captureScreen, .captureAgain, .captureScroll, .captureSelf, .record, .preset: return false
        case _ where tab == .videos: return false
        case .export: guard current != nil || !targets.isEmpty else { return false }; export()
        case .copyText: guard current != nil else { return false }; copyText()
        case .pin: guard current != nil else { return false }; pin()
        case .readCodes: guard editing else { return false }; readCodes()
        case _ where !editing: return false
        case .tool(let t): pick(t)
        case .duplicate: duplicateSelection()
        case .copyItem: guard canCopyItems else { return false }; copyItems()
        case .copyStyle: guard selected != nil else { return false }; copyStyle()
        case .pasteStyle: guard canPasteStyle else { return false }; pasteStyle()
        case .front: reorder(front: true)
        case .back: reorder(front: false)
        case .bold, .italic, .underline:
            guard styledKind?.isWritten == true else { return false }
            var s = style
            switch c { case .bold: s.bold.toggle(); case .italic: s.italic.toggle(); default: s.underline.toggle() }
            setStyle(s)
        case .pickColor: togglePicking()
        case .fit: zoom(.fit)
        case .actual: zoom(.actual)
        }
        return true
    }

    func applyCrop() { pick(.select) }

    /// Garde la zone tracée ; un simple clic, donc un cadre minuscule, n'en laisse aucune.
    func setZone(_ r: CGRect?) {
        let r = r.map { $0.intersection(outer) }.flatMap { $0.width >= 4 && $0.height >= 4 ? $0 : nil }
        if zone != r { zone = r }
    }
    /// Cache la zone, ou l'entoure, avec les derniers réglages de cet outil.
    func markZone(_ kind: AnnotationKind) {
        guard let z = zone else { return }
        endTextEditing()
        var a = style(for: kind).applied(to: Annotation(kind: kind, start: z.origin, end: CGPoint(x: z.maxX, y: z.maxY)))
        if kind == .pixelate { a.oval = false; a.outside = false } // c'est cette zone-là qu'on cache, tout entière
        zone = nil
        state.annotations.append(a)
        selection = a.id
        commit(kind == .pixelate ? tr("Flouter la zone") : tr("Encadrer la zone"))
    }
    /// Ne garde de la capture que la zone tracée ; ⌘Z revient en arrière.
    func cropToZone() {
        guard let z = zone?.intersection(sheet).integral.intersection(sheet), z.width >= 4, z.height >= 4 else { return }
        endTextEditing()
        zone = nil
        state.crop = z == fullRect ? nil : z
        commit(tr("Recadrer"))
    }
    /// Pixels de la zone dans l'image rendue, dont l'origine est le coin de la feuille et de son fond.
    private func cut(_ img: CGImage, _ rec: CaptureRecord) -> CGImage? {
        guard let zone else { return nil }
        let o = outer, k = rec.scale, x = (o.minX * k).rounded(.down), y = (o.minY * k).rounded(.down)
        let px = CGRect(x: (zone.minX * k).rounded() - x, y: (zone.minY * k).rounded() - y, width: (zone.width * k).rounded(), height: (zone.height * k).rounded())
        return img.cropping(to: px)
    }

    /// La saisie en cours, la sélection et l'outil restent : la couleur leur est destinée.
    func togglePicking() {
        guard image != nil, tool != .crop else { return }
        picking.toggle()
    }
    func stopPicking() { if picking { picking = false } }

    func sample(at p: CGPoint, side: Int) -> Sample? {
        guard let image, let rec = record else { return nil }
        return Sample.around(p, side: side, image: image, scale: rec.scale, state: state)
    }
    /// Donne la couleur sous `p` à ce qui est choisi, ou à l'outil. Hors de la feuille, la pipette reste en main.
    func pickColor(at p: CGPoint) {
        guard let c = sample(at: p, side: 1)?.color else { return }
        stopPicking()
        pickedColor = c
        if !group.isEmpty { colorGroup(c); return }
        guard styledKind != nil else { return }
        var s = style
        s.color = c
        setStyle(s)
    }
    func copyText(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// Lit les QR codes et codes-barres visibles : un code flouté ou hors de la feuille n'est pas lu.
    func readCodes() {
        endTextEditing()
        guard !reading, let image, let rec = record else { return }
        reading = true
        codes = []
        let state = state
        codeTask = Task {
            let found = await Task.detached(priority: .userInitiated) {
                Renderer.render(image: image, scale: rec.scale, state: state).flatMap { try? ReadCode.find(in: $0) }
            }.value
            reading = false
            guard rec.id == current else { return }
            guard let found else { error = tr("Cette capture n’a pas pu être lue."); return }
            if found.isEmpty { notice = tr("Aucun QR code ni code-barres n’a été trouvé dans cette capture.") }
            codes = found
            if !found.isEmpty, tool != .select || selected != nil { pick(.select); selection = nil } // le résultat s'affiche là
        }
    }
    /// Pour les tests : attend la fin de la lecture des codes.
    func finishCodes() async { await codeTask?.value }

    func startCut() { guard tool == .crop else { return }; cutting = true; band = nil }
    func stopCut() { if cutting || band != nil { cutting = false; band = nil } }
    /// Crée une capture sans la bande choisie. Celle de départ ne change pas.
    func cutBand() {
        guard let band, let image, let rec = record else { return }
        var from = state
        // La feuille en cours de réglage sert à la nouvelle capture.
        if let c = pendingCrop { from.crop = c == fullRect ? nil : c }
        guard let r = Cut.band(image: image, scale: rec.scale, state: from, from: band.lowerBound, to: band.upperBound) else {
            error = tr("Il ne resterait presque rien de l’image. Choisissez une bande moins haute.")
            return
        }
        state.paper = committed.paper // la couleur essayée sur la feuille ne reste pas sur la capture de départ
        add(image: r.image, scale: rec.scale, title: tr("\(rec.title) – raccourcie"), state: r.state)
        if let p = rec.project, let id = current { file([id], in: p) }
        notice = tr("Bande retirée dans une nouvelle capture. Celle de départ reste entière dans la bibliothèque.")
    }

    private func keepSheet() {
        guard let c = pendingCrop?.intersection(limit), c.width >= 4, c.height >= 4 else { return }
        state.crop = c == fullRect ? nil : c
        commit(fullRect.contains(c) ? tr("Recadrer") : tr("Agrandir la feuille"))
    }

    func resetCrop() { pendingCrop = fullRect; makeRoom(around: fullRect) }

    /// La feuille ne dépasse pas l'image de plus d'une fois sa taille de chaque côté.
    private var limit: CGRect { fullRect.insetBy(dx: -max(fullRect.width, 400), dy: -max(fullRect.height, 400)) }

    /// Garde de la place à tirer autour de la feuille. À la fin d'un geste seulement : le zoom peut changer.
    func makeRoom(around r: CGRect) {
        let all = fullRect.union(r), d = max(40, max(all.width, all.height) * 0.12)
        workspace = all.insetBy(dx: -d, dy: -d).intersection(limit.insetBy(dx: -20, dy: -20)).integral
    }

    enum Side: CaseIterable { case all, left, right, top, bottom }
    /// Ajoute de la place d'un côté de la feuille, ou tout autour.
    func extend(_ side: Side) {
        guard var r = pendingCrop else { return }
        let dx = (fullRect.width * 0.25).rounded(), dy = (fullRect.height * 0.25).rounded(), all = (min(fullRect.width, fullRect.height) * 0.1).rounded()
        switch side {
        case .all: r = r.insetBy(dx: -all, dy: -all)
        case .left: r.origin.x -= dx; r.size.width += dx
        case .right: r.size.width += dx
        case .top: r.origin.y -= dy; r.size.height += dy
        case .bottom: r.size.height += dy
        }
        r = r.intersection(limit)
        pendingCrop = r
        makeRoom(around: r)
    }

    /// Quitte le réglage sans rien garder, couleur comprise.
    func cancelCrop() {
        state.paper = committed.paper
        pendingCrop = sheet
        pick(.select)
    }

    func setBackdrop(_ b: Backdrop?, final: Bool = true) {
        endTextEditing()
        state.backdrop = b
        if final { commit(tr("Changer le fond")) }
    }

    /// Le projecteur assombrit autour de la zone tracée ; les autres modes cachent la zone elle-même.
    func setBlur(_ m: BlurMode) {
        var s = style
        if (m == .shade) != (s.blur == .shade) { s.outside = m == .shade }
        s.blur = m
        setStyle(s)
    }

    func setPaper(_ c: RGBA) { state.paper = c == .white ? nil : c }

    func deleteSelection() {
        let ids = Set(picked.map(\.id))
        guard !ids.isEmpty else { return }
        state.annotations.removeAll { ids.contains($0.id) }
        commit(tr("Supprimer"))
    }

    func duplicateSelection() {
        endTextEditing()
        var ids = Set<UUID>()
        for a in picked where !a.isFixed {
            var copy = a.duplicated(in: state.annotations)
            if a.kind == .number { copy.text = String(nextNumber); lastNumber = copy.id }
            state.annotations.append(copy)
            ids.insert(copy.id)
        }
        guard !ids.isEmpty else { return }
        choose(ids)
        commit(tr("Dupliquer"))
    }

    /// Les floutages restent sous le reste : chacun ne change de place que parmi les siens.
    private func peers(_ a: Annotation) -> [Annotation] {
        state.annotations.filter { ($0.kind == .pixelate) == (a.kind == .pixelate) }
    }
    func canReorder(front: Bool) -> Bool {
        guard let a = selected else { return false }
        return (front ? peers(a).last : peers(a).first)?.id != a.id
    }
    func reorder(front: Bool) {
        endTextEditing()
        guard canReorder(front: front), let a = selected else { return }
        state.annotations.removeAll { $0.id == a.id }
        state.annotations.insert(a, at: front ? state.annotations.count : 0)
        commit(front ? tr("Mettre devant") : tr("Mettre derrière"))
    }

    func update(_ a: Annotation) {
        if let i = state.annotations.firstIndex(where: { $0.id == a.id }) { state.annotations[i] = a }
    }

    // MARK: Réglages

    /// Type auquel s'appliquent les réglages : l'élément sélectionné, sinon l'outil actif.
    var styledKind: AnnotationKind? { writing?.kind ?? selected?.kind ?? toolKind }

    /// Ce que l'outil actif dessine.
    var toolKind: AnnotationKind? { tool == .shape ? shape : AnnotationKind(rawValue: tool.rawValue) }

    /// Change la forme à tracer, et celle de l'élément sélectionné.
    func setShape(_ kind: AnnotationKind) {
        shape = kind
        if var a = selected, a.kind.isShape {
            a.kind = kind
            update(a)
            commit(tr("Changer la forme"))
        }
    }

    // MARK: Préréglages de capture

    /// Garde les réglages en cours sous un nom.
    @discardableResult func addPreset() -> Preset? {
        guard presets.count < Preset.most else { return nil }
        let p = Preset(name: recipe.title, recipe: recipe)
        presets.append(p)
        return p
    }
    func renamePreset(_ id: UUID, to name: String) {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let i = presets.firstIndex(where: { $0.id == id }) else { return }
        presets[i].name = String(t.prefix(60))
    }
    func replacePreset(_ id: UUID) {
        guard let i = presets.firstIndex(where: { $0.id == id }) else { return }
        if presets[i].name == presets[i].recipe.title { presets[i].name = recipe.title } // le nom proposé suit les réglages
        presets[i].recipe = recipe
    }
    func removePreset(_ id: UUID) {
        presets.removeAll { $0.id == id }
        shortcuts.forget(.preset(id))
    }

    // MARK: Pot de peinture

    private var fillTask: Task<Void, Never>?
    /// Pour les tests : attend la fin du remplissage.
    func finishFill() async { await fillTask?.value }

    /// Remplit la surface sous `p` avec les réglages de l'outil. Les clics rapprochés sont traités l'un après l'autre.
    func fill(at p: CGPoint) {
        guard sheet.contains(p) else { return }
        guard !state.hides(p) else { notice = tr("Une zone floutée ne se remplit pas : ce qu’elle cache pourrait se deviner."); return }
        let id = current, before = fillTask, s = style(for: .fill)
        selection = nil
        fillTask = Task {
            await before?.value
            guard id == current else { return }
            let new = s.applied(to: Annotation(kind: .fill, start: p, end: p))
            guard let done = await poured(new, from: p, on: state), id == current else { return }
            state.annotations.append(done)
            if tool == .fill { selection = done.id }
            commit(tr("Remplir"))
        }
    }
    /// Recommence le remplissage choisi avec ses nouveaux réglages, depuis le même point.
    func refill() {
        guard let a = selected, a.kind == .fill else { return }
        let id = current, before = fillTask
        fillTask = Task {
            await before?.value
            guard id == current, let i = state.annotations.firstIndex(where: { $0.id == a.id }) else { return }
            let now = state.annotations[i]
            // Sans point de départ, après le retrait d'une bande, la forme reste comme elle est.
            guard let seed = now.seed else { commit(tr("Modifier le style")); return }
            var under = state
            under.annotations = Array(state.annotations[..<i]) // ce qui se voyait avant lui
            guard var done = await poured(now, from: seed, on: under), id == current,
                  let last = state.annotations.first(where: { $0.id == a.id }) else { return }
            done.color = last.color; done.opacity = last.opacity // réglés pendant le calcul
            update(done)
            commit(tr("Modifier le style"))
        }
    }
    private func poured(_ a: Annotation, from p: CGPoint, on state: EditState) async -> Annotation? {
        guard let image else { return nil }
        let k = scale
        let done = await Task.detached(priority: .userInitiated) { a.filled(from: p, image: image, scale: k, state: state) }.value
        if done == nil { error = tr("Cette surface n’a pas pu être remplie.") }
        return done
    }

    // MARK: Tampons

    /// Choisit ce que pose l'outil, et change le tampon sélectionné. Un modèle peut avoir sa couleur.
    func setStamp(_ s: Stamp, color: RGBA? = nil) {
        guard styledKind == .stamp else { return }
        var new = style
        new.stamp = s
        if let color { new.color = color }
        setStyle(new)
    }
    func setWords(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { setStamp(.words(String(t.prefix(40)))) }
    }

    func chooseLogo() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image, .pdf]
        p.message = tr("Choisissez votre logo. Une image à fond transparent rend mieux.")
        p.prompt = tr("Ajouter")
        if p.runModal() == .OK, let u = p.url { importLogo(u) }
    }
    /// Garde une copie du logo dans OneShoot, prête à poser.
    func importLogo(_ url: URL) {
        guard let d = Stamp.picture(from: url) else { error = tr("Cette image n’a pas pu être ouverte."); return }
        do { try store.addLogo(d) } catch {
            self.error = tr("Le logo n’a pas pu être enregistré. \(error.localizedDescription)")
            return
        }
        logos = store.logos()
        setStamp(.picture(d))
    }
    // MARK: Tampons importés

    var stampCategories: [String] { stampFiles.reduce(into: []) { if $0.last != $1.category { $0.append($1.category) } } }

    func chooseStamps() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.allowsMultipleSelection = true
        p.allowedContentTypes = [.image, .pdf, .folder]
        p.message = tr("Choisissez des images, ou un dossier entier : son nom devient la catégorie.")
        p.prompt = tr("Importer")
        if p.runModal() == .OK { importStamps(p.urls) }
    }

    private var importTask: Task<Void, Never>?
    /// Pour les tests : attend la fin de l'importation.
    func finishImport() async { await importTask?.value }

    func importStamps(_ urls: [URL]) {
        guard !importing, !urls.isEmpty else { return }
        importing = true
        let store = store
        importTask = Task {
            let r = await Task.detached(priority: .userInitiated) { Result { try store.importStamps(urls) } }.value
            importing = false
            stampFiles = store.stamps()
            switch r {
            case .failure(let e): error = tr("Les tampons n’ont pas tous été importés. \(e.localizedDescription)")
            case .success(let r): notice = Self.report(r)
            }
        }
    }
    static func report(_ r: CaptureStore.ImportResult) -> String {
        guard r != .init() else { return tr("Aucune image n’a été trouvée. Si vos icônes sont dans un fichier .zip, ouvrez-le d’abord, puis importez le dossier.") }
        var t = [r.added == 0 ? tr("Aucun nouveau tampon.") : r.added == 1 ? tr("1 tampon importé.") : tr("\(r.added) tampons importés.")]
        if r.known > 0 { t.append(r.known == 1 ? tr("1 était déjà là.") : tr("\(r.known) étaient déjà là.")) }
        if r.unreadable > 0 { t.append(r.unreadable == 1 ? tr("1 fichier est illisible.") : tr("\(r.unreadable) fichiers sont illisibles.")) }
        if r.left > 0 { t.append(tr("\(r.left) restent à importer : relancez avec moins de dossiers à la fois.")) }
        return t.joined(separator: " ")
    }

    func use(_ s: StampFile) {
        guard let d = try? Data(contentsOf: s.url) else { error = tr("Ce tampon est introuvable ou illisible."); stampFiles = store.stamps(); return }
        setStamp(.picture(d))
    }
    func remove(_ s: StampFile) {
        do { try store.trash(s) } catch { self.error = tr("Le tampon n’a pas pu être mis à la corbeille. \(error.localizedDescription)") }
        stampFiles = store.stamps()
    }
    func removeStamps(category: String) {
        do { try store.trashStamps(category: category) } catch { self.error = tr("La catégorie n’a pas pu être mise à la corbeille. \(error.localizedDescription)") }
        stampFiles = store.stamps()
    }

    func removeLogo(_ l: Logo) {
        do { try store.trash(l) } catch { self.error = tr("Le logo n’a pas pu être mis à la corbeille. \(error.localizedDescription)") }
        logos = store.logos()
    }

    func placeInCorner(_ g: Grip) {
        guard let a = selected, a.kind == .stamp else { return }
        update(a.inCorner(g, of: sheet))
        commit(tr("Placer dans un coin"))
    }

    static let textSizes: [CGFloat] = [8, 10, 12, 14, 16, 18, 20, 24, 28, 32, 36, 40, 48, 56, 64, 72, 96, 120, 144]
    /// Taille suivante ou précédente dans la liste.
    func stepTextSize(up: Bool) {
        var s = style
        guard let n = up ? Self.textSizes.first(where: { $0 > s.fontSize }) : Self.textSizes.last(where: { $0 < s.fontSize }) else { return }
        s.fontSize = n
        setStyle(s)
    }

    /// Retire tous les points de courbure de la flèche choisie.
    func straighten() {
        guard var a = selected, !a.via.isEmpty else { return }
        a.via = []
        update(a)
        commit(tr("Redresser"))
    }

    func setNumber(_ n: Int) {
        guard var a = selected, a.kind == .number, n > 0 else { return }
        a.text = String(n)
        update(a)
        lastNumber = a.id
        commit(tr("Changer le numéro"))
    }

    /// Dernière pastille posée ou renumérotée : la suivante continue après elle.
    var lastNumber: UUID?
    var nextNumber: Int {
        state.annotations.first { $0.id == lastNumber && $0.kind == .number }.flatMap { Int($0.text) }.map { min(999, $0 + 1) }
            ?? Annotation.nextNumber(in: state.annotations)
    }

    /// Outils dont l'utilisateur a réglé la taille du texte : elle ne suit plus le zoom.
    private(set) var sizeChosen: Set<AnnotationKind> = []

    func style(for kind: AnnotationKind) -> Style { styles[kind.styleKey] ?? Style() }

    var style: Style {
        if let a = writing ?? selected { return Style(a) }
        return styledKind.map(style(for:)) ?? Style()
    }

    /// `final` à faux pendant qu'un curseur glisse : une seule étape d'annulation à la fin.
    func setStyle(_ s: Style, final: Bool = true) {
        guard let kind = styledKind else { return }
        if s.fontSize != style.fontSize { sizeChosen.insert(kind) }
        styles[kind.styleKey] = s
        // Pendant la saisie, on continue d'écrire : le tout ne fera qu'une étape d'annulation.
        if writing != nil { writing = restyleWriting(s); return }
        if let a = selected {
            update(s.applied(to: a))
            if final { commit(tr("Modifier le style")) }
        }
    }

    /// Ouvre la version présente sur le disque, puis ferme celle-ci.
    /// Efface l'ancien accord, puis rouvre l'app pour que macOS le redemande.
    func repairPermission(_ reset: @escaping (String) async -> Bool = { await ScreenPermission.reset(bundle: $0) }, then: (() -> Void)? = nil) {
        Task {
            if await reset(Bundle.main.bundleIdentifier ?? "local.oneshoot.app") {
                defaults.set(false, forKey: ScreenPermission.askedKey)
                if let then { then() } else { relaunch() }
            } else { error = tr("L’autorisation n’a pas pu être réparée. Dans Réglages Système > Confidentialité et sécurité > Enregistrement de l’écran, retirez OneShoot avec le bouton « − », puis relancez l’app.") }
        }
    }

    func relaunch() {
        endTextEditing()
        let c = NSWorkspace.OpenConfiguration()
        c.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: c) { _, error in
            DispatchQueue.main.async {
                if let error { self.error = tr("OneShoot n’a pas pu se rouvrir. \(error.localizedDescription)") } else { NSApp.terminate(nil) }
            }
        }
    }

    func copyStyle() {
        endTextEditing()
        if let a = selected { copiedStyle = (Style(a), a.kind) }
    }
    var canPasteStyle: Bool { copiedStyle != nil && !picked.isEmpty }
    func pasteStyle() {
        endTextEditing()
        guard canPasteStyle, let (s, kind) = copiedStyle else { return }
        for a in picked { update(s.pasted(on: a, from: kind)) }
        commit(tr("Coller le style"))
    }

    func styles(for kind: AnnotationKind) -> [Style] { myStyles[kind.styleKey.rawValue] ?? [] }

    var canSaveStyle: Bool {
        guard let kind = styledKind else { return false }
        return styles(for: kind).count < Self.maxStyles && !styles(for: kind).contains(style)
    }
    func saveStyle() {
        guard canSaveStyle, let kind = styledKind else { return }
        myStyles[kind.styleKey.rawValue, default: []].append(style)
    }
    func removeStyle(_ s: Style, for kind: AnnotationKind) { myStyles[kind.styleKey.rawValue]?.removeAll { $0 == s } }

    /// Applique un style enregistré. Une zone déjà tracée garde sa forme : un trait de pinceau ne devient pas un rectangle.
    func apply(_ saved: Style) {
        var s = saved
        if let a = selected, a.kind == .pixelate, a.points.isEmpty == (s.area == .brush) { s.area = style.area }
        setStyle(s)
    }

    /// Applique un style rapide, forme comprise, à l'outil et à l'élément choisi. Une seule étape d'annulation.
    func apply(_ q: QuickStyle) {
        guard let kind = styledKind, kind.styleKey == q.kind.styleKey else { return }
        let s = q.applied(to: style)
        if writing != nil { setStyle(s); return }
        if q.kind.isShape { shape = q.kind }
        styles[q.kind.styleKey] = s
        if var a = selected {
            a.kind = q.kind
            update(s.applied(to: a))
            commit(tr("Modifier le style"))
        }
    }

    // MARK: Pour un assistant

    /// La capture telle qu'on la voit, sans rien changer à ce qui est en cours dans l'éditeur.
    func picture(_ id: UUID) -> CGImage? {
        guard let rec = captures.first(where: { $0.id == id }), let base = store.original(id) else { return nil }
        return Renderer.render(image: base, scale: rec.scale, state: rec.state)
    }
    /// Comme `matches`, mais sans jamais chercher dans ce qui est flouté ou recadré.
    func finds(_ rec: CaptureRecord, _ q: String) -> Bool {
        [rec.title, rec.note, rec.project, store.reading(rec)?.visibleText(rec.state)].contains { $0?.localizedStandardContains(q) == true }
    }
    func draw(_ new: [Annotation], on id: UUID) {
        if id == current {
            endTextEditing(); commit(tr("Modifier"))
            state.annotations += new
            commit(tr("Annoter"))
        } else if let i = captures.firstIndex(where: { $0.id == id }) {
            captures[i].state.annotations += new
            save(captures[i])
        }
    }

    // MARK: Sortie

    private func rendered(_ id: UUID?) -> (CGImage, CaptureRecord)? {
        endTextEditing()
        if tool == .crop { applyCrop() } // on copie ce qu'on voit
        guard let rec = captures.first(where: { $0.id == id }) else { return nil }
        let base = id == current ? image : store.original(rec.id)
        guard let img = base.flatMap({ Renderer.render(image: $0, scale: rec.scale, state: rec.state) }) else {
            error = tr("L’image de cette capture est introuvable ou illisible.")
            return nil
        }
        return (img, rec)
    }

    /// Copie la capture donnée. Sans précision, dans l'éditeur, copie la zone tracée s'il y en a une.
    func copy(_ id: UUID? = nil) {
        if id == nil, !targets.isEmpty { copy(targets); return }
        guard let (whole, rec) = rendered(id ?? current) else { return }
        let img = id == nil && tab == .editor ? cut(whole, rec) ?? whole : whole
        guard let png = Renderer.pngData(img, scale: rec.scale) else { return }
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        if let tiff = NSBitmapImageRep(data: png)?.tiffRepresentation { item.setData(tiff, forType: .tiff) }
        pasteboard.writeObjects([item])
    }

    func export(_ id: UUID? = nil) {
        if id == nil, !targets.isEmpty { export(targets); return }
        guard let (img, rec) = rendered(id ?? current) else { return }
        let panel = ExportPanel(name: Self.fileName(rec), choice: ExportChoice.saved(defaults))
        guard let url = panel.run() else { return }
        panel.choice.save(defaults)
        do {
            guard let data = Renderer.exportData(img, scale: rec.scale, format: panel.choice.format, reduced: panel.choice.reduced) else { throw StoreError.encoding }
            try data.write(to: url, options: .atomic)
        } catch {
            self.error = tr("L’export a échoué. \(error.localizedDescription)")
        }
    }

    // MARK: Plusieurs captures

    /// Images choisies dans la bibliothèque : copier et exporter portent sur elles, pas sur la capture ouverte dans l'éditeur.
    var targets: Set<UUID> { tab == .library ? chosen : [] }

    func copy(_ ids: Set<UUID>) {
        if ids.count == 1 { copy(ids.first); return }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("OneShoot-copie-\(UUID().uuidString)")
        do { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) } catch {
            self.error = tr("Les images n’ont pas pu être copiées. \(error.localizedDescription)")
            return
        }
        run(ids, tr("Copie"), to: dir, ExportChoice()) { [weak self] r in
            guard let self, !r.files.isEmpty else { return }
            self.pasteboard.clearContents()
            self.pasteboard.writeObjects(r.files as [NSURL])
            // Les fichiers de la copie d'avant ne servent plus : le presse-papiers vient de changer.
            if let old = self.copied { try? FileManager.default.removeItem(at: old) }
            self.copied = dir
            if r.failed == 0 { self.notice = tr("\(r.files.count) images copiées. Collez-les dans un e-mail, une discussion ou un dossier.") }
        }
    }

    func export(_ ids: Set<UUID>) {
        if ids.count == 1 { export(ids.first); return }
        guard work == nil else { return }
        let panel = ExportPanel(name: nil, count: ids.count, choice: ExportChoice.saved(defaults))
        guard let dir = panel.run() else { return }
        panel.choice.save(defaults)
        export(ids, to: dir, panel.choice) { NSWorkspace.shared.activateFileViewerSelecting($0) }
    }
    func export(_ ids: Set<UUID>, to dir: URL, _ choice: ExportChoice, done: @escaping ([URL]) -> Void = { _ in }) {
        run(ids, tr("Export"), to: dir, choice) { if !$0.files.isEmpty { done($0.files) } }
    }

    private func run(_ ids: Set<UUID>, _ verb: String, to dir: URL, _ choice: ExportChoice, then: @escaping (Batch.Result) -> Void) {
        guard work == nil else { return }
        endTextEditing()
        if tool == .crop { applyCrop() } // comme pour une seule image : ce qu'on voit
        let list = inOrder(ids).compactMap { id in captures.first { $0.id == id } }.map { (rec: $0, name: String(Self.fileName($0).dropLast(4))) }
        guard !list.isEmpty else { return }
        let store = store, all = list.count
        work = "\(verb)…"
        workTask = Task { [weak self] in
            let r = await Task.detached(priority: .userInitiated) {
                await Batch.write(list, from: store, to: dir, choice) { n in await MainActor.run { self?.work = tr("\(verb) : image \(n) sur \(all)") } }
            }.value
            guard let self else { return }
            self.work = nil
            then(r)
            if r.failed > 0 {
                self.error = r.files.isEmpty ? tr("\(verb) impossible : aucune des \(all) images n’a pu être écrite.")
                    : r.failed == 1 ? tr("1 image sur \(all) n’a pas pu être écrite. Les autres sont prêtes.") : tr("\(r.failed) images sur \(all) n’ont pas pu être écrites. Les autres sont prêtes.")
            }
        }
    }
    /// Pour les tests : attend la fin de la copie ou de l'export.
    func finishWork() async { await workTask?.value }

    /// Toutes en favoris, ou plus aucune si elles le sont déjà.
    func toggleFavorites(_ ids: Set<UUID>) {
        let on = !allFavorites(ids)
        for i in captures.indices where ids.contains(captures[i].id) && captures[i].isFavorite != on {
            captures[i].favorite = on ? true : nil
            save(captures[i])
        }
    }
    func allFavorites(_ ids: Set<UUID>) -> Bool { captures.filter { ids.contains($0.id) }.allSatisfy(\.isFavorite) }

    /// De la plus ancienne à la plus récente : l'ordre dans lequel elles ont été prises.
    func inOrder(_ ids: Set<UUID>) -> [UUID] { captures.filter { ids.contains($0.id) }.reversed().map(\.id) }

    func setNote(_ id: UUID, _ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let i = captures.firstIndex(where: { $0.id == id }), (captures[i].note ?? "") != t else { return }
        captures[i].note = t.isEmpty ? nil : t
        save(captures[i])
    }

    /// Réunit plusieurs captures sur une page blanche. Chacune reste un élément qu'on déplace et qu'on agrandit.
    func gather(_ ids: Set<UUID>) {
        endTextEditing()
        if tool == .crop { applyCrop() }
        let list = inOrder(ids).compactMap { id in captures.first { $0.id == id } }
        guard (2...Montage.most).contains(list.count) else { return }
        let scale = list.map(\.scale).max()!, sizes = list.map { $0.state.outer($0.size).size }
        let letters = Self.titleSize(Montage.grid(sizes, scale: scale).size.width), grid = Montage.grid(sizes, scale: scale, title: letters)
        guard let page = Montage.page(grid.size, scale: scale) else { error = tr("Le plan de travail n’a pas pu être créé."); return }
        var made: CaptureRecord?
        do {
            var rec = try store.add(image: page, scale: scale, title: tr("Plan de travail"))
            made = rec
            for (one, frame) in zip(list, grid.frames) {
                guard let (img, _) = rendered(one.id) else { throw StoreError.encoding }
                var a = Annotation.picture(try store.addPicture(img, scale: one.scale, to: rec.id), in: frame)
                a.text = one.title; a.fontSize = letters
                rec.state.annotations.append(a)
            }
            let homes = Set(list.map(\.project))
            if homes.count == 1 { rec.project = homes.first ?? nil }
            try store.save(rec)
            captures.insert(rec, at: 0)
            open(rec.id)
            pick(.select)
            readTexts()
        } catch {
            if let made { try? FileManager.default.removeItem(at: store.folder(made.id)) } // la page inachevée, rien d'autre
            self.error = tr("Le plan de travail n’a pas pu être créé. \(error.localizedDescription)")
        }
    }

    func canPlace(_ id: UUID) -> Bool { image != nil && current != nil && id != current }
    /// Pose une capture au milieu de celle qui est ouverte.
    func place(_ id: UUID) {
        guard canPlace(id), let (img, rec) = rendered(id) else { return }
        put([(img, rec.scale)], at: nil)
    }
    private static let onlyImages: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: [UTType.image.identifier, UTType.pdf.identifier]]
    static func holdsImages(_ b: NSPasteboard) -> Bool {
        b.canReadObject(forClasses: [NSURL.self], options: onlyImages) || b.availableType(from: [.png, .tiff]) != nil
    }
    /// Images d'un presse-papiers : des fichiers, ou l'image elle-même.
    static func images(in b: NSPasteboard) -> [(image: CGImage, scale: CGFloat)] {
        let urls = b.readObjects(forClasses: [NSURL.self], options: onlyImages) as? [URL] ?? []
        // Un dessin SVG ou PDF n'a pas de pixels : il est tracé d'abord.
        if !urls.isEmpty { return urls.prefix(Montage.most + 1).compactMap { u in (try? Data(contentsOf: u)).flatMap(Renderer.open) ?? Stamp.picture(from: u, largest: 2000).flatMap(Renderer.open) } }
        return (b.data(forType: .png) ?? b.data(forType: .tiff)).flatMap(Renderer.open).map { [$0] } ?? []
    }
    var canPaste: Bool { tab == .editor && current != nil && image != nil && (pasteboard.availableType(from: [Self.carried]) != nil || Self.holdsImages(pasteboard)) }

    /// Éléments copiés, avec les images posées qu'ils montrent.
    private struct Carried: Codable { var from: UUID, items: [Annotation], pictures: [UUID: Data] }
    private static let carried = NSPasteboard.PasteboardType("com.oloruntech.oneshoot.elements")
    var canCopyItems: Bool { tab == .editor && picked.contains { !$0.isFixed } }
    /// Copie les éléments choisis, à coller dans une autre capture ou dans celle-ci.
    @discardableResult func copyItems() -> Bool {
        endTextEditing()
        let items = picked.filter { !$0.isFixed }
        guard let home = current, !items.isEmpty else { return false }
        var pictures: [UUID: Data] = [:]
        for f in items.compactMap(\.file) { pictures[f] = store.pictureData(f, of: home) }
        guard let d = try? JSONEncoder().encode(Carried(from: home, items: items, pictures: pictures)) else { return false }
        pasteboard.clearContents()
        return pasteboard.setData(d, forType: Self.carried)
    }
    func cutItems() { if canCopyItems, copyItems() { deleteSelection() } }

    private func paste(_ c: Carried, at p: CGPoint?) {
        guard let home = current, let first = c.items.first else { return }
        endTextEditing()
        pick(.select)
        var items = c.items
        do {
            for i in items.indices { // une image posée appartient à sa capture : elle est recopiée
                guard let f = items[i].file else { continue }
                guard let (img, k) = c.pictures[f].flatMap(Renderer.open) else { throw StoreError.encoding }
                items[i].file = try store.addPicture(img, scale: k, to: home)
            }
        } catch { self.error = tr("L’élément n’a pas pu être collé. \(error.localizedDescription)"); return }
        let all = items.dropFirst().reduce(first.frame) { $0.union($1.frame) }
        var d = CGVector.zero
        if let p { d = CGVector(dx: p.x - all.midX, dy: p.y - all.midY) }
        // À la même place que dans l'autre capture, si on l'y voit.
        else if !sheet.contains(CGPoint(x: all.midX, y: all.midY)) { d = CGVector(dx: sheet.midX - all.midX, dy: sheet.midY - all.midY) }
        while state.annotations.contains(where: { $0.kind == first.kind && hypot($0.start.x - first.start.x - d.dx, $0.start.y - first.start.y - d.dy) < 1 }) { d.dx += 16; d.dy += 16 }
        var ids = Set<UUID>()
        for a in items {
            var n = a.shifted(dx: d.dx.rounded(), dy: d.dy.rounded())
            n.id = UUID()
            if n.kind == .number { n.text = String(nextNumber); lastNumber = n.id }
            state.annotations.append(n)
            ids.insert(n.id)
        }
        choose(ids)
        commit(tr("Coller"))
    }
    /// Pose l'image copiée, d'ici ou d'une autre app : sous le clic droit, ou au milieu de la capture ouverte avec ⌘V.
    func paste(at p: CGPoint? = nil) {
        guard canPaste else { return }
        if let c = pasteboard.data(forType: Self.carried).flatMap({ try? JSONDecoder().decode(Carried.self, from: $0) }) { paste(c, at: p); return }
        let found = Self.images(in: pasteboard)
        guard !found.isEmpty else { error = tr("Cette image n’a pas pu être ouverte."); return }
        put(found, at: p)
    }

    /// Pose des images centrées sur `p`, ou au milieu de la feuille. Plusieurs se décalent pour rester toutes visibles.
    @discardableResult func put(_ images: [(image: CGImage, scale: CGFloat)], at p: CGPoint?) -> Bool {
        guard let home = current, image != nil, !images.isEmpty else { return false }
        endTextEditing()
        tab = .editor
        pick(.select)
        do {
            let s = sheet, c = p ?? CGPoint(x: s.midX, y: s.midY)
            var new: [Annotation] = []
            for (n, i) in images.prefix(Montage.most).enumerated() {
                let w = CGFloat(i.image.width) / i.scale, h = CGFloat(i.image.height) / i.scale, k = min(1, s.width * 0.6 / w, s.height * 0.6 / h), d = CGFloat(n) * 24
                var a = Annotation.picture(try store.addPicture(i.image, scale: i.scale, to: home),
                                           in: CGRect(x: (c.x - w * k / 2).rounded() + d, y: (c.y - h * k / 2).rounded() + d, width: max(1, (w * k).rounded()), height: max(1, (h * k).rounded())))
                // Collée deux fois au milieu, la seconde ne cache pas la première.
                if p == nil { while (state.annotations + new).contains(where: { $0.kind == .picture && $0.frame.origin == a.frame.origin }) { a.start.x += 24; a.start.y += 24; a.end.x += 24; a.end.y += 24 } }
                a.fontSize = Self.titleSize(s.width)
                new.append(a)
            }
            state.annotations += new
            selection = new.last?.id
            commit(new.count == 1 ? tr("Poser une image") : tr("Poser des images"))
            if images.count > new.count { notice = tr("Seules les \(Montage.most) premières images ont été posées.") }
            return true
        } catch { self.error = tr("L’image n’a pas pu être posée. \(error.localizedDescription)"); return false }
    }

    /// Taille des titres, selon la largeur de la page.
    static func titleSize(_ width: CGFloat) -> CGFloat { max(13, min(40, (width / 75).rounded())) }
    func setTitle(_ t: String, of id: UUID) {
        let t = String(t.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        guard let i = state.annotations.firstIndex(where: { $0.id == id && $0.kind == .picture }), state.annotations[i].text != t else { return }
        state.annotations[i].text = t
        commit(tr("Titre de la capture"))
    }
    func removeTitles() {
        guard state.pictures.contains(where: { !$0.text.isEmpty }) else { return }
        for i in state.annotations.indices where state.annotations[i].kind == .picture { state.annotations[i].text = "" }
        commit(tr("Retirer les titres"))
    }

    /// Crée une capture de plus ; les deux premières ne changent pas.
    func compare(_ ids: Set<UUID>) {
        let pair = inOrder(ids)
        let homes = Set(captures.filter { ids.contains($0.id) }.map(\.project))
        guard pair.count == 2, let (a, first) = rendered(pair[0]), let (b, second) = rendered(pair[1]) else { return }
        guard let m = Montage.sideBySide((a, first.scale), (b, second.scale), titles: (tr("Avant"), tr("Après"))) else {
            error = tr("Le montage n’a pas pu être créé.")
            return
        }
        add(image: m.image, scale: m.scale, title: tr("Avant / après"), annotations: m.annotations)
        if homes.count == 1, let p = homes.first ?? nil, let id = current { file([id], in: p) }
    }

    func guide(title: String, steps: [(UUID, String)]) -> Data? {
        var out: [Guide.Step] = []
        for (id, text) in steps {
            guard let (img, rec) = rendered(id), let s = Guide.Step(image: img, scale: rec.scale, text: text) else { return nil }
            out.append(s)
        }
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return Guide.pdf(title: t.isEmpty ? tr("Guide") : t, steps: out, logo: Theme.logo?.cgImage(forProposedRect: nil, context: nil, hints: nil))
    }

    func exportGuide(title: String, steps: [(UUID, String)]) {
        guard let data = guide(title: title, steps: steps) else {
            error = error ?? tr("Le guide n’a pas pu être créé.")
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        let name = title.components(separatedBy: CharacterSet(charactersIn: "/:\\\n")).joined(separator: "-").trimmingCharacters(in: .whitespaces)
        panel.nameFieldStringValue = "\(name.isEmpty ? tr("Guide") : String(name.prefix(80))).pdf"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch { self.error = tr("Le guide n’a pas pu être enregistré. \(error.localizedDescription)") }
    }

    func pin(_ id: UUID? = nil) {
        guard let (img, rec) = rendered(id ?? current) else { return }
        Pin.show(img, scale: rec.scale, title: rec.title) { [weak self] in self?.copy(rec.id) }
    }

    static func fileName(_ rec: CaptureRecord) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let title = rec.title.components(separatedBy: CharacterSet(charactersIn: "/:\\\n")).joined(separator: "-").prefix(80)
        return "\(title) \(f.string(from: rec.createdAt)).png"
    }

    /// Fichier temporaire pour glisser une capture vers une autre app.
    func dragItem(_ rec: CaptureRecord) -> NSItemProvider {
        guard let (img, rec) = rendered(rec.id), let png = Renderer.pngData(img, scale: rec.scale) else { return NSItemProvider() }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("OneShoot-\(rec.id.uuidString)")
        let url = dir.appendingPathComponent(Self.fileName(rec))
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard (try? png.write(to: url)) != nil else { return NSItemProvider() }
        return NSItemProvider(contentsOf: url) ?? NSItemProvider()
    }
}
