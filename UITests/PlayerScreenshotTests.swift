import notify
import UIKit
import XCTest

/// The player on the fake server's Caminandes episode 2 (intro 0:05–0:35, final credits from 2:10).
/// The simulator decodes no video, so the show's backdrop stands in for the picture, with a clock
/// that runs while playing. Launch arguments open the player straight on the episode.
final class PlayerScreenshotTests: XCTestCase {
    @MainActor
    func testPausedControlsAndPanels() throws {
        try pausedFlow(mode: "dark", suffix: "rose-pine")
    }

    /// The panels keep the app's own light theme while the player stays dark.
    @MainActor
    func testPanelsInLightTheme() throws {
        try panelsFlow(mode: "light", suffix: "paper")
    }

    /// The first start shows the file's format for a moment, but only once the controls have faded, in the
    /// top trailing corner inside the controls' own margins. The hold is lengthened for this launch so a
    /// loaded runner can catch it; Sintel is 4K Dolby Vision with Atmos.
    @MainActor
    func testFormatBadgeShowsOnFirstStart() throws {
        let app = launchPlayer(at: 0, paused: false, mode: "dark", item: "108", badgeSeconds: 6)
        // The controls are up at first and fade 3 s into the playing picture; the badge waits for that.
        let controls = element("player.playPause", in: app)
        let badge = element("player.formatBadge", in: app)
        XCTAssertTrue(badge.waitForExistence(timeout: 20), "No format badge")
        XCTAssertFalse(controls.exists, "The badge showed while the controls were up")
        // The player turns the interface on its side inside an upright simulator, and XCUI then reports the
        // badge and the window in different frames (0.1.36 run: the recording shows the badge in the top
        // trailing corner while its reported maxX equalled the window's). The corner is reviewed in the shot.
        try snap("player-11-format-badge-rose-pine")
        XCTAssertTrue(badge.waitForNonExistence(timeout: 15), "The badge did not fade")
    }

    @MainActor
    func testSkipIntroCountsDownThenSkips() throws {
        try skipIntroFlow(suffix: "rose-pine")
    }

    /// The skip lands as the controls fade, both 3 s into playback, and the screen keeps up with both. On an
    /// iPhone, and in about one run in four on the simulator, 0.1.49 to 0.1.51 left the Skip Intro pill drawn
    /// after the skip, and the controls brought back afterwards never drew. Both are judged by the screen's
    /// pixels: the accessibility tree, which the other skip tests read, may list what is not drawn.
    @MainActor
    func testSkipIntroLeavesNothingOnScreen() throws {
        let app = launchPlayer(at: 8, paused: false, mode: "dark", introSkipDelay: 3)
        let skip = element("player.skipIntro", in: app)
        XCTAssertTrue(skip.waitForExistence(timeout: 10), "No Skip Intro offer")
        let shown = accentPixels()
        // Only while it still shows: a loaded runner may get here after the skip.
        if skip.exists { XCTAssertGreaterThan(shown, 2000, "The pixel check does not find the Skip Intro pill") }
        let left = skip.waitForNonExistence(timeout: 8)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertLessThan(accentPixels(), 200, "The Skip Intro pill is still drawn after the skip")
        XCTAssertTrue(left, "Skip Intro is still listed after the countdown")
        // The leftover showed with the controls on the phone: bring them back, and see that they draw.
        let controls = element("player.playPause", in: app)
        let band = edgeBrightness()
        let hidden = !controls.exists
        if hidden { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        XCTAssertTrue(controls.waitForExistence(timeout: 3), "The controls did not come back")
        Thread.sleep(forTimeInterval: 0.5)
        if hidden { XCTAssertLessThan(edgeBrightness(), band - 15, "The controls came back without drawing their scrims") }
        XCTAssertLessThan(accentPixels(), 200, "The Skip Intro pill is drawn with the controls after the skip")
        XCTAssertFalse(skip.exists, "Skip Intro came back after the skip")
    }

    @MainActor
    func testNetworkWaitOffersALowerQuality() throws {
        try networkWaitFlow(suffix: "rose-pine")
    }

    @MainActor
    func testAutoBuffersInsteadOfDroppingBelowPictureFloor() throws {
        // Paused, the controls stay up, so the first look at the menu cannot race their fade.
        let app = launchPlayer(at: 61, paused: true, mode: "dark", item: "912", linkTest: true)
        let quality = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Quality'")).firstMatch
        func shown() -> String { "\(quality.label) \(quality.value as? String ?? "")" }
        let more = element("player.more", in: app)
        XCTAssertTrue(more.waitForExistence(timeout: 10), "No More button")
        let moreFrame = more.frame
        // Playing, the controls fade 3 s after a touch, or after a move to a new stream has started playing.
        // From hidden, a tap on the picture brings them back once the double-tap window has passed; the next
        // tap lands where More stands, and the open menu then holds them up.
        func openMoreFromHidden() {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            XCTAssertTrue(more.waitForExistence(timeout: 3), "The controls did not come back")
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: moreFrame.midX, dy: moreFrame.midY)).tap()
            XCTAssertTrue(quality.waitForExistence(timeout: 5), "The More menu did not open")
        }
        openMore(in: app)
        XCTAssertTrue(shown().contains("Auto · Original"), "Auto did not start at Original: \(shown())")
        dismissMenu(in: app)
        tap("player.playPause", in: app)
        let playPause = element("player.playPause", in: app)
        XCTAssertTrue(playPause.waitForNonExistence(timeout: 10), "Controls did not hide after the menu closed")

        // A poor link still plays, so Auto goes down to the floor with nothing said and the controls fade as ever.
        notify_post("marquee.uitest.link.poor")
        openMoreFromHidden()
        let atFloor = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in shown().contains("Auto · 4 Mbps 720p") }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [atFloor], timeout: 90), .completed, "Auto did not reach the 720p floor: \(shown())")
        dismissMenu(in: app)
        XCTAssertTrue(playPause.waitForNonExistence(timeout: 10), "Controls did not hide at the floor")

        // A wait on the network at the floor is where the warning shows.
        notify_post("marquee.uitest.link.stall")
        let floor = element("player.qualityFloor", in: app)
        XCTAssertTrue(floor.waitForExistence(timeout: 10), "A stall at the floor did not surface the floor warning")
        XCTAssertTrue(playPause.exists, "The warning did not reveal hidden controls")
        XCTAssertFalse(element("player.lowerQuality", in: app).exists)
        try snap("player-43-auto-quality-floor")
        Thread.sleep(forTimeInterval: 8)
        XCTAssertTrue(floor.exists, "The floor warning disappeared while stalled")
        XCTAssertFalse(element("player.lowerQuality", in: app).exists)
        openMore(in: app)
        XCTAssertTrue(shown().contains("Auto · 4 Mbps 720p"), "Auto dropped below the floor while stalled: \(shown())")
        dismissMenu(in: app)

        notify_post("marquee.uitest.link.healthy")
        XCTAssertTrue(floor.waitForNonExistence(timeout: 45), "The floor warning did not clear after recovery")
        XCTAssertTrue(element("player.close", in: app).waitForNonExistence(timeout: 15), "Controls did not hide after recovery")
        openMoreFromHidden()
        let climbed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let value = shown()
            return value.contains("Auto ·") && !value.contains("4 Mbps 720p")
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [climbed], timeout: 60), .completed, "Auto did not climb after recovery: \(shown())")
    }

    /// "Watch Intro" stops the countdown; Skip Intro stays as a plain button. The offer drops to the
    /// bottom edge when the controls hide 3 s into playback, and a loaded runner can take several
    /// seconds to find the button, so the countdown is 20 s. The intro ends 28 s after the start, so
    /// the check that no skip happened falls between the two.
    @MainActor
    func testWatchIntroStopsTheCountdown() throws {
        let app = launchPlayer(at: 6, paused: false, mode: "dark", introSkipDelay: 20)
        let landed = Date()
        XCTAssertTrue(element("player.playPause", in: app).waitForNonExistence(timeout: 6), "The controls did not hide")
        tap("player.watchIntro", in: app)
        XCTAssertTrue(element("player.watchIntro", in: app).waitForNonExistence(timeout: 3), "Watch Intro is still showing")
        // Past the end of the countdown, which began no later than the player appeared.
        Thread.sleep(forTimeInterval: max(0, 22 - Date().timeIntervalSince(landed)))
        XCTAssertTrue(element("player.skipIntro", in: app).exists, "The intro was skipped after Watch Intro")
        try snap("player-10-watch-intro-rose-pine")
    }

    @MainActor
    func testUpNextCountsDownThenPlaysNext() throws {
        try upNextFlow(suffix: "rose-pine")
    }

    /// Skip Credits Instantly: the credits marker moves straight to episode 3, with no Up Next card.
    @MainActor
    func testSkipCreditsInstantly() throws {
        let app = launchPlayer(at: 132, paused: false, mode: "dark", instantCredits: true)
        let title = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'player.title' AND label CONTAINS 'Llamigos'")).firstMatch
        if !title.waitForExistence(timeout: 8), !element("player.playPause", in: app).exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Episode 3 is not playing")
        XCTAssertFalse(element("player.playNext", in: app).exists, "The Up Next card showed")
        try snap("player-22-skip-credits-instantly-rose-pine")
    }

    @MainActor
    func testFindSubtitlesFromBazarr() throws {
        try findSubtitlesFlow(mode: "dark", suffix: "rose-pine")
    }

    @MainActor
    func testFindSubtitlesFromBazarrInLightTheme() throws {
        try findSubtitlesFlow(mode: "light", suffix: "paper")
    }

    /// Bazarr out of reach: the same Find English Subtitles goes on to Plex's own agents by itself.
    @MainActor
    func testFindSubtitlesFallsBackToPlex() throws {
        let app = launchPlayer(at: 61, paused: true, mode: "dark", bazarr: "http://bazarr-offline.local:6767")
        subtitleAdvancedRow("Find English Subtitles", in: app).tap()
        let found = subtitleSearch("English subtitles on", in: app)
        XCTAssertTrue(found.waitForExistence(timeout: 30), "Plex's file did not come on: \(element("player.subtitleSearch", in: app).label)")
        XCTAssertTrue(found.label.contains("From Plex"), "The file did not come from Plex: \(found.label)")
        try snap("player-15-subtitles-from-plex-rose-pine")
    }

    @MainActor
    func testScrubPreviewFollowsTheThumb() throws {
        try scrubPreviewFlow(suffix: "rose-pine")
    }

    @MainActor
    func testGeneratesScrubPreviewForUnindexedMKV() {
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock {
            await MainActor.run { XCUIDevice.shared.orientation = .portrait }
        }
        let app = launch(matchSystem: false, fixedMode: "dark", dark: "rose-pine", arguments: [
            "-marquee.fakeSignedIn", "YES",
            "-marquee.uitest.play", "9901",
            "-marquee.uitest.directPlay", "force",
            "-marquee.uitest.paused", "YES",
            "-marquee.uitest.scrub", "0.5",
        ], waitingFor: nil)
        let preview = element("player.seekPreview", in: app)
        let drawn = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@ AND value == %@", "0:10", "ready"), object: preview
        )
        XCTAssertEqual(XCTWaiter().wait(for: [drawn], timeout: 20), .completed, "No frame decoded from the unindexed MKV")
    }

    /// A converted film left paused lets go of its stream. Back in the app the stream is made again under the picture,
    /// without a loading ring, and play goes on from where it stood.
    @MainActor
    func testAFilmLeftPausedLetsGoAndPlaysOn() throws {
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock {
            await MainActor.run { XCUIDevice.shared.orientation = .portrait }
        }
        let app = launch(matchSystem: false, fixedMode: "dark", dark: "rose-pine", arguments: [
            "-marquee.fakeSignedIn", "YES",
            "-marquee.uitest.play", "9901",
            "-marquee.uitest.playerTime", "8",
            "-marquee.uitest.directPlay", "force",
            "-marquee.uitest.paused", "YES",
            "-marquee.uitest.stats", "YES",
            "-marquee.uitest.restSeconds", "8",
            "-marquee.uitest.frame", "art/caminandes-backdrop.jpg",
        ], waitingFor: nil)
        let stats = element("player.stats", in: app)
        func waitForStream(held: Bool, _ message: String) {
            let format = held ? "label CONTAINS 'in memory' AND NOT label CONTAINS 'Zero kB in memory'" : "label CONTAINS 'Zero kB in memory'"
            let reached = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: stats)
            XCTAssertEqual(XCTWaiter().wait(for: [reached], timeout: 25), .completed, "\(message): \(stats.label)")
        }
        waitForStream(held: true, "The film was not converted")
        waitForStream(held: false, "The paused film kept its stream")
        try snap("player-36-left-paused-rose-pine")

        XCUIDevice.shared.press(.home)
        app.activate()
        waitForStream(held: true, "The stream was not made again")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Loading'")).firstMatch.exists, "A ring over the paused picture")
        waitForStream(held: false, "The film did not rest again")

        let play = element("player.playPause", in: app)
        if !play.isHittable { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap() }
        play.tap()
        waitForStream(held: true, "Play did not make the stream again")
        let position = element("player.scrubber", in: app)
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value MATCHES '(9|1[0-9]) seconds of .*'"), object: position)
        XCTAssertEqual(XCTWaiter().wait(for: [moved], timeout: 15), .completed, "The film did not go on from 8 seconds: \(position.value ?? "-")")
    }

    /// The Chromecast plugin's route popover, a hand-off to FakeCast's receiver and back to the phone.
    @MainActor
    func testCastsToAChromecastAndBack() throws {
        let app = launchPlayer(at: 30, paused: true, mode: "dark", cast: true)
        tap("player.route", in: app)
        let receiver = element("route.fake-cast", in: app)
        XCTAssertTrue(receiver.waitForExistence(timeout: 10), "The Chromecast was not listed")
        try snap("player-30-cast-picker-rose-pine")
        receiver.tap()
        let playing = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Playing on Living Room TV")).firstMatch
        XCTAssertTrue(playing.waitForExistence(timeout: 15), "The video did not move to the Chromecast")
        try snap("player-31-casting-rose-pine")
        tap("player.route", in: app)
        tap("route.phone", in: app)
        XCTAssertTrue(playing.waitForNonExistence(timeout: 10), "The video did not come back to the phone")
    }

    /// More › Enhance Picture › Automatic brings the Sharpen and Deband sliders.
    @MainActor
    func testEnhancePictureShowsSliders() throws {
        let app = launchPlayer(at: 61, paused: true, mode: "dark")
        openMore(in: app)
        let row = element("player.enhancePicture", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 5), "No Enhance Picture row in the More menu")
        XCTAssertNotNil(scrollMenu(in: app) { row.isHittable ? row : nil }, "Enhance Picture is out of reach")
        row.tap()
        let automatic = element("player.enhance.automatic", in: app)
        XCTAssertTrue(automatic.waitForExistence(timeout: 5), "No Automatic choice")
        automatic.tap()
        XCTAssertTrue(element("player.enhanceSharpen", in: app).waitForExistence(timeout: 5), "No Sharpen slider")
        XCTAssertTrue(element("player.enhanceDeband", in: app).exists, "No Deband slider")
    }

    /// Picture in Picture stands in the top row on a phone on its side, where four buttons still leave the
    /// title room, and is the first row of More upright (DESIGN §8.6 item 2). Turning the phone moves it.
    @MainActor
    func testPictureInPictureMovesIntoMoreUpright() throws {
        let app = launchPlayer(at: 61, paused: true, mode: "dark", pictureInPicture: true)
        let screen = app.windows.firstMatch.frame
        let size = "\(Int(min(screen.width, screen.height)))x\(Int(max(screen.width, screen.height)))"
        let pip = element("player.pip", in: app)

        XCTAssertTrue(pip.waitForExistence(timeout: 5) && pip.isHittable, "No Picture in Picture button in the top row on its side")
        XCTAssertGreaterThanOrEqual(min(pip.frame.width, pip.frame.height), 44, "The Picture in Picture button is under 44 pt")
        XCTAssertEqual(pip.frame.midY, element("player.close", in: app).frame.midY, accuracy: 2, "The button is not in the top row")
        try snap("player-34-pip-in-row-landscape-\(size)-rose-pine")

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(pip.waitForNonExistence(timeout: 10), "The top row keeps Picture in Picture upright")
        assertChrome(in: app)
        openMore(in: app)
        let row = menuRow("Picture in Picture", in: app)
        XCTAssertNotNil(row, "No Picture in Picture row in More upright")
        let quality = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Quality'")).firstMatch
        if let row {
            XCTAssertLessThan(row.frame.minY, quality.frame.minY, "Picture in Picture does not head the first group of More")
        }
        try snap("player-35-pip-in-more-portrait-\(size)-rose-pine")
        dismissMenu(in: app)

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(pip.waitForExistence(timeout: 10) && pip.isHittable, "The top row did not take Picture in Picture back on its side")
    }
}

/// The route menu with FakeCast's four receivers, on a phone on its side and upright. Besides the standard
/// simulator, CI runs these on the smallest and largest iPhone simulators; the shots carry the screen's size.
final class PlayerRouteMenuScreenshots: XCTestCase {
    @MainActor
    func testRouteMenuLandscape() throws {
        try routeMenuFlow(orientation: .landscapeLeft, suffix: "rose-pine")
    }

    @MainActor
    func testRouteMenuPortrait() throws {
        try routeMenuFlow(orientation: .portrait, suffix: "rose-pine")
    }
}

/// Subtitle Style over the player, on a phone on its side and upright. Besides the standard
/// simulator, CI runs these on the smallest and largest iPhone simulators; the shots carry the screen's size.
final class SubtitleStylePlayerScreenshots: XCTestCase {
    @MainActor
    func testStyleLandscape() throws {
        try subtitleStyleFlow(orientation: .landscapeLeft, mode: "dark", suffix: "rose-pine")
    }

    @MainActor
    func testStylePortrait() throws {
        try subtitleStyleFlow(orientation: .portrait, mode: "light", suffix: "paper")
    }
}

/// Run by CI with Increase Contrast and an accessibility text size.
final class PlayerAccessibilityScreenshots: XCTestCase {
    @MainActor
    func testPausedControlsAndPanels() throws {
        try pausedFlow(mode: "dark", suffix: "ax")
    }

    @MainActor
    func testSkipIntro() throws {
        try skipIntroFlow(suffix: "ax")
    }

    @MainActor
    func testNetworkWait() throws {
        try networkWaitFlow(suffix: "ax")
    }

    @MainActor
    func testUpNext() throws {
        try upNextFlow(suffix: "ax")
    }

    @MainActor
    func testFindSubtitles() throws {
        try findSubtitlesFlow(mode: "dark", suffix: "ax")
    }

    @MainActor
    func testRouteMenu() throws {
        try routeMenuFlow(orientation: .landscapeLeft, suffix: "ax")
    }
}

private extension XCTestCase {
    /// Subtitle Style beside the picture, or in a sheet under it upright: the picture is the sample. One of the
    /// profile's presets is applied, changed and saved as a new one, with the controls out of the way.
    @MainActor
    func subtitleStyleFlow(orientation: UIDeviceOrientation, mode: String, suffix: String) throws {
        let app = launchPlayer(at: 61, paused: true, mode: mode, subtitlePresets: 3)
        XCUIDevice.shared.orientation = orientation
        defer { XCUIDevice.shared.orientation = .portrait }
        openSubtitleStyle(in: app)
        XCTAssertFalse(element("player.tracks", in: app).exists, "The controls stay over the picture")
        let screen = app.windows.firstMatch.frame
        let width = Int(min(screen.width, screen.height)), height = Int(max(screen.width, screen.height))
        let size = "\(orientation.isLandscape ? "landscape" : "portrait")-\(width)x\(height)-\(suffix)"
        try snap("player-33-subtitle-style-\(size)")

        let night = app.buttons["Night"]
        night.tap()
        XCTAssertTrue(night.isSelected, "Night is not the preset in use")
        XCTAssertFalse(element("style.save", in: app).exists, "A preset as it was saved is offered for saving")
        let list = element("style.list", in: app)
        let bold = app.switches["style.bold"].firstMatch
        flip(scrollList(list, to: bold).identifier, in: app)
        XCTAssertTrue(element("style.update", in: app).waitForExistence(timeout: 5), "A changed preset cannot be updated")
        try snap("player-34-subtitle-changed-\(size)")
        tap("style.saveNew", in: app)
        typePresetName("Late Night", in: app)
        try snap("player-35-subtitle-name-\(size)")
        tap("style.name.save", in: app)
        XCTAssertTrue(app.navigationBars["Subtitle Style"].waitForExistence(timeout: 5), "Saving did not go back to the style")
        XCTAssertFalse(element("style.update", in: app).exists, "The new preset is not the one in use")
        tap("player.style.close", in: app)
        XCTAssertTrue(element("player.style.close", in: app).waitForNonExistence(timeout: 5), "The style did not close")
    }

    /// Paused mid-episode: the controls on the phone's side and upright, the audio and subtitles menu
    /// with the subtitle choices on it, the More menu, Playback Info, the episode list and stats for nerds.
    @MainActor
    func pausedFlow(mode: String, suffix: String) throws {
        let app = launchPlayer(at: 61, paused: true, mode: mode)
        assertChrome(in: app)
        try snap("player-01-paused-\(suffix)")

        XCUIDevice.shared.orientation = .portrait
        try snap("player-07-portrait-\(suffix)")
        assertChrome(in: app)
        XCUIDevice.shared.orientation = .landscapeLeft

        tap("player.tracks", in: app)
        XCTAssertTrue(labelled("Off", in: app).waitForExistence(timeout: 5), "The tracks menu does not open on the subtitle choices")
        XCTAssertFalse(labelled("Subtitles…", in: app).exists, "The subtitle choices are behind a row of their own")
        try snap("player-02-tracks-menu-\(suffix)")
        XCTAssertNotNil(menuRow("On", in: app), "No On row in the tracks menu")
        XCTAssertNotNil(menuRow("Advanced", in: app, hasValue: true), "No Advanced row in the tracks menu")
        XCTAssertNotNil(menuRow("Subtitle Style", in: app, hasValue: true), "No Subtitle Style row in the tracks menu")
        dismissMenu(in: app)

        tap("player.more", in: app)
        let aspect = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Aspect'")).firstMatch
        XCTAssertTrue(aspect.waitForExistence(timeout: 5), "No More menu")
        // Auto is the default; at home it plays the original.
        let quality = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Quality'")).firstMatch
        let shown = "\(quality.label) \(quality.value as? String ?? "")"
        XCTAssertTrue(shown.contains("Auto · Original"), "The More menu shows \(shown), not Auto · Original")
        try snap("player-03-more-menu-\(suffix)")
        dismissMenu(in: app)

        try panels(in: app, suffix: suffix)

        tap("player.more", in: app)
        let stats = moreMenuItem("Stats for Nerds", in: app)
        XCTAssertTrue(stats.exists && stats.isHittable, "No Stats for Nerds item")
        stats.tap()
        waitFor("player.stats", in: app)
        let copy = app.buttons["player.stats.copy"]
        XCTAssertTrue(copy.exists, "No Copy button on the stats overlay")
        for control in ["player.scrubber", "player.playPause", "player.tracks", "player.more"] {
            XCTAssertFalse(copy.frame.intersects(element(control, in: app).frame), "\(control) covers the stats Copy button")
        }
        try snap("player-06-stats-\(suffix)")
    }

    @MainActor
    func panelsFlow(mode: String, suffix: String) throws {
        let app = launchPlayer(at: 61, paused: true, mode: mode)
        try panels(in: app, suffix: suffix)
    }

    /// Playback Info from the More menu, then the episode list.
    @MainActor
    func panels(in app: XCUIApplication, suffix: String) throws {
        tap("player.more", in: app)
        let info = moreMenuItem("Playback Info", in: app)
        XCTAssertTrue(info.exists && info.isHittable, "No Playback Info item")
        info.tap()
        waitFor("player.info", in: app)
        try snap("player-04-playback-info-\(suffix)")
        let copy = scrollList(app.collectionViews["player.info"], to: app.buttons["Copy Diagnostics"])
        XCTAssertTrue(copy.wait(for: \.isHittable, toEqual: true, timeout: 5), "No Copy Diagnostics")
        try snap("player-04-playback-info-diagnostics-\(suffix)")
        app.navigationBars["Playback Info"].buttons["Done"].tap()

        tap("player.episodes", in: app)
        // The list opens on the playing episode, also when large text leaves room for one row.
        let playing = element("player.episode.212", in: app)
        XCTAssertTrue(playing.wait(for: \.isHittable, toEqual: true, timeout: 10), "The list did not open on episode 2")
        // The rows run to the screen's edge on the side away from the Dynamic Island, with no empty strip.
        XCTAssertGreaterThanOrEqual(playing.frame.maxX, app.windows.firstMatch.frame.maxX - 20, "The rows stop short of the screen edge")
        try snap("player-05-episodes-\(suffix)")
        // The season menu is pinned in the panel's header, above the list.
        waitFor("player.episodes.close", in: app)
        tap("player.episodes.close", in: app)
        XCTAssertTrue(element("player.episodeSheet", in: app).waitForNonExistence(timeout: 5), "The episode list did not close")
    }

    /// The chrome holds close, title, the route button, the transport, the scrubber, restart, episodes,
    /// next, Tracks and More, every control at least 44 pt at any text size.
    @MainActor
    func assertChrome(in app: XCUIApplication) {
        for control in [
            "player.close", "player.skipBack", "player.playPause", "player.skipForward", "player.previous",
            "player.episodes", "player.next", "player.tracks", "player.more",
        ] {
            let button = element(control, in: app)
            XCTAssertTrue(button.waitForExistence(timeout: 5) && button.isHittable, "\(control) is not on screen")
            XCTAssertGreaterThanOrEqual(min(button.frame.width, button.frame.height), 44, "\(control) is under 44 pt")
        }
    }

    /// Inside the intro while playing, the pill counts down and then skips by itself.
    @MainActor
    func skipIntroFlow(suffix: String) throws {
        let app = launchPlayer(at: 8, paused: false, mode: "dark")
        let skip = element("player.skipIntro", in: app)
        XCTAssertTrue(skip.waitForExistence(timeout: 10), "No Skip Intro offer")
        XCTAssertTrue(element("player.watchIntro", in: app).exists, "No countdown: Watch Intro is missing")
        try snap("player-09-skip-intro-\(suffix)")
        XCTAssertTrue(skip.waitForNonExistence(timeout: 8), "The intro was not skipped after the countdown")
    }

    /// Screen pixels in the dark theme's accent (Rosé Pine, #A79BF5). In the player only an offer is drawn in
    /// it: the Skip Intro pill and the play button of Up Next.
    @MainActor
    func accentPixels() -> Int {
        screenPixels { pixels, width, height in
            var count = 0
            for index in stride(from: 0, to: width * height * 4, by: 4)
            where abs(Int(pixels[index]) - 0xA7) <= 20 && abs(Int(pixels[index + 1]) - 0x9B) <= 20
                && abs(Int(pixels[index + 2]) - 0xF5) <= 20 {
                count += 1
            }
            return count
        }
    }

    /// Mean brightness, 0–255, of the screen's two long edges, which the controls' top and bottom scrims darken.
    /// The screenshot's pixels stay upright while the player is on its side, so the long edges are its columns
    /// there, past the picture's side bars.
    @MainActor
    func edgeBrightness() -> Int {
        screenPixels { pixels, width, height in
            let sideways = height > width
            let band = max(1, (sideways ? width : height) * 6 / 100)
            var total = 0, count = 0
            for y in 0..<height {
                for x in 0..<width {
                    let edge = sideways ? x < band || x >= width - band : y < band || y >= height - band
                    guard edge else { continue }
                    let index = (y * width + x) * 4
                    total += Int(pixels[index]) + Int(pixels[index + 1]) + Int(pixels[index + 2])
                    count += 3
                }
            }
            return total / max(1, count)
        }
    }

    /// The screen as sRGB bytes, four to a pixel and the top row first, handed to `measure`.
    @MainActor
    func screenPixels(_ measure: (UnsafePointer<UInt8>, Int, Int) -> Int) -> Int {
        guard let image = XCUIScreen.main.screenshot().image.cgImage,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return 0 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let data = context.data else { return 0 }
        return measure(UnsafePointer(data.bindMemory(to: UInt8.self, capacity: image.width * image.height * 4)), image.width, image.height)
    }

    /// Playback that waits on data for good at a fixed quality (Auto steps down by itself): "Waiting for the
    /// network" under the ring after 2 s, the lower-quality offer after 10 s (the caption gives way to it), and,
    /// once taken, the new stream's own wait and the More menu showing the quality it took (8 Mbps file → 4 Mbps).
    @MainActor
    func networkWaitFlow(suffix: String) throws {
        let app = launchPlayer(at: 61, paused: false, mode: "dark", stall: true, quality: 0)
        waitFor("player.networkWait", in: app)
        try snap("player-40-network-wait-\(suffix)")
        let offer = element("player.lowerQuality", in: app)
        XCTAssertTrue(offer.waitForExistence(timeout: 15), "No lower-quality offer after 10 s of waiting")
        try snap("player-41-lower-quality-\(suffix)")
        offer.tap()
        // The stream at the lower quality waits too, which keeps the controls up.
        XCTAssertTrue(offer.waitForNonExistence(timeout: 5), "The offer stayed after it was taken")
        waitFor("player.networkWait", in: app)
        tap("player.more", in: app)
        let picked = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '4 Mbps 720p'")).firstMatch
        let quality = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Quality'")).firstMatch
        XCTAssertTrue(quality.waitForExistence(timeout: 5), "No Quality item in the More menu")
        let shown = "\(quality.label) \(quality.value as? String ?? "")"
        XCTAssertTrue(picked.exists || shown.contains("4 Mbps 720p"), "The More menu shows \(shown), not 4 Mbps 720p")
        try snap("player-42-lower-quality-more-\(suffix)")
        dismissMenu(in: app)
    }

    /// The scrub preview with the scrubber held mid-drag at the start, middle and end of the track.
    /// The preview must sit a fixed gap above the thumb, centred on it, and stay `Space.inset` inside
    /// the safe area at both ends.
    @MainActor
    func scrubPreviewFlow(suffix: String) throws {
        for (name, fraction) in [("start", 0.0), ("middle", 0.5), ("end", 1.0)] {
            let app = launchPlayer(at: 61, paused: true, mode: "dark", scrub: fraction)
            let preview = element("player.seekPreview", in: app)
            let drawn = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "ready"), object: preview)
            XCTAssertEqual(XCTWaiter().wait(for: [drawn], timeout: 15), .completed, "The scene thumbnail never showed at \(name)")
            try snap("player-13-scrub-\(name)-\(suffix)")

            // The scrubber's ends are the safe area's edges plus `Space.inset`, the margin the preview keeps.
            let scrubber = element("player.scrubber", in: app).frame
            let thumb = element("player.scrubThumb", in: app).frame
            let box = preview.frame
            let lowest = scrubber.minX + box.width / 2
            let highest = scrubber.maxX - box.width / 2
            XCTAssertEqual(box.width, 224, accuracy: 1, "\(name): preview width")
            XCTAssertEqual(box.maxY, thumb.minY - 12, accuracy: 1, "\(name): gap above the thumb")
            XCTAssertEqual(box.midX, min(max(thumb.midX, lowest), highest), accuracy: 1, "\(name): preview centre")
            switch name {
            case "start": XCTAssertLessThan(thumb.midX, lowest, "start: the thumb is not at the start")
            case "end": XCTAssertGreaterThan(thumb.midX, highest, "end: the thumb is not at the end")
            default: XCTAssertTrue((lowest...highest).contains(thumb.midX), "middle: the thumb is not clear of the edges")
            }
            XCTAssertGreaterThanOrEqual(box.minX, scrubber.minX - 1, "\(name): preview past the left edge")
            XCTAssertLessThanOrEqual(box.maxX, scrubber.maxX + 1, "\(name): preview past the right edge")
            app.terminate()
        }
    }

    /// At the final credits, Up Next counts down and then plays episode 3.
    @MainActor
    func upNextFlow(suffix: String) throws {
        let app = launchPlayer(at: 132, paused: false, mode: "dark")
        let next = element("player.playNext", in: app)
        XCTAssertTrue(next.waitForExistence(timeout: 10), "No Up Next card")
        if element("player.close", in: app).exists {
            XCTAssertFalse(element("player.playPause", in: app).exists, "The transport shows under the Up Next card")
        }
        try snap("player-11-up-next-\(suffix)")
        XCTAssertTrue(next.waitForNonExistence(timeout: 8), "Up Next did not move on")

        let title = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'player.title' AND label CONTAINS 'Llamigos'")).firstMatch
        if !title.waitForExistence(timeout: 6), !element("player.playPause", in: app).exists {
            // The controls hide while playing; a tap brings them back.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Episode 3 is not playing")
        try snap("player-12-next-episode-\(suffix)")
    }

    /// Find English Subtitles, under the tracks menu's Advanced row, with Bazarr set up: the file's other tracks
    /// stay out of the menu, Bazarr's best English file is downloaded, listed by Plex and put on screen with the
    /// outcome in a banner, then Reveal as Spoken from Subtitle Style, SpeechDock timing the
    /// file's lines.
    @MainActor
    func findSubtitlesFlow(mode: String, suffix: String) throws {
        let app = launchPlayer(at: 61, paused: true, mode: mode, bazarr: "http://bazarr.local:6767", speechDock: true)

        tap("player.tracks", in: app)
        XCTAssertTrue(labelled("Off", in: app).waitForExistence(timeout: 5), "The tracks menu did not open")
        let others = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Spanish' OR label BEGINSWITH 'Español' OR label CONTAINS 'SDH'"))
        XCTAssertFalse(others.firstMatch.exists, "The subtitle choices list the file's other tracks")
        let advanced = menuRow("Advanced", in: app, hasValue: true)
        XCTAssertNotNil(advanced, "No Advanced row in the tracks menu")
        advanced?.tap()
        let find = menuRow("Find English Subtitles", in: app)
        XCTAssertNotNil(find, "No Find English Subtitles row")
        find?.tap()
        XCTAssertTrue(element("player.subtitleSearch", in: app).waitForExistence(timeout: 5), "No search status over the picture")
        let found = subtitleSearch("English subtitles on", in: app)
        XCTAssertTrue(found.waitForExistence(timeout: 30), "Bazarr's file did not come on: \(element("player.subtitleSearch", in: app).label)")
        XCTAssertTrue(found.label.contains("From Bazarr"), "The file did not come from Bazarr: \(found.label)")
        try snap("player-13-subtitles-found-\(suffix)")

        openSubtitleStyle(in: app)
        try snap("player-14-subtitle-style-\(suffix)")
        scrollList(element("style.list", in: app), to: element("style.moreOptions", in: app)).tap()
        tap("style.reveal", in: app)
        let word = labelled("Word by Word", in: app)
        XCTAssertTrue(word.waitForExistence(timeout: 5), "No Word by Word reveal")
        word.tap()
        pop(to: "Subtitle Style", in: app)
        tap("player.style.close", in: app)
        try snap("player-21-reveal-as-spoken-\(suffix)")
    }

    /// Opens Subtitle Style from the tracks menu.
    @MainActor
    func openSubtitleStyle(in app: XCUIApplication) {
        tap("player.tracks", in: app)
        let style = menuRow("Subtitle Style", in: app, hasValue: true)
        XCTAssertNotNil(style, "No Subtitle Style row in the tracks menu")
        style?.tap()
        XCTAssertTrue(app.navigationBars["Subtitle Style"].waitForExistence(timeout: 5), "Subtitle Style did not open")
    }

    /// The Find Subtitles banner once its words begin with `title`.
    @MainActor
    func subtitleSearch(_ title: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@ AND label BEGINSWITH %@", "player.subtitleSearch", title)).firstMatch
    }

    /// Opens the tracks menu and its Advanced row for the subtitles, and brings the row with `label` into reach.
    @MainActor
    func subtitleAdvancedRow(_ label: String, in app: XCUIApplication) -> XCUIElement {
        tap("player.tracks", in: app)
        let advanced = menuRow("Advanced", in: app, hasValue: true)
        XCTAssertNotNil(advanced, "No Advanced row in the tracks menu")
        advanced?.tap()
        let row = menuRow(label, in: app)
        XCTAssertNotNil(row, "No \(label) row under Advanced")
        return row ?? labelled(label, in: app)
    }

    /// A row of the open menu by its label, once it can be tapped. A row that `hasValue` may read its
    /// value as part of the label, so only the start is matched.
    @MainActor
    func menuRow(_ label: String, in app: XCUIApplication, hasValue: Bool = false) -> XCUIElement? {
        let row = hasValue ? app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch : labelled(label, in: app)
        // A menu still opening has no rows yet; a drag then would land on the player.
        _ = row.waitForExistence(timeout: 3)
        return scrollMenu(in: app) { row.exists && row.isHittable ? row : nil }
    }

    /// Opens the More menu and returns once its Quality row shows, while the controls are held up: paused,
    /// or waiting on the network.
    @MainActor
    func openMore(in app: XCUIApplication) {
        tap("player.more", in: app)
        let quality = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Quality'")).firstMatch
        XCTAssertTrue(quality.waitForExistence(timeout: 5), "The More menu did not open")
    }

    /// An open menu lays out only the rows that fit on screen. The tracks and More menus hang from the
    /// right of the screen with their first rows at the top, so drags up the middle bring the rest in, held
    /// still before letting go so the menu stops where the drag ends, until `row` finds one that can be tapped.
    @MainActor
    func scrollMenu(in app: XCUIApplication, to row: () -> XCUIElement?) -> XCUIElement? {
        // The More panel is a popover over the bottom row, so the drags run inside its own frame; the
        // tracks menu hangs from the right of the screen.
        let panel = app.descendants(matching: .any)["player.more.menu"]
        for _ in 0..<12 {
            if let found = row() { return found }
            let from: XCUICoordinate
            let to: XCUICoordinate
            if panel.exists {
                from = panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
                to = panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15))
            } else {
                from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.85))
                to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.3))
            }
            from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        return row()
    }

    /// app.swipeUp() leaves a landscape sheet's list unscrolled, so the drags run between two points of
    /// the list. At accessibility sizes a row is hittable while only its top shows, so they go on until
    /// `row` is whole on screen.
    @MainActor
    func scrollList(_ list: XCUIElement, to row: XCUIElement) -> XCUIElement {
        XCTAssertTrue(list.waitForExistence(timeout: 10), "No list to scroll")
        var drags = 0
        while !(row.exists && row.isHittable && list.frame.contains(row.frame)), drags < 15 {
            list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).press(
                forDuration: 0.1,
                thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)),
                withVelocity: .slow,
                thenHoldForDuration: 0.2
            )
            drags += 1
        }
        XCTAssertTrue(row.exists && row.isHittable, "Scrolling did not bring the row on screen")
        return row
    }

    /// A button by its label alone, whatever identifier it carries.
    @MainActor
    func labelled(_ label: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// Opens the player on episode 212 at `seconds` with the phone on its side, and waits until it
    /// has landed there. `introSkipDelay` overrides the profile's intro countdown for this launch;
    /// `bazarr` sets up Bazarr at that address; `scrub` holds the scrubber at that fraction; `cast` turns the
    /// Chromecast plugin on with FakeCast's receiver; `stall` keeps playback waiting on data;
    /// `pictureInPicture` offers a window to go to, which the simulator has none to give.
    @MainActor
    func launchPlayer(
        at seconds: Double, paused: Bool, mode: String, introSkipDelay: Int? = nil, instantCredits: Bool = false, bazarr: String? = nil, speechDock: Bool = false,
        scrub: Double? = nil, cast: Bool = false, stall: Bool = false, quality: Int? = nil, item: String = "212",
        badgeSeconds: Double? = nil, linkTest: Bool = false, pictureInPicture: Bool = false, subtitlePresets: Int? = nil
    ) -> XCUIApplication {
        XCUIDevice.shared.orientation = .landscapeLeft
        // A failed step ends the test early; the next test still has to start upright.
        addTeardownBlock {
            await MainActor.run { XCUIDevice.shared.orientation = .portrait }
        }
        var arguments = [
            "-marquee.fakeSignedIn", "YES",
            "-marquee.uitest.play", item,
            "-marquee.uitest.playerTime", String(seconds),
            "-marquee.uitest.paused", paused ? "YES" : "NO",
            "-marquee.uitest.frame", "art/caminandes-backdrop.jpg",
        ]
        if let introSkipDelay { arguments += ["-marquee.uitest.introSkipDelay", String(introSkipDelay)] }
        if instantCredits { arguments += ["-marquee.uitest.creditsAutoplay", "skipInstantly"] }
        if speechDock { arguments += ["-marquee.uitest.speechDock", "http://speechdock.local:8765"] }
        if let bazarr { arguments += ["-marquee.uitest.bazarr", bazarr] }
        if let scrub { arguments += ["-marquee.uitest.scrub", String(scrub)] }
        if cast { arguments += ["-marquee.uitest.cast", "YES"] }
        if stall { arguments += ["-marquee.uitest.stall", "YES"] }
        if let quality { arguments += ["-marquee.uitest.quality", String(quality)] }
        if let badgeSeconds { arguments += ["-marquee.uitest.badgeSeconds", String(badgeSeconds)] }
        if linkTest { arguments += ["-marquee.uitest.linkTest", "YES"] }
        if pictureInPicture { arguments += ["-marquee.uitest.pip", "YES"] }
        if let subtitlePresets { arguments += ["-marquee.uitest.subtitlePresets", String(subtitlePresets)] }
        let app = launch(matchSystem: false, fixedMode: mode, dark: "rose-pine", light: "paper", arguments: arguments, waitingFor: nil)
        // Up Next hides the transport, so whichever control shows first means the player is up.
        // The scrub hold hides the transport, so the preview stands for it.
        let landed = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier IN %@", scrub == nil
                ? ["player.playPause", "player.skipIntro", "player.playNext"] : ["player.seekPreview"]))
            .firstMatch.waitForExistence(timeout: 20)
        let failure = element("player.failed", in: app)
        XCTAssertTrue(landed, failure.exists ? "Playback failed: \(failure.label)" : "The player did not open")
        return app
    }

    /// The route menu open: every row inside the screen with a margin, the first row reachable, and the
    /// last reachable by scrolling when the rows are taller than the room. The shots show the icons in one
    /// column, the labels on one line and the check at the trailing margin.
    @MainActor
    func routeMenuFlow(orientation: UIDeviceOrientation, suffix: String) throws {
        let app = launchPlayer(at: 61, paused: true, mode: "dark", cast: true)
        XCUIDevice.shared.orientation = orientation
        assertChrome(in: app)
        tap("player.route", in: app)
        let menu = element("route.menu", in: app)
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "The route menu did not open")
        let phone = element("route.phone", in: app)
        XCTAssertTrue(phone.waitForExistence(timeout: 10), "No This iPhone row")
        for id in ["route.fake-cast", "route.fake-cast-2", "route.fake-cast-3", "route.fake-cast-4"] {
            XCTAssertTrue(element(id, in: app).exists, "The Chromecast \(id) was not listed")
        }

        let screen = app.windows.firstMatch.frame
        let box = menu.frame
        let margin: CGFloat = 8
        XCTAssertGreaterThanOrEqual(box.minX, screen.minX + margin, "The menu runs off the leading edge: \(box) in \(screen)")
        XCTAssertLessThanOrEqual(box.maxX, screen.maxX - margin, "The menu runs off the trailing edge: \(box) in \(screen)")
        XCTAssertGreaterThanOrEqual(box.minY, screen.minY + margin, "The menu runs off the top: \(box) in \(screen)")
        XCTAssertLessThanOrEqual(box.maxY, screen.maxY - margin, "The menu runs off the bottom: \(box) in \(screen)")
        XCTAssertTrue(phone.isHittable, "The first row is under the menu's edge")
        XCTAssertGreaterThanOrEqual(phone.frame.minY, box.minY - 1, "The first row starts above the menu")

        let width = Int(min(screen.width, screen.height)), height = Int(max(screen.width, screen.height))
        let place = orientation.isLandscape ? "landscape" : "portrait"
        try snap("player-32-route-menu-\(place)-\(width)x\(height)-\(suffix)")

        // The last row: in view, or one drag brings it in.
        let airplay = element("route.airplay", in: app)
        XCTAssertTrue(airplay.exists, "No AirPlay & Bluetooth row")
        if !airplay.isHittable {
            menu.swipeUp()
            XCTAssertTrue(airplay.isHittable, "The last row cannot be scrolled into view")
            try snap("player-32-route-menu-\(place)-\(width)x\(height)-\(suffix)-end")
        }
    }

    /// A tap away from a menu closes it without reaching the player underneath.
    @MainActor
    func dismissMenu(in app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 0.5)
    }

    /// An item of the More menu, which scrolls on a phone on its side and at accessibility sizes.
    @MainActor
    func moreMenuItem(_ label: String, in app: XCUIApplication) -> XCUIElement {
        menuRow(label, in: app) ?? labelled(label, in: app)
    }
}
