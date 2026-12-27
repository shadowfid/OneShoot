import AppKit
import CryptoKit
import OneShootCore
import Security

/// Met OneShoot à jour depuis ses versions publiées sur GitHub. Seule une app portant la signature de OneShoot est acceptée.
@MainActor
final class Updater: ObservableObject {
    enum Mode: String, CaseIterable { case manual, notify, auto }
    struct Release: Equatable, Codable { var version: String, url: URL, sha: String? }
    enum State: Equatable { case idle, checking, available(Release), downloading(Double), ready(Release) }
    enum Failure: LocalizedError {
        case answer, damaged, signature, place, busy
        var errorDescription: String? {
            switch self {
            case .answer: tr("La réponse de GitHub n’a pas pu être lue. Réessayez plus tard.")
            case .damaged: tr("Le fichier téléchargé est incomplet. Réessayez.")
            case .signature: tr("Le fichier téléchargé ne porte pas la signature de OneShoot. Rien n’a été changé.")
            case .place: tr("OneShoot ne peut pas se remplacer là où elle se trouve. Glissez-la d’abord dans le dossier Applications.")
            case .busy: tr("Terminez d’abord l’enregistrement ou l’export en cours.")
            }
        }
    }

    @Published private(set) var state = State.idle
    @Published var mode: Mode { didSet { defaults.set(mode.rawValue, forKey: "majMode"); if mode != .manual { Task { await look() } } } }
    let version: String
    private let defaults: UserDefaults
    private var app: URL
    private var timer: Timer?
    /// Remplacés dans les essais.
    var fetch: (URL) async throws -> Data = Updater.ask
    var prepare: (Release, URL, @escaping @Sendable (Double) -> Void) async throws -> URL = Updater.bring
    var launch: (URL, URL, Bool) throws -> Void = Updater.replace
    var quit: () -> Void = { NSApp.terminate(nil) }
    var busy: () -> Bool = { false }
    var tell: (String) -> Void = { _ in }
    var fail: (String) -> Void = { _ in }
    /// App prête, posée à côté de celle qui tourne.
    private var staged: URL?

    init(defaults: UserDefaults, version: String? = nil, app: URL = Bundle.main.bundleURL) {
        self.defaults = defaults; self.app = app
        self.version = version ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        mode = defaults.string(forKey: "majMode").flatMap(Mode.init) ?? .notify
    }

    /// À l'ouverture, puis une fois par jour.
    func start() {
        if let wanted = defaults.string(forKey: "majVersion") {
            defaults.removeObject(forKey: "majVersion")
            if Self.newer(wanted, than: version) { fail(tr("La mise à jour n’a pas pu être installée. Téléchargez OneShoot.dmg sur \(Self.page), puis glissez OneShoot dans Applications.")) }
        }
        // Trouvée hier : le bouton le dit encore, sans attendre la prochaine recherche.
        if mode != .manual, let r = defaults.data(forKey: "majTrouvee").flatMap({ try? JSONDecoder().decode(Release.self, from: $0) }), Self.newer(r.version, than: version) { state = .available(r) }
        Task { await look() }
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in Task { @MainActor in await self?.look() } }
    }
    /// Recherche silencieuse : ni réseau ni erreur ne dérangent.
    func look(now: Date = Date()) async {
        guard mode != .manual else { return }
        if state == .idle {
            if let last = defaults.object(forKey: "majDate") as? Date, now.timeIntervalSince(last) < 20 * 3600, now >= last { return }
            guard let r = try? await find() else { return }
            defaults.set(now, forKey: "majDate")
            guard state == .idle else { return }
            state = .available(r)
        }
        if mode == .auto, case .available(let r) = state { try? await get(r) } // installée à la fermeture, sans interrompre le travail
    }

    /// Le bouton : cherche, télécharge, remplace et rouvre, d'un seul clic.
    func run() async {
        do {
            switch state {
            case .checking, .downloading: return
            case .idle:
                state = .checking
                guard let r = try await find() else { state = .idle; defaults.set(Date(), forKey: "majDate"); tell(tr("OneShoot est à jour (version \(version)).")); return }
                state = .available(r)
                try await get(r)
            case .available(let r): try await get(r)
            case .ready: break
            }
            guard case .ready(let r) = state, let staged else { return }
            if busy() { throw Failure.busy }
            defaults.set(r.version, forKey: "majVersion")
            try launch(staged, app, true)
            self.staged = nil
            quit()
        } catch {
            if state == .checking { state = .idle }
            fail(tr("OneShoot n’a pas pu se mettre à jour. \(error.localizedDescription)"))
        }
    }
    /// À la fermeture, en mode automatique : la nouvelle version prend la place, sans se rouvrir.
    func finish() {
        guard mode == .auto, case .ready(let r) = state, let staged else { return }
        defaults.set(r.version, forKey: "majVersion")
        try? launch(staged, app, false)
        self.staged = nil
    }

    private func find() async throws -> Release? {
        guard let r = Self.read(try await fetch(Self.latest)) else { throw Failure.answer }
        let new = Self.newer(r.version, than: version)
        defaults.set(new ? try? JSONEncoder().encode(r) : nil, forKey: "majTrouvee")
        return new ? r : nil
    }
    private func get(_ r: Release) async throws {
        state = .downloading(0)
        do {
            guard app.pathExtension == "app", !app.path.contains("/AppTranslocation/"), FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) else { throw Failure.place }
            staged = try await prepare(r, app) { v in Task { @MainActor [weak self] in if case .downloading = self?.state { self?.state = .downloading(v) } } }
            state = .ready(r)
        } catch { state = .available(r); throw error }
    }

    // MARK: Étapes

    static let page = "https://github.com/shadowfid/OneShoot/releases/latest"
    private static let latest = URL(string: "https://api.github.com/repos/shadowfid/OneShoot/releases/latest")!
    nonisolated private static let files = "https://github.com/shadowfid/OneShoot/releases/download/"
    /// Équipe Apple de OneShoot, lue aussi par scripts/sign.sh. Vide tant que les versions portent l'ancienne signature.
    nonisolated static let team = ""
    /// Signature des versions publiées : le certificat « Developer ID » de l'équipe, sinon l'ancien certificat.
    nonisolated static func rule(team: String) -> String {
        let who = "identifier \"local.oneshoot.app\" and "
        guard !team.isEmpty else { return who + "certificate leaf = H\"2cc4ae9eff5f0300d474c41f1aa632f7e7e6ccb9\"" }
        // Les deux numéros disent « certificat Developer ID », délivré par Apple.
        return who + "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"\(team)\""
    }

    nonisolated static func newer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int] { s.split(separator: ".").map { Int($0) ?? 0 } }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) { let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0; if p != q { return p > q } }
        return false
    }
    nonisolated static func read(_ d: Data) -> Release? {
        struct Answer: Decodable { struct Asset: Decodable { var name: String, browser_download_url: String, digest: String? }; var tag_name: String, assets: [Asset] }
        guard let a = try? JSONDecoder().decode(Answer.self, from: d), let f = a.assets.first(where: { $0.name == "OneShoot.dmg" }),
              f.browser_download_url.hasPrefix(files), let url = URL(string: f.browser_download_url) else { return nil }
        let v = a.tag_name.hasPrefix("v") ? String(a.tag_name.dropFirst()) : a.tag_name
        guard !v.isEmpty, v.allSatisfy({ $0.isNumber || $0 == "." }) else { return nil }
        return Release(version: v, url: url, sha: f.digest.flatMap { $0.hasPrefix("sha256:") ? String($0.dropFirst(7)).lowercased() : nil })
    }
    nonisolated private static func ask(_ u: URL) async throws -> Data {
        var q = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        q.setValue("OneShoot", forHTTPHeaderField: "User-Agent")
        let (d, r) = try await URLSession.shared.data(for: q)
        guard (r as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.answer }
        return d
    }

    /// Télécharge, contrôle, et pose la nouvelle app à côté de celle qui tourne.
    nonisolated private static func bring(_ r: Release, _ app: URL, _ progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let room = FileManager.default.temporaryDirectory.appendingPathComponent("OneShoot-maj-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: room, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: room) }
        let dmg = room.appendingPathComponent("OneShoot.dmg")
        try await download(r.url, to: dmg, progress)
        if let sha = r.sha, SHA256.hash(data: try Data(contentsOf: dmg)).map({ String(format: "%02x", $0) }).joined() != sha { throw Failure.damaged }
        return try unpack(dmg, version: r.version, beside: app, room: room)
    }
    nonisolated private static func download(_ u: URL, to file: URL, _ progress: @escaping @Sendable (Double) -> Void) async throws {
        var watch: NSKeyValueObservation?
        defer { watch?.invalidate() }
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            let t = URLSession.shared.downloadTask(with: u) { got, r, e in
                do {
                    guard let got, (r as? HTTPURLResponse)?.statusCode == 200 else { throw e ?? Failure.damaged }
                    try FileManager.default.moveItem(at: got, to: file)
                    c.resume()
                } catch { c.resume(throwing: error) }
            }
            watch = t.progress.observe(\.fractionCompleted) { p, _ in progress(p.fractionCompleted) }
            t.resume()
        }
    }
    /// Sort l'app du disque, vérifie sa signature et sa version, puis la copie à côté de `app`.
    nonisolated static func unpack(_ dmg: URL, version: String, beside app: URL, room: URL) throws -> URL {
        let disk = room.appendingPathComponent("disque", isDirectory: true)
        try FileManager.default.createDirectory(at: disk, withIntermediateDirectories: true)
        guard try tool("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-quiet", "-mountpoint", disk.path, dmg.path]) else { throw Failure.damaged }
        defer { _ = try? tool("/usr/bin/hdiutil", ["detach", "-quiet", "-force", disk.path]) }
        let new = app.deletingLastPathComponent().appendingPathComponent(".OneShoot-maj.app", isDirectory: true)
        try? FileManager.default.removeItem(at: new)
        guard try tool("/usr/bin/ditto", [disk.appendingPathComponent("OneShoot.app").path, new.path]) else { throw Failure.place }
        // Contrôlée une fois copiée : c'est bien elle qui sera installée.
        let info = NSDictionary(contentsOf: new.appendingPathComponent("Contents/Info.plist"))
        guard signed(new), info?["CFBundleShortVersionString"] as? String == version else { try? FileManager.default.removeItem(at: new); throw Failure.signature }
        return new
    }
    nonisolated static func signed(_ app: URL, team: String = Updater.team) -> Bool {
        var code: SecStaticCode?, rule: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code, SecRequirementCreateWithString(Updater.rule(team: team) as CFString, [], &rule) == errSecSuccess, let rule else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode), rule) == errSecSuccess
    }
    nonisolated private static func tool(_ path: String, _ args: [String]) throws -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path); p.arguments = args
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
        return p.terminationStatus == 0
    }

    /// Attend que l'app soit fermée : remplacée ouverte, macOS ne la reconnaîtrait plus. En cas d'échec, l'ancienne reste.
    nonisolated static func replace(_ new: URL, _ app: URL, _ reopen: Bool) throws { try replace(new, app, reopen, waiting: ProcessInfo.processInfo.processIdentifier) }
    nonisolated static func replace(_ new: URL, _ app: URL, _ reopen: Bool, waiting pid: Int32) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-f", "-c", script, "oneshoot-maj", String(pid), new.path, app.path, reopen ? "1" : "0"]
        p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try p.run()
    }
    nonisolated private static let script = """
    pid=$1 new=$2 app=$3 again=$4 old="${3:h}/.OneShoot-ancienne.app"
    for i in {1..2400}; do kill -0 $pid 2>/dev/null || break; sleep 0.25; done
    kill -0 $pid 2>/dev/null && exit 1
    if [[ -d "$new" && -d "$app" ]]; then
      rm -rf "$old"
      if mv "$app" "$old"; then
        if mv "$new" "$app"; then rm -rf "$old"; else mv "$old" "$app"; fi
      fi
      rm -rf "$new"
    fi
    [[ $again == 1 ]] || exit 0
    for i in {1..4}; do
      sleep 1.5; open "$app"; sleep 1.5
      pgrep -f "^$app/Contents/MacOS/" >/dev/null && exit 0
    done
    """
}

import SwiftUI

/// Bouton de mise à jour, dans l'en-tête.
struct UpdateButton: View {
    @ObservedObject var updater: Updater
    let tight: Bool
    var body: some View {
        Button { Task { await updater.run() } } label: {
            switch updater.state {
            case .idle: if tight { Image(systemName: "arrow.triangle.2.circlepath").accessibilityLabel(tr("Rechercher une mise à jour")) } else { Label(tr("Mises à jour"), systemImage: "arrow.triangle.2.circlepath") }
            case .checking: ProgressView().controlSize(.small).frame(width: 16, height: 16)
            case .available: if tight { Image(systemName: "arrow.down.circle.fill").accessibilityLabel(tr("Mettre à jour")) } else { Label(tr("Mettre à jour"), systemImage: "arrow.down.circle.fill") }
            case .downloading(let v): Text("\(Int(v * 100)) %").monospacedDigit()
            case .ready: if tight { Image(systemName: "arrow.clockwise.circle.fill").accessibilityLabel(tr("Relancer pour mettre à jour")) } else { Label(tr("Relancer"), systemImage: "arrow.clockwise.circle.fill") }
            }
        }
        .buttonStyle(BoxButton(filled: strong)).fixedSize().help(hint)
    }
    private var strong: Bool { switch updater.state { case .available, .ready: true; default: false } }
    private var hint: String {
        switch updater.state {
        case .idle: tr("Rechercher une mise à jour. Version \(updater.version).")
        case .checking: tr("Recherche d’une mise à jour…")
        case .available(let r): tr("Installe la version \(r.version), puis rouvre OneShoot")
        case .downloading: tr("Téléchargement de la mise à jour…")
        case .ready(let r): tr("La version \(r.version) est prête : OneShoot se ferme et se rouvre")
        }
    }
}
