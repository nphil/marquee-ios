import MarqueeCore
import SwiftUI

/// The profile's watchlist, as plex.tv keeps it: every saved title as a poster, whether or not this server
/// has it.
struct WatchlistView: View {
    @Environment(\.plexWatchlist) private var watchlist
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(LibraryChanges.self) private var changes
    @State private var titles = PagedLoader<PlexMetadata>()

    var body: some View {
        WidthReader { width in
            let metrics = PosterGridMetrics(width: width - Space.inset * 2, typeSize: typeSize)
            PagedContent(loader: titles) {
                ScrollView {
                    LazyVGrid(columns: metrics.gridItems, alignment: .leading, spacing: Space.s4) {
                        ForEach(changes.shownInWatchlist(titles.items)) { item in
                            let zoomID = "watchlist/\(item.ratingKey)"
                            NavigationLink(value: Route.watchlist(item, zoomID: zoomID)) {
                                PosterCell(item: item, width: metrics.cellWidth, zoomID: zoomID)
                            }
                            .buttonStyle(.press)
                            .tileMenu(item, zoomID: zoomID, inWatchlist: true) { RemoveFromWatchlistButton(item: item) }
                            .onAppear { titles.cellAppeared(item.id) }
                        }
                    }
                    .padding(.horizontal, Space.inset)
                    .padding(.vertical, Space.s3)
                    .prefetchesNewestPage(of: titles, cellWidth: metrics.cellWidth)
                }
                .refreshable { await titles.refresh() }
                .scrollHeader()
                .tabBarFollowsScroll()
            } skeleton: {
                ScrollView {
                    Skeleton.Grid(metrics: metrics)
                        .padding(.horizontal, Space.inset)
                        .padding(.top, Space.s3)
                }
                .scrollDisabled(true)
            } empty: {
                EmptyState(
                    title: "Your watchlist is empty",
                    message: "Tap the bookmark on a title to add it here, from this iPhone or any Plex app.",
                    systemImage: "bookmark"
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(theme.canvas)
        .navigationTitle("Watchlist")
        .toolbarTitleDisplayMode(.inlineLarge)
        // Each profile has its own watchlist, reached with its own token.
        .task(id: watchlist.map { ObjectIdentifier($0.http) }) {
            guard let watchlist else { return }
            await titles.reload { start, size in
                try await watchlist.items(start: start, size: size)
            }
        }
        .onChange(of: changes.watchlistRevision) {
            Task { await titles.refresh() }
        }
    }
}

/// The watchlist's latest titles as a Home shelf, while Watchlist is not a tab (DESIGN §7, §8.1). Like any
/// Home row it shows only with titles in it. Home loads the page: a view that draws nothing never runs a
/// `.task`, so the shelf cannot load itself.
struct WatchlistShelf: View {
    let page: PlexPage<PlexMetadata>?
    @Environment(LibraryChanges.self) private var changes

    var body: some View {
        if let page, !changes.shownInWatchlist(page.items).isEmpty {
            PosterShelf(
                id: "watchlist",
                title: "Watchlist",
                items: page.items,
                seeAll: page.totalSize > page.items.count ? .destination(.watchlist) : nil,
                watchlist: true
            )
        }
    }
}
