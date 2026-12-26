import MarqueeCore
import SwiftUI

/// The backdrop at its natural 16:9, full width and uncropped, fading into the canvas over its lower part
/// (DESIGN §8.3). Above it, under the status and navigation bars, the art runs on as a blurred mirror of its
/// top edge, so it bleeds to the top of the screen without the bars hiding a third of it. With `bleeds`
/// off, a rounded card beside the title (landscape). Without a backdrop the poster stands in, blurred.
struct DetailHero: View {
    let backdrop: String?
    let poster: String?
    let size: CGSize
    /// The trailer that plays over the art once the page has been in view for a moment.
    var trailer: TrailerPlan?
    /// The bars' height above the backdrop.
    var reach: CGFloat = 0
    var bleeds = true

    @Environment(\.theme) private var theme

    var body: some View {
        if bleeds {
            VStack(spacing: 0) {
                if reach > 0 {
                    art
                        .scaleEffect(x: 1, y: -1)
                        .frame(height: min(reach, size.height), alignment: .bottom)
                        .clipped()
                        .blur(radius: Space.s6, opaque: true)
                }
                art
                    .overlay {
                        if let trailer {
                            TrailerPreview(plan: trailer) { fade }
                        } else {
                            fade
                        }
                    }
            }
        } else {
            art
                .overlay {
                    if let trailer {
                        TrailerPreview(plan: trailer) { EmptyView() }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        }
    }

    /// Eased, so the art keeps its colour longer than a straight ramp, and at 85% canvas where the title
    /// starts, `Space.s7` above the foot (DESIGN §5.3).
    private var fade: some View {
        let title = 1 - Space.s7 / max(size.height, 1)
        return LinearGradient(
            stops: [
                .init(color: theme.canvas.opacity(0), location: title - 0.45),
                .init(color: theme.canvas.opacity(0.2), location: title - 0.3),
                .init(color: theme.canvas.opacity(0.55), location: title - 0.15),
                .init(color: theme.canvas.opacity(0.85), location: title),
                .init(color: theme.canvas, location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private var art: some View {
        ZStack {
            if let backdrop {
                PlexArtView(path: backdrop, size: size)
            } else {
                PlexArtView(path: poster, size: size)
                    .blur(radius: Space.s6, opaque: true)
            }
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
    }
}

/// The page's shape while it loads, in the layout the page will have.
struct DetailSkeleton: View {
    let width: CGFloat

    @Environment(\.theme) private var theme
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        let landscape = verticalSizeClass == .compact
        Group {
            if landscape {
                let cardWidth = max(((width - Space.inset * 2 - Space.s6) / 2).rounded(.down), 1)
                HStack(alignment: .top, spacing: Space.s6) {
                    RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                        .fill(theme.trackOff)
                        .frame(width: cardWidth, height: (cardWidth * 9 / 16).rounded())
                    lines
                }
                .padding(.horizontal, Space.inset)
                .padding(.top, Space.s3)
            } else {
                VStack(alignment: .leading, spacing: Space.s4) {
                    // Below the bars like the backdrop, and filled on up under them like its mirror.
                    Color.clear
                        .frame(height: (max(width, 1) * 9 / 16).rounded())
                        .background(theme.trackOff, ignoresSafeAreaEdges: .top)
                    lines
                        .padding(.horizontal, Space.inset)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .accessibilityHidden(true)
    }

    private var lines: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Capsule().fill(theme.trackOff).frame(width: 220, height: 28)
            Capsule().fill(theme.trackOff).frame(width: 140, height: 14)
            Capsule().fill(theme.trackOff).frame(height: Size.target)
        }
    }
}

/// Body text, three lines, with a chevron to show the rest (DESIGN §8.3).
struct Synopsis: View {
    let text: String

    init(text: String) {
        self.text = text
    }

    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false
    @State private var fullHeight: CGFloat = 0
    @State private var shownHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(text)
                .textRole(.body)
                .foregroundStyle(theme.ink)
                .lineLimit(expanded ? nil : 3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { shownHeight = $0 }
                .background(alignment: .topLeading) {
                    Text(text)
                        .textRole(.body)
                        .fixedSize(horizontal: false, vertical: true)
                        .hidden()
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fullHeight = $0 }
                }
            if expanded || fullHeight > shownHeight + 1 {
                Button {
                    withAnimation(Motion.spring(reduceMotion: reduceMotion)) { expanded.toggle() }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(theme.ink2)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                        .frame(width: Size.target, height: Size.target)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(expanded ? "Show less" : "Show more")
            }
        }
        .frame(maxWidth: 640, alignment: .leading)
    }
}
