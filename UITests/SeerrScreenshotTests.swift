import XCTest

final class SeerrScreenshotTests: XCTestCase {
    @MainActor
    func testRequestsDark() throws {
        let app = try seerrFlow(mode: "dark", suffix: "rose-pine")
        try browseFilters(in: app, suffix: "rose-pine")
    }

    @MainActor
    func testRequestsLight() throws {
        try seerrFlow(mode: "light", suffix: "dawn")
    }

    @MainActor
    func testSearch() {
        let app = launchSeerr(mode: "dark")
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Wing")
        waitFor("seerr.poster.movie/9101", in: app)
        // Plex already has one result. The barely rated one was asked for by name, so it is listed.
        XCTAssertFalse(element("seerr.poster.movie/9102", in: app).exists)
        XCTAssertTrue(element("seerr.poster.movie/9106", in: app).exists)
        tap("seerr.poster.movie/9101", in: app)
        XCTAssertTrue(app.buttons["Request"].firstMatch.waitForExistence(timeout: 10))
    }

    /// The View menu's one option for the whole of Discover, and a title whose 4K copy alone is left.
    @MainActor
    func testRealFilmsSwitchAndRequestIn4K() throws {
        let app = launchSeerr(mode: "dark")
        app.navigationBars.buttons["View"].firstMatch.tap()
        XCTAssertTrue(element("seerr.realFilms", in: app).waitForExistence(timeout: 5), "No Real Films Only")
        try snap("seerr-08-real-films-rose-pine")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).tap()
        tap("seerr.poster.movie/9102", in: app)
        XCTAssertTrue(app.buttons["Request in 4K"].firstMatch.waitForExistence(timeout: 10))
        try snap("seerr-09-title-4k-rose-pine")
    }

    @MainActor
    func testSeasonChoices() {
        let app = launchSeerr(mode: "dark")
        tap("seerr.poster.tv/9201", in: app)
        let request = app.buttons["Request"].firstMatch
        XCTAssertTrue(request.waitForExistence(timeout: 10))
        request.tap()
        let seasonOne = app.switches.matching(NSPredicate(format: "label CONTAINS %@", "Season 1")).firstMatch
        let seasonTwo = app.switches.matching(NSPredicate(format: "label CONTAINS %@", "Season 2")).firstMatch
        XCTAssertTrue(seasonOne.waitForExistence(timeout: 10))
        XCTAssertFalse(seasonOne.isEnabled)
        XCTAssertTrue(seasonTwo.exists)
        XCTAssertTrue(seasonTwo.isEnabled)
        app.buttons["Cancel"].tap()
    }
}

final class SeerrAccessibilityScreenshots: XCTestCase {
    @MainActor
    func testRequests() throws {
        try seerrFlow(mode: "light", suffix: "ax-dawn")
    }
}

private extension XCTestCase {
    @MainActor
    func launchSeerr(mode: String) -> XCUIApplication {
        let app = launch(matchSystem: false, fixedMode: mode, dark: "rose-pine", arguments: [
            "-marquee.fakeSignedIn", "YES",
            "-marquee.tabs", "(home, library, liveTV, requests, search)",
            "-marquee.uitest.seerr", "http://seerr.local:5055",
        ])
        open(tab: "Discover", title: "Discover", in: app)
        waitFor("seerr.poster.movie/9101", in: app)
        return app
    }

    /// Discover, a title and its request, My Requests, then the Action card's list. Ends on that list.
    @MainActor
    @discardableResult
    func seerrFlow(mode: String, suffix: String) throws -> XCUIApplication {
        let app = launchSeerr(mode: mode)
        try snap("seerr-01-discover-\(suffix)")
        tap("seerr.poster.movie/9101", in: app)
        let request = app.buttons["Request"].firstMatch
        XCTAssertTrue(request.waitForExistence(timeout: 10))
        try snap("seerr-02-title-\(suffix)")
        request.tap()
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 10))
        try snap("seerr-03-request-sheet-\(suffix)")
        app.navigationBars.buttons["Request"].firstMatch.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 10))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let myRequests = app.buttons["My Requests"].firstMatch
        XCTAssertTrue(myRequests.waitForExistence(timeout: 10))
        myRequests.tap()
        waitFor("seerr.request.502", in: app)
        try snap("seerr-04-my-requests-\(suffix)")
        app.segmentedControls.buttons["Discover"].tap()
        // The genre cards sit below the first shelves, which a lazy stack creates only as they scroll in.
        _ = reveal("seerr.genre.movie.28", in: app)
        tap("seerr.genre.movie.28", in: app)
        waitForBar("Movies", in: app)
        waitFor("seerr.poster.movie/9104", in: app)
        try snap("seerr-05-browse-\(suffix)")
        return app
    }

    /// From the Action list: the genre chip is chosen, the View menu turns on Upcoming Only, and Series
    /// swaps in the series genres and titles while the filter stays on.
    @MainActor
    func browseFilters(in app: XCUIApplication, suffix: String) throws {
        waitFor("seerr.chip.28", in: app)
        XCTAssertTrue(element("seerr.chip.28", in: app).isSelected, "The Action chip is not chosen")
        app.navigationBars.buttons["View"].firstMatch.tap()
        let upcoming = app.buttons["Upcoming Only"].firstMatch
        XCTAssertTrue(upcoming.waitForExistence(timeout: 5), "No Upcoming Only in the View menu")
        try snap("seerr-06-view-menu-\(suffix)")
        upcoming.tap()
        let chip = app.buttons["Upcoming"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "No Upcoming filter chip")
        try snap("seerr-07-browse-filtered-\(suffix)")
        app.buttons["Series"].firstMatch.tap()
        waitFor("seerr.chip.10765", in: app)
        waitFor("seerr.poster.tv/9201", in: app)
        chip.tap()
        XCTAssertTrue(chip.waitForNonExistence(timeout: 5), "The Upcoming chip stayed after a tap")
    }
}
