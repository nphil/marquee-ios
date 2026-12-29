import XCTest

/// Discover and what every page shares with it: Search, Refine and Moods, against the fake Seerr
/// (`FakeSeerr`), which answers a filter with the titles that pass it.
final class DiscoverTests: XCTestCase {
    /// A heist tonight: from Movies to one title that is not in the library, by a mood and two filters.
    @MainActor
    func testHeistFromMovies() throws {
        let app = launchDiscover(mode: "dark")
        waitFor("poster.102", in: app)
        for tool in ["finder.search", "finder.refine", "finder.moods"] {
            XCTAssertFalse(element(tool, in: app).exists, "\(tool) is on Home")
        }
        try snap("discover-10-home-rose-pine")
        open(tab: "Movies", title: "Movies", in: app)
        tap("finder.moods", in: app)
        let mood = app.buttons["Heists"].firstMatch
        XCTAssertTrue(mood.waitForExistence(timeout: 5), "No Heists among the moods")
        try snap("discover-11-moods-rose-pine")
        mood.tap()
        waitFor("finder.chip.Heists", in: app)
        waitFor("finder.more", in: app)
        waitFor("seerr.poster.movie/9130", in: app)
        XCTAssertEqual(element("finder.moods", in: app).value as? String, "On")
        try snap("discover-12-heists-rose-pine")
        let all = element("finder.more", in: app).label

        tap("finder.refine", in: app)
        waitForBar("Refine", in: app)
        try snap("discover-13-refine-rose-pine")
        pick("Comedy", under: "Genre", in: app)
        try snap("discover-14-refine-genre-rose-pine")
        app.navigationBars["Genre"].buttons.element(boundBy: 0).tap()
        pick("1990s", under: "Years", in: app)
        app.navigationBars["Years"].buttons.element(boundBy: 0).tap()
        waitForBar("Refine", in: app)
        tap("refine.close", in: app)
        for chip in ["Heists", "Comedy", "1990s"] { waitFor("finder.chip.\(chip)", in: app) }
        XCTAssertEqual(element("finder.refine", in: app).value as? String, "On")
        waitFor("seerr.poster.movie/9130", in: app)
        XCTAssertNotEqual(element("finder.more", in: app).label, all, "Two more filters left the count as it was")
        try snap("discover-15-refined-rose-pine")

        // Its page has the one button that gets it, which then says how it stands.
        tap("seerr.poster.movie/9130", in: app)
        waitFor("title.download", in: app)
        try snap("title-01-missing-rose-pine")
        tap("title.download", in: app)
        waitFor("title.status", in: app)
        XCTAssertEqual(element("title.status", in: app).label, "Requested")
        try snap("title-02-requested-rose-pine")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // One chip goes, then all; the library is back.
        tap("finder.chip.Comedy", in: app)
        XCTAssertTrue(element("finder.chip.Comedy", in: app).waitForNonExistence(timeout: 5))
        tap("finder.clear", in: app)
        waitFor("poster.101", in: app)
    }

    /// Something cosy from what is there: the owned titles come first and open their own page.
    @MainActor
    func testCosyFromTheLibrary() throws {
        let app = launchDiscover(mode: "light")
        open(tab: "Movies", title: "Movies", in: app)
        waitFor("poster.101", in: app)
        try snap("discover-20-movies-dawn")
        tap("finder.moods", in: app)
        let mood = app.buttons["Cosy"].firstMatch
        XCTAssertTrue(mood.waitForExistence(timeout: 5), "No Cosy among the moods")
        try snap("discover-21-moods-dawn")
        mood.tap()
        waitFor("finder.more", in: app)
        waitFor("poster.101", in: app)
        XCTAssertLessThan(
            element("poster.101", in: app).frame.minY, element("finder.more", in: app).frame.minY,
            "What is in the library does not come first"
        )
        try snap("discover-22-cosy-dawn")
        tap("poster.101", in: app)
        waitFor("detail.title", in: app)
        waitFor("detail.play", in: app)
    }

    /// Filters that leave nothing say which one to let go.
    @MainActor
    func testNothingFoundOffersAWayBack() throws {
        let app = launchDiscover(mode: "dark")
        open(tab: "Discover", title: "Discover", in: app)
        tap("finder.moods", in: app)
        app.buttons["Heists"].firstMatch.tap()
        waitFor("seerr.poster.movie/9130", in: app)
        tap("finder.refine", in: app)
        pick("Western", under: "Genre", in: app)
        app.navigationBars["Genre"].buttons.element(boundBy: 0).tap()
        tap("refine.close", in: app)
        waitFor("finder.without.Western", in: app)
        try snap("discover-16-nothing-rose-pine")
        tap("finder.without.Western", in: app)
        waitFor("seerr.poster.movie/9130", in: app)
    }

    @MainActor
    func testLandingRosePine() throws {
        try landing(mode: "dark", suffix: "rose-pine")
    }

    @MainActor
    func testLandingDawn() throws {
        try landing(mode: "light", suffix: "dawn")
    }

    /// Where is my download: the profile's menu leads to every request with how it stands. Then Seerr goes
    /// away: what was read stays, marked as old.
    @MainActor
    func testMyRequests() throws {
        let app = launchDiscover(mode: "dark", arguments: ["-marquee.uitest.seerrLeaves", "YES"])
        tap("profile.button", in: app)
        _ = profileItem("myRequests", in: app)
        try snap("discover-30-profile-menu-rose-pine")
        app.buttons["My Requests"].firstMatch.tap()
        waitForBar("My Requests", in: app)
        waitFor("seerr.request.movie/9103", in: app)
        try snap("discover-31-my-requests-rose-pine")
        // A long pull, so the list is read again.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)), withVelocity: .fast, thenHoldForDuration: 0.3)
        XCTAssertTrue(app.buttons["Try again"].firstMatch.waitForExistence(timeout: 15), "Nothing says Seerr went away")
        XCTAssertTrue(element("seerr.request.movie/9103", in: app).exists, "The requests went with Seerr")
        try snap("discover-32-away-rose-pine")
    }

    /// Press and hold a poster; Not Interested takes it away at once and Undo brings it back.
    @MainActor
    func testNotInterestedAndUndo() throws {
        let app = launchDiscover(mode: "dark")
        openShelfPosters(in: app)
        let poster = element("seerr.poster.movie/9101", in: app)
        poster.press(forDuration: 1.2)
        let hide = app.buttons["Not Interested"].firstMatch
        XCTAssertTrue(hide.waitForExistence(timeout: 5), "No Not Interested in the menu")
        for title in ["Download", "Add to Watchlist"] { XCTAssertTrue(app.buttons[title].firstMatch.exists, "No \(title) in the menu") }
        try snap("discover-33-hold-rose-pine")
        hide.tap()
        // Undo leaves after eight seconds, which a slow simulator needs for a check and a picture: those come after it.
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "No Undo")
        undo.tap()
        XCTAssertTrue(poster.waitForExistence(timeout: 5), "Undo did not bring the poster back")
        poster.press(forDuration: 1.2)
        XCTAssertTrue(hide.waitForExistence(timeout: 5), "No Not Interested after Undo")
        hide.tap()
        XCTAssertTrue(poster.waitForNonExistence(timeout: 5), "The poster stayed")
        try snap("discover-34-undo-rose-pine")
    }

    /// The library's titles, then what Seerr can download, for the same words.
    @MainActor
    func testSearch() throws {
        let app = launchDiscover(mode: "dark")
        open(tab: "Movies", title: "Movies", in: app)
        openSearch(in: app).typeText("Wing")
        // One result Plex already has is not offered; a barely rated one was asked for by name, so it is.
        waitFor("search.result.movie/9101", in: app)
        XCTAssertTrue(element("search.result.movie/9106", in: app).exists)
        XCTAssertFalse(element("search.result.movie/9102", in: app).exists)
        try snap("discover-35-search-rose-pine")
    }

    /// A shelf's whole list: a count, an order, and the same Refine.
    @MainActor
    func testGenreList() throws {
        let app = launchDiscover(mode: "light")
        open(tab: "Discover", title: "Discover", in: app)
        waitFor("seerr.poster.movie/9101", in: app)
        reveal("seerr.genre.movie.16", in: app).tap()
        waitFor("finder.count", in: app)
        waitFor("finder.sort", in: app)
        try snap("discover-36-genre-dawn")
        tap("finder.sort", in: app)
        XCTAssertTrue(app.buttons["Newest"].firstMatch.waitForExistence(timeout: 5), "No Newest order")
        try snap("discover-37-sort-dawn")
    }

    @MainActor
    func testNotSetUp() throws {
        let app = launch(matchSystem: false, fixedMode: "dark", dark: "rose-pine")
        open(tab: "Discover", title: "Discover", in: app)
        let connect = app.buttons["Connect Seerr"].firstMatch
        XCTAssertTrue(connect.waitForExistence(timeout: 5), "No way to set Discover up")
        try snap("discover-38-not-set-up-rose-pine")
        connect.tap()
        waitFor("seerr.address", in: app)
    }

    /// No service is asked for anything until it is set up, whatever page is open.
    @MainActor
    func testServicesOffAskForNothing() {
        let app = launch(matchSystem: false, fixedMode: "dark", dark: "rose-pine", arguments: ["-marquee.fakeSignedIn", "YES", "-marquee.uitest.servicesOff", "YES"])
        open(tab: "Discover", title: "Discover", in: app)
        open(tab: "Movies", title: "Movies", in: app)
        tap("finder.moods", in: app)
        app.buttons["Feel good"].firstMatch.tap()
        waitFor("poster.101", in: app)
        tap("poster.101", in: app)
        waitFor("detail.title", in: app)
        // The fake stops the app at the first request to a service (`servicesOff`), so nothing would answer now.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        waitFor("poster.101", in: app)
    }

    /// NZBGet and MDBList have a page each with a connection check, and MDBList's switch is off at first.
    @MainActor
    func testServicePages() throws {
        let app = launch(matchSystem: false, fixedMode: "dark", dark: "rose-pine")
        openSettings(in: app)
        reveal("settings.nzbget", in: app).tap()
        type("http://nzbget.local:6789", into: "nzbget.address", in: app)
        type("viewer", into: "nzbget.username", in: app)
        type("fakefakefake\n", into: "nzbget.password", in: app)
        waitFor("nzbget.status", in: app)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "24.5")).firstMatch.waitForExistence(timeout: 10), "NZBGet did not connect")
        try snap("discover-40-nzbget-rose-pine")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        // iOS offers to keep the login.
        let offer = app.buttons["Not Now"].firstMatch
        if offer.waitForExistence(timeout: 3) { offer.tap() }
        reveal("settings.mdblist", in: app).tap()
        waitFor("mdblist.enabled", in: app)
        XCTAssertEqual(element("mdblist.enabled", in: app).switches.firstMatch.value as? String, "0")
        type("fakefakefakefakefakefakefakefake\n", into: "mdblist.key", in: app)
        flip("mdblist.enabled", in: app)
        waitFor("mdblist.status", in: app)
        try snap("discover-41-mdblist-rose-pine")
    }
}

/// The same with Increase Contrast on and the text at accessibility size 2; CI runs this class in its own
/// pass.
final class DiscoverAccessibilityScreenshots: XCTestCase {
    @MainActor
    func testLandingAndResults() throws {
        let app = launchDiscover(mode: "light")
        open(tab: "Discover", title: "Discover", in: app)
        waitFor("seerr.request.movie/9103", in: app)
        try snap("discover-50-landing-ax-dawn")
        tap("finder.moods", in: app)
        app.buttons["Heists"].firstMatch.tap()
        waitFor("seerr.poster.movie/9130", in: app)
        try snap("discover-51-results-ax-dawn")
        tap("finder.refine", in: app)
        waitForBar("Refine", in: app)
        try snap("discover-52-refine-ax-dawn")
    }
}

extension XCTestCase {
    /// Signed in with Seerr, Radarr, Sonarr, NZBGet and MDBList set up.
    @MainActor
    func launchDiscover(mode: String, arguments: [String] = [], waitingFor bar: String? = "Home") -> XCUIApplication {
        launch(matchSystem: false, fixedMode: mode, dark: "rose-pine", arguments: [
            "-marquee.fakeSignedIn", "YES",
            "-marquee.uitest.seerr", "http://seerr.local:5055",
            "-marquee.uitest.radarr", "http://radarr.local:7878",
            "-marquee.uitest.sonarr", "http://sonarr.local:8989",
            "-marquee.uitest.nzbget", "http://nzbget.local:6789",
            "-marquee.uitest.mdblist", "YES",
        ] + arguments, waitingFor: bar)
    }

    /// Discover scrolled to a shelf's poster that can be pressed.
    @MainActor
    func openShelfPosters(in app: XCUIApplication) {
        open(tab: "Discover", title: "Discover", in: app)
        waitFor("seerr.request.movie/9103", in: app)
        _ = reveal("seerr.poster.movie/9101", in: app)
    }
}

private extension XCTestCase {
    /// Discover's landing: the requests with their states, and the shelves under them.
    @MainActor
    func landing(mode: String, suffix: String) throws {
        let app = launchDiscover(mode: mode)
        open(tab: "Discover", title: "Discover", in: app)
        let getting = element("seerr.request.movie/9103", in: app)
        XCTAssertTrue(getting.waitForExistence(timeout: 10), "No request on Discover")
        let state = NSPredicate(format: "value CONTAINS %@", "62")
        expectation(for: state, evaluatedWith: getting)
        waitForExpectations(timeout: 15)
        waitFor("seerr.poster.movie/9101", in: app)
        try snap("discover-01-landing-\(suffix)")
        app.swipeUp(velocity: .slow)
        try snap("discover-02-shelves-\(suffix)")
    }

    /// Opens a row of Refine and presses one of its chips.
    @MainActor
    func pick(_ chip: String, under row: String, in app: XCUIApplication) {
        tap("refine.\(row)", in: app)
        waitForBar(row, in: app)
        let button = app.buttons[chip].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), "No \(chip) under \(row)")
        button.tap()
        XCTAssertTrue(button.isSelected, "\(chip) was not chosen")
    }

    @MainActor
    func type(_ text: String, into field: String, in app: XCUIApplication) {
        let entry = reveal(field, in: app)
        entry.tap()
        entry.typeText(text)
    }
}
