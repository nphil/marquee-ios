import LumaRemoteFakeTV
import XCTest

/// The LumaTV remote against a fake TV that the test runner serves on loopback: the Settings switch, then
/// pairing by the TV's QR link and the remote itself, in Rosé Pine and Dawn.
final class RemoteScreenshotTests: XCTestCase {
    @MainActor
    func testRemoteRosePine() async throws {
        try await remoteFlow(mode: "dark", suffix: "rose-pine")
    }

    @MainActor
    func testRemoteDawn() async throws {
        try await remoteFlow(mode: "light", suffix: "dawn")
    }

    @MainActor
    func testSettingsSwitch() throws {
        let app = launch(matchSystem: false, fixedMode: "dark", dark: "rose-pine",
                         arguments: ["-marquee.fakeSignedIn", "YES", "--ui-testing-place-home"])
        XCTAssertFalse(element("remote.button", in: app).exists, "The remote is on before Settings turns it on")
        XCTAssertFalse(element("remote.miniBar", in: app).exists)
        openSettings(in: app)
        reveal("settings.remote", in: app).tap()
        waitForBar("LumaTV Remote", in: app)
        flip("remote.enabled", in: app)
        try snap("settings-remote-rose-pine")
        goBack(from: "LumaTV Remote", in: app)
        tap("settings.close", in: app)
        waitFor("remote.button", in: app)
    }

    /// The Home button opens the remote's sheet as soon as Home shows, and again after it closes: once by Close,
    /// once by a swipe down. In 0.1.102 a tap 1.5 s after launch marked the remote open with nothing on screen,
    /// and later taps did nothing.
    @MainActor
    func testHomeButtonOpensTheRemoteEachTime() throws {
        let app = launch(matchSystem: false, fixedMode: "light", dark: "rose-pine",
                         arguments: ["-marquee.fakeSignedIn", "YES", "-marquee.uitest.remote", "YES", "--ui-testing-place-home"])
        for swipe in [false, true] {
            tap("remote.button", in: app)
            waitFor("remote.close", in: app)
            if swipe {
                // From the header's band down the screen: the sheet follows the finger and goes.
                let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.12))
                top.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.95)))
            } else {
                tap("remote.close", in: app)
            }
            XCTAssertTrue(element("remote.close", in: app).waitForNonExistence(timeout: 5), "The remote did not close")
        }
    }

    @MainActor
    func testMiniBarTap() async throws {
        try await remoteAccessFlow(swipe: false)
    }

    @MainActor
    func testMiniBarSwipe() async throws {
        try await remoteAccessFlow(swipe: true)
    }

    /// A minimised playback does not take the remote's mini bar away: it sits under the playback's bar and
    /// swipes up to the remote.
    @MainActor
    func testMiniBarBesideAMinimisedPlayback() throws {
        let app = launch(matchSystem: false, fixedMode: "dark", dark: "rose-pine", arguments: [
            "-marquee.fakeSignedIn", "YES", "-marquee.uitest.remote", "YES", "-marquee.uitest.remoteAccess", "miniBar",
            "--ui-testing-place-home",
            "-marquee.uitest.play", "212", "-marquee.uitest.playerTime", "61", "-marquee.uitest.paused", "YES",
            "-marquee.uitest.frame", "art/caminandes-backdrop.jpg",
        ], waitingFor: nil)
        XCTAssertTrue(element("player.playPause", in: app).waitForExistence(timeout: 20), "The player did not open")
        tap("player.minimise", in: app)
        XCTAssertTrue(element("miniplayer", in: app).waitForExistence(timeout: 10), "Minimising left no bar")
        let bar = element("remote.miniBar", in: app)
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "The remote's mini bar went with the minimised playback")
        bar.swipeUp()
        waitFor("remote.close", in: app)
        tap("remote.close", in: app)
        XCTAssertTrue(element("remote.close", in: app).waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testAccessChoice() async throws {
        let tv = FakeTV()
        let listener = try await FakeTVListener(tv: tv)
        defer { listener.stop() }
        let link = await tv.pairingLink(host: "127.0.0.1", port: listener.port)
        let app = launch(matchSystem: false, fixedMode: "dark", dark: "rose-pine",
                         arguments: ["-marquee.fakeSignedIn", "YES", "-marquee.uitest.remote", "YES",
                                     "--ui-testing-place-home"])
        waitFor("remote.button", in: app)
        XCTAssertFalse(element("remote.miniBar", in: app).exists)
        try snap("remote-button")
        openRemoteSettings(in: app)
        selectRemoteAccess("Mini Bar", in: app)
        try snap("settings-remote-mini-bar")
        goBack(from: "LumaTV Remote", in: app)
        tap("settings.close", in: app)
        waitFor("remote.miniBar", in: app)
        XCTAssertFalse(element("remote.button", in: app).exists)
        openRemoteSettings(in: app)
        selectRemoteAccess("Button by Profile", in: app)
        goBack(from: "LumaTV Remote", in: app)
        tap("settings.close", in: app)
        waitFor("remote.button", in: app)
        XCTAssertFalse(element("remote.miniBar", in: app).exists)
        tap("remote.button", in: app)
        try await pairAndPressHome(link: link, tv: tv, in: app)
    }

    /// The button opens the panel, which invites pairing while no TV is paired, and the panel's own Close puts
    /// it away.
    @MainActor
    func testButtonOpensAndCloses() throws {
        let app = launch(matchSystem: false, fixedMode: "dark", dark: "rose-pine",
                         arguments: ["-marquee.fakeSignedIn", "YES", "-marquee.uitest.remote", "YES",
                                     "--ui-testing-place-home"])
        tap("remote.button", in: app)
        waitFor("remote.pair", in: app)
        try snap("remote-panel-no-tv")
        tap("remote.close", in: app)
        XCTAssertTrue(element("remote.close", in: app).waitForNonExistence(timeout: 5))
        waitFor("remote.button", in: app)
    }

    /// Arranging hides a group of keys, and Reset brings it back.
    @MainActor
    func testArrangeHidesAndResets() async throws {
        let tv = FakeTV()
        let listener = try await FakeTVListener(tv: tv)
        defer { listener.stop() }
        let link = await tv.pairingLink(host: "127.0.0.1", port: listener.port)
        let app = launch(matchSystem: false, fixedMode: "dark", dark: "rose-pine",
                         arguments: ["-marquee.fakeSignedIn", "YES", "-marquee.uitest.remote", "YES",
                                     "--ui-testing-place-home"])
        waitFor("remote.button", in: app)
        app.open(link)
        tap("pairing.pair", in: app)
        await waitUntil(tv, received: "pair")
        waitFor("remote.key.chup", in: app)
        tap("remote.arrange", in: app)
        tap("remote.hide.channel", in: app)
        tap("remote.edit.done", in: app)
        XCTAssertTrue(element("remote.edit.done", in: app).waitForNonExistence(timeout: 5))
        XCTAssertFalse(element("remote.key.chup", in: app).exists, "The channel keys stay after they were hidden")
        tap("remote.arrange", in: app)
        tap("remote.edit.reset", in: app)
        tap("remote.edit.done", in: app)
        waitFor("remote.key.chup", in: app)
    }

    /// The Mini Bar needs the phone at home; the button by the profile does not.
    @MainActor
    func testRemoteAwayAndWhenPresenceUnknown() {
        for place in ["--ui-testing-place-away", "--ui-testing-place-unknown"] {
            let app = launch(matchSystem: false, fixedMode: "dark", dark: "rose-pine",
                             arguments: ["-marquee.fakeSignedIn", "YES", "-marquee.uitest.remote", "YES", place])
            waitFor("remote.button", in: app)
            XCTAssertFalse(element("remote.miniBar", in: app).exists, place)
            openRemoteSettings(in: app)
            waitFor("remote.setup", in: app)
            selectRemoteAccess("Mini Bar", in: app)
            goBack(from: "LumaTV Remote", in: app)
            tap("settings.close", in: app)
            XCTAssertTrue(element("remote.button", in: app).waitForNonExistence(timeout: 5), place)
            XCTAssertFalse(element("remote.miniBar", in: app).exists, place)
            app.terminate()
        }
    }
}

/// The remote with Increase Contrast on and the text at accessibility size 2; CI runs this class in its
/// own pass.
final class RemoteAccessibilityScreenshots: XCTestCase {
    @MainActor
    func testRemote() async throws {
        try await remoteFlow(mode: "light", suffix: "ax-dawn")
    }

    @MainActor
    func testMiniBar() async throws {
        try await remoteAccessFlow(swipe: true, suffix: "ax-dawn")
    }

    @MainActor
    func testButtonByProfile() async throws {
        let tv = FakeTV()
        let listener = try await FakeTVListener(tv: tv)
        defer { listener.stop() }
        let link = await tv.pairingLink(host: "127.0.0.1", port: listener.port)
        let app = launch(matchSystem: false, fixedMode: "light", dark: "rose-pine",
                         arguments: ["-marquee.fakeSignedIn", "YES", "-marquee.uitest.remote", "YES",
                                     "--ui-testing-place-home"])
        openRemoteSettings(in: app)
        try snap("settings-remote-button-ax-dawn")
        goBack(from: "LumaTV Remote", in: app)
        tap("settings.close", in: app)
        waitFor("remote.button", in: app)
        XCTAssertFalse(element("remote.miniBar", in: app).exists)
        try snap("remote-button-ax-dawn")
        tap("remote.button", in: app)
        try await pairAndPressHome(link: link, tv: tv, in: app)
    }
}

extension XCTestCase {
    /// Opens the TV's pairing link in the app as the Camera would, pairs, presses Home and checks that the
    /// TV received it, then opens More.
    @MainActor
    func remoteFlow(mode: String, suffix: String) async throws {
        let tv = FakeTV()
        let listener = try await FakeTVListener(tv: tv)
        defer { listener.stop() }
        let link = await tv.pairingLink(host: "127.0.0.1", port: listener.port)

        let app = launch(
            matchSystem: false, fixedMode: mode, dark: "rose-pine",
            arguments: ["-marquee.fakeSignedIn", "YES", "-marquee.uitest.remote", "YES",
                        "--ui-testing-place-home"]
        )
        waitFor("remote.button", in: app)
        try snap("remote-home-\(suffix)")

        app.open(link)
        waitFor("pairing.pair", in: app)
        try snap("remote-pair-\(suffix)")
        tap("pairing.pair", in: app)
        await waitUntil(tv, received: "pair")

        waitFor("remote.dpad", in: app)
        try snap("remote-\(suffix)")
        tap("remote.key.home", in: app)
        await waitUntil(tv, received: "key home tap")

        tap("remote.arrange", in: app)
        waitFor("remote.edit.done", in: app)
        try snap("remote-arrange-\(suffix)")
        tap("remote.edit.done", in: app)

        tap("remote.more", in: app)
        try snap("remote-more-\(suffix)")
    }


    @MainActor
    func openRemoteSettings(in app: XCUIApplication) {
        openSettings(in: app)
        reveal("settings.remote", in: app).tap()
        waitForBar("LumaTV Remote", in: app)
    }

    @MainActor
    func selectRemoteAccess(_ choice: String, in app: XCUIApplication) {
        tap("remote.access", in: app)
        let option = app.buttons[choice].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 5), "No remote access choice \(choice)")
        option.tap()
    }

    @MainActor
    func remoteAccessFlow(swipe: Bool, suffix: String = "rose-pine") async throws {
        let tv = FakeTV()
        let listener = try await FakeTVListener(tv: tv)
        defer { listener.stop() }
        let link = await tv.pairingLink(host: "127.0.0.1", port: listener.port)
        let app = launch(matchSystem: false, fixedMode: "dark", dark: "rose-pine",
                         arguments: ["-marquee.fakeSignedIn", "YES", "-marquee.uitest.remote", "YES",
                                     "-marquee.uitest.remoteAccess", "miniBar", "--ui-testing-place-home"])
        let bar = element("remote.miniBar", in: app)
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        XCTAssertFalse(element("remote.button", in: app).exists)
        try snap("remote-mini-bar-\(swipe ? "swipe" : "tap")-\(suffix)")
        if swipe { bar.swipeUp() } else { bar.tap() }
        waitFor("remote.close", in: app)
        tap("remote.close", in: app)
        XCTAssertTrue(element("remote.close", in: app).waitForNonExistence(timeout: 5))
        waitFor("remote.miniBar", in: app)
        bar.tap()
        try await pairAndPressHome(link: link, tv: tv, in: app)
    }

    @MainActor
    func pairAndPressHome(link: URL, tv: FakeTV, in app: XCUIApplication) async throws {
        waitFor("remote.pair", in: app)
        app.open(link)
        tap("pairing.pair", in: app)
        await waitUntil(tv, received: "pair")
        waitFor("remote.dpad", in: app)
        tap("remote.key.home", in: app)
        await waitUntil(tv, received: "key home tap")
    }
    /// The TV's log is polled rather than awaited, so an entry that never comes fails the test instead
    /// of hanging it.
    @MainActor
    func waitUntil(_ tv: FakeTV, received prefix: String) async {
        var log: [String] = []
        for _ in 0..<100 {
            log = await tv.log
            if log.contains(where: { $0.hasPrefix(prefix) }) { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("The TV never received \"\(prefix)\"; it logged \(log)")
    }
}
