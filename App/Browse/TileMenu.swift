import MarqueeCore
import SwiftUI

/// The long-press menu of a title tile, the same on every shelf, grid and result list: where the tile can
/// go, named for the place ("Go to Show"), then watched state. The tile's own page keeps the zoom its tap
/// uses; parent pages open plainly. Collections, clips and playlists have no menu. A surface adds its own
/// entries after these with `extras`.
private struct TileMenu<Extras: View>: ViewModifier {
    let item: PlexMetadata
    let zoomID: String?
    let inWatchlist: Bool
    let show: @MainActor (Bool) -> Void
    @ViewBuilder let extras: Extras

    @Environment(\.openRoute) private var openRoute
    private let actions = ItemActions()

    private var hasMenu: Bool {
        switch item.type {
        case .episode, .season, .show, .movie: true
        default: false
        }
    }

    func body(content: Content) -> some View {
        if hasMenu {
            content
                .contextMenu { entries }
                .accessibilityActions { entries }
        } else {
            content
        }
    }

    @ViewBuilder
    private var entries: some View {
        switch item.type {
        case .episode:
            goTo("Go to Episode", "info.circle")
            if let season = item.parentRatingKey { goTo("Go to Season", "square.stack", key: season) }
            if let show = item.grandparentRatingKey { goTo("Go to Show", "tv", key: show) }
        case .season:
            goTo("Go to Season", "square.stack")
            if let show = item.parentRatingKey { goTo("Go to Show", "tv", key: show) }
        case .show:
            goTo("Go to Show", "tv")
        default:
            goTo("Go to Movie", "film")
        }
        // A watchlist title may only exist on plex.tv, which has no watched state to change.
        if !inWatchlist {
            let watched = item.isWatched
            let noun = switch item.type {
            case .season: "Season "
            case .show: "Show "
            default: ""
            }
            Button(
                "Mark \(noun)\(watched ? "Unwatched" : "Watched")",
                systemImage: watched ? "circle" : "checkmark.circle"
            ) {
                actions.setWatched(!watched, item, show: show)
            }
        }
        extras
    }

    private func goTo(_ title: String, _ image: String) -> some View {
        Button(title, systemImage: image) {
            openRoute(inWatchlist ? .watchlist(item, zoomID: zoomID) : .item(ratingKey: item.ratingKey, zoomID: zoomID))
        }
    }

    private func goTo(_ title: String, _ image: String, key: String) -> some View {
        Button(title, systemImage: image) { openRoute(.item(ratingKey: key)) }
    }
}

extension View {
    /// The shared title menu; a nil `item` (a person's row) has none. `show` puts a watched change on
    /// screen ahead of the server, as for `ItemActions.setWatched`. A tile on the watchlist passes
    /// `inWatchlist`, which opens the title as the watchlist does and leaves out watched state.
    @ViewBuilder
    func tileMenu<Extras: View>(
        _ item: PlexMetadata?,
        zoomID: String?,
        inWatchlist: Bool = false,
        show: @escaping @MainActor (Bool) -> Void = { _ in },
        @ViewBuilder extras: () -> Extras
    ) -> some View {
        if let item {
            modifier(TileMenu(item: item, zoomID: zoomID, inWatchlist: inWatchlist, show: show, extras: extras))
        } else {
            self
        }
    }

    func tileMenu(
        _ item: PlexMetadata?,
        zoomID: String?,
        show: @escaping @MainActor (Bool) -> Void = { _ in }
    ) -> some View {
        tileMenu(item, zoomID: zoomID, show: show) { EmptyView() }
    }
}

/// The watchlist's own entry on a title's menu.
struct RemoveFromWatchlistButton: View {
    let item: PlexMetadata
    private let actions = ItemActions()

    var body: some View {
        if let guid = item.guid, actions.canWatchlist(guid) {
            Button("Remove from Watchlist", systemImage: "bookmark.slash", role: .destructive) {
                actions.setWatchlisted(false, guid: guid) { _ in }
            }
        }
    }
}
