import notify
import UIKit
import XCTest

/// What the viewer ends up watching, and where, when a title's offers meet the ways it can be presented: full
/// screen, the mini player bar, Picture in Picture (a stand-in window, `PictureInPicture.make`) and the app in
/// the background. The checks read the title and its position from `uitest.playback`
/// (`App/Testing/PlaybackProbe.swift`), not whether a button is drawn: the controls are out of reach in three
/// of the four. Every test starts paused just before the marker, moves to the presentation, then plays, so
/// the run does not depend on how fast the runner taps.
///
/// Fixtures (`pms/library/metadata`), after the real files:
/// - `311` The Apothecary Diaries S2E24, 1424.021 s. Chapters Opening 0-90.007, Part A, Part B, Ending
///   1234.44-1322.78, Part C -1424.02; Plex credits 1234.44-1322.78 (not final). Part C follows the credits, so
///   they are "Skip Credits", never an Up Next. Episode `312` follows it.
/// - `411` One-Punch Man S1E9, 1462.06 s. Plex credits 1323.9-1363.9 and the final 1443.9-1462.1; chapters
///   End Credits 1320-1409 and Preview 1409-1462. `412` follows it and is the last of the queue.
/// - `421` One-Punch Man S3E3, 1473.152 s: no intro marker, a chapter called "Intro" at 0-100.974.
final class PlaybackMatrixTests: XCTestCase {
    // MARK: Marked intro: auto skip, in every presentation

    @MainActor
    func testMarkedIntroSkipsInFullScreen() {
        markedIntro(.full)
    }
    @MainActor
    func testMarkedIntroSkipsInTheMiniPlayer() {
        markedIntro(.mini)
    }
    @MainActor
    func testMarkedIntroSkipsInPictureInPicture() {
        markedIntro(.pip)
    }
    @MainActor
    func testMarkedIntroSkipsInTheBackground() {
        markedIntro(.background)
    }

    // MARK: Chapter named "Intro": a button, never a skip by itself

    @MainActor
    func testNamedIntroStaysManualInFullScreen() {
        namedIntro(.full)
    }
    @MainActor
    func testNamedIntroStaysManualInTheMiniPlayer() {
        namedIntro(.mini)
    }
    @MainActor
    func testNamedIntroStaysManualInPictureInPicture() {
        namedIntro(.pip)
    }
    @MainActor
    func testNamedIntroStaysManualInTheBackground() {
        namedIntro(.background)
    }

    // MARK: Credits with story after them: a button in reach, automatic out of reach, never the next episode

    @MainActor
    func testNonEndingCreditsStayManualInFullScreen() {
        nonEndingCredits(.full)
    }
    @MainActor
    func testNonEndingCreditsSkipInTheMiniPlayer() {
        nonEndingCredits(.mini)
    }
    @MainActor
    func testNonEndingCreditsSkipInPictureInPicture() {
        nonEndingCredits(.pip)
    }
    @MainActor
    func testNonEndingCreditsSkipInTheBackground() {
        nonEndingCredits(.background)
    }

    // MARK: Ending credits: the Up Next countdown plays the next episode, in every presentation

    @MainActor
    func testUpNextPlaysTheNextEpisodeInFullScreen() {
        upNext(.full)
    }
    @MainActor
    func testUpNextPlaysTheNextEpisodeInTheMiniPlayer() {
        upNext(.mini)
    }
    @MainActor
    func testUpNextPlaysTheNextEpisodeInPictureInPicture() {
        upNext(.pip)
    }
    @MainActor
    func testUpNextPlaysTheNextEpisodeInTheBackground() {
        upNext(.background)
    }

    // MARK: Binge (Skip Credits Instantly)

    @MainActor
    func testBingeStartsTheNextEpisodeInFullScreen() {
        binge(.full)
    }
    @MainActor
    func testBingeStartsTheNextEpisodeInTheMiniPlayer() {
        binge(.mini)
    }
    @MainActor
    func testBingeStartsTheNextEpisodeInPictureInPicture() {
        binge(.pip)
    }
    @MainActor
    func testBingeStartsTheNextEpisodeInTheBackground() {
        binge(.background)
    }

    /// Binge acts on the ending credits only: credits with Part C after them never start episode 25.
    @MainActor
    func testBingeNeverLeavesFromNonEndingCredits() {
        for presentation in [Presentation.full, .mini] {
            let app = launch(key: "311", at: 1228, binge: true)
            move(to: presentation, in: app)
            resume(app)
            if presentation == .full {
                hold(app, for: 9, "binge left episode 24 at its non-ending credits") { $0.key == "311" && $0.time < 1300 }
            } else {
                let landed = wait(app, 25, "the credits were not skipped out of reach") { $0.time >= 1322.7 || $0.key != "311" }
                XCTAssertEqual(landed.key, "311", "Binge started episode 25 from non-ending credits")
                XCTAssertLessThan(landed.time, 1340, "The skip went past the credits")
            }
            app.terminate()
        }
    }

    // MARK: A countdown the viewer cancelled, the last episode, lower quality

    /// Watch Credits stops the countdown for good: the title carries on into its credits and stays.
    @MainActor
    func testCancelledCountdownStaysOnTheTitle() {
        let app = launch(key: "411", at: 1440)
        resume(app)
        wait(app, 20, "no Up Next offer") { $0.offer.hasPrefix("upNext") }
        tap("player.watchCredits", in: app)
        hold(app, for: 9, "the cancelled Up Next went on") { $0.key == "411" && $0.offer == "none" }
        XCTAssertGreaterThan(playback(app).time, 1448, "The title did not carry on")
        notify_post("marquee.uitest.minimise")
        wait(app, 10, "no bar") { $0.mode == "mini" }
        hold(app, for: 4, "the cancelled Up Next went on in the bar") { $0.key == "411" }
    }

    /// The countdown runs on when the player is minimised half way through it.
    @MainActor
    func testUpNextCountdownSurvivesMinimising() {
        let app = launch(key: "411", at: 1440)
        resume(app)
        wait(app, 15, "no Up Next offer") { $0.offer.hasPrefix("upNext") }
        notify_post("marquee.uitest.minimise")
        let next = wait(app, 25, "the countdown did not play the next episode") { $0.key == "412" }
        XCTAssertEqual(next.mode, "mini")
        XCTAssertLessThan(next.time, 20)
    }

    /// The last episode of the queue has no successor: no Up Next, and its title stays.
    @MainActor
    func testLastEpisodeHasNoSuccessorInFullScreen() {
        lastEpisode(.full)
    }
    @MainActor
    func testLastEpisodeHasNoSuccessorInTheMiniPlayer() {
        lastEpisode(.mini)
    }
    @MainActor
    func testLastEpisodeHasNoSuccessorInPictureInPicture() {
        lastEpisode(.pip)
    }

    /// Lower quality is a button and nothing else: waiting on the network out of reach never changes the
    /// quality by itself.
    @MainActor
    func testLowerQualityStaysManualInTheMiniPlayer() {
        lowerQuality(.mini)
    }
    @MainActor
    func testLowerQualityStaysManualInPictureInPicture() {
        lowerQuality(.pip)
    }
    @MainActor
    func testLowerQualityStaysManualInTheBackground() {
        lowerQuality(.background)
    }

    // MARK: Crossing presentations

    /// A far seek (an auto Skip Intro) in Picture in Picture keeps the window and the title (the partner's r5f12, rfe15).
    @MainActor
    func testFarSeekInPictureInPictureKeepsPlayback() {
        let app = launch(key: "311", at: 3)
        move(to: .pip, in: app)
        resume(app)
        let skipped = wait(app, 20, "the intro was not skipped") { $0.time >= 89.9 }
        XCTAssertEqual(skipped.key, "311")
        XCTAssertEqual(skipped.mode, "pip", "The skip closed Picture in Picture")
        XCTAssertEqual(skipped.playing, "1")
        hold(app, for: 3, "playback stopped after the skip in Picture in Picture") { $0.key == "311" && $0.mode == "pip" && $0.playing == "1" }
    }

    /// The window's X, outside a stream change of the app's own, closes the title as Close does.
    @MainActor
    func testClosingPictureInPictureEndsTheTitle() {
        let app = launch(key: "311", at: 600)
        move(to: .pip, in: app)
        resume(app)
        _ = wait(app, 10, "no time passed") { $0.time >= 602 }
        notify_post("marquee.uitest.pip.close")
        let after = wait(app, 10, "the title played on after the window's X") { $0.mode == "closed" }
        XCTAssertEqual(after.key, "none")
    }

    /// Restoring from the window brings the same title back at its position.
    @MainActor
    func testRestoringFromPictureInPictureKeepsTitleAndPosition() {
        let app = launch(key: "311", at: 600)
        move(to: .pip, in: app)
        resume(app)
        let before = wait(app, 10, "no time passed") { $0.time >= 603 }
        back(from: .pip, in: app)
        let restored = playback(app)
        XCTAssertEqual(restored.key, "311")
        XCTAssertEqual(restored.mode, "full")
        XCTAssertGreaterThanOrEqual(restored.time, before.time)
        XCTAssertLessThan(restored.time, before.time + 20, "The title restarted or jumped")
        XCTAssertEqual(restored.playing, "1")
    }

    /// The bar's tap opens the same title at its position.
    @MainActor
    func testExpandingTheMiniPlayerKeepsTitleAndPosition() {
        let app = launch(key: "311", at: 600)
        move(to: .mini, in: app)
        resume(app)
        let before = wait(app, 10, "no time passed") { $0.time >= 603 }
        back(from: .mini, in: app)
        let expanded = playback(app)
        XCTAssertEqual(expanded.key, "311")
        XCTAssertEqual(expanded.mode, "full")
        XCTAssertGreaterThanOrEqual(expanded.time, before.time)
        XCTAssertLessThan(expanded.time, before.time + 20)
    }

    /// The app sent to the Home screen and brought back, with the OS's own transitions.
    @MainActor
    func testHomeScreenAndBackKeepsTitleAndPosition() {
        let app = launch(key: "311", at: 600)
        resume(app)
        let before = wait(app, 10, "no time passed") { $0.time >= 603 }
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 3)
        app.activate()
        let back = wait(app, 15, "the player did not come back") { $0.mode == "full" || $0.mode == "mini" }
        XCTAssertEqual(back.key, "311", "The title changed over a background trip")
        XCTAssertGreaterThanOrEqual(back.time, before.time, "The title lost its position")
        XCTAssertLessThan(back.time, before.time + 60)
    }

    // MARK: Scenarios

    @MainActor
    private func markedIntro(_ presentation: Presentation) {
        let app = launch(key: "311", at: 3)
        move(to: presentation, in: app)
        resume(app)
        let skipped = wait(app, 25, "the intro was not skipped") { $0.time >= 89.9 || $0.key != "311" }
        XCTAssertEqual(skipped.key, "311")
        XCTAssertLessThan(skipped.time, 100, "The skip went past the intro")
        presentation.assertStill(skipped)
    }

    @MainActor
    private func namedIntro(_ presentation: Presentation) {
        let app = launch(key: "421", at: 5)
        move(to: presentation, in: app)
        resume(app)
        // Longer than the 2 s countdown an automatic skip would use, and shorter than the intro.
        hold(app, for: 8, "the chapter called Intro was skipped by itself") { $0.key == "421" && $0.time < 100 }
        let state = playback(app)
        XCTAssertGreaterThan(state.time, 7, "The title did not play")
        XCTAssertEqual(state.offer, "skipIntro", "The button went away while out of reach")
        presentation.assertStill(state)
        // The button is there when the viewer is back, and takes the skip.
        back(from: presentation, in: app)
        pressOffer("player.skipIntro", in: app) { $0.time >= 100.9 }
        let landed = wait(app, 10, "Skip Intro did not skip") { $0.time >= 100.9 }
        XCTAssertEqual(landed.key, "421")
        XCTAssertLessThan(landed.time, 115)
    }

    @MainActor
    private func nonEndingCredits(_ presentation: Presentation) {
        let app = launch(key: "311", at: 1228)
        move(to: presentation, in: app)
        resume(app)
        if presentation == .full {
            // In reach: a button, with no countdown.
            wait(app, 20, "no Skip Credits button") { $0.offer == "skipCredits" }
            hold(app, for: 8, "Skip Credits acted without a tap") { $0.key == "311" && $0.time < 1300 && $0.offer == "skipCredits" }
            pressOffer("player.skipCredits", in: app) { $0.time >= 1322.7 }
            let landed = wait(app, 10, "Skip Credits did not skip") { $0.time >= 1322.7 }
            XCTAssertEqual(landed.key, "311")
            XCTAssertLessThan(landed.time, 1340)
        } else {
            let landed = wait(app, 25, "Skip Credits did not act out of reach") { $0.time >= 1322.7 || $0.key != "311" }
            XCTAssertEqual(landed.key, "311", "Non-ending credits started the next episode")
            XCTAssertLessThan(landed.time, 1340, "The skip went past the credits")
            presentation.assertStill(landed)
        }
    }

    @MainActor
    private func upNext(_ presentation: Presentation) {
        let app = launch(key: "411", at: 1440)
        move(to: presentation, in: app)
        resume(app)
        let next = wait(app, 30, "Up Next did not play the next episode") { $0.key != "411" }
        XCTAssertEqual(next.key, "412")
        XCTAssertLessThan(next.time, 25, "The next episode did not start from its beginning")
        presentation.assertStill(next)
    }

    @MainActor
    private func binge(_ presentation: Presentation) {
        let app = launch(key: "411", at: 1440, binge: true)
        move(to: presentation, in: app)
        resume(app)
        let next = wait(app, 20, "Binge did not start the next episode") { $0.key != "411" }
        XCTAssertEqual(next.key, "412")
        XCTAssertLessThan(next.time, 15)
        presentation.assertStill(next)
    }

    @MainActor
    private func lastEpisode(_ presentation: Presentation) {
        let app = launch(key: "412", at: 1440)
        move(to: presentation, in: app)
        resume(app)
        hold(app, for: 10, "the last episode went somewhere else, or offered a next one") {
            $0.key == "412" && !$0.offer.hasPrefix("upNext")
        }
        XCTAssertGreaterThan(playback(app).time, 1444.5, "The last episode did not play on")
    }

    @MainActor
    private func lowerQuality(_ presentation: Presentation) {
        let app = launch(key: "212", at: 61, paused: false, stall: true, quality: 0)
        let before = playback(app).quality
        move(to: presentation, in: app)
        let offered = wait(app, 30, "no lower-quality offer after the wait") { $0.offer == "lowerQuality" }
        XCTAssertEqual(offered.quality, before)
        hold(app, for: 12, "the quality changed without a tap") { $0.offer == "lowerQuality" && $0.quality == before && $0.key == "212" }
    }

    // MARK: Driving

    fileprivate enum Presentation {
        case full, mini, pip, background

        var mode: String {
            switch self {
            case .full, .background: "full"
            case .mini: "mini"
            case .pip: "pip"
            }
        }

        @MainActor func assertStill(_ state: Playback, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(state.mode, mode, "The presentation changed to \(state.mode)", file: file, line: line)
            XCTAssertEqual(state.background, self == .background ? "1" : "0", file: file, line: line)
        }
    }

    fileprivate struct Playback: CustomStringConvertible {
        var fields: [String: String] = [:]
        var key: String { fields["key"] ?? "" }
        var time: Double { Double(fields["time"] ?? "") ?? 0 }
        var mode: String { fields["mode"] ?? "" }
        var offer: String { fields["offer"] ?? "" }
        var playing: String { fields["playing"] ?? "" }
        var quality: String { fields["quality"] ?? "" }
        var background: String { fields["background"] ?? "" }
        var events: String { fields["events"] ?? "" }
        var description: String { fields.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ";") }
    }

    @MainActor
    private func launch(key: String, at seconds: Double, paused: Bool = true, binge: Bool = false, stall: Bool = false, quality: Int? = nil) -> XCUIApplication {
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { await MainActor.run { XCUIDevice.shared.orientation = .portrait } }
        var arguments = [
            "-marquee.fakeSignedIn", "YES",
            "-marquee.uitest.play", key,
            "-marquee.uitest.playerTime", String(seconds),
            "-marquee.uitest.paused", paused ? "YES" : "NO",
            "-marquee.uitest.frame", "art/caminandes-backdrop.jpg",
            "-marquee.uitest.pip", "YES",
            "-marquee.uitest.introSkipDelay", "2",
        ]
        if binge { arguments += ["-marquee.uitest.creditsAutoplay", "skipInstantly"] }
        if stall { arguments += ["-marquee.uitest.stall", "YES"] }
        if let quality { arguments += ["-marquee.uitest.quality", String(quality)] }
        let app = launch(matchSystem: false, fixedMode: "dark", dark: "rose-pine", light: "paper", arguments: arguments, waitingFor: nil)
        let landed = wait(app, 30, "the player did not open on \(key)") { $0.key == key && $0.mode == "full" && $0.time >= seconds - 0.5 }
        XCTAssertEqual(landed.key, key)
        return app
    }

    @MainActor
    private func playback(_ app: XCUIApplication) -> Playback {
        let probe = element("uitest.playback", in: app)
        guard probe.exists, let value = probe.value as? String else { return Playback() }
        var state = Playback()
        for pair in value.split(separator: ";") {
            guard let split = pair.firstIndex(of: "=") else { continue }
            state.fields[String(pair[..<split])] = String(pair[pair.index(after: split)...])
        }
        return state
    }

    /// The simulator clock runs slowly on a loaded runner (10 s of play read as 2.7 s), so a wait gets twice its
    /// nominal time.
    @MainActor @discardableResult
    private func wait(_ app: XCUIApplication, _ seconds: TimeInterval, _ failure: String, until done: (Playback) -> Bool) -> Playback {
        let deadline = Date().addingTimeInterval(seconds * 2)
        var state = playback(app)
        while !done(state), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.25)
            state = playback(app)
        }
        XCTAssertTrue(done(state), "\(failure): \(state)")
        return state
    }

    /// The state holds for `seconds`; the first reading that breaks it fails.
    @MainActor
    private func hold(_ app: XCUIApplication, for seconds: TimeInterval, _ failure: String, while holds: (Playback) -> Bool) {
        let deadline = Date().addingTimeInterval(seconds)
        repeat {
            let state = playback(app)
            XCTAssertTrue(holds(state), "\(failure): \(state)")
            Thread.sleep(forTimeInterval: 0.25)
        } while Date() < deadline
    }

    /// Plays the title that was started paused. In the bar, in the window or in the background there is no
    /// Play button to press, so the test hook does it.
    @MainActor
    private func resume(_ app: XCUIApplication) {
        notify_post("marquee.uitest.play")
        wait(app, 10, "the title did not play") { $0.playing == "1" }
    }

    /// Presses an offer's button.
    @MainActor
    private func pressOffer(_ identifier: String, in app: XCUIApplication, moved: (Playback) -> Bool) {
        // The button moves down when the controls fade: a press in that moment lands on the picture.
        XCTAssertTrue(element("player.playPause", in: app).waitForNonExistence(timeout: 10), "The controls stay while playing")
        let button = app.buttons.matching(identifier: identifier).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "No button \(identifier)")
        // The accessibility frame is the pill: VoiceOver and Voice Control activate at its centre.
        let window = app.windows.firstMatch.frame
        XCTAssertLessThan(button.frame.width, window.width / 2, "\(identifier) frame \(button.frame) in \(window)")
        XCTAssertLessThan(button.frame.height, 100, "\(identifier) frame \(button.frame) in \(window)")
        button.tap()
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline, !moved(playback(app)) { Thread.sleep(forTimeInterval: 0.25) }
        XCTAssertTrue(moved(playback(app)), "\(identifier) press did not skip: \(playback(app))")
    }

    @MainActor
    private func move(to presentation: Presentation, in app: XCUIApplication) {
        switch presentation {
        case .full:
            return
        case .mini:
            tap("player.minimise", in: app)
        case .pip:
            tap("player.pip", in: app)
        case .background:
            notify_post("marquee.uitest.bg")
        }
        wait(app, 10, "the title did not move to \(presentation)") {
            presentation == .background ? $0.background == "1" : $0.mode == presentation.mode
        }
    }

    @MainActor
    private func back(from presentation: Presentation, in app: XCUIApplication) {
        switch presentation {
        case .full:
            return
        case .mini:
            tap("miniplayer.expand", in: app)
        case .pip:
            notify_post("marquee.uitest.pip.restore")
        case .background:
            notify_post("marquee.uitest.fg")
        }
        wait(app, 15, "the player did not come back") { $0.mode == "full" && $0.background == "0" }
    }
}
