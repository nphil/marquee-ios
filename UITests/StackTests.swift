import XCTest

/// An iPhone's main thread has 1 MB of stack and a simulator's 8 MB. `StackWatch` ends it at 1 MB in every UI test;
/// here every kind of title page opens once, so one that needs more ends the app.
final class StackTests: XCTestCase {
    /// Titles the library does not have, from Discover, search and the Watchlist.
    @MainActor
    func testPagesOutsideTheLibrary() throws {
        let app = launchDiscover(mode: "dark")
        openShelfPosters(in: app)
        tap("seerr.poster.movie/9101", in: app)
        waitFor("title.download", in: app)
        _ = reveal("title.about", in: app)
        pop(to: "Discover", in: app)
        openSearch(in: app).typeText("Northbound\n")
        tap("search.result.tv/9203", in: app)
        waitFor("title.season.all", in: app)
        app.swipeUp()
        app.swipeUp()
        app.navigationBars.buttons.element(boundBy: 0).tap()

        open(tab: "Home", title: "Home", in: app)
        openFromProfile("watchlist", in: app)
        waitForBar("Watchlist", in: app)
        reveal("poster.62a1b2c3d4e5f60718000112", in: app).tap()
        waitFor("detail.title", in: app)
        app.swipeUp()
    }

    /// The library's own: a movie, a show, a season and an episode.
    @MainActor
    func testPagesOfTheLibrary() throws {
        var app = launchDiscover(mode: "dark")
        open(tab: "Movies", title: "Movies", in: app)
        tap("poster.101", in: app)
        waitFor("detail.play", in: app)
        app.swipeUp()
        app.swipeUp()
        open(tab: "TV Shows", title: "TV Shows", in: app)
        tap("poster.201", in: app)
        waitFor("detail.play", in: app)
        app.swipeUp()
        app.swipeUp()
        for key in ["202", "212"] {
            app = launchDiscover(mode: "dark", arguments: ["-marquee.uitest.open", key], waitingFor: nil)
            waitFor("detail.title", in: app)
            app.swipeUp()
            app.swipeUp()
        }
    }
}
