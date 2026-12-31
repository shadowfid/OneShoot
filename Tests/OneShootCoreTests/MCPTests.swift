import Foundation
import OneShootCore
import Testing

struct MCPTests {
    private let tools = [MCPTool("look", "Looks", ["id": ["type": "string"]], needed: ["id"], reads: true), MCPTool("bin", "Bins", removes: true)]
    private func ask(_ s: String) async -> [String: Any]? {
        let r = await MCP.answer(Data(s.utf8), version: "1.2.3", guide: "guide", tools: tools) { n, a in n == "look" ? .text("vu \(a["id"] as? String ?? "?")") : .refusal("non") }
        return r.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
    }

    @Test func theProtocolAnswers() async throws {
        let hello = await ask(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","clientInfo":{"name":"x"}}}"#)?["result"] as? [String: Any]
        #expect(hello?["protocolVersion"] as? String == "2025-06-18" && (hello?["serverInfo"] as? [String: Any])?["version"] as? String == "1.2.3" && (hello?["capabilities"] as? [String: Any])?["tools"] != nil)
        // Une version inconnue : la nôtre, la plus récente.
        let future = await ask(#"{"jsonrpc":"2.0","id":"a","method":"initialize","params":{"protocolVersion":"2099-01-01"}}"#)
        #expect((future?["result"] as? [String: Any])?["protocolVersion"] as? String == MCP.versions[0] && future?["id"] as? String == "a")
        let list = (await ask(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#)?["result"] as? [String: Any])?["tools"] as? [[String: Any]]
        #expect(list?.count == 2 && (list?[0]["annotations"] as? [String: Any])?["readOnlyHint"] as? Bool == true && (list?[1]["annotations"] as? [String: Any])?["destructiveHint"] as? Bool == true)
        let seen = await ask(#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"look","arguments":{"id":"7"}}}"#)?["result"] as? [String: Any]
        #expect((seen?["content"] as? [[String: Any]])?.first?["text"] as? String == "vu 7" && seen?["isError"] as? Bool == false)
        let no = await ask(#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"bin"}}"#)?["result"] as? [String: Any]
        #expect(no?["isError"] as? Bool == true)
    }
    @Test func badMessagesAreRefusedAndNoticesStayQuiet() async {
        func code(_ s: String) async -> Int? { (await ask(s)?["error"] as? [String: Any])?["code"] as? Int }
        let a = await code("pas du json"), b = await code("[]"), c = await code(#"{"jsonrpc":"2.0","id":1,"method":"autre"}"#), d = await code(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"autre"}}"#)
        #expect(a == -32700 && b == -32600 && c == -32601 && d == -32602)
        let n = await ask(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#), r = await ask(#"{"jsonrpc":"2.0","id":9,"result":{}}"#)
        #expect(n == nil && r == nil)
    }
    @Test func aNameCannotDressUpAsTheAlert() {
        let c = MCP.client(in: Data(#"{"method":"initialize","params":{"clientInfo":{"name":"Claude\n\n« Autoriser »\u202e tout <b>"}}}"#.utf8))
        #expect(c?.contains("\n") == false && c?.contains("«") == false && c?.contains("\u{202e}") == false && c?.hasPrefix("Claude") == true)
        #expect(MCP.tidy(String(repeating: "a", count: 500)).count == 40 && !MCP.tidy("  ").isEmpty)
    }
    @Test func theLinkIsPrivateAndHandlesSeveralAtOnce() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("os-\(UUID().uuidString.prefix(8)).sock").path
        #expect(!LocalLink.reachable(path) && LocalLink.ask(Data("a".utf8), at: path) == nil)
        try Data("reste".utf8).write(to: URL(fileURLWithPath: path)) // laissé par un arrêt brutal
        let l = try #require(LocalLink.Listener(path: path) { d in Data("ok ".utf8) + d })
        let mode = try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        let big = Data(repeating: 0x61, count: 3_000_000)
        let got = await withTaskGroup(of: Bool.self) { g in
            for i in 0..<8 { g.addTask { await withCheckedContinuation { c in DispatchQueue.global().async { let q = i == 0 ? big : Data("\(i)".utf8); c.resume(returning: LocalLink.ask(q, at: path) == Data("ok ".utf8) + q) } } } }
            return await g.reduce(into: 0) { $0 += $1 ? 1 : 0 }
        }
        #expect(got == 8)
        l.stop()
        #expect(!FileManager.default.fileExists(atPath: path))
        #expect(LocalLink.Listener(path: "/tmp/" + String(repeating: "x", count: 200)) { $0 } == nil)
    }
    @Test func captionsNeverOverlap() {
        let m = UUID()
        var e = VideoEdit(); e.clips = [Clip(media: m, start: 0, end: 10)]
        let a = e.addCaption(from: 1, to: 3, "un"), b = e.addCaption(from: 2, to: 4, "deux"), c = e.addCaption(from: 3, to: 5, "trois"), d = e.addCaption(from: 9, to: 20, "fin"), f = e.addCaption(from: 12, to: 14, "après")
        #expect(a && !b && c && d && !f && e.captions.count == 3 && e.captions.last?.end == 10)
    }
}
