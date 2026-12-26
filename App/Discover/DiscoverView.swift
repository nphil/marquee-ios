import MarqueeCore
import SwiftUI

/// What is not in the library yet (DESIGN §8.5): the profile's requests, then Seerr's shelves. Search, Refine
/// and Moods work as on every page; once something is picked its results take the shelves' place.
struct DiscoverView: View {
    @State private var finder = Finder(.discover)
    @State private var feed = DiscoverFeed()
    @State private var connects = false

    @Environment(AppSession.self) private var session
    @Environment(ThemeStore.self) private var store
    @Environment(\.theme) private var theme

    var body: some View {
        let client = session.seerr.client
        Group {
            if let client {
                if finder.isActive {
                    FinderResults(finder: finder)
                } else {
                    landing(client)
                }
            } else {
                EmptyState(
                    title: "Set up Discover",
                    message: "Connect Seerr to find and download titles that are not in your library.",
                    systemImage: "safari",
                    action: .init(title: "Connect Seerr", systemImage: "link") { connects = true }
                )
                .accessibilityIdentifier("discover.setup")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.canvas)
        .navigationTitle("Discover")
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar { FinderTools(finder: finder, canFind: client != nil) }
        .finds(with: finder)
        .onChange(of: client.map(ObjectIdentifier.init), initial: true) {
            if let client { feed.use(client) }
        }
        .onChange(of: session.seerr.requestsSent) { feed.invalidate() }
        .onChange(of: session.seerr.realFilmsOnly) { feed.invalidate() }
        .sheet(isPresented: $connects) {
            NavigationStack {
                SeerrView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done", role: .confirm) { connects = false } }
                    }
            }
            .preferredColorScheme(store.presentationScheme(for: theme))
        }
        .diagPresentation("seerr.connect", isPresented: connects)
    }

    private func landing(_ client: SeerrClient) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                RequestShelf()
                if feed.hasFailed {
                    if let failure = feed.failure {
                        EmptyState(
                            title: "Seerr can't be reached", message: SeerrView.message(for: failure), systemImage: "exclamationmark.triangle",
                            action: .init(title: "Try Again", systemImage: "arrow.clockwise") { feed.reset() }
                        )
                    } else {
                        EmptyState(title: "Nothing to discover", message: "There are no titles to show right now.", systemImage: "film.stack")
                    }
                } else {
                    DiscoverRows(feed: feed, client: client)
                }
            }
            .padding(.top, Space.s2)
            .padding(.bottom, Space.s6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .refreshable {
            session.requests.reload()
            await feed.refresh(using: client, realFilmsOnly: session.seerr.realFilmsOnly)
        }
        .scrollHeader()
        .tabBarFollowsScroll()
    }
}

/// The profile's requests at the top of Discover. Absent when there are none.
private struct RequestShelf: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let requests = session.requests
        VStack(alignment: .leading, spacing: 0) {
            if let entries = requests.entries, !entries.isEmpty {
                VStack(alignment: .leading, spacing: Space.s3) {
                    ShelfHeader(title: "My Requests", seeAll: .destination(.requests))
                    RequestsAway()
                        .padding(.horizontal, Space.inset)
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: Space.s3) {
                            ForEach(entries.prefix(20)) { RequestPosterLink(entry: $0, width: PosterGridMetrics.minimum(typeSize)) }
                        }
                        .scrollTargetLayout()
                    }
                    .contentMargins(.horizontal, Space.inset, for: .scrollContent)
                    .scrollIndicators(.hidden)
                    .scrollTargetBehavior(.viewAligned)
                }
                .padding(.bottom, Space.s7)
            } else if requests.entries == nil, requests.failure == nil {
                Skeleton.Shelf()
                    .padding(.bottom, Space.s7)
            }
        }
        .followsRequests()
    }
}

/// Says the states are old when Seerr stopped answering; what was read last stays on screen.
struct RequestsAway: View {
    @Environment(AppSession.self) private var session

    var body: some View {
        let requests = session.requests
        if requests.failure != nil, let since = requests.loadedAt {
            TimelineView(.everyMinute) { _ in
                Retry(text: "Seerr can't be reached. Shown as of \(since.formatted(.relative(presentation: .numeric)))", retry: requests.reload)
            }
        }
    }
}

extension View {
    /// Keeps the profile's requests current while this view is on screen and the app is in front.
    func followsRequests() -> some View { modifier(FollowsRequests()) }
}

private struct FollowsRequests: ViewModifier {
    @Environment(AppSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .task(id: scenePhase == .background) {
                if scenePhase != .background { await session.requests.watch() }
            }
            .onChange(of: session.seerr.requestsSent) { session.requests.reload() }
            .onChange(of: session.seerr.client.map(ObjectIdentifier.init)) { session.requests.reload() }
    }
}

/// Everything the profile asked for, newest first, each with how it stands (DESIGN §8.5).
struct MyRequestsView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let requests = session.requests
        WidthReader { width in
            let metrics = PosterGridMetrics(width: width - 2 * Space.inset, typeSize: typeSize)
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s4) {
                    if session.seerr.client == nil {
                        EmptyState(title: "No requests yet", message: "Connect Seerr in Discover, and what is downloaded from there shows here.", systemImage: "tray.and.arrow.down")
                    } else if let entries = requests.entries {
                        if entries.isEmpty {
                            EmptyState(title: "No requests yet", message: "What is downloaded from Discover shows here until it is in the library.", systemImage: "tray.and.arrow.down")
                        } else {
                            RequestsAway()
                            LazyVGrid(columns: metrics.gridItems, alignment: .leading, spacing: Space.s4) {
                                ForEach(entries) { RequestPosterLink(entry: $0, width: metrics.cellWidth) }
                            }
                        }
                    } else if let failure = requests.failure {
                        EmptyState(
                            title: "Seerr can't be reached", message: SeerrView.message(for: failure), systemImage: "exclamationmark.triangle",
                            action: .init(title: "Try Again", systemImage: "arrow.clockwise") { requests.reload() }
                        )
                    } else {
                        Skeleton.Grid(metrics: metrics)
                    }
                }
                .padding(.horizontal, Space.inset)
                .padding(.vertical, Space.s3)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .refreshable { requests.reload() }
            .scrollHeader()
            .tabBarFollowsScroll()
        }
        .background(theme.canvas)
        .navigationTitle(Destination.requests.title)
        .toolbarTitleDisplayMode(.inline)
        .followsRequests()
    }
}
