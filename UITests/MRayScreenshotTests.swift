import XCTest

/// M-Ray on the paused player and its Settings page (DESIGN §8.6.2). The fake server knows Tears of Steel's faces
/// (`111`) and Sprite Fright's voices (`110`), still looks at 5:00 of any title, and fails for every other.
final class MRayScreenshotTests: XCTestCase {
    @MainActor
    func testNamesOnFacesRosePine() throws {
        try facesFlow(mode: "dark", suffix: "rose-pine")
    }

    @MainActor
    func testNamesOnFacesDawn() throws {
        try facesFlow(mode: "light", suffix: "dawn")
    }

    @MainActor
    func testUprightRosePine() throws {
        try uprightFlow(mode: "dark", suffix: "rose-pine")
    }

    @MainActor
    func testUprightDawn() throws {
        try uprightFlow(mode: "light", suffix: "dawn")
    }

    @MainActor
    func testVoiceCastFindingAndFailure() throws {
        var app = openPaused("110", at: 61, frame: "sprite-fright", sideways: true)
        waitFor("mray.trivia", in: app)
        try snap("mray-voices-trivia-sideways-rose-pine")
        // Without faces the cast stands where the trivia was once that is closed.
        tap("mray.castPill", in: app)
        waitFor("mray.cast.tmdb:9011", in: app)
        XCTAssertFalse(element("mray.castPill", in: app).exists, "The cast's button shows beside the open cast")
        try snap("mray-voices-sideways-rose-pine")
        XCUIDevice.shared.orientation = .portrait
        waitFor("mray.trivia", in: app)
        try snap("mray-voices-upright-rose-pine")

        app = openPaused("108", at: 300, frame: "sintel", sideways: true)
        waitFor("mray.finding", in: app)
        try snap("mray-finding-sideways-rose-pine")
        XCUIDevice.shared.orientation = .portrait
        waitFor("mray.finding", in: app)
        try snap("mray-finding-upright-rose-pine")

        // The server fails: the title's own cast, no trivia and no error.
        app = openPaused("108", at: 61, frame: "sintel", sideways: true)
        waitFor("mray.cast.plex:3001", in: app)
        XCTAssertTrue(element("mray.finding", in: app).waitForNonExistence(timeout: 5), "M-Ray still looks after a failure")
        XCTAssertFalse(element("mray.triviaButton", in: app).exists, "Trivia without a server")
        try snap("mray-own-cast-sideways-rose-pine")
        XCUIDevice.shared.orientation = .portrait
        waitFor("mray.cast.plex:3001", in: app)
        try snap("mray-own-cast-upright-rose-pine")
    }

    /// A fact that was read is gone at the next pause, and with the last one the trivia and its button.
    @MainActor
    func testReadFactsDoNotComeBack() throws {
        let app = openPaused("111", at: 61, frame: "tears-of-steel", sideways: true)
        let card = element("mray.trivia", in: app)
        let facts = ["Project Mango", "Oude Kerk", "Blender Foundation"]
        for (index, fact) in facts.enumerated() {
            waitFor("mray.trivia", in: app)
            XCTAssertTrue(card.label.contains(fact), "Pause \(index + 1) shows \(card.label)")
            let left = facts.count - index
            if left > 1 {
                XCTAssertTrue((card.value as? String ?? "").contains("1 of \(left)"), "Pause \(index + 1) counts \(card.value ?? "-")")
            }
            try snap("mray-facts-\(index + 1)-sideways-rose-pine")
            Thread.sleep(forTimeInterval: 4)
            tap("player.playPause", in: app)
            waitForProbe("playing=1", in: app)
            // The controls fade a few seconds after Play: a tap in that moment finds no button.
            XCTAssertTrue(element("player.playPause", in: app).waitForNonExistence(timeout: 10), "The controls stay while playing")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)).tap()
            tap("player.playPause", in: app)
        }
        waitFor("mray.tag.tmdb:9001", in: app)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(element("mray.triviaButton", in: app).exists, "Trivia after the last fact was read")
        try snap("mray-facts-none-sideways-rose-pine")
    }

    /// Play is where it was whatever stands at the foot: names, the cast, or a server still looking.
    @MainActor
    func testPlayKeepsItsPlace() throws {
        var app = openPaused("111", at: 61, frame: "tears-of-steel", sideways: true)
        waitFor("mray.tag.tmdb:9001", in: app)
        let ready = element("player.playPause", in: app).frame
        for panel in ["mray.castPill", "mray.triviaButton"] {
            tap(panel, in: app)
            waitFor(panel == "mray.castPill" ? "mray.cast.tmdb:9003" : "mray.trivia", in: app)
            Thread.sleep(forTimeInterval: 1)
            XCTAssertEqual(element("player.playPause", in: app).frame, ready, "\(panel) moved Play")
        }

        // Still looking, and the failed server's own cast.
        for (second, identifier) in [(300.0, "mray.finding"), (61.0, "mray.cast.plex:3001")] {
            app = openPaused("108", at: second, frame: "sintel", sideways: true)
            waitFor(identifier, in: app)
            Thread.sleep(forTimeInterval: 1)
            XCTAssertEqual(element("player.playPause", in: app).frame, ready, "\(identifier) moved Play")
        }
    }

    /// Off, nothing asks the server and the paused player is the usual one.
    @MainActor
    func testOffSendsNothing() throws {
        let app = openPaused("111", at: 61, frame: "tears-of-steel", sideways: true, on: false)
        waitFor("player.playPause", in: app)
        Thread.sleep(forTimeInterval: 3)
        XCTAssertFalse(element("mray.more", in: app).exists, "M-Ray shows while off")
        XCTAssertTrue(element("player.more", in: app).exists, "The usual controls are gone")
        XCTAssertTrue(probe(in: app).contains("mray=0"), "M-Ray was asked while off: \(probe(in: app))")
        try snap("mray-off-sideways-rose-pine")
    }

    /// A title started from the person's page takes the paused one's place.
    @MainActor
    func testStartingATitleFromThePersonPage() throws {
        let app = openPaused("111", at: 61, frame: "tears-of-steel", sideways: false)
        tap("mray.tag.tmdb:9001", in: app)
        tap("mray.title.102", in: app)
        waitFor("detail.play", in: app)
        tap("detail.play", in: app)
        waitForProbe("key=102", in: app)
        XCTAssertTrue(element("mray.browse.done", in: app).waitForNonExistence(timeout: 10), "The page stayed over the new title")
    }

    /// A paused picture nobody touches dims; the touch that wakes it does nothing else.
    @MainActor
    func testUntouchedPauseDims() throws {
        let app = openPaused("111", at: 61, frame: "tears-of-steel", sideways: true, arguments: ["-marquee.uitest.dimSeconds", "6"])
        waitFor("mray.tag.tmdb:9001", in: app)
        XCTAssertTrue(element("mray.tag.tmdb:9001", in: app).waitForNonExistence(timeout: 20), "The names stayed on a resting screen")
        Thread.sleep(forTimeInterval: 1)
        try snap("mray-dimmed-sideways-rose-pine")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        waitFor("mray.tag.tmdb:9001", in: app)
        XCTAssertTrue(probe(in: app).contains("playing=0"), "The touch that woke the screen also pressed Play")
    }

    @MainActor
    func testSettings() throws {
        try settingsFlow(mode: "dark", suffix: "rose-pine")
        try settingsFlow(mode: "light", suffix: "dawn")
    }
}

/// Accessibility text sizes; the class name puts it in CI's large-text pass.
final class MRayAccessibilityScreenshots: XCTestCase {
    @MainActor
    func testNamesOnFaces() throws {
        try facesFlow(mode: "dark", suffix: "ax")
    }

    @MainActor
    func testUpright() throws {
        try uprightFlow(mode: "dark", suffix: "ax")
    }

    @MainActor
    func testSettings() throws {
        try settingsFlow(mode: "dark", suffix: "ax")
    }
}

private extension XCTestCase {
    /// Sideways: names, the cast, the trivia and a person's card, then Play with one tap.
    @MainActor
    func facesFlow(mode: String, suffix: String) throws {
        let app = openPaused("111", at: 61, frame: "tears-of-steel", sideways: true, mode: mode)
        waitFor("mray.castPill", in: app)
        // At the largest text a face without room for a tag is named in the row at the foot.
        let face = element("mray.tag.tmdb:9001", in: app).waitForExistence(timeout: 3) ? "mray.tag.tmdb:9001" : "mray.cast.tmdb:9001"
        waitFor(face, in: app)
        XCTAssertFalse(element("player.more", in: app).exists, "The usual controls show under M-Ray")
        // The trivia opens by itself, but for the accessibility text sizes.
        XCTAssertEqual(element("mray.trivia", in: app).waitForExistence(timeout: 3), suffix != "ax", "The trivia on a new pause")
        try snap("mray-ready-sideways-\(suffix)")

        tap("mray.castPill", in: app)
        waitFor("mray.cast.tmdb:9003", in: app)
        try snap("mray-cast-sideways-\(suffix)")
        tap("mray.triviaButton", in: app)
        waitFor("mray.trivia", in: app)
        try snap("mray-trivia-sideways-\(suffix)")
        tap("mray.triviaButton", in: app)

        tap(face, in: app)
        waitFor("mray.title.105", in: app)
        XCTAssertFalse(element("mray.tag.tmdb:9002", in: app).exists, "Names stay beside an open card")
        try snap("mray-person-sideways-\(suffix)")
        let play = element("player.playPause", in: app).frame
        XCTAssertFalse(play.intersects(element("mray.card", in: app).frame), "The card covers Play")

        // The person's page and back: the same spot, still paused.
        tap("mray.card.seeAll", in: app)
        waitFor("mray.browse.done", in: app)
        try snap("mray-person-page-\(suffix)")
        tap("mray.browse.done", in: app)
        waitFor("mray.card.close", in: app)
        XCTAssertTrue(probe(in: app).contains("time=61.0;playing=0"), "Not at the paused spot: \(probe(in: app))")
        tap("mray.card.close", in: app)

        // ⋯ brings the usual controls, which carry the way back.
        tap("mray.more", in: app)
        waitFor("player.more", in: app)
        XCTAssertFalse(element(face, in: app).exists, "Names stay under the usual controls")
        try snap("mray-left-sideways-\(suffix)")
        tap("player.mray", in: app)
        waitFor(face, in: app)
        XCTAssertFalse(element("player.more", in: app).exists, "The usual controls stay over M-Ray")
        tap("mray.more", in: app)
        waitFor("player.more", in: app)
        tap("player.playPause", in: app)
        waitForProbe("playing=1", in: app)
        // The controls fade a few seconds after Play: a tap in that moment finds no button. Wait for it, then bring them back.
        XCTAssertTrue(element("player.playPause", in: app).waitForNonExistence(timeout: 10), "The controls stay while playing")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)).tap()
        tap("player.playPause", in: app)
        // A tap on the picture right after the pause is no refusal: before M-Ray shows it is about the controls, and
        // after that it closes the trivia, which the accessibility text sizes do not open.
        if suffix != "ax" { app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)).tap() }
        waitFor(face, in: app)
        tap("player.playPause", in: app)
        waitForProbe("playing=1", in: app)
        XCTAssertTrue(element("mray.more", in: app).waitForNonExistence(timeout: 3), "M-Ray stays while playing")
    }

    @MainActor
    func uprightFlow(mode: String, suffix: String) throws {
        let app = openPaused("111", at: 61, frame: "tears-of-steel", sideways: false, mode: mode)
        waitFor("mray.cast.tmdb:9001", in: app)
        try snap("mray-ready-upright-\(suffix)")
        tap("mray.cast.tmdb:9001", in: app)
        waitFor("mray.title.105", in: app)
        try snap("mray-person-upright-\(suffix)")
        tap("mray.card.close", in: app)
        XCTAssertTrue(element("mray.card", in: app).waitForNonExistence(timeout: 5), "The card stays after Close")
        tap("player.playPause", in: app)
        waitForProbe("playing=1", in: app)
    }

    @MainActor
    func settingsFlow(mode: String, suffix: String) throws {
        let app = launch(matchSystem: false, fixedMode: mode, dark: "rose-pine", arguments: ["-marquee.fakeSignedIn", "YES"])
        openSettings(in: app)
        reveal("settings.mray", in: app).tap()
        waitFor("mray.enabled", in: app)
        try snap("mray-settings-off-\(suffix)")
        flip("mray.enabled", in: app)
        let address = reveal("mray.address", in: app)
        address.tap()
        address.typeText("http://mray.local:8080")
        let token = reveal("mray.token", in: app)
        token.tap()
        token.typeText("fake-token\n")
        waitFor("mray.status", in: app)
        try snap("mray-settings-on-\(suffix)")
        app.terminate()
    }

    @MainActor
    func openPaused(
        _ item: String, at seconds: Double, frame: String, sideways: Bool, mode: String = "dark", on: Bool = true, arguments: [String] = []
    ) -> XCUIApplication {
        XCUIDevice.shared.orientation = sideways ? .landscapeLeft : .portrait
        // A failed step ends the test early; the next test still has to start upright.
        addTeardownBlock {
            await MainActor.run { XCUIDevice.shared.orientation = .portrait }
        }
        return launch(matchSystem: false, fixedMode: mode, dark: "rose-pine", arguments: [
            "-marquee.fakeSignedIn", "YES",
            "-marquee.uitest.play", item,
            "-marquee.uitest.playerTime", String(seconds),
            "-marquee.uitest.paused", "YES",
            "-marquee.uitest.frame", "art/\(frame)-backdrop.jpg",
        ] + (on ? ["-marquee.uitest.mray", "http://mray.local:8080"] : []) + arguments, waitingFor: nil)
    }

    @MainActor
    func probe(in app: XCUIApplication) -> String {
        element("uitest.playback", in: app).value as? String ?? ""
    }

    @MainActor
    func waitForProbe(_ part: String, in app: XCUIApplication) {
        let there = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value CONTAINS %@", part), object: element("uitest.playback", in: app)
        )
        XCTAssertEqual(XCTWaiter().wait(for: [there], timeout: 15), .completed, "No \(part) in \(probe(in: app))")
    }
}
