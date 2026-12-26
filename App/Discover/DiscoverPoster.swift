import MarqueeCore
import SwiftUI

/// A title that is not in the library: 2:3 art with a badge once it is on its way, its scores, its name, and its
/// year or how its request stands. Tapping opens its page; holding offers Download, Add to Watchlist, Mark
/// Watched and Not Interested.
struct DiscoverPosterLink: View {
    let title: SeerrTitle
    let width: CGFloat
    /// Where it sits names the zoom to its page: one title can be in several places at once.
    var inGrid = false
    var shelf = ""

    @Environment(\.openRoute) private var openRoute

    var body: some View {
        let zoom = "\(inGrid ? "grid" : shelf).\(title.id)"
        Button { openRoute(.seerrTitle(title, zoomID: zoom)) } label: {
            DiscoverPoster(title: title, width: width, zoomID: zoom)
        }
        .buttonStyle(.press)
        .discoverMenu(title, zoomID: zoom)
        .accessibilityIdentifier("seerr.poster.\(title.id)")
    }
}

struct DiscoverPoster: View {
    /// Wider at the accessibility text sizes, where a name needs the room.
    static func shelfWidth(_ typeSize: DynamicTypeSize) -> CGFloat {
        typeSize.isAccessibilitySize ? Size.gridMin * 1.5 : Size.gridMin
    }

    let title: SeerrTitle
    let width: CGFloat
    var zoomID: String?

    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let scores = ScoreLine(session.scores.entry(for: title).scores)
        let line = title.badge?.posterLine ?? title.year.map(String.init)
        VStack(alignment: .leading, spacing: Space.s1) {
            RemotePoster(path: title.posterPath, width: width, zoomID: zoomID) {
                if let badge = title.badge { PosterMark(symbol: badge.symbol) }
            }
            scores
            Text(title.name)
                .textRole(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(theme.ink)
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
            Text(line ?? " ")
                .textRole(.caption)
                .monospacedDigit()
                .foregroundStyle(theme.ink2)
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
        }
        .frame(width: width, alignment: .leading)
        .contentShape(Rectangle())
        .onAppear { session.scores.want(title, seerr: session.seerr.client, mdblist: session.mdblist.client) }
        .onDisappear { session.scores.unwant(title) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title.name)
        .accessibilityValue([line, scores.spoken].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: ", "))
    }
}

/// TMDB's 2:3 art at `width`, clipped like every poster, with a mark at the top trailing corner.
struct RemotePoster<Mark: View>: View {
    let path: String?
    let width: CGFloat
    var zoomID: String?
    @ViewBuilder let mark: Mark

    @Environment(\.displayScale) private var scale

    var body: some View {
        let radius = width >= 96 ? Radius.tile : Radius.control
        PlexArtView(path: TMDBImage.url(path, pixels: width * scale)?.absoluteString, size: PosterCell.artSize(width: width))
            .overlay(alignment: .topTrailing) { mark }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .zoomSource(zoomID, cornerRadius: radius)
    }
}

/// A state on a poster's corner: a solid pill, as the watched check is.
struct PosterMark: View {
    let symbol: String
    @Environment(\.theme) private var theme

    var body: some View {
        Image(systemName: symbol)
            .textRole(.caption)
            .foregroundStyle(theme.ink)
            .padding(.horizontal, Space.s2)
            .padding(.vertical, Space.s1 / 2)
            .background(theme.canvas, in: Capsule())
            .padding(Space.s2)
            .accessibilityHidden(true)
    }
}

/// One of the profile's requests: the poster, a bar while a real percentage is known, and how it stands.
struct RequestPosterLink: View {
    let entry: RequestCenter.Entry
    let width: CGFloat

    @Environment(\.openRoute) private var openRoute
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let zoom = "request.\(entry.id)"
        let line = entry.status.posterLine
        Button { openRoute(.seerrTitle(entry.title, zoomID: zoom)) } label: {
            VStack(alignment: .leading, spacing: Space.s1) {
                RemotePoster(path: entry.title.posterPath, width: width, zoomID: zoom) {
                    PosterMark(symbol: entry.status.symbol)
                }
                ProgressBar(value: entry.status.fraction ?? 0)
                    .opacity(entry.status.fraction == nil ? 0 : 1)
                    .animation(.linear(duration: 0.3), value: entry.status.fraction)
                Text(entry.title.name)
                    .textRole(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(theme.ink)
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                Text(line)
                    .textRole(.caption)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(color)
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
            }
            .frame(width: width, alignment: .leading)
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(entry.title.name)
            .accessibilityValue(line)
        }
        .buttonStyle(.press)
        .accessibilityIdentifier("seerr.request.\(entry.id)")
    }

    private var color: Color {
        switch entry.status {
        case .downloading: theme.accentText
        case .needsAttention: theme.danger
        default: theme.ink2
        }
    }
}

extension SeerrBadge {
    /// The few words under a poster, the same as `RequestStatus.posterLine` for the same state.
    var posterLine: String {
        switch self {
        case .available: "Available"
        case .partiallyAvailable: "Partly available"
        case .processing, .approved: "Requested"
        case .pending: "Awaiting approval"
        case .declined: "Declined"
        case .failed: "Needs attention"
        case .blocklisted: "Blocked in Seerr"
        }
    }

    var symbol: String {
        switch self {
        case .available: "checkmark"
        case .partiallyAvailable: "circle.lefthalf.filled"
        case .processing, .approved: "clock"
        case .pending: "hourglass"
        case .declined: "xmark"
        case .failed: "exclamationmark.triangle"
        case .blocklisted: "nosign"
        }
    }
}

extension View {
    /// What holding a title in Discover offers.
    func discoverMenu(_ title: SeerrTitle, zoomID: String?) -> some View {
        modifier(DiscoverMenu(title: title, zoomID: zoomID))
    }
}

private struct DiscoverMenu: ViewModifier {
    let title: SeerrTitle
    let zoomID: String?

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.openRoute) private var openRoute
    @Environment(\.plexWatchlist) private var watchlist
    private let actions = ItemActions()

    func body(content: Content) -> some View {
        content
            .contextMenu { entries }
            .accessibilityActions { entries }
    }

    @ViewBuilder
    private var entries: some View {
        if title.badge == nil {
            if title.kind == .movie {
                Button("Download", systemImage: "arrow.down.circle", action: download)
            } else {
                Button("Download…", systemImage: "arrow.down.circle") { openRoute(.seerrTitle(title, zoomID: zoomID)) }
            }
        }
        if watchlist != nil {
            Button("Add to Watchlist", systemImage: "bookmark", action: addToWatchlist)
        }
        if DiscoverFeedback.offersWatched(title.kind) {
            Button("Mark Watched", systemImage: "checkmark.circle") { mark(.watched, "Marked \(title.name) watched") }
        }
        Button("Not Interested", systemImage: "nosign") { mark(.notInterested, "Not interested in \(title.name)") }
    }

    private func download() {
        let (session, toasts, title) = (session, toasts, title)
        Task {
            do {
                try await session.seerr.request(SeerrOrder(kind: title.kind, tmdbID: title.tmdbID))
                Haptics.success()
                toasts.show("Requested \(title.name)")
            } catch SeerrError.alreadyRequested {
                toasts.show("\(title.name) is already requested")
            } catch {
                Haptics.error()
                toasts.show("Couldn't request \(title.name). \(SeerrView.message(for: error))")
            }
        }
    }

    private func addToWatchlist() {
        guard let watchlist else { return }
        let (actions, toasts, title) = (actions, toasts, title)
        Task {
            guard let guid = try? await watchlist.guid(title.kind, tmdbID: title.tmdbID) else {
                Haptics.error()
                toasts.show("Couldn't add \(title.name) to the Watchlist")
                return
            }
            actions.setWatchlisted(true, guid: guid) { _ in }
        }
    }

    private func mark(_ reason: DiscoverMark.Reason, _ message: String) {
        let discover = session.discover
        let undo = discover.mark(title, as: reason)
        Haptics.selection()
        toasts.show(message, undo: { discover.undo(undo) })
    }
}
