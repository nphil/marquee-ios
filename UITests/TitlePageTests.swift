import XCTest

/// The one title page for what is not in the library, or only partly: how a request stands, in every state the
/// fakes keep, and what can be done about it.
final class TitlePageTests: XCTestCase {
    /// Sixty-two percent of a film: the button fills, and the details open in its place.
    @MainActor
    func testDownloading() throws {
        let app = launchDiscover(mode: "dark")
        openRequest("movie/9103", in: app)
        let status = waitForStatus("Downloading", in: app)
        XCTAssertTrue((status.value as? String)?.contains("62%") == true, "The button does not say how far it is")
        waitFor("title.ratings", in: app)
        try snap("title-10-downloading-rose-pine")
        status.tap()
        waitFor("title.details", in: app)
        XCTAssertTrue(app.staticTexts["Live from NZBGet"].firstMatch.waitForExistence(timeout: 5), "The speed has no source")
        try snap("title-11-details-rose-pine")
        status.tap()
        XCTAssertTrue(element("title.details", in: app).waitForNonExistence(timeout: 5), "The details did not close")
    }

    @MainActor
    func testDownloadingDawn() throws {
        let app = launchDiscover(mode: "light")
        openRequest("movie/9103", in: app)
        waitForStatus("Downloading", in: app).tap()
        waitFor("title.details", in: app)
        try snap("title-12-details-dawn")
    }

    /// A download that cannot be added says why, and another copy is one press away.
    @MainActor
    func testProblemAndAnotherCopy() throws {
        let app = launchDiscover(mode: "dark")
        openRequest("movie/9151", in: app)
        waitForStatus("Problem", in: app).tap()
        waitFor("title.details", in: app)
        try snap("title-13-problem-rose-pine")
        tap("title.anotherCopy", in: app)
        waitForStatus("Requested", in: app)
        try snap("title-14-another-copy-rose-pine")
    }

    /// Nothing to download yet, and nothing found yet, are told apart.
    @MainActor
    func testWaiting() throws {
        let app = launchDiscover(mode: "light")
        openRequest("movie/9152", in: app)
        waitForStatus("Requested", in: app).tap()
        XCTAssertTrue(app.staticTexts["Waiting for a release"].firstMatch.waitForExistence(timeout: 10))
        try snap("title-15-not-out-dawn")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        reveal("seerr.request.movie/9153", in: app).tap()
        waitForStatus("Requested", in: app).tap()
        XCTAssertTrue(app.staticTexts["Last search"].firstMatch.waitForExistence(timeout: 10))
        try snap("title-16-searching-dawn")
    }

    /// A series asks which seasons; the ones not asked for stay on offer.
    @MainActor
    func testSeasons() throws {
        let app = launchDiscover(mode: "dark")
        search("Northbound", in: app)
        tap("search.result.tv/9203", in: app)
        waitFor("title.season.all", in: app)
        XCTAssertTrue(element("title.season.all", in: app).isSelected)
        tap("title.season.1", in: app)
        XCTAssertTrue(app.staticTexts["Season 1 · 8 episodes"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(element("title.season.all", in: app).isSelected)
        try snap("title-17-seasons-rose-pine")
        tap("title.download", in: app)
        waitForStatus("Requested", in: app)
        XCTAssertTrue(reveal("title.season.2", in: app).isEnabled)
        XCTAssertFalse(element("title.season.1", in: app).isEnabled, "Season 1 can be asked for twice")
        try snap("title-18-more-seasons-rose-pine")
    }

    /// Part of a show is there: it plays, and the page offers what is missing.
    @MainActor
    func testOwnedShowOffersWhatIsMissing() throws {
        let app = launchDiscover(mode: "dark")
        open(tab: "TV Shows", title: "TV Shows", in: app)
        tap("poster.201", in: app)
        waitFor("detail.play", in: app)
        try snap("title-20-owned-show-rose-pine")
        for part in ["detail.watched", "detail.watchlist", "detail.more"] { waitFor(part, in: app) }
        _ = reveal("title.download", in: app)
        try snap("title-21-owned-show-missing-rose-pine")
    }

    /// Everything the owned page offered is still on it, beside what Seerr adds.
    @MainActor
    func testOwnedMovieKeepsItsActions() throws {
        let app = launchDiscover(mode: "light")
        open(tab: "Movies", title: "Movies", in: app)
        tap("poster.101", in: app)
        for part in ["detail.play", "detail.watchlist", "detail.watched", "detail.download", "detail.more", "title.ratings"] {
            waitFor(part, in: app)
        }
        try snap("title-22-owned-movie-dawn")
        tap("detail.more", in: app)
        for title in ["Download in 4K", "Share"] {
            XCTAssertTrue(app.buttons[title].firstMatch.waitForExistence(timeout: 5), "No \(title) under More")
        }
        try snap("title-23-owned-more-dawn")
    }

    /// A theme on the page is a way to more titles like it.
    @MainActor
    func testThemeOpensItsTitles() throws {
        let app = launchDiscover(mode: "dark")
        search("Wing It", in: app)
        tap("search.result.movie/9101", in: app)
        waitFor("title.download", in: app)
        let theme = reveal("title.theme.9882", in: app)
        try snap("title-24-themes-rose-pine")
        let name = theme.label
        theme.tap()
        waitFor("finder.chip.\(name)", in: app)
        waitFor("seerr.poster.movie/9101", in: app)
    }

    /// Seerr goes away while a page is open: it says so and offers another try.
    @MainActor
    func testSeerrAway() throws {
        let app = launchDiscover(mode: "dark", arguments: ["-marquee.uitest.seerrLeaves", "YES"])
        openRequest("movie/9103", in: app)
        XCTAssertTrue(app.buttons["Try Again"].firstMatch.waitForExistence(timeout: 15), "No way to try again")
        try snap("title-25-away-rose-pine")
    }
}

/// The same with Increase Contrast on and the text at accessibility size 2; CI runs this class in its own pass.
final class TitlePageAccessibilityScreenshots: XCTestCase {
    @MainActor
    func testDownloading() throws {
        let app = launchDiscover(mode: "light")
        openRequest("movie/9103", in: app)
        try snap("title-50-downloading-ax-dawn")
        reveal("title.status", in: app).tap()
        _ = reveal("title.details", in: app)
        try snap("title-51-details-ax-dawn")
    }

    @MainActor
    func testSeasons() throws {
        let app = launchDiscover(mode: "dark")
        search("Northbound", in: app)
        reveal("search.result.tv/9203", in: app).tap()
        _ = reveal("title.download", in: app)
        try snap("title-52-seasons-ax-rose-pine")
    }
}

private extension XCTestCase {
    /// The title page of a request, from My Requests.
    @MainActor
    func openRequest(_ id: String, in app: XCUIApplication) {
        openFromProfile("myRequests", in: app)
        waitForBar("My Requests", in: app)
        reveal("seerr.request.\(id)", in: app).tap()
        waitFor("detail.title", in: app)
    }

    @MainActor
    func search(_ text: String, in app: XCUIApplication) {
        let field = openSearch(in: app)
        field.tap()
        field.typeText(text + "\n")
    }

    /// The state comes with Radarr's and Sonarr's first answer, after Seerr's.
    @MainActor @discardableResult
    func waitForStatus(_ word: String, in app: XCUIApplication) -> XCUIElement {
        let status = element("title.status", in: app)
        expectation(for: NSPredicate(format: "exists == true AND label == %@", word), evaluatedWith: status)
        waitForExpectations(timeout: 20)
        return status
    }
}
