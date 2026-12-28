import Foundation
import Testing
@testable import MarqueeCore

struct RemuxHandOffTests {
    /// Landing 4 s past the run's start needs 36 s remuxed.
    let gate = RemuxHandOff(landing: 104)

    func decide(
        origin: TimeInterval?, media: TimeInterval, listed: TimeInterval = 0, paced: Bool = false, finished: Bool = false, ms: Int = 200
    ) -> RemuxHandOff.Decision {
        gate.decide(
            origin: origin, mediaSeconds: media, listedSeconds: listed, targetDuration: 11, isPaced: paced, finished: finished,
            elapsed: .milliseconds(ms)
        )
    }

    @Test func waitsForTheLeadPastTheLandingPoint() {
        #expect(decide(origin: nil, media: 0) == .wait(nil))
        #expect(decide(origin: 100, media: 9) == .wait(0.25))
        #expect(decide(origin: 100, media: 36) == .handOver(.lead))
    }

    /// 4 s to the landing point, 11 s until the playlist is read again and half a second for the read.
    @Test func aSlowSourceHandsOverOnceTheListingLastsUntilTheNextRead() {
        #expect(decide(origin: 100, media: 18, listed: 16, ms: 1499) == .wait(0.5))
        #expect(decide(origin: 100, media: 18, listed: 16, ms: 1500) == .handOver(.cap))
        // Written but not listed: the last segment is still open.
        #expect(decide(origin: 100, media: 18, listed: 10.4, ms: 1500) == .wait(0.5))
        #expect(decide(origin: 100, media: 18, listed: 10.4, ms: 19_999) == .wait(0.5))
        #expect(decide(origin: 100, media: 18, listed: 10.4, ms: 20_000) == .handOver(.patience))
        #expect(decide(origin: nil, media: 0, ms: 1500) == .wait(nil))
        #expect(decide(origin: nil, media: 0, ms: 20_000) == .handOver(.patience))
    }

    @Test func aPacedOrFinishedRemuxHandsOverAtOnce() {
        #expect(decide(origin: 100, media: 9, paced: true) == .handOver(.paced))
        #expect(decide(origin: nil, media: 0, finished: true) == .handOver(.end))
    }
}
