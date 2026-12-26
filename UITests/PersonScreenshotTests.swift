import XCTest

/// A person's page and their photos (DESIGN §8.11), with the invented cast of Cosmos Laundromat.
final class PersonScreenshotTests: XCTestCase {
    @MainActor
    func testPageAndPhotosRosePine() throws {
        try pageFlow(mode: "dark", suffix: "rose-pine")
    }

    @MainActor
    func testPageAndPhotosDawn() throws {
        try pageFlow(mode: "light", suffix: "dawn")
    }

    /// The portrait opens the photos, and closing them leaves the page scrolled as it was, also from
    /// another photo and with a drag down.
    @MainActor
    func testPhotosReturnToTheSamePlace() throws {
        let app = openPerson("3021", mode: "dark")
        let biography = element("person.biography", in: app)
        app.swipeUp(velocity: .slow)
        Thread.sleep(forTimeInterval: 1)
        // Back far enough for the portrait to be touched under the bar.
        let portrait = element("person.portrait", in: app)
        for _ in 0..<6 where portrait.frame.maxY < 260 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        let place = biography.frame
        XCTAssertLessThan(portrait.frame.minY, 0, "The page is not scrolled")

        let touch = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: place.midX, dy: 200))
        touch.tap()
        waitFor("person.photos.count", in: app)
        XCTAssertEqual(element("person.photos.count", in: app).label, "1 of 23")
        tap("person.photos.close", in: app)
        waitForPage(in: app)
        XCTAssertEqual(biography.frame, place, "The page moved while the photos were open")

        touch.tap()
        waitFor("person.photos.count", in: app)
        app.swipeLeft()
        expect("person.photos.count", label: "2 of 23", in: app)
        element("person.photos.stage", in: app).swipeDown()
        waitForPage(in: app)
        XCTAssertEqual(biography.frame, place, "The page moved while the photos were open")
    }

    /// One photo fills the screen at once and closes to the page; two have no strip; nobody's photos open nothing.
    @MainActor
    func testFewPhotos() throws {
        var app = openPerson("3022", mode: "dark")
        XCTAssertFalse(element("person.biography", in: app).isEnabled, "A short biography offers to unfold")
        try snap("person-short-rose-pine")
        element("person.portrait", in: app).tap()
        expect("person.photos.count", label: "1 of 2", in: app)
        try snap("person-photos-two-rose-pine")

        app = openPerson("3023", mode: "dark")
        XCTAssertFalse(element("person.biography", in: app).exists, "An empty biography")
        try snap("person-no-biography-rose-pine")
        element("person.portrait", in: app).tap()
        waitFor("person.photos.close", in: app)
        XCTAssertFalse(element("person.photos.count", in: app).exists, "A single photo is counted")
        try snap("person-photos-one-rose-pine")
        closeFullPhoto(in: app)
        waitForPage(in: app)

        app = openPerson("3024", mode: "dark")
        XCTAssertFalse(element("person.portrait", in: app).exists, "A person without a photo offers photos")
        try snap("person-unknown-rose-pine")
    }

    /// The other photos come from M-Ray's server: with M-Ray off the portrait is the only one.
    @MainActor
    func testOnlyThePortraitWithoutMRay() {
        let app = openPerson("3021", mode: "dark", mray: false)
        element("person.portrait", in: app).tap()
        waitFor("person.photos.close", in: app)
        XCTAssertFalse(element("person.photos.count", in: app).exists, "More than the portrait")
    }

    /// See all over the paused film, a person's photos, one of them on the whole screen: closing goes back
    /// one of these at a time, and the film stays where it was.
    @MainActor
    func testFromMRayStepByStep() throws {
        let app = launchPerson(mode: "dark", arguments: [
            "-marquee.uitest.play", "111", "-marquee.uitest.playerTime", "61", "-marquee.uitest.paused", "YES",
            "-marquee.uitest.frame", "art/tears-of-steel-backdrop.jpg",
        ], waitingFor: nil)
        waitFor("mray.cast.tmdb:9001", in: app)
        tap("mray.cast.tmdb:9001", in: app)
        waitFor("mray.card.seeAll", in: app)
        tap("mray.card.seeAll", in: app)
        waitFor("person.name", in: app)
        try snap("person-from-mray-rose-pine")
        element("person.portrait", in: app).tap()
        waitFor("person.photos.count", in: app)
        element("person.photos.stage", in: app).tap()
        expect("person.photos.close", label: "Back to all photos", in: app)
        try snap("person-from-mray-full-rose-pine")

        closeFullPhoto(in: app)
        expect("person.photos.close", label: "Close", in: app)
        tap("person.photos.close", in: app)
        waitForPage(in: app)
        tap("mray.browse.done", in: app)
        waitFor("mray.card.close", in: app)
        XCTAssertTrue(probe(in: app).contains("time=61.0;playing=0"), "Not at the paused spot: \(probe(in: app))")
    }
}

final class PersonAccessibilityScreenshots: XCTestCase {
    @MainActor
    func testPageAndPhotos() throws {
        try pageFlow(mode: "dark", suffix: "ax")
    }
}

private extension XCTestCase {
    @MainActor
    func pageFlow(mode: String, suffix: String) throws {
        let app = openPerson("3021", mode: mode)
        try snap("person-page-\(suffix)")

        let biography = element("person.biography", in: app)
        XCTAssertEqual(biography.value as? String, "Collapsed")
        let folded = biography.frame.height
        if !biography.isHittable { app.swipeUp(velocity: .slow) }
        biography.tap()
        expect("person.biography", value: "Expanded", in: app)
        XCTAssertGreaterThan(biography.frame.height, folded * 2, "The biography did not unfold")
        app.swipeUp()
        try snap("person-biography-\(suffix)")
        biography.tap()
        expect("person.biography", value: "Collapsed", in: app)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(biography.frame.height, folded, accuracy: 1, "The biography did not fold")
        XCTAssertTrue(app.frame.contains(CGPoint(x: biography.frame.midX, y: biography.frame.minY)), "Folding lost the biography")
        app.swipeDown()
        app.swipeDown()

        element("person.portrait", in: app).tap()
        expect("person.photos.count", label: "1 of 23", in: app)
        try snap("person-photos-\(suffix)")
        for photo in 2...4 {
            element("person.photos.stage", in: app).swipeLeft()
            expect("person.photos.count", label: "\(photo) of 23", in: app)
        }
        try snap("person-photos-wide-\(suffix)")
        element("person.photos.stage", in: app).tap()
        expect("person.photos.close", label: "Back to all photos", in: app)
        try snap("person-photo-full-\(suffix)")
        closeFullPhoto(in: app)
        expect("person.photos.close", label: "Close", in: app)

        XCUIDevice.shared.orientation = .landscapeLeft
        try snap("person-photos-sideways-\(suffix)")
        tap("person.photos.close", in: app)
        waitForPage(in: app)
        try snap("person-page-sideways-\(suffix)")
        XCUIDevice.shared.orientation = .portrait
    }

    /// The page of someone in the cast of Cosmos Laundromat, opened from the film.
    @MainActor
    func openPerson(_ id: String, mode: String, mray: Bool = true) -> XCUIApplication {
        let app = launchPerson(mode: mode, mray: mray)
        open(tab: "Library", title: "Movies", in: app)
        reveal("poster.104", in: app).tap()
        reveal("cast.\(id)", in: app).tap()
        waitFor("person.name", in: app)
        return app
    }

    @MainActor
    func launchPerson(mode: String, mray: Bool = true, arguments: [String] = [], waitingFor bar: String? = "Home") -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        // A failed step ends the test early; the next test still has to start upright.
        addTeardownBlock {
            await MainActor.run { XCUIDevice.shared.orientation = .portrait }
        }
        return launch(matchSystem: false, fixedMode: mode, dark: "rose-pine", arguments: [
            "-marquee.fakeSignedIn", "YES", "-marquee.uitest.seerr", "http://seerr.local:5055",
        ] + (mray ? ["-marquee.uitest.mray", "http://mray.local:8080"] : []) + arguments, waitingFor: bar)
    }

    /// Close over a photo that fills the screen. It fades after three seconds, so its fading is waited for and a tap
    /// brings it back with that time ahead. Tests also find what is only invisible: "hittable" tells the two apart.
    @MainActor
    func closeFullPhoto(in app: XCUIApplication) {
        let close = element("person.photos.close", in: app)
        let faded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == NO"), object: close)
        XCTAssertEqual(XCTWaiter().wait(for: [faded], timeout: 10), .completed, "Close stays over the photo")
        element("person.photos.stage", in: app).tap()
        // While the button fades in, tapping the element picks a corner outside its circle.
        Thread.sleep(forTimeInterval: 0.5)
        close.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    /// The photos are gone and the page can be touched again.
    @MainActor
    func waitForPage(in app: XCUIApplication) {
        XCTAssertTrue(element("person.photos.close", in: app).waitForNonExistence(timeout: 5), "The photos stay open")
        waitFor("person.portrait", in: app)
    }

    @MainActor
    func expect(_ identifier: String, label: String, in app: XCUIApplication) {
        expect(identifier, NSPredicate(format: "label == %@", label), in: app)
    }

    @MainActor
    func expect(_ identifier: String, value: String, in app: XCUIApplication) {
        expect(identifier, NSPredicate(format: "value == %@", value), in: app)
    }

    @MainActor
    private func expect(_ identifier: String, _ predicate: NSPredicate, in app: XCUIApplication) {
        let there = XCTNSPredicateExpectation(predicate: predicate, object: element(identifier, in: app))
        XCTAssertEqual(XCTWaiter().wait(for: [there], timeout: 10), .completed, "\(identifier) is not \(predicate)")
    }

    @MainActor
    func probe(in app: XCUIApplication) -> String {
        element("uitest.playback", in: app).value as? String ?? ""
    }
}
