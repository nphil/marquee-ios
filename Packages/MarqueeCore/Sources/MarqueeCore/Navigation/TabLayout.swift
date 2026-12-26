/// A top-level place in the app (DESIGN §7). Each can be a tab; one that is not opens from the profile menu.
/// Search is not one of them: it is a button on every page that can be searched.
public enum Destination: String, CaseIterable, Hashable, Sendable, Identifiable {
    case home, movies, shows, discover, liveTV, watchlist
    /// Not `requests`, which earlier layouts used for Discover.
    case requests = "myRequests"
    case saved

    public var id: String { rawValue }
}

/// The tab bar as the person arranged it (DESIGN §7): every destination in their order, and which are
/// tabs. Home is always a tab, since its profile button opens the other places and Settings.
public struct TabLayout: Hashable, Sendable {
    public static let maximumTabs = 5

    /// Home, Movies, TV Shows, Discover and Live TV.
    public static let standard = TabLayout(
        order: Destination.allCases,
        shown: [.home, .movies, .shows, .discover, .liveTV]
    )

    /// Every destination once.
    public private(set) var order: [Destination]
    /// The destinations switched on, at most five; always holds Home.
    public private(set) var shown: Set<Destination>

    /// Destinations missing from `order`, such as one a later version adds, follow it switched off. Past
    /// the maximum the last ones are switched off.
    public init(order: [Destination], shown: Set<Destination>) {
        var seen: Set<Destination> = []
        let order = (order + Destination.allCases).filter { seen.insert($0).inserted }
        var tabs = order.filter { $0 == .home || shown.contains($0) }
        while tabs.count > Self.maximumTabs, let last = tabs.lastIndex(where: { $0 != .home }) {
            tabs.remove(at: last)
        }
        self.order = order
        self.shown = Set(tabs)
    }

    /// A layout saved as destination names. Names this version does not know, such as one saved by a later
    /// version, are dropped. One saved while Library and Search were tabs (`isEarlier`) is carried over: Library becomes Movies and
    /// TV Shows with Discover after them, Downloads becomes Saved, and Search leaves the bar. When that is
    /// more than five, Saved and then the Watchlist make room; both open from the profile menu.
    public init(savedOrder: [String], savedShown: [String]) {
        guard Self.isEarlier(savedOrder + savedShown) else {
            self.init(
                order: savedOrder.compactMap(Destination.init(rawValue:)),
                shown: Set(savedShown.compactMap(Destination.init(rawValue:)))
            )
            return
        }
        let discoverWasATab = savedShown.contains("requests")
        func places(_ name: String) -> [Destination] {
            switch name {
            case "library": discoverWasATab ? [.movies, .shows] : [.movies, .shows, .discover]
            case "requests": discoverWasATab ? [.discover] : []
            case "downloads": [.saved]
            default: Destination(rawValue: name).map { [$0] } ?? []
            }
        }
        var shown = Set(savedShown.flatMap(places)).union([.home, .discover])
        for place in [Destination.saved, .watchlist] where shown.count > Self.maximumTabs { shown.remove(place) }
        self.init(order: savedOrder.flatMap(places), shown: shown)
    }

    /// Whether any name is one only such a layout holds.
    private static func isEarlier(_ names: [String]) -> Bool {
        !Set(names).isDisjoint(with: ["library", "requests", "downloads", "search"])
    }

    /// The tabs in order.
    public var tabs: [Destination] {
        order.filter(shown.contains)
    }

    /// The tabs by name, as `init(savedOrder:savedShown:)` reads them.
    public var savedShown: [String] {
        tabs.map(\.rawValue)
    }

    /// Whether the switch for `destination` can change: never Home's, and an off one only while the bar has
    /// room.
    public func canSwitch(_ destination: Destination) -> Bool {
        destination != .home && (shown.contains(destination) || shown.count < Self.maximumTabs)
    }

    /// Switches `destination` on or off as a tab when `canSwitch` allows.
    public mutating func setTab(_ destination: Destination, _ on: Bool) {
        guard canSwitch(destination) else { return }
        if on { shown.insert(destination) } else { shown.remove(destination) }
    }

    /// Takes `order`, this layout's order rearranged, as the new order.
    public mutating func reorder(_ order: [Destination]) {
        self = TabLayout(order: order, shown: shown)
    }
}
