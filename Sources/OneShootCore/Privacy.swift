import CoreGraphics
import Foundation

extension Annotation {
    /// Déplacée en entier, avec le point qu'une bulle ou une loupe montre : l'image a bougé dessous.
    public func shifted(dx: CGFloat, dy: CGFloat) -> Annotation {
        var a = moved(dx: dx, dy: dy)
        if kind == .callout || kind == .loupe { a.end.x += dx; a.end.y += dy }
        return a
    }
}

extension EditState {
    /// Floutages qui cachent vraiment ; une ombre laisse lire.
    public var hiding: [Annotation] { annotations.filter { $0.kind == .pixelate && $0.blur != .shade } }
    /// Vrai si ce point est sous un floutage.
    public func hides(_ p: CGPoint) -> Bool { hiding.contains { $0.blurArea.contains(p) } }
    /// Vrai si l'original garde quelque chose que l'image finale ne montre pas : zone floutée ou partie recadrée.
    public func hidesSomething(size: CGSize) -> Bool {
        let full = CGRect(origin: .zero, size: size), sheet = (crop ?? full).insetBy(dx: -0.5, dy: -0.5)
        return !hiding.isEmpty || !sheet.contains(full) || pictures.contains { !sheet.contains($0.pictureArea) }
    }

    /// Image où les floutages sont inscrits et les bords recadrés retirés, avec les annotations remises à leur place.
    /// Ce qu'on voit ne change pas, mais ce qui était caché n'y est plus.
    public func burnt(into image: CGImage, scale: CGFloat) -> (image: CGImage, state: EditState)? {
        if !pictures.isEmpty {
            guard let f = flattened(into: image, scale: scale) else { return nil }
            return f.state.burnt(into: f.image, scale: scale)
        }
        guard let flat = Renderer.render(image: image, scale: scale, state: EditState(annotations: hiding)) else { return nil }
        var out = self
        let areas = hiding.map(\.blurArea)
        out.annotations = annotations.filter { $0.kind != .pixelate || $0.blur == .shade }
            .compactMap { $0.kind == .fill ? $0.maskWithout(areas, sheet: crop) : $0 }
        guard let c = crop else { return (flat, out) }
        let px = CGRect(x: c.minX * scale, y: c.minY * scale, width: c.width * scale, height: c.height * scale).integral
            .intersection(CGRect(x: 0, y: 0, width: flat.width, height: flat.height))
        guard !px.isNull, px.width >= 1, px.height >= 1, let part = flat.cropping(to: px) else { return nil }
        // Une copie : `cropping` garderait toute l'image derrière elle.
        guard let alone = Renderer.render(image: part, scale: scale, state: EditState()) else { return nil }
        let dx = -px.minX / scale, dy = -px.minY / scale
        out.annotations = out.annotations.map { $0.shifted(dx: dx, dy: dy) }
        let sheet = c.offsetBy(dx: dx, dy: dy), full = CGRect(x: 0, y: 0, width: px.width / scale, height: px.height / scale)
        let same = abs(sheet.minX - full.minX) < 1 && abs(sheet.minY - full.minY) < 1 && abs(sheet.maxX - full.maxX) < 1 && abs(sheet.maxY - full.maxY) < 1
        out.crop = same ? nil : sheet
        return (alone, out)
    }
}

extension CaptureStore {
    /// Remplace pour de bon l'original par l'image sans ce qui était caché. Le dossier change d'un coup, ou pas du tout.
    /// Le texte lu dans l'ancienne image disparaît avec elle.
    public func eraseHidden(_ rec: CaptureRecord) throws -> CaptureRecord {
        guard let image = original(rec.id), let (new, state) = rec.state.burnt(into: image, scale: rec.scale),
              let png = Renderer.pngData(new, scale: rec.scale) else { throw StoreError.encoding }
        let out = rec.with(state: state, pixelWidth: new.width, pixelHeight: new.height)
        let fm = FileManager.default, place = folder(rec.id)
        let temp = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: place, create: true)
        defer { try? fm.removeItem(at: temp) }
        let next = temp.appendingPathComponent(rec.id.uuidString, isDirectory: true)
        try fm.createDirectory(at: next, withIntermediateDirectories: true)
        try png.write(to: next.appendingPathComponent("original.png"))
        try JSONEncoder().encode(out).write(to: next.appendingPathComponent("capture.json"))
        _ = try fm.replaceItemAt(place, withItemAt: next)
        return out
    }
}

/// Vieilles captures à mettre à la corbeille, quand l'utilisateur l'a demandé.
public enum Cleanup {
    /// En jours ; zéro : jamais.
    public static let choices = [0, 30, 90, 365]
    /// Les favoris et les captures rangées dans un dossier restent toujours.
    public static func old(_ list: [CaptureRecord], days: Int, now: Date = Date()) -> [CaptureRecord] {
        guard days > 0, let limit = Calendar.current.date(byAdding: .day, value: -days, to: now) else { return [] }
        return list.filter { $0.createdAt < limit && !$0.isFavorite && $0.project == nil }
    }
}
