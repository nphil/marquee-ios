import SwiftUI

/// One line of outcome under a control: a symbol in its role's colour, then the words, which carry the
/// meaning on their own.
struct StatusLine: View {
    let symbol: String
    let tint: Color
    let text: String
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(text)
                .foregroundStyle(theme.ink)
        }
        .multilineTextAlignment(.leading)
        .accessibilityElement(children: .combine)
    }
}

/// The panel of a notice that stands over a list, pinned to its top edge.
private struct BannerPanel: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        content
            .background(theme.glass, in: shape)
            .overlay { shape.strokeBorder(theme.edge, lineWidth: 1) }
            .shadow(color: theme.mode == .light ? theme.ink.opacity(0.08) : .clear, radius: 2, y: 2)
            .padding(.horizontal, Space.inset)
            .padding(.vertical, Space.s2)
    }
}

extension View {
    func bannerPanel() -> some View { modifier(BannerPanel()) }
}

struct ProblemLine: View {
    let text: String
    @Environment(\.theme) private var theme

    var body: some View {
        StatusLine(symbol: "exclamationmark.circle.fill", tint: theme.danger, text: text)
            .diagShown(text, category: "problem")
    }
}
