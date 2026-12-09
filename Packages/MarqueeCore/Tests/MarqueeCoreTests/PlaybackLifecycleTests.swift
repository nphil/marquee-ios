import MarqueeCore
import XCTest

final class PlaybackLifecycleTests: XCTestCase {
    func testEndOfRunIsNotEndOfTitle() {
        XCTAssertEqual(PlaybackLifecycle.end(transitioning: true, sourceComplete: true), .ignore)
        XCTAssertEqual(PlaybackLifecycle.end(transitioning: false, sourceComplete: false), .recover)
        XCTAssertEqual(PlaybackLifecycle.end(transitioning: false, sourceComplete: true), .finish)
    }

    func testPauseDuringRepeatedInterruptionWinsOverSystemResume() {
        var interruption = PlaybackAudioInterruption()
        interruption.activated()
        interruption.began(wantsPlay: true)
        interruption.began(wantsPlay: false)
        XCTAssertTrue(interruption.needsActivation)
        XCTAssertTrue(interruption.ended(shouldResume: true))
        interruption.began(wantsPlay: true)
        interruption.userActed()
        XCTAssertFalse(interruption.ended(shouldResume: true))
    }

    func testLostNetworkRetriesButRefusedMetadataDoesNot() {
        XCTAssertTrue(PlaybackLifecycle.canRetryMetadata(.unreachable(.offline)))
        XCTAssertTrue(PlaybackLifecycle.canRetryMetadata(.server(status: 503, message: nil)))
        XCTAssertFalse(PlaybackLifecycle.canRetryMetadata(.unauthorized))
        XCTAssertFalse(PlaybackLifecycle.canRetryMetadata(.server(status: 404, message: nil)))
    }

    func testSeekAndDetachedPictureDoNotCountTowardFreeze() {
        var watch = FrozenPictureWatch()
        for n in [0, 1, 2, 70, 71, 72] { XCTAssertFalse(watch.sample(at: Double(n), displayedFPS: 0)) }
        XCTAssertFalse(watch.sample(at: 73, displayedFPS: nil))
        for n in 74...78 { XCTAssertFalse(watch.sample(at: Double(n), displayedFPS: 0)) }
        XCTAssertTrue(watch.sample(at: 79, displayedFPS: 0))
        XCTAssertFalse(watch.sample(at: 80, displayedFPS: 24))
    }
}
