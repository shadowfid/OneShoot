import AppKit

/// Tampon importé, gardé dans la bibliothèque de OneShoot sur ce Mac.
public struct StampFile: Identifiable, Equatable, Sendable {
    public let url: URL
    public let name: String, category: String
    public var id: URL { url }
}

/// Recherche dans les noms des tampons. Les icônes achetées ont souvent un nom anglais : on les trouve aussi en français.
public enum StampSearch {
    private static let same: [[String]] = [
        ["attention", "alerte", "warning", "alert", "caution", "danger", "exclamation"], ["oui", "valide", "ok", "coche", "check", "tick", "approved", "correct", "yes"],
        ["non", "croix", "refuse", "cross", "wrong", "no", "cancel", "delete", "close"], ["interdit", "stop", "forbidden", "prohibited", "ban", "block"],
        ["trophee", "coupe", "trophy", "cup", "award", "winner"], ["medaille", "medal", "badge"], ["etoile", "star", "favori", "favorite"], ["coeur", "heart", "love", "like", "aime"],
        ["cadenas", "verrou", "lock", "securite", "security", "padlock"], ["fleche", "arrow", "vers"], ["travaux", "barriere", "barrier", "construction", "roadblock"],
        ["temps", "horloge", "chronometre", "attente", "clock", "time", "stopwatch", "timer"], ["echanger", "transfert", "swap", "transfer", "exchange"],
        ["synchroniser", "actualiser", "refaire", "sync", "refresh", "reload", "update"], ["reglage", "engrenage", "gear", "settings", "cog", "cours", "process"],
        ["liste", "clipboard", "checklist", "task", "tache"], ["main", "hand"], ["crane", "skull", "poison"], ["argent", "euro", "dollar", "money", "paye", "price"],
        ["personne", "utilisateur", "user", "person", "people"], ["courrier", "mail", "email", "message", "envelope", "lettre"], ["telephone", "phone", "call"],
        ["document", "fichier", "file", "paper"], ["maison", "accueil", "home", "house"], ["chercher", "rechercher", "loupe", "search", "find"], ["question", "aide", "help"],
        ["information", "info"], ["idee", "ampoule", "idea", "bulb", "light"], ["drapeau", "flag", "etape"], ["calendrier", "date", "calendar"], ["graphique", "chart", "graph", "statistique"],
        ["achat", "panier", "cart", "shopping", "basket"], ["bug", "anomalie", "insecte"], ["telecharger", "download"], ["envoyer", "upload", "send"],
    ]

    static func plain(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "fr")).replacingOccurrences(of: "œ", with: "oe") }
    private static func words(_ s: String) -> [String] { plain(s).split { !$0.isLetter && !$0.isNumber }.map(String.init) }

    /// Vrai si chaque mot cherché commence un mot du nom, ou un de ses équivalents.
    public static func matches(_ name: String, _ query: String) -> Bool {
        let have = words(name)
        return words(query).allSatisfy { q in
            var wanted = [q]
            if q.count >= 3 { for g in same where g.contains(where: { $0.hasPrefix(q) }) { wanted += g } }
            return have.contains { h in wanted.contains { $0 == q ? h.hasPrefix(q) : h == $0 } }
        }
    }
}

extension CaptureStore {
    private var stampFolder: URL { root.appendingPathComponent("Tampons", isDirectory: true) }

    /// Par catégorie, puis par nom.
    public func stamps() -> [StampFile] {
        let fm = FileManager.default
        func order(_ a: String, _ b: String) -> Bool { a.localizedStandardCompare(b) == .orderedAscending }
        return ((try? fm.contentsOfDirectory(at: stampFolder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
            .sorted { order($0.lastPathComponent, $1.lastPathComponent) }
            .flatMap { dir in
                ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []).filter { $0.pathExtension == "png" }
                    .map { StampFile(url: $0, name: $0.deletingPathExtension().lastPathComponent, category: dir.lastPathComponent) }
                    .sorted { order($0.name, $1.name) }
            }
    }

    public struct ImportResult: Equatable, Sendable { public var added = 0, known = 0, unreadable = 0, left = 0; public init() {} }
    /// Nombre d'images prises d'un coup.
    public static let mostStamps = 3000

    /// Copie des images dans la bibliothèque de tampons. Un dossier est pris avec ses sous-dossiers, et son nom devient la catégorie.
    /// La même icône fournie en PNG et en SVG n'est prise qu'une fois. Les fichiers d'origine ne changent pas.
    public func importStamps(_ urls: [URL], loose: String = tr("Importés")) throws -> ImportResult {
        let fm = FileManager.default, kinds = ["png", "svg", "webp", "jpg", "jpeg", "heic", "gif", "tif", "tiff", "icns"] // du meilleur choix au moins bon
        var found: [String: (URL, String, String, Int)] = [:], order: [String] = []
        func take(_ u: URL, _ category: String, alone: Bool) {
            let ext = u.pathExtension.lowercased()
            guard let rank = kinds.firstIndex(of: ext) ?? (alone && ext == "pdf" ? kinds.count : nil) else { return }
            let name = Self.stampName(u), key = "\(category)/\(StampSearch.plain(u.deletingPathExtension().lastPathComponent))"
            if let old = found[key] { if old.3 <= rank { return } } else { order.append(key) }
            found[key] = (u, name, category, rank)
        }
        for u in urls {
            guard (try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { take(u, loose, alone: true); continue }
            let home = u.standardizedFileURL.pathComponents.count
            for case let f as URL in fm.enumerator(at: u, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) ?? .init() {
                guard let v = try? f.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), v.isRegularFile == true, (v.fileSize ?? 0) < 20_000_000 else { continue }
                // Le dossier le plus proche qui dit quelque chose : « png » ou « 512 » n'en dit rien.
                let path = f.standardizedFileURL.deletingLastPathComponent().pathComponents
                let near = path.indices.reversed().first { $0 >= home && !Self.isPlainFolder(path[$0]) }
                take(f, Self.clean(near.map { path[$0] } ?? u.lastPathComponent), alone: false)
            }
        }
        var out = ImportResult(), here: [String: Set<Data>] = [:]
        out.left = max(0, order.count - Self.mostStamps)
        for key in order.prefix(Self.mostStamps) {
            let (u, name, category, _) = found[key]!, dir = stampFolder.appendingPathComponent(category, isDirectory: true)
            try autoreleasepool {
                guard let png = Stamp.picture(from: u, largest: 512) else { out.unreadable += 1; return }
                if here[category] == nil {
                    here[category] = Set(((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).compactMap { try? Data(contentsOf: $0) })
                }
                guard here[category]!.insert(png).inserted else { out.known += 1; return }
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                var to = dir.appendingPathComponent("\(name).png"), n = 2
                while fm.fileExists(atPath: to.path) { to = dir.appendingPathComponent("\(name) \(n).png"); n += 1 }
                try png.write(to: to, options: .atomic)
                out.added += 1
            }
        }
        return out
    }

    /// « 001-warning_sign.png » devient « warning sign ».
    static func stampName(_ u: URL) -> String {
        let raw = u.deletingPathExtension().lastPathComponent
        let short = raw.drop { $0.isNumber || $0 == "-" || $0 == "_" || $0 == " " }
        return clean(short.isEmpty ? raw : String(short))
    }
    private static func clean(_ s: String) -> String {
        let t = s.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ").components(separatedBy: CharacterSet(charactersIn: "/:\\\n")).joined(separator: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ").drop { $0 == "." }.prefix(60)
        return t.isEmpty ? tr("Sans nom") : String(t)
    }
    private static func isPlainFolder(_ s: String) -> Bool {
        ["png", "svg", "icons", "icon", "webp", "jpg", "images"].contains(s.lowercased()) || s.allSatisfy { $0.isNumber || "xXpP@ ".contains($0) }
    }

    /// À la corbeille : le tampon reste récupérable. Les captures qui le portent le gardent.
    public func trash(_ s: StampFile) throws {
        try FileManager.default.trashItem(at: s.url, resultingItemURL: nil)
        let dir = s.url.deletingLastPathComponent()
        if (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles))?.isEmpty == true { try? FileManager.default.removeItem(at: dir) }
    }
    public func trashStamps(category: String) throws { try FileManager.default.trashItem(at: stampFolder.appendingPathComponent(category, isDirectory: true), resultingItemURL: nil) }
}
