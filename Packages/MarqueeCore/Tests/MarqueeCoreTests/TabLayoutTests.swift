import Testing
@testable import MarqueeCore

struct TabLayoutTests {
    @Test func standardBar() {
        #expect(TabLayout.standard.tabs == [.home, .movies, .shows, .discover, .liveTV])
    }

    @Test func homeIsAlwaysATabAndTheBarHoldsFive() {
        #expect(TabLayout(order: [.discover, .home, .movies], shown: [.discover]).tabs == [.discover, .home])
        #expect(TabLayout(order: [.saved, .watchlist], shown: Set(Destination.allCases)).tabs == [.saved, .watchlist, .home, .movies, .shows])
    }

    @Test func switchesFollowTheRules() {
        var layout = TabLayout.standard
        #expect(!layout.canSwitch(.home))
        #expect(!layout.canSwitch(.saved))

        layout.setTab(.saved, true)
        #expect(!layout.tabs.contains(.saved))

        layout.setTab(.liveTV, false)
        layout.setTab(.saved, true)
        #expect(layout.tabs == [.home, .movies, .shows, .discover, .saved])
    }

    @Test func savedLayoutReadsBackAndSkipsUnknownNames() {
        var layout = TabLayout.standard
        layout.reorder([.requests, .shows, .home])
        #expect(TabLayout(savedOrder: layout.order.map(\.rawValue), savedShown: layout.savedShown) == layout)

        let saved = TabLayout(savedOrder: ["teleport", "movies", "home"], savedShown: ["movies", "teleport"])
        #expect(saved.tabs == [.movies, .home])
    }

    @Test func theEarlierStandardBecomesTheNewOne() {
        let saved = TabLayout(
            savedOrder: ["home", "library", "liveTV", "watchlist", "requests", "downloads", "search"],
            savedShown: ["home", "library", "liveTV", "watchlist", "search"]
        )
        #expect(saved.tabs == TabLayout.standard.tabs)
    }

    @Test func anEarlierArrangementKeepsItsOrderAndGainsDiscover() {
        let noLiveTV = TabLayout(
            savedOrder: ["watchlist", "home", "downloads", "library", "liveTV", "requests", "search"],
            savedShown: ["watchlist", "home", "downloads", "library", "search"]
        )
        #expect(noLiveTV.tabs == [.watchlist, .home, .movies, .shows, .discover])

        let withDiscover = TabLayout(
            savedOrder: ["home", "requests", "library", "downloads", "search"],
            savedShown: ["home", "requests", "library"]
        )
        #expect(withDiscover.tabs == [.home, .discover, .movies, .shows])
    }
}
