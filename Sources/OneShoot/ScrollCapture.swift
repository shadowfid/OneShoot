import AppKit
import OneShootCore

/// L'assemblage se fait hors du fil principal : l'écran reste fluide pendant qu'on défile.
private actor Assembly {
    private var stitcher: Stitcher?
    func add(_ image: CGImage) -> (Stitcher.Step, Int) {
        guard stitcher != nil else {
            stitcher = Stitcher(first: image)
            return (.still, image.height)
        }
        let step = stitcher!.add(image)
        return (step, stitcher!.height)
    }
    func finish() -> CGImage? { stitcher?.finish() }
}

/// Prend la même zone en continu pendant que l'utilisateur fait défiler la page, puis réunit le tout.
@MainActor
final class ScrollCapture {
    private var done = false, cancelled = false
    func finish() { done = true }

    /// `rect` : zone en points, origine en haut à gauche de l'écran. `area` : la même en coordonnées AppKit globales.
    func run(shot: ScreenShot, rect: CGRect, area: CGRect, includingSelf: Bool) async throws -> (image: CGImage, scale: CGFloat, full: Bool)? {
        let source = try await ScreenCapture.Source(shot.screen, includingSelf: includingSelf)
        let size = ScrollBar.size, visible = shot.screen.visibleFrame
        let bar = Countdown.panel(CGRect(origin: Countdown.place(beside: area, in: visible, size: size), size: size))
        let view = ScrollBar(finish: { [weak self] in self?.done = true }, cancel: { [weak self] in self?.cancelled = true })
        bar.contentView = view
        let panels = [Countdown.outline(area), bar]
        defer { panels.forEach { $0.orderOut(nil) } }
        panels.forEach { $0.orderFrontRegardless() }

        let assembly = Assembly()
        var full = false
        while !done, !cancelled {
            let (step, height) = await assembly.add(try await source.grab(rect))
            view.show(step, height: height)
            if step == .full { full = true; break }
            try await Task.sleep(for: .milliseconds(30))
        }
        guard !cancelled, let image = await assembly.finish() else { return nil }
        return (image, source.scale, full)
    }
}

final class ScrollBar: NSView {
    static let size = CGSize(width: 430, height: 52)
    let label = NSTextField(labelWithString: tr("Faites défiler doucement vers le bas"))
    let count = NSTextField(labelWithString: "")
    private let finish: () -> Void, cancel: () -> Void

    init(finish: @escaping () -> Void, cancel: @escaping () -> Void) {
        self.finish = finish
        self.cancel = cancel
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        wantsLayer = true
        layer?.backgroundColor = Theme.navyNS.cgColor
        layer?.cornerRadius = 10
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = .white
        label.frame = CGRect(x: 14, y: 26, width: 236, height: 18)
        count.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        count.textColor = NSColor.white.withAlphaComponent(0.8)
        count.frame = CGRect(x: 14, y: 9, width: 236, height: 15)
        addSubview(label); addSubview(count)
        button(tr("Annuler"), CGRect(x: 254, y: 11, width: 76, height: 30), NSColor.white.withAlphaComponent(0.16), #selector(cancelIt))
        button(tr("Terminer"), CGRect(x: 338, y: 11, width: 82, height: 30), Theme.redNS, #selector(finishIt))
    }
    required init?(coder: NSCoder) { fatalError("non utilisé") }

    private func button(_ title: String, _ r: CGRect, _ color: NSColor, _ action: Selector) {
        let b = FirstClickButton(frame: r)
        b.isBordered = false
        b.wantsLayer = true
        b.layer?.backgroundColor = color.cgColor
        b.layer?.cornerRadius = 6
        b.attributedTitle = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.white])
        b.target = self
        b.action = action
        addSubview(b)
    }
    @objc private func finishIt() { finish() }
    @objc private func cancelIt() { cancel() }

    func show(_ step: Stitcher.Step, height: Int) {
        // « Immobile » garde le dernier message : on peut s'arrêter juste après un défilement trop rapide.
        if step == .moved { label.stringValue = tr("Faites défiler doucement vers le bas") }
        if step == .lost { label.stringValue = tr("Trop vite : remontez un peu") }
        label.textColor = step == .lost ? .systemYellow : step == .moved ? .white : label.textColor
        count.stringValue = tr("Hauteur : \(height) px")
    }
}

/// Réagit au premier clic, même quand une autre app est devant.
final class FirstClickButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
