import MarqueeCore
import SwiftUI

/// Each destination as a tab and as a page (DESIGN §7). One without a tab opens as the same page pushed
/// onto the current tab's stack, so it looks alike wherever it opens.
extension Destination {
    var title: String {
        switch self {
        case .home: "Home"
        case .movies: "Movies"
        case .shows: "TV Shows"
        case .discover: "Discover"
        case .liveTV: "Live TV"
        case .watchlist: "Watchlist"
        case .requests: "My Requests"
        case .saved: "Saved"
        }
    }

    var systemImage: String {
        switch self {
        case .home: "house"
        case .movies: "film"
        case .shows: "tv"
        case .discover: "safari"
        case .liveTV: "antenna.radiowaves.left.and.right"
        case .watchlist: "bookmark"
        case .requests: "tray.and.arrow.down"
        case .saved: "iphone.and.arrow.forward.inward"
        }
    }

    /// The number on the tab: titles being saved to the iPhone. Zero shows none.
    @MainActor
    func badge(in session: AppSession) -> Int {
        self == .saved ? session.downloads.activeCount : 0
    }

    @MainActor @ViewBuilder
    var page: some View {
        switch self {
        case .home: HomeView()
        case .movies: LibraryView(kind: .movie)
        case .shows: LibraryView(kind: .show)
        case .discover: DiscoverView()
        case .liveTV: LiveTVView()
        case .watchlist: WatchlistView()
        case .requests: MyRequestsView()
        case .saved: DownloadsView()
        }
    }
}

/// The tabs on the bar and the way to switch to one, set by the tab view. Outside it every destination
/// counts as a tab, so no page offers a second way in.
struct TabSelection {
    var tabs: [Destination] = Destination.allCases
    var select: @MainActor (Destination) -> Void = { _ in }

    func isTab(_ destination: Destination) -> Bool {
        tabs.contains(destination)
    }
}

/// Opens a destination: its tab when it has one, else its page pushed onto the current tab's stack.
struct OpenDestinationAction {
    let open: @MainActor (Destination) -> Void

    @MainActor
    func callAsFunction(_ destination: Destination) {
        open(destination)
    }
}

extension EnvironmentValues {
    @Entry var tabSelection = TabSelection()
    @Entry var openDestination = OpenDestinationAction { _ in }
}
