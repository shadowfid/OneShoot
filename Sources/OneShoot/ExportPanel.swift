import AppKit
import OneShootCore

struct ExportChoice: Codable, Equatable {
    var format = ExportFormat.png
    var reduced = false

    private static let key = "export"
    static func saved(_ defaults: UserDefaults) -> ExportChoice {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(ExportChoice.self, from: $0) } ?? ExportChoice()
    }
    func save(_ defaults: UserDefaults) { defaults.set(try? JSONEncoder().encode(self), forKey: Self.key) }
}

/// Fenêtre d'enregistrement, avec le format et la taille.
@MainActor
final class ExportPanel: NSObject {
    private let panel = NSSavePanel()
    private let format = NSPopUpButton()
    private let reduced = NSButton(checkboxWithTitle: "Taille réduite, pour un e-mail", target: nil, action: nil)
    private(set) var choice: ExportChoice

    init(name: String, choice: ExportChoice) {
        self.choice = choice
        super.init()
        format.addItems(withTitles: ExportFormat.allCases.map(\.label))
        format.selectItem(at: ExportFormat.allCases.firstIndex(of: choice.format)!)
        reduced.state = choice.reduced ? .on : .off
        for c in [format, reduced] as [NSControl] { c.target = self; c.action = #selector(changed) }
        let row = NSStackView(views: [NSTextField(labelWithString: "Format :"), format, reduced])
        row.spacing = 10
        row.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
        row.setFrameSize(row.fittingSize)
        panel.accessoryView = row
        panel.nameFieldStringValue = name
        changed()
    }

    @objc private func changed() {
        choice = ExportChoice(format: ExportFormat.allCases[format.indexOfSelectedItem], reduced: reduced.state == .on)
        panel.allowedContentTypes = [choice.format.type] // corrige aussi l'extension du nom
    }

    func run() -> URL? { panel.runModal() == .OK ? panel.url : nil }
}
