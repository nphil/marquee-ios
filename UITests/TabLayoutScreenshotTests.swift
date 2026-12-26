import XCTest

/// Where every place is (DESIGN §7): the five tabs, what the profile's menu holds, what Movies and TV Shows
/// hold, and the same places with most tabs switched off.
final class TabLayoutScreenshotTests: XCTestCase {
    /// Each destination the app had before Movies, TV Shows and Discover became tabs still opens.
    @MainActor
    func testEveryPlaceIsReachable() throws {
        let app = launch(matchSystem: false, fixedMode: "dark", dark: "rose-pine", arguments: [
            "-marquee.fakeSignedIn", "YES", "-marquee.uitest.seerr", "http://seerr.local:5055",
            "-marquee.uitest.moreLibraries", "YES",
        ])
        for tab in ["Home", "Movies", "TV Shows", "Discover", "Live TV"] {
            XCTAssertTrue(app.tabBars.buttons[tab].exists, "No \(tab) tab")
        }
        for (place, title) in [("watchlist", "Watchlist"), ("myRequests", "My Requests"), ("saved", "Saved")] {
            openFromProfile(place, in: app)
            waitForBar(title, in: app)
            goBack(from: title, in: app)
            waitForBar("Home", in: app)
        }
        _ = openSearch(in: app)
        // The field's own Close first: it stands where the page's back button does until then.
        app.buttons["Close"].firstMatch.tap()
        pop(to: "Discover", in: app)

        // Movies: another library of films, the collections and what the server recommends.
        openTab("Movies", in: app)
        waitFor("poster.101", in: app)
        tap("title.menu", in: app)
        let other = app.buttons["Family Films"].firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 5), "No second film library in the title's menu")
        try snap("places-01-libraries-rose-pine")
        other.tap()
        waitForMenu("Family Films", in: app)
        XCTAssertTrue(element("poster.102", in: app).waitForNonExistence(timeout: 5), "The other library shows the first one's films")
        tap("title.menu", in: app)
        // The menu's row, not the tab below it.
        let row = app.buttons.matching(identifier: "Movies").allElementsBoundByIndex.first { $0.identifier != "title.menu" && $0.frame.midY < app.frame.midY }
        XCTAssertNotNil(row)
        row?.tap()
        waitForMenu("Movies", in: app)
        app.segmentedControls.buttons["Collections"].tap()
        waitFor("poster.301", in: app)
        try snap("places-02-collections-rose-pine")
        app.segmentedControls.buttons["Recommended"].tap()
        XCTAssertTrue(app.segmentedControls.buttons["Recommended"].isSelected)

        open(tab: "TV Shows", title: "TV Shows", in: app)
        waitFor("poster.201", in: app)
        for part in ["All", "Collections", "Recommended"] {
            XCTAssertTrue(app.segmentedControls.buttons[part].exists, "No \(part) in TV Shows")
        }
        try snap("places-03-shows-rose-pine")
        open(tab: "Live TV", title: "Live TV", in: app)
        waitFor("livetv.screen", in: app)
    }

    @MainActor
    private func openTab(_ tab: String, in app: XCUIApplication) {
        app.tabBars.buttons[tab].firstMatch.tap()
        waitForMenu(tab, in: app)
    }

    /// The title of a page whose title is a menu; not every simulator names its bar.
    @MainActor
    private func waitForMenu(_ title: String, in app: XCUIApplication) {
        let menu = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label == %@", "title.menu", title)).firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "No \(title) title")
    }

    @MainActor
    func testPlacesOffTheBarRosePine() throws {
        try placesOffTheBarFlow(mode: "dark", suffix: "rose-pine")
    }

    @MainActor
    func testPlacesOffTheBarDawn() throws {
        try placesOffTheBarFlow(mode: "light", suffix: "dawn")
    }
}

/// The same with Increase Contrast on and the text at accessibility size 2; CI runs this class in its own
/// pass.
final class TabLayoutAccessibilityScreenshots: XCTestCase {
    @MainActor
    func testPlacesOffTheBar() throws {
        try placesOffTheBarFlow(mode: "light", suffix: "ax-dawn")
    }
}

extension XCTestCase {
    /// With only Home and Live TV on the bar, the profile's menu holds the rest, and the Watchlist keeps its
    /// row on Home.
    @MainActor
    func placesOffTheBarFlow(mode: String, suffix: String) throws {
        let app = launch(matchSystem: false, fixedMode: mode, dark: "rose-pine", arguments: [
            "-marquee.fakeSignedIn", "YES", "-marquee.tabs", "(home, liveTV)",
        ])
        XCTAssertFalse(app.tabBars.buttons["Movies"].exists, "Movies is still a tab")
        // The Watchlist shelf loads with Home, not when it scrolls into the lazy stack.
        waitFor("continue.212", in: app)
        // Wing It! is on the watchlist only, so its poster on Home is the Watchlist row's.
        _ = reveal("poster.62a1b2c3d4e5f60718000112", in: app)
        try snap("places-04-home-watchlist-row-\(suffix)")

        tap("profile.button", in: app)
        for place in ["watchlist", "myRequests", "saved", "movies", "shows", "discover", "settings"] {
            _ = profileItem(place, in: app)
        }
        try snap("places-05-profile-menu-\(suffix)")
        profileItem("movies", in: app).tap()
        waitForBar("Movies", in: app)
        waitFor("finder.search", in: app)
        try snap("places-06-movies-pushed-\(suffix)")
    }
}
