import AppKit
import OneShootCore
import Testing
@testable import OneShoot

/// Sans réseau, et jamais sur l'app installée.
@MainActor struct UpdaterTests {
    private let answer = Data(#"{"tag_name":"v0.40.0","assets":[{"name":"OneShoot.dmg","browser_download_url":"https://github.com/shadowfid/OneShoot/releases/download/v0.40.0/OneShoot.dmg","digest":"sha256:AB12"}]}"#.utf8)

    private func updater(_ version: String = "0.32.0", place: URL? = nil) throws -> (Updater, UserDefaults, URL, () -> Void) {
        let room = place ?? FileManager.default.temporaryDirectory.appendingPathComponent("oneshoot-maj-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: room, withIntermediateDirectories: true)
        let name = "oneshoot-essais-\(UUID().uuidString)", d = try #require(UserDefaults(suiteName: name))
        let u = Updater(defaults: d, version: version, app: room.appendingPathComponent("OneShoot.app"))
        u.fetch = { [answer] _ in answer }
        u.prepare = { _, app, _ in app.deletingLastPathComponent().appendingPathComponent(".OneShoot-maj.app") }
        u.launch = { _, _, _ in Issue.record("pas attendu") }; u.quit = { Issue.record("pas attendu") }
        return (u, d, room, { d.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: room) })
    }

    @Test func versionsCompareByNumber() {
        #expect(Updater.newer("0.32.0", than: "0.9.1") && Updater.newer("1.0", than: "0.99.9") && Updater.newer("0.28.1", than: "0.28"))
        #expect(!Updater.newer("0.32.0", than: "0.32") && !Updater.newer("0.31.9", than: "0.32.0"))
    }
    @Test func onlyOurReleasesAreRead() {
        #expect(Updater.read(answer) == .init(version: "0.40.0", url: URL(string: "https://github.com/shadowfid/OneShoot/releases/download/v0.40.0/OneShoot.dmg")!, sha: "ab12"))
        let elsewhere = String(decoding: answer, as: UTF8.self).replacingOccurrences(of: "github.com/shadowfid", with: "example.com/shadowfid")
        #expect(Updater.read(Data(elsewhere.utf8)) == nil && Updater.read(Data("{}".utf8)) == nil)
    }
    @Test func oneClickDoesItAll() async throws {
        let (u, d, room, clean) = try updater()
        defer { clean() }
        var done: [String] = []
        u.launch = { new, app, again in done.append("\(new.lastPathComponent) \(app.lastPathComponent) \(again)"); #expect(app.deletingLastPathComponent().path == room.path) }
        u.quit = { done.append("quitte") }
        await u.run()
        #expect(done == [".OneShoot-maj.app OneShoot.app true", "quitte"] && d.string(forKey: "majVersion") == "0.40.0")
    }
    @Test func upToDateIsSaid() async throws {
        let (u, _, _, clean) = try updater("0.40.0")
        defer { clean() }
        var told = ""
        u.tell = { told = $0 }
        await u.run()
        #expect(u.state == .idle && told.contains("à jour"))
    }
    @Test func aRecordingIsNeverCut() async throws {
        let (u, _, _, clean) = try updater()
        defer { clean() }
        var said = ""
        u.fail = { said = $0 }; u.busy = { true }
        await u.run()
        guard case .ready = u.state else { Issue.record("\(u.state)"); return }
        #expect(said.contains("enregistrement"))
    }
    @Test func aBadFileChangesNothing() async throws {
        let (u, d, _, clean) = try updater()
        defer { clean() }
        var said = ""
        u.fail = { said = $0 }; u.prepare = { _, _, _ in throw Updater.Failure.signature }
        await u.run()
        guard case .available = u.state else { Issue.record("\(u.state)"); return }
        #expect(said.contains("signature") && d.string(forKey: "majVersion") == nil)
    }
    @Test func theModeDecidesWhatHappensAlone() async throws {
        let (u, d, _, clean) = try updater()
        defer { clean() }
        #expect(u.mode == .notify)
        d.set("manual", forKey: "majMode")
        let still = Updater(defaults: d, version: "0.32.0")
        still.fetch = { _ in Issue.record("pas de réseau en mode manuel"); return Data() }
        await still.look()
        #expect(still.mode == .manual && still.state == .idle)
        // Prévenir : le bouton change, rien n'est téléchargé. Une seule recherche par jour.
        let now = Date()
        await u.look(now: now)
        guard case .available(let r) = u.state else { Issue.record("\(u.state)"); return }
        u.finish()
        var asked = 0
        let next = Updater(defaults: d, version: "0.32.0")
        next.mode = .notify // rallume ; la date de la dernière recherche reste
        next.fetch = { [answer] _ in asked += 1; return answer }
        await next.look(now: now.addingTimeInterval(3600))
        #expect(asked == 0)
        await next.look(now: now.addingTimeInterval(86_400))
        #expect(asked == 1 && r.version == "0.40.0")
    }
    @Test func automaticWaitsForTheAppToQuit() async throws {
        let (u, _, _, clean) = try updater()
        defer { clean() }
        u.mode = .auto
        for _ in 0..<100 { if case .ready = u.state { break }; try await Task.sleep(for: .milliseconds(20)) }
        guard case .ready = u.state else { Issue.record("\(u.state)"); return }
        var again: Bool?
        u.launch = { again = $2 }
        u.finish()
        #expect(again == false)
    }
    @Test func theAppIsReplacedOnceClosed() async throws {
        let room = FileManager.default.temporaryDirectory.appendingPathComponent("oneshoot maj \(UUID().uuidString)"), fm = FileManager.default
        defer { try? fm.removeItem(at: room) }
        let app = room.appendingPathComponent("OneShoot.app"), new = room.appendingPathComponent(".OneShoot-maj.app")
        for (u, t) in [(app, "ancienne"), (new, "nouvelle")] { try fm.createDirectory(at: u, withIntermediateDirectories: true); try Data(t.utf8).write(to: u.appendingPathComponent("quoi")) }
        func what() -> String? { try? String(contentsOf: app.appendingPathComponent("quoi"), encoding: .utf8) }
        let running = Process()
        running.executableURL = URL(fileURLWithPath: "/bin/sleep"); running.arguments = ["30"]
        try running.run()
        try Updater.replace(new, app, false, waiting: running.processIdentifier)
        try await Task.sleep(for: .milliseconds(700))
        #expect(what() == "ancienne")
        running.terminate()
        for _ in 0..<100 { if what() == "nouvelle" { break }; try await Task.sleep(for: .milliseconds(50)) }
        try await Task.sleep(for: .milliseconds(300))
        let left = try fm.contentsOfDirectory(atPath: room.path)
        #expect(what() == "nouvelle" && left == ["OneShoot.app"])
    }
    @Test func theAppleRuleIsStrict() {
        var r: SecRequirement?
        #expect(SecRequirementCreateWithString(Updater.rule(team: "ABCDE12345") as CFString, [], &r) == errSecSuccess && r != nil)
        // Une app d'Apple, ou d'une autre équipe, n'est pas la nôtre.
        #expect(!Updater.signed(URL(fileURLWithPath: "/System/Applications/Calculator.app"), team: "ABCDE12345"))
    }
    /// ONESHOOT_DMG=chemin:version — une version publiée, dépliée dans un dossier d'essai.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ONESHOOT_DMG"] != nil)) func aPublishedDiskPassesTheChecks() throws {
        let p = try #require(ProcessInfo.processInfo.environment["ONESHOOT_DMG"]).split(separator: ":").map(String.init), fm = FileManager.default
        let room = fm.temporaryDirectory.appendingPathComponent("oneshoot-dmg-\(UUID().uuidString)")
        try fm.createDirectory(at: room, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: room) }
        let app = room.appendingPathComponent("OneShoot.app"), dmg = URL(fileURLWithPath: p[0])
        let new = try Updater.unpack(dmg, version: p[1], beside: app, room: room)
        #expect(Updater.signed(new))
        // Une autre version que celle annoncée, ou un seul octet changé : refusée.
        #expect(throws: Updater.Failure.self) { try Updater.unpack(dmg, version: "9.9.9", beside: app, room: room) }
        let again = try Updater.unpack(dmg, version: p[1], beside: app, room: room), logo = again.appendingPathComponent("Contents/Resources/olorun-logo.png")
        try (Data(contentsOf: logo) + Data([0])).write(to: logo)
        #expect(!Updater.signed(again))
    }
}
