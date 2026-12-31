import AppKit
import OneShootCore
import SwiftUI

/// Réglage du serveur MCP : ce qu'il permet, ce qu'il expose, et comment y relier un assistant.
struct AssistantOptions: View {
    @ObservedObject var assistant: Assistant
    let pasteboard: NSPasteboard
    @ViewState private var copied = ""

    static var program: String { Bundle.main.executablePath ?? "/Applications/OneShoot.app/Contents/MacOS/OneShoot" }
    static func command(_ p: String) -> String { "claude mcp add --scope user oneshoot -- '\(p.replacingOccurrences(of: "'", with: "'\\''"))' --mcp" }
    static func settings(_ p: String) -> String {
        let o: [String: Any] = ["mcpServers": ["oneshoot": ["command": p, "args": ["--mcp"]] as [String: Any]]]
        return (try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
    private func copy(_ s: String, _ what: String) { pasteboard.clearContents(); pasteboard.setString(s, forType: .string); copied = what }
    private func small(_ s: String) -> some View { Text(s).font(.system(size: 12)).foregroundStyle(Theme.slate).fixedSize(horizontal: false, vertical: true) }

    private func option(_ name: String, _ on: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            Text(name).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Toggle(name, isOn: on).toggleStyle(.switch).controlSize(.small).labelsHidden()
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text(tr("Laisser un assistant se servir de OneShoot")).font(.system(size: 13, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Toggle(tr("Laisser un assistant se servir de OneShoot"), isOn: Binding(get: { assistant.on }, set: { assistant.set($0) })).toggleStyle(.switch).controlSize(.small).labelsHidden()
            }
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(tr("Les images et les textes qu’il consulte partent chez le fournisseur de l’assistant. Un mot de passe visible sur une capture partirait aussi : floutez-le avant."))
                    .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            }
            .padding(10).background(RoundedRectangle(cornerRadius: 6).fill(Color.orange.opacity(0.12)))
            small(tr("Il peut chercher et regarder vos captures et vos vidéos, les annoter, écrire des guides et préparer des montages. Il peut aussi faire une capture d’écran et mettre des éléments à la corbeille du Mac."))
            small(tr("Seules les apps de ce Mac peuvent s’y relier. Rien n’est ouvert sur le réseau."))
            if assistant.on {
                Divider()
                option(tr("Demander avant chaque capture"), $assistant.asksCapture)
                    .help(tr("Éteint, la capture se fait dès que l’assistant la demande."))
                option(tr("M’alerter avant de mettre à la corbeille"), $assistant.warnsTrash)
                    .help(tr("Éteint, les éléments partent sans question. Ils restent dans la corbeille du Mac tant qu’elle n’est pas vidée."))
                Divider()
                Text(tr("Relier un assistant")).font(.system(size: 13, weight: .semibold))
                Button { copy(Self.command(Self.program), "c") } label: { Label(copied == "c" ? tr("Copié") : tr("Copier la commande pour Claude Code"), systemImage: copied == "c" ? "checkmark" : "terminal") }
                    .buttonStyle(BoxButton()).help(tr("À coller dans le Terminal"))
                Button { copy(Self.settings(Self.program), "r") } label: { Label(copied == "r" ? tr("Copié") : tr("Copier le réglage pour une autre app"), systemImage: copied == "r" ? "checkmark" : "curlybraces") }
                    .buttonStyle(BoxButton()).help(tr("À coller dans le fichier de réglages MCP de l’app, Claude Desktop ou Cursor par exemple"))
                if !assistant.log.isEmpty {
                    Divider()
                    Text(tr("Dernières demandes")).font(.system(size: 13, weight: .semibold))
                    ForEach(assistant.log.prefix(5)) { e in
                        HStack(spacing: 6) {
                            Image(systemName: e.done ? "checkmark.circle" : "xmark.circle").foregroundStyle(e.done ? .green : .orange)
                            Text(e.done ? e.what : tr("Non abouti : \(e.what)")).lineLimit(1)
                            Spacer(minLength: 6)
                            Text(e.date, style: .time).foregroundStyle(Theme.slate)
                        }
                        .font(.system(size: 12)).help(e.who)
                    }
                }
            }
        }
    }
}
