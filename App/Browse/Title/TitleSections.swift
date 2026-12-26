import MarqueeCore
import SwiftUI

/// The scores with their names, under the title: IMDb out of 10, critics and audience in percent. It keeps its
/// height while `isExpected` says that scores are still on their way.
struct RatingsLine: View {
    let scores: TitleScores?
    /// Plex's own score where it does not name the source.
    var plain: Double?
    var isExpected = false
    @Environment(\.theme) private var theme

    var body: some View {
        let star = scores?.imdb ?? scores?.tmdb ?? plain
        if star != nil || scores?.rottenTomatoes != nil || scores?.rottenAudience != nil {
            ChipFlow(spacing: Space.s4) {
                if let star {
                    let name = scores?.imdb != nil ? "IMDb" : scores?.tmdb != nil ? "TMDB" : nil
                    entry(star.formatted(.number.precision(.fractionLength(1))), name, spoken: "\(name ?? "Rated") %@ out of 10") {
                        Image(systemName: "star.fill")
                            .imageScale(.small)
                            .foregroundStyle(theme.warning)
                    }
                }
                if let critics = scores?.rottenTomatoes {
                    entry("\(critics)%", "Critics", spoken: "Critics %@") { TomatoMark() }
                }
                if let audience = scores?.rottenAudience {
                    entry("\(audience)%", "Audience", spoken: "Audience %@") {
                        Image(systemName: "person.2.fill")
                            .imageScale(.small)
                            .foregroundStyle(theme.positive)
                    }
                }
            }
            .monospacedDigit()
            .transition(.opacity)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("title.ratings")
        } else if isExpected {
            Text(" ")
                .textRole(.label)
                .accessibilityHidden(true)
        }
    }

    private func entry(_ value: String, _ name: String?, spoken: String, @ViewBuilder mark: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s1) {
            mark()
            Text(value)
                .fontWeight(.semibold)
                .foregroundStyle(theme.ink)
            if let name {
                Text(name)
                    .foregroundStyle(theme.ink2)
            }
        }
        .textRole(.label)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken.replacingOccurrences(of: "%@", with: value))
    }
}

/// What the title is about, each a way to more like it. The first few show; the rest unfold in place.
struct ThemeChips: View {
    let themes: [DiscoverTheme]
    let kind: SeerrMediaKind
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsAll = false
    private static let first = 6

    var body: some View {
        // One or two more are shown rather than counted.
        let folded = !showsAll && themes.count > Self.first + 2
        VStack(alignment: .leading, spacing: Space.s3) {
            ShelfHeader(title: "Themes")
            ChipFlow {
                ForEach(folded ? Array(themes.prefix(Self.first)) : themes, id: \.keywordID) { theme in
                    NavigationLink(value: Route.results(.theme(theme, kind: kind))) { chip(theme.name) }
                        .buttonStyle(.press)
                        .accessibilityHint("Shows titles with this theme")
                        .accessibilityIdentifier("title.theme.\(theme.keywordID)")
                }
                if folded {
                    Button {
                        withAnimation(Motion.spring(reduceMotion: reduceMotion)) { showsAll = true }
                    } label: {
                        Text("\(themes.count - Self.first) more")
                            .textRole(.label)
                            .foregroundStyle(theme.accentText)
                            .padding(.horizontal, Space.s2)
                            .frame(minHeight: Size.target)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(themes.count - Self.first) more themes")
                    .accessibilityIdentifier("title.theme.more")
                }
            }
            .padding(.horizontal, Space.inset)
        }
    }

    private func chip(_ title: String) -> some View {
        Text(title)
            .textRole(.label)
            .foregroundStyle(theme.ink)
            .padding(.horizontal, Space.s3)
            .padding(.vertical, Space.s2)
            .background(theme.canvas, in: Capsule())
            .overlay { Capsule().strokeBorder(theme.ink2, lineWidth: 1) }
            .frame(minHeight: Size.target)
            .contentShape(Rectangle())
    }
}

/// Who made it, when it came out and what kind it is.
struct AboutSection: View {
    let rows: [(name: String, value: String)]
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            ShelfHeader(title: "About")
            VStack(alignment: .leading, spacing: Space.s3) {
                ForEach(rows, id: \.name) { row in
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                        : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Space.s4))
                    layout {
                        Text(row.name)
                            .foregroundStyle(theme.ink2)
                            .frame(minWidth: Size.gridMin, alignment: .leading)
                        Text(row.value)
                            .foregroundStyle(theme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .textRole(.label)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, Space.inset)
        }
        .accessibilityIdentifier("title.about")
    }
}
