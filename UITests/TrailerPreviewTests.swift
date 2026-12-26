import XCTest

final class TrailerPreviewTests: XCTestCase {
    /// Elephants Dream has a trailer on the fake server. After the dwell it plays over the hero; the
    /// simulator decodes no video, so the fixture frame stands in for it.
    @MainActor
    func testTrailerPlaysInTheHero() throws {
        let app = launch(matchSystem: false, fixedMode: "dark", dark: "rose-pine", arguments: [
            "-marquee.fakeSignedIn", "YES", "-marquee.uitest.frame", "art/caminandes-backdrop.jpg",
        ])
        open(tab: "Library", title: "Movies", in: app)
        reveal("poster.105", in: app).tap()
        waitFor("detail.title", in: app)
        waitFor("detail.trailerPreview", in: app)
        try snap("trailer-01-hero-dark")
    }

    /// The setting is on by default and can be turned off under Video & Playback.
    @MainActor
    func testTheSettingTurnsItOff() throws {
        let app = launch(matchSystem: false, fixedMode: "dark", dark: "rose-pine")
        openSettings(in: app)
        reveal("settings.video", in: app).tap()
        waitForBar("Video & Playback", in: app)
        let toggle = element("video.playsTrailers", in: app)
        XCTAssertEqual(reveal("video.playsTrailers", in: app).switches.firstMatch.value as? String, "1")
        try snap("trailer-02-setting-dark")
        flip("video.playsTrailers", in: app)
        XCTAssertEqual(toggle.switches.firstMatch.value as? String, "0")
    }

    /// Wing It! is not in the library and Plex has a trailer for it: it plays over the art on the Discover page too, is
    /// muted for every trailer at once, and a tap plays it full screen and comes back.
    @MainActor
    func testDiscoverTitlePlaysPlexsTrailer() throws {
        let app = launch(matchSystem: false, fixedMode: "dark", dark: "rose-pine", arguments: [
            "-marquee.fakeSignedIn", "YES", "-marquee.uitest.frame", "art/wing-it-backdrop.jpg",
            "-marquee.tabs", "(home, library, liveTV, requests, search)", "-marquee.uitest.seerr", "http://seerr.local:5055",
        ])
        open(tab: "Requests", title: "Requests", in: app)
        waitFor("seerr.poster.movie/9101", in: app)
        tap("seerr.poster.movie/9101", in: app)
        waitFor("detail.trailerPreview", in: app)
        let mute = element("detail.trailerMute", in: app)
        XCTAssertEqual(mute.label, "Mute trailer")
        try snap("trailer-03-discover-dark")
        mute.tap()
        XCTAssertEqual(mute.label, "Unmute trailer")

        element("detail.trailerPreview", in: app).tap()
        XCTAssertTrue(mute.waitForNonExistence(timeout: 10), "The trailer did not open full screen")
        let close = app.buttons["Close"].firstMatch
        if !close.waitForExistence(timeout: 5) { app.tap() }
        XCTAssertTrue(close.waitForExistence(timeout: 5), "No way out of full screen")
        close.tap()
        waitFor("detail.trailerPreview", in: app)
        XCTAssertEqual(mute.label, "Unmute trailer")

        // Spring has no trailer anywhere: the page keeps its art, without a control.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        tap("seerr.poster.movie/9102", in: app)
        XCTAssertTrue(app.buttons["Open in Library"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(mute.waitForExistence(timeout: 4))
    }

    /// Off until switched on; then the login is checked as soon as it is typed.
    @MainActor
    func testYouTubeTrailersSettings() throws {
        let app = launch(matchSystem: false, fixedMode: "dark", dark: "rose-pine")
        openSettings(in: app)
        reveal("settings.yattee", in: app).tap()
        waitFor("yattee.enabled", in: app)
        XCTAssertEqual(element("yattee.enabled", in: app).switches.firstMatch.value as? String, "0")
        flip("yattee.enabled", in: app)
        for (field, text) in [("address", "https://yattee.local"), ("username", "viewer"), ("password", "fake-password\n")] {
            let entry = reveal("yattee.\(field)", in: app)
            entry.tap()
            entry.typeText(text)
        }
        waitFor("yattee.status", in: app)
        XCTAssertTrue(app.staticTexts["Connected"].firstMatch.waitForExistence(timeout: 10))
        try snap("trailer-04-settings-dark")
    }
}
