import Foundation

/// Un outil proposé à un assistant. Noms et descriptions sont en anglais : ce sont les assistants qui les lisent.
public struct MCPTool {
    public let name: String, about: String, fields: [String: Any], needed: [String]
    /// Ne change rien ; peut enlever quelque chose.
    public let reads: Bool, removes: Bool
    public init(_ name: String, _ about: String, _ fields: [String: Any] = [:], needed: [String] = [], reads: Bool = false, removes: Bool = false) {
        self.name = name; self.about = about; self.fields = fields; self.needed = needed; self.reads = reads; self.removes = removes
    }
    var listed: [String: Any] {
        ["name": name, "description": about, "inputSchema": ["type": "object", "properties": fields, "required": needed, "additionalProperties": false] as [String: Any],
         "annotations": ["readOnlyHint": reads, "destructiveHint": removes, "openWorldHint": false]]
    }
}

/// Réponse d'un outil : du texte, des images, ou un refus expliqué.
public struct MCPReply {
    public var content: [[String: Any]], failed: Bool
    public init(content: [[String: Any]], failed: Bool = false) { self.content = content; self.failed = failed }
    public static func text(_ s: String) -> MCPReply { MCPReply(content: [["type": "text", "text": s]]) }
    public static func refusal(_ s: String) -> MCPReply { MCPReply(content: [["type": "text", "text": s]], failed: true) }
    public static func image(_ d: Data, type: String) -> [String: Any] { ["type": "image", "data": d.base64EncodedString(), "mimeType": type] }

    public var data: Data { MCP.line(["content": content, "isError": failed]) }
    public init?(data: Data) {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let c = o["content"] as? [[String: Any]] else { return nil }
        content = c; failed = o["isError"] as? Bool ?? false
    }
}

/// Le protocole MCP, sans rien savoir de ce que font les outils ni du chemin que prennent les messages.
public enum MCP {
    /// De la plus récente à la plus ancienne.
    public static let versions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
    /// Une ligne de JSON, sans retour à la ligne à l'intérieur.
    public static func line(_ o: [String: Any]) -> Data { (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data("{}".utf8) }

    /// Nom d'un assistant, tel qu'il se présente : on n'en garde que de quoi l'afficher.
    public static func tidy(_ name: String?) -> String {
        let t = String((name ?? "").unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || " -_.".unicodeScalars.contains($0) }.prefix(40).map(Character.init)).trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? tr("Un assistant") : t
    }
    /// Comment l'assistant se présente, si ce message le dit.
    public static func client(in line: Data) -> String? {
        guard let o = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any], o["method"] as? String == "initialize" else { return nil }
        let info = (o["params"] as? [String: Any])?["clientInfo"] as? [String: Any]
        return tidy(info?["title"] as? String ?? info?["name"] as? String)
    }

    /// Répond à un message ; rien pour une simple annonce.
    public static func answer(_ line: Data, version: String, guide: String, tools: [MCPTool], call: (String, [String: Any]) async -> MCPReply) async -> Data? {
        func reply(_ id: Any, _ result: [String: Any]) -> Data { Self.line(["jsonrpc": "2.0", "id": id, "result": result]) }
        func fault(_ id: Any, _ code: Int, _ why: String) -> Data { Self.line(["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": why] as [String: Any]]) }
        guard let any = try? JSONSerialization.jsonObject(with: line) else { return fault(NSNull(), -32700, "Parse error") }
        guard let o = any as? [String: Any], let method = o["method"] as? String else {
            // Une réponse à une question qu'on n'a pas posée : rien à en faire.
            if let o = any as? [String: Any], o["result"] != nil || o["error"] != nil { return nil }
            return fault(NSNull(), -32600, "Invalid request")
        }
        guard let id = o["id"], id is String || id is NSNumber else { return nil }
        let params = o["params"] as? [String: Any] ?? [:]
        switch method {
        case "initialize":
            let asked = params["protocolVersion"] as? String ?? ""
            return reply(id, ["protocolVersion": versions.contains(asked) ? asked : versions[0], "capabilities": ["tools": [String: Any]()], "serverInfo": ["name": "oneshoot", "title": "OneShoot", "version": version], "instructions": guide])
        case "ping": return reply(id, [:])
        case "tools/list": return reply(id, ["tools": tools.map(\.listed)])
        case "tools/call":
            guard let name = params["name"] as? String, tools.contains(where: { $0.name == name }) else { return fault(id, -32602, "Unknown tool") }
            let r = await call(name, params["arguments"] as? [String: Any] ?? [:])
            return reply(id, ["content": r.content, "isError": r.failed])
        default: return fault(id, -32601, "Method not found")
        }
    }
}
