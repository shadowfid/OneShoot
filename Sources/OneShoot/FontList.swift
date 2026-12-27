import AppKit
import OneShootCore
import SwiftUI

/// Choix d'une police : celles de OneShoot d'abord, puis toutes celles du Mac, chacune écrite dans son dessin.
struct FontList: View {
    let current: Style
    let choose: (String?, FontStyle?) -> Void
    @ViewState private var search = ""

    static var own: [(FontStyle, String)] { [(.system, tr("Moderne")), (.rounded, tr("Ronde")), (.serif, tr("Classique")), (.mono, tr("Code")), (.hand, tr("Manuscrite"))] }
    /// Les noms qui commencent par un point sont réservés à macOS.
    private static let families = NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") }.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }

    static func name(_ s: Style) -> String { s.family ?? own.first { $0.0 == s.font }?.1 ?? tr("Moderne") }
    static func sample(_ family: String?, _ style: FontStyle, _ size: CGFloat) -> Font { family.map { .custom($0, size: size) } ?? Font(style.font(size) as CTFont) }
    static func matching(_ q: String) -> [String] { q.isEmpty ? families : families.filter { $0.localizedStandardContains(q) } }

    var body: some View {
        let q = search.trimmingCharacters(in: .whitespaces)
        VStack(spacing: 0) {
            TextField(tr("Chercher une police"), text: $search).textFieldStyle(.roundedBorder).padding(10)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if q.isEmpty {
                        ForEach(Self.own, id: \.0) { f, name in row(name, Self.sample(nil, f, 15), current.family == nil && current.font == f) { choose(nil, f) } }
                        Divider().padding(.vertical, 4)
                    }
                    ForEach(Self.matching(q), id: \.self) { f in row(f, .custom(f, size: 15), current.family == f) { choose(f, nil) } }
                    if Self.matching(q).isEmpty { Text(tr("Aucune police de ce nom")).font(.system(size: 13)).foregroundStyle(Theme.slate).padding(12) }
                }
                .padding(6)
            }
        }
        .frame(width: 270, height: 380)
    }

    private func row(_ name: String, _ font: Font, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(name).font(font).lineLimit(1)
                Spacer(minLength: 6)
                if on { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)) }
            }
            .padding(.horizontal, 8).frame(height: 30)
            .foregroundStyle(on ? .white : Theme.navy)
            .background(RoundedRectangle(cornerRadius: 5).fill(on ? Theme.navy : .clear)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(name).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
}
