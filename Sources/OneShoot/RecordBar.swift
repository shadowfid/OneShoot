import AppKit
import OneShootCore

/// Temps écoulé, pause et arrêt. Jamais dans la vidéo.
final class RecordBar: NSView {
    static let size = CGSize(width: 316, height: 52)
    let time = NSTextField(labelWithString: "0:00")
    private let dot = NSView()
    private(set) var pauseButton: NSButton!, stopButton: NSButton!
    private let pause: () -> Void, stop: () -> Void

    init(pause: @escaping () -> Void, stop: @escaping () -> Void) {
        self.pause = pause; self.stop = stop
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        wantsLayer = true
        layer?.backgroundColor = Theme.navyNS.cgColor
        layer?.cornerRadius = 10
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 6
        dot.frame = CGRect(x: 16, y: 20, width: 12, height: 12)
        addSubview(dot)
        time.font = .monospacedDigitSystemFont(ofSize: 18, weight: .semibold)
        time.textColor = .white
        time.frame = CGRect(x: 36, y: 14, width: 84, height: 24)
        addSubview(time)
        pauseButton = button(tr("Pause"), CGRect(x: 124, y: 11, width: 92, height: 30), NSColor.white.withAlphaComponent(0.16), #selector(pauseIt))
        stopButton = button(tr("Terminer"), CGRect(x: 224, y: 11, width: 82, height: 30), Theme.redNS, #selector(stopIt))
        show(0, paused: false)
    }
    required init?(coder: NSCoder) { fatalError("non utilisé") }

    private func button(_ title: String, _ r: CGRect, _ color: NSColor, _ action: Selector) -> NSButton {
        let b = FirstClickButton(frame: r)
        b.isBordered = false
        b.wantsLayer = true
        b.layer?.backgroundColor = color.cgColor
        b.layer?.cornerRadius = 6
        b.target = self
        b.action = action
        name(b, title)
        addSubview(b)
        return b
    }
    private func name(_ b: NSButton, _ t: String) {
        b.attributedTitle = NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.white])
    }
    @objc private func pauseIt() { pause() }
    @objc private func stopIt() { stop() }

    func show(_ seconds: Double, paused: Bool) {
        time.stringValue = clock(seconds)
        time.setAccessibilityLabel(paused ? tr("En pause, \(clock(seconds))") : tr("Enregistrement, \(clock(seconds))"))
        dot.layer?.backgroundColor = (paused ? NSColor.systemYellow : Theme.redNS).cgColor
        name(pauseButton, paused ? tr("Reprendre") : tr("Pause"))
    }
}
