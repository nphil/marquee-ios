import Foundation
import Testing
@testable import MarqueeCore

// Replays of reported playback failures: each test feeds Core's decisions the values of the report (Plex
// metadata, positions, event order) and checks the outcome. Fake clocks only; nothing sleeps.

/// The Apothecary Diaries S2 E24: credits with Part C after them were taken for the end (fixed in 0.1.115).
struct ApothecaryS2E24ReplayTests {
    @Test func creditsWithPartCAfterThemAreNotTheEndingAndOfferASkipOnly() throws {
        let item = try Replay.apothecaryS2E24()
        let credits = try #require(item.markers(.credits).first)

        #expect(item.markers(.credits).count == 1)
        #expect((credits.start, credits.end, credits.isFinal, credits.fromChapter) == (1_234_440, 1_322_780, false, true))
        #expect(item.endingCredits == nil)
        // The Plex intro and the Opening chapter are one marker, widened to the chapter.
        #expect(item.markers(.intro).map { [$0.start, $0.end] } == [[0, 90_007]])

        // In the credits the offer is a skip to Part C; Up Next, which needs the ending credits, never shows.
        let queue = Replay.queue([item, try Replay.opmS1E10()])
        #expect(queue.item(after: item) != nil && item.endingCredits == nil)
        #expect([1_235_000, 1_280_000, 1_322_000].allSatisfy(credits.contains))
        #expect(!credits.contains(1_322_780))
    }

    @Test func outOfReachTheSkipLandsInPartCAndPlaysOn() throws {
        let item = try Replay.apothecaryS2E24()
        let credits = try #require(item.markers(.credits).first)
        let target = Double(credits.end) / 1000

        // Button reachable: waits for a tap. In PiP, mini or background: follows the intro's setting, here 5 s.
        #expect(OfferAutomation.delay(for: .skipCredits, introSkipDelay: 5, atCredits: .countdown(seconds: 5), controlsHidden: false) == nil)
        #expect(OfferAutomation.delay(for: .skipCredits, introSkipDelay: 5, atCredits: .countdown(seconds: 5), controlsHidden: true) == 5)

        var check = SkipCheck(target: target)
        #expect(check.check(playhead: 1240, advanced: 0, pending: true) == .waiting)
        #expect(check.check(playhead: 1322.78, advanced: 0, pending: false) == .landed)
    }
}

/// One-Punch Man S1 E9: a Preview chapter sits between the credits chapter and the final credits.
struct OPMS1E9ReplayTests {
    @Test func upNextWaitsForTheFinalCreditsAfterThePreview() throws {
        let item = try Replay.opmS1E9()
        let credits = item.markers(.credits)

        // Plex's first credits widen to the End Credits chapter; the final ones stay as they are.
        #expect(credits.map { [$0.start, $0.end] } == [[1_320_000, 1_409_000], [1_443_900, 1_462_100]])
        #expect(credits.map(\.isFinal) == [false, true])
        #expect(credits.map(\.fromChapter) == [true, false])
        #expect(item.endingCredits?.start == 1_443_900)

        // Walking the title: what each position falls in, in order.
        var seen: [String] = []
        for second in [1319.0, 1330, 1408.9, 1409.1, 1443.8, 1443.9, 1461.9] {
            let ms = Int(second * 1000)
            let inEnding = item.endingCredits.map { ms >= $0.start } ?? false
            if inEnding {
                seen.append("upNext")
            } else if let marker = credits.first(where: { $0.contains(ms) }) {
                seen.append("skipCredits to \(Double(marker.end) / 1000)")
            } else {
                seen.append("none")
            }
        }
        #expect(seen == ["none", "skipCredits to 1409.0", "skipCredits to 1409.0", "none", "none", "upNext", "upNext"])
    }

    @Test func theSkipInTheFirstCreditsStaysOnTheEpisodeAndUpNextFollowsTheSetting() throws {
        let item = try Replay.opmS1E9()
        let next = try Replay.opmS1E10()
        let queue = Replay.queue([item, next])

        #expect(queue.item(after: item)?.ratingKey == "15506")
        for hidden in [false, true] {
            // Up Next counts down at the credits the title ends on, wherever the controls are.
            #expect(OfferAutomation.delay(for: .upNext, introSkipDelay: 3, atCredits: .countdown(seconds: 3), controlsHidden: hidden) == 3)
        }
        // Binge mode starts the next episode with no card, offer-free.
        #expect(OfferAutomation.delay(for: .upNext, introSkipDelay: 3, atCredits: .playNow, controlsHidden: true) == nil)
        // The first credits skip only when out of reach.
        #expect(OfferAutomation.delay(for: .skipCredits, introSkipDelay: 3, atCredits: .countdown(seconds: 3), controlsHidden: false) == nil)
        #expect(OfferAutomation.delay(for: .skipCredits, introSkipDelay: 3, atCredits: .countdown(seconds: 3), controlsHidden: true) == 3)
    }

    /// Imperfect markers: without Plex's intro the "Intro" chapter is a button, even out of reach.
    @Test func withoutPlexsIntroTheIntroChapterStaysAButton() throws {
        let item = try Replay.opmS1E9(introMarker: false)

        #expect(item.markers(.intro).isEmpty)
        #expect(item.namedIntro.map { [$0.start, $0.end] } == [0, 110_800])
        #expect(OfferAutomation.delay(for: .skipIntro(named: true), introSkipDelay: 3, atCredits: .countdown(seconds: 3), controlsHidden: true) == nil)
    }
}

/// OPM S3E4: sound the decoder rejects. The engine turns it into silence (videoengine 3.1.2, pinned in project.yml;
/// the run no longer ends at the rejected packet), and Plex cannot convert it either. Core's part is only the route:
/// AAC stays on the phone's remux, and no server fallback is chosen for it.
struct OPMS3E4ReplayTests {
    @Test func aacInMatroskaStaysOnThePhonesRemuxWithoutAudioConversion() throws {
        let file = try PlaybackRouteTests.file("mkv", streams: [Fixture.audio(2, "jpn", isDefault: true)])

        let route = PlaybackRouteTests.route(file)

        #expect(route.kind == .remux)
        #expect(!route.convertsAudio && !route.audioIsStandIn && !route.reencodesVideo)
        #expect(route.reasons == [.container("mkv")])
    }
}

/// r5f12 and rfe15: an automatic Skip Intro in Picture in Picture is a far seek of the remux, which replaces the
/// run, not the title. The player must keep the title and the position while the old run stops.
struct PiPFarSeekReplayTests {
    enum Step: Equatable {
        case countdownFires(at: Double, after: Double)
        case seek(to: Double)
        case runStopped(PlaybackLifecycle.End)
        case skipCheck(SkipCheck.Verdict)
    }

    /// r5f12: One-Punch Man S1 E9, the offer at 110.9 s, 3 s Skip Intro, skip to 201.512 of 1462.06 s.
    @Test func theOldRunsStopDuringTheSeekDoesNotEndTheTitle() throws {
        let item = try Replay.opmS1E9()
        let intro = try #require(item.markers(.intro).first)
        let target = Double(intro.end) / 1000

        let delay = try #require(OfferAutomation.delay(
            for: .skipIntro(named: false), introSkipDelay: 3, atCredits: .countdown(seconds: 3), controlsHidden: true
        ))
        var check = SkipCheck(target: target)
        var steps: [Step] = [.countdownFires(at: 110.9 + delay, after: delay), .seek(to: target)]
        // The engine replaces the run under the item and the old run stops: its end is not the title's.
        steps.append(.runStopped(PlaybackLifecycle.end(transitioning: true, sourceComplete: false)))
        steps.append(.skipCheck(check.check(playhead: 113.9, advanced: 0, pending: true)))
        steps.append(.skipCheck(check.check(playhead: target, advanced: 0, pending: false)))

        #expect(steps == [
            .countdownFires(at: 113.9, after: 3), .seek(to: 201.512), .runStopped(.ignore),
            .skipCheck(.waiting), .skipCheck(.landed),
        ])
    }

    /// rfe15: the same on item 15499 (intro 77-181.056 of 1472.148 s, fired at 80 s), with the new run starting from
    /// the title time: the checkpoint is the seek target, not the playhead the old run left.
    @Test func aStopAfterTheLandingRecoversAtTheTargetThroughTheReconnectBudget() throws {
        let item = try Replay.opmPiPEpisode()
        let intro = try #require(item.markers(.intro).first)
        let target = Double(intro.end) / 1000
        #expect(intro.fromChapter && target == 181.056)

        // The seek is over and the run has not written the title's end: a premature stop, not the end.
        #expect(PlaybackLifecycle.end(transitioning: false, sourceComplete: false) == .recover)

        var reconnect = StreamReconnect()
        #expect(reconnect.failed(now: 0) == .reconnect(attempt: 1, after: .seconds(1)))
        reconnect.landed(at: target)
        reconnect.playing(at: target + 19)
        #expect(reconnect.attempts == 1)
        reconnect.playing(at: target + 20)
        #expect(reconnect.attempts == 0)
    }

    @Test func aSkipThatMissedItsTargetIsRetriedOnceThenOfferedAgain() {
        var check = SkipCheck(target: 201.512)
        var verdicts: [SkipCheck.Verdict] = []

        // The playhead sits at 113.9 s through 3 s of play, twice: the retry, then the miss.
        for _ in 1...6 { verdicts.append(check.check(playhead: 113.9, advanced: 1, pending: false)) }

        #expect(verdicts == [.waiting, .waiting, .retry, .waiting, .waiting, .missed])
    }
}

/// ra6aa: the app was left in landscape after playback closed from Picture in Picture. Core's part is whether the
/// hold needs undoing when the player goes away; the call to turn the screen is the app's.
struct PiPOrientationReplayTests {
    /// Start in Landscape, as the player opened with the phone upright (held=1) and again flat (held=5): the screen is
    /// held on its side, and going to Picture in Picture has to turn it upright however it ends, including after
    /// the system refused the first turn in the background.
    @Test func aPlayerOpenedUprightHoldsLandscapeUntilItTurnsTheScreenBack() {
        var hold = OrientationHold(.startInLandscape, screenSideways: false, held: .upright)
        #expect(hold.holdsLandscape && hold.turnsUprightOnClose)

        // The portrait requests made in the background were refused; the hold keeps saying the screen must turn back.
        // A phone laid flat and lifted again is the hold it opened in, not a turn.
        hold.turned(to: .upright)
        #expect(hold.holdsLandscape && hold.turnsUprightOnClose)
    }

    /// The same player, reopened with the screen already on its side (sideways=yes held=4): nothing to undo.
    @Test func aScreenAlreadyOnItsSideIsNotTurnedBack() {
        var hold = OrientationHold(.startInLandscape, screenSideways: true, held: .sideways)

        #expect(!hold.holdsLandscape && !hold.turnsUprightOnClose)
        hold.turned(to: .upright)
        #expect(!hold.holdsLandscape && !hold.turnsUprightOnClose)
    }

    /// The phone turned on its side while the player was open: the hold is released and the screen follows the phone
    /// from then on, so a later close never forces portrait.
    @Test func turningThePhoneSidewaysReleasesTheHold() {
        var hold = OrientationHold(.startInLandscape, screenSideways: false, held: .upright)

        hold.turned(to: .sideways)
        hold.turned(to: .upright)

        #expect(!hold.holdsLandscape && !hold.turnsUprightOnClose)
    }
}

/// rb020 and rf10b: a still picture over sound that plays on. The log's own frame-rate samples are the inputs.
struct FrozenPictureReplayTests {
    /// Which of `samples` (title seconds, displayed frames a second) the watch calls frozen.
    static func caught(_ samples: [(Double, Float?)]) -> [Double] {
        var watch = FrozenPictureWatch()
        return samples.compactMap { watch.sample(at: $0.0, displayedFPS: $0.1) ? $0.0 : nil }
    }

    /// Real samples from the reports' logs: 0 fps is normal on the first sample of a stream (title time 0), right after
    /// a skip lands (189.815 s) and while a restored window attaches (30.865 s); the next second shows 24 fps.
    @Test func zeroFramesForOneSampleAfterAStartLandingOrRestoreIsNotFrozen() {
        for (zero, healthy) in [(0.0, 1.0), (189.815, 190.8), (30.865, 31.9)] {
            #expect(Self.caught([(zero, 0), (healthy, 24.2), (healthy + 1, 24.3)]).isEmpty)
        }
    }

    /// Sound plays on (the title clock moves 1 s per sample) while the picture shows 0 fps: caught on the fifth second,
    /// once, then counted again from the next sample so a picture that stays frozen is logged again.
    @Test func fiveMovingSecondsAtZeroFramesAreCaughtOnce() {
        let caught = Self.caught((0...12).map { (1334.0 + Double($0), Float(0)) })

        #expect(caught == [1339, 1345])
    }

    /// A detached picture (nil: Picture in Picture, background, AirPlay, an off-screen layer), a pause and a seek are
    /// not a frozen local picture.
    @Test func aDetachedPicturePauseOrSeekNeverCounts() {
        #expect(Self.caught((0..<30).map { (602.454 + Double($0), nil) }).isEmpty)
        #expect(Self.caught(Array(repeating: (602.454, Float(0)), count: 30)).isEmpty)
        #expect(Self.caught([10.0, 11, 12, 13, 600, 601, 602, 603, 1200, 1201].map { ($0, Float(0)) }).isEmpty)
    }
}

/// r2f07 (a restart after a crash) and the rewatch resume of 0.1.104.
struct ResumeReplayTests {
    static let now = RewatchQueueTests.now

    /// The rewatch card that Home shows for episode 6 after episode 5 of show 100 was finished two hours ago, and the
    /// fresh server item of episode 6 with the progress of an old viewing.
    static func card(oldOffset: Int) throws -> (card: PlexMetadata, stale: PlexMetadata) {
        let finished = try RewatchQueueTests.episode(1, 5, viewed: 2)
        let old = try RewatchQueueTests.episode(1, 6, viewed: 900, offset: oldOffset)
        let row = RewatchQueueTests.queue([finished]).merged(next: ["100": old])
        return (try #require(row.first), old)
    }

    @Test func aPastViewingsProgressDoesNotResumeARewatch() throws {
        let (card, stale) = try Self.card(oldOffset: 700_000)

        #expect(card.viewOffset == 0)
        #expect(card.rewatchedAt == Self.now.addingTimeInterval(-2 * 3600))
        #expect(PlaybackLifecycle.resumeOffset(
            offset: 700, duration: 1320, lastViewed: stale.lastViewedAt, rewatchSince: card.rewatchedAt
        ) == 0)
        // No view date at all: nothing says this rewatch has been in it.
        #expect(PlaybackLifecycle.resumeOffset(offset: 700, duration: 1320, lastViewed: nil, rewatchSince: card.rewatchedAt) == 0)
    }

    /// r2f07: after the crash a cached card (no progress) restarted the episode 13 minutes in; the fresh item, viewed since
    /// the rewatch began, resumes there.
    @Test func progressMadeSinceTheRewatchBeganResumesAfterACrash() throws {
        let (card, _) = try Self.card(oldOffset: 700_000)
        let since = try #require(card.rewatchedAt)

        #expect(PlaybackLifecycle.resumeOffset(
            offset: 783, duration: 1320, lastViewed: since.addingTimeInterval(3600), rewatchSince: since
        ) == 783)
        // A tie with the rewatch's start is not progress made after it.
        #expect(PlaybackLifecycle.resumeOffset(offset: 783, duration: 1320, lastViewed: since, rewatchSince: since) == 0)
    }

    @Test func anOrdinaryResumeKeepsItsPointUnlessTheTitleIsNearlyOver() {
        #expect(PlaybackLifecycle.resumeOffset(offset: 783, duration: 1320, lastViewed: nil, rewatchSince: nil) == 783)
        #expect(PlaybackLifecycle.resumeOffset(offset: 1250, duration: 1320, lastViewed: nil, rewatchSince: nil) == 1250)
        #expect(PlaybackLifecycle.resumeOffset(offset: 1255, duration: 1320, lastViewed: nil, rewatchSince: nil) == 0)
        #expect(PlaybackLifecycle.resumeOffset(offset: 0, duration: 1320, lastViewed: nil, rewatchSince: nil) == 0)
        // Duration unknown: the saved point stands.
        #expect(PlaybackLifecycle.resumeOffset(offset: 783, duration: 0, lastViewed: nil, rewatchSince: nil) == 783)
    }
}

/// r3f30: the end of a last episode. Up Next needs a successor; the credits of a finale with story after them are
/// not its end; the title ends only at its end.
struct LastEpisodeReplayTests {
    @Test func finalCreditsWithoutASuccessorOfferNoUpNextAndTheTitleFinishes() throws {
        let item = try Replay.opmS1E9()
        let queue = Replay.queue([try Replay.opmS1E10(), item])

        #expect(item.endingCredits?.start == 1_443_900)
        #expect(queue.item(after: item) == nil)
        // No successor: a run that stops short is restarted; the title finishes when its source is complete.
        #expect(PlaybackLifecycle.end(transitioning: false, sourceComplete: false) == .recover)
        #expect(PlaybackLifecycle.end(transitioning: false, sourceComplete: true) == .finish)
    }

    /// 0.1.102: Plex's credits 76 s before the finale's end were taken for its ending, and Up Next's countdown skipped the epilogue.
    @Test func aFinalesCreditsWithAnEpilogueAfterThemAreNotItsEnd() throws {
        let item = try Replay.finale()
        let credits = try #require(item.markers(.credits).first)

        #expect(item.endingCredits == nil)
        #expect(credits.contains(1_270_000) && !credits.contains(1_296_500))
        #expect(OfferAutomation.delay(for: .skipCredits, introSkipDelay: 5, atCredits: .countdown(seconds: 5), controlsHidden: true) == 5)
    }

/// The partner's r0249: Up Next from The Apothecary Diaries S1 E9 opened S1 E10 (watched 8 times) at 1141 s of 1372.
struct ContinuingOffsetTests {
    @Test func aWatchedEpisodeReachedByGoingOnStartsFromItsBeginning() {
        #expect(PlaybackLifecycle.continuingOffset(offset: 1141.338, duration: 1372.073, viewCount: 8, endingCreditsStart: 1266) == 0)
    }

    @Test func anUnwatchedEpisodeResumesWhereItWasLeftUnlessThatIsItsEnding() {
        #expect(PlaybackLifecycle.continuingOffset(offset: 600, duration: 1372, viewCount: 0, endingCreditsStart: 1266) == 600)
        #expect(PlaybackLifecycle.continuingOffset(offset: 1270, duration: 1372, viewCount: 0, endingCreditsStart: 1266) == 0)
        #expect(PlaybackLifecycle.continuingOffset(offset: 1340, duration: 1372, viewCount: 0, endingCreditsStart: nil) == 0)
    }
}

}
