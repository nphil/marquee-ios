import Foundation
import Testing
@testable import MarqueeCore

struct PlexNotificationsTests {
    static func frames(_ chunks: [String]) -> [SSEFrame] {
        var parser = SSEParser()
        return chunks.flatMap { parser.feed(Array($0.utf8)) }
    }

    static func message(_ event: String, _ data: String) -> SSEFrame { .message(event: event, data: data) }

    static func timeline(_ entries: Any, event: String = "notification") -> PlexNotification {
        let data = try! JSONSerialization.data(withJSONObject: ["NotificationContainer": ["type": "timeline", "size": 1, "TimelineEntry": entries]])
        return PlexNotifications.classify(.message(event: event, data: String(decoding: data, as: UTF8.self)), ownClientID: "me")
    }

    static func playing(_ sessions: [[String: Any]]) -> PlexNotification {
        let data = try! JSONSerialization.data(withJSONObject: ["NotificationContainer": ["type": "playing", "PlaySessionStateNotification": sessions]])
        return PlexNotifications.classify(.message(event: "notification", data: String(decoding: data, as: UTF8.self)), ownClientID: "me")
    }

    // MARK: Parser

    @Test func aFrameSplitAcrossPiecesIsJoinedAndCRLFIsReadEvenWhenSplit() {
        #expect(Self.frames(["event: noti", "fication\nda", "ta: {\"a\":1}\n", "\n"]) == [Self.message("notification", "{\"a\":1}")])
        #expect(Self.frames(["event: e\r\ndata: x\r", "\n\r\ndata: y\r\n\r\n"]) == [Self.message("e", "x"), Self.message("message", "y")])
    }

    @Test func commentsPingWithoutDisturbingAFrameAndDataLinesJoinWithNewlines() {
        #expect(Self.frames(["data: a\n: ping\ndata: b\n\n: ping\n"]) == [.comment, Self.message("message", "a\nb"), .comment])
        #expect(Self.frames(["data:  one\ndata:two\ndata\n\n"]) == [Self.message("message", " one\ntwo\n")])
        #expect(Self.frames(["\n\nid: 7\nretry: 100\n\n"]).isEmpty)
    }

    @Test func anOverlongLineDropsItsWholeFrameAndTheStreamResumes() {
        let big = String(repeating: "x", count: SSEParser.maxLine + 10)
        #expect(Self.frames(["data: first\ndata: \(big)\ndata: last\n\ndata: ok\n\n"]) == [Self.message("message", "ok")])
        #expect(Self.frames(["data: \(big)\n\n"]).isEmpty)
        let fits = String(repeating: "y", count: SSEParser.maxLine - 6)
        #expect(Self.frames(["data: \(fits)\n\n"]).count == 1)
    }

    @Test func dataBeyondTheCapDropsTheFrame() {
        let line = String(repeating: "z", count: 60_000)
        let many = (0..<5).map { _ in "data: \(line)\n" }.joined()
        #expect(Self.frames([many + "\ndata: ok\n\n"]) == [Self.message("message", "ok")])
    }

    // MARK: Classify

    @Test func playingSessionsKeepTheirFieldsAndOurOwnAreDropped() {
        let result = Self.playing([
            ["sessionKey": "7", "clientIdentifier": "tv", "ratingKey": "42", "key": "/library/metadata/42", "viewOffset": 12000, "state": "playing"],
            ["sessionKey": 8, "clientIdentifier": "me", "ratingKey": "9", "state": "paused"],
            ["sessionKey": "9", "ratingKey": "10", "viewOffset": "500", "state": "weird"],
        ])
        #expect(result == .play([
            PlexPlaySession(sessionKey: "7", clientIdentifier: "tv", ratingKey: "42", key: "/library/metadata/42", viewOffsetMS: 12_000, state: .playing),
            PlexPlaySession(sessionKey: "9", clientIdentifier: nil, ratingKey: "10", key: nil, viewOffsetMS: 500, state: .other),
        ]))
        #expect(Self.playing([["sessionKey": "8", "clientIdentifier": "me", "state": "playing"]]) == .ignored)
        #expect(Self.playing([]) == .ignored)
    }

    @Test func pingsAndStrangersAreToldApart() {
        #expect(PlexNotifications.classify(.comment, ownClientID: "me") == .ping)
        #expect(PlexNotifications.classify(.message(event: "ping", data: ""), ownClientID: "me") == .ping)
        #expect(PlexNotifications.classify(.message(event: "notification", data: "not json"), ownClientID: "me") == .ignored)
        let status = #"{"NotificationContainer":{"type":"status","StatusNotification":[{"title":"x"}]}}"#
        #expect(PlexNotifications.classify(.message(event: "notification", data: status), ownClientID: "me") == .ignored)
        let bare = #"{"type":"playing","PlaySessionStateNotification":[{"sessionKey":"1","ratingKey":"2","state":"stopped"}]}"#
        guard case .play(let sessions) = PlexNotifications.classify(.message(event: "playing", data: bare), ownClientID: "") else {
            Issue.record("a bare container reads too")
            return
        }
        #expect(sessions.first?.state == .stopped)
    }

    @Test func aLibraryEntryIsFinishedOnlyWhenNothingIsStillBeingAnalysed() {
        let created: [String: Any] = ["identifier": "com.plexapp.plugins.library", "sectionID": "1", "itemID": "5001", "type": 1, "state": 5, "metadataState": "", "mediaState": ""]
        #expect(Self.timeline(created) == .library([PlexLibraryEntry(itemID: "5001", kind: .movie, change: .created, section: "1")]))
        var analysing = created
        analysing["mediaState"] = "analyzing"
        #expect(Self.timeline(analysing) == .ignored)
        analysing["mediaState"] = nil
        analysing["metadataState"] = "loading"
        #expect(Self.timeline([analysing]) == .ignored)
        let removed: [String: Any] = ["itemID": 77, "sectionID": 3, "type": "4", "state": "9"]
        #expect(Self.timeline([removed, created], event: "timeline") == .library([
            PlexLibraryEntry(itemID: "77", kind: .episode, change: .deleted, section: "3"),
            PlexLibraryEntry(itemID: "5001", kind: .movie, change: .created, section: "1"),
        ]))
    }

    @Test func otherPluginsOtherTypesAndOtherStatesAreDropped() {
        func entry(_ changes: [String: Any]) -> PlexNotification {
            var base: [String: Any] = ["itemID": "1", "type": 2, "state": 5]
            base.merge(changes) { $1 }
            return Self.timeline(base)
        }
        #expect(entry([:]) == .library([PlexLibraryEntry(itemID: "1", kind: .show, change: .created, section: nil)]))
        #expect(entry(["identifier": "com.plexapp.plugins.other"]) == .ignored)
        #expect(entry(["type": 8]) == .ignored, "an artist is not for this app")
        #expect(entry(["state": 0]) == .ignored && entry(["state": 2]) == .ignored)
        #expect(entry(["itemID": ""]) == .ignored)
        #expect(Self.timeline("nothing") == .ignored)
    }

    // MARK: Feed request

    @Test func theFeedRequestAsksForPlayingAndTimelineAsAnEventStreamWithTheTokenInAHeader() throws {
        let request = try #require(PlexNotifications.request(server: URL(string: "https://192-168-1-5.abc.plex.direct:32400")!, token: "tok", identity: testIdentity))
        #expect(request.url.path == "/:/eventsource/notifications" && request.url.query("filters") == "playing,timeline")
        #expect(request.headers["Accept"] == "text/event-stream" && request.headers[PlexHeader.token] == "tok")
        #expect(request.headers["X-Plex-Provides"] == nil && !request.url.absoluteString.contains("tok"))
        #expect(request.restrictToOrigin && !request.isIdempotent)
        #expect(PlexNotifications.request(server: URL(string: "https://x")!, token: "", identity: testIdentity) == nil)
    }

    // MARK: Reconnect

    static func link() -> PlexNotifyLink { PlexNotifyLink(jitter: { 0 }) }

    @Test func retriesDoubleFromTwoSecondsToAMinuteAndAStableFeedStartsOver() {
        var link = Self.link()
        var now = 0.0
        var waits: [Double] = []
        for _ in 0..<7 {
            let r1 = link.connectIfDue(now: now)
            #expect(r1)
            link.ended(.transport, now: now)
            guard case .backoff(let until) = link.state else { Issue.record("not backing off"); return }
            waits.append(until - now)
            let r2 = link.connectIfDue(now: until - 0.1)
            #expect(!r2)
            now = until
        }
        #expect(waits == [2, 4, 8, 16, 32, 60, 60])
        let r3 = link.connectIfDue(now: now)
        #expect(r3)
        link.heard(now: now)
        link.heard(now: now + 24.9)
        #expect(link.attempts == 7)
        link.heard(now: now + 25)
        #expect(link.attempts == 0)
        link.ended(.closed, now: now + 30)
        #expect(link.state == .backoff(until: now + 32))
    }

    @Test func jitterAddsUpToAQuarter() {
        var link = PlexNotifyLink(jitter: { 0.5 })
        _ = link.connectIfDue(now: 0)
        link.ended(.silent, now: 0)
        #expect(link.state == .backoff(until: 2.25))
    }

    @Test func aFeedLostWhileLiveOwesOneReReadWhenItComesBack() {
        var link = Self.link()
        _ = link.connectIfDue(now: 0)
        let r4 = link.heard(now: 1)
        #expect(!r4, "the first connection owes nothing")
        link.ended(.transport, now: 5)
        let r5 = link.connectIfDue(now: 7)
        #expect(r5)
        let r6 = link.heard(now: 8)
        #expect(r6 && link.resyncEpoch == 1)
    }

    @Test func aDeadConnectionAttemptIsNoGapButAFlappingFeedResyncsOncePerStableStretch() {
        var link = Self.link()
        _ = link.connectIfDue(now: 0)
        link.ended(.refused(status: 503), now: 0)
        _ = link.connectIfDue(now: 2)
        let r7 = link.heard(now: 2)
        #expect(!r7 && link.resyncEpoch == 0)
        link.ended(.closed, now: 3)
        _ = link.connectIfDue(now: 5)
        let r8 = link.heard(now: 5)
        #expect(r8 && link.resyncEpoch == 1)
        // lost again before 25 s: the debt waits for stability
        link.ended(.closed, now: 8)
        _ = link.connectIfDue(now: 10)
        let r9 = link.heard(now: 10)
        #expect(!r9 && link.resyncEpoch == 1)
        let r10 = link.tick(now: 34.9)
        #expect(!r10)
        let r11 = link.tick(now: 35)
        #expect(r11 && link.resyncEpoch == 2)
        let r12 = link.tick(now: 60)
        #expect(!r12)
    }

    @Test func a401WaitsForANewTokenAndAnother4xxOrNoStreamingWaitsForResume() {
        var token = Self.link()
        _ = token.connectIfDue(now: 0)
        token.ended(.refused(status: 401), now: 0)
        let r13 = token.connectIfDue(now: 1000)
        #expect(token.state == .parkedForToken && !r13)
        token.credentialsChanged()
        let r14 = token.connectIfDue(now: 1)
        #expect(r14)

        var session = Self.link()
        _ = session.connectIfDue(now: 0)
        session.ended(.refused(status: 404), now: 0)
        session.credentialsChanged()
        let r15 = session.connectIfDue(now: 1000)
        #expect(session.state == .parkedForSession && !r15)
        session.resume()
        let r16 = session.connectIfDue(now: 1000)
        #expect(r16)

        var device = Self.link()
        _ = device.connectIfDue(now: 0)
        device.ended(.unsupported, now: 0)
        #expect(device.state == .parkedForSession)
        var zero = Self.link()
        _ = zero.connectIfDue(now: 0)
        zero.ended(.refused(status: 0), now: 0)
        #expect(zero.state == .backoff(until: 2), "a refusal with no status is retried")
    }

    @Test func droppingALiveFeedOnPurposeOwesAReReadUnlessTheCallerDoesItItself() {
        var link = Self.link()
        _ = link.connectIfDue(now: 0)
        link.heard(now: 0)
        link.dropped()
        #expect(link.state == .idle)
        _ = link.connectIfDue(now: 100)
        let r17 = link.heard(now: 100)
        #expect(r17)
        link.dropped()
        link.forgetGap()
        _ = link.connectIfDue(now: 200)
        let r18 = link.heard(now: 200)
        #expect(!r18)
        var starting = Self.link()
        _ = starting.connectIfDue(now: 0)
        starting.couldNotStart(now: 0)
        #expect(starting.state == .backoff(until: 2))
    }

    // MARK: Sessions

    @Test func aSteadyReportIsNoNewsAndAChangedItemOrStateIs() {
        var ledger = PlexSessionLedger()
        func report(_ session: String, _ item: String, _ state: PlexPlayState, server: String = "a") -> Bool {
            ledger.observe(server: server, session: PlexPlaySession(sessionKey: session, clientIdentifier: nil, ratingKey: item, key: nil, viewOffsetMS: nil, state: state))
        }
        #expect(report("1", "10", .playing))
        #expect(!report("1", "10", .playing) && !report("1", "10", .buffering), "buffering is playing")
        #expect(!report("1", "10", .other) && ledger.count == 1)
        #expect(report("1", "10", .paused) && report("1", "11", .paused))
        #expect(report("1", "11", .paused, server: "b"), "another server's session 1 is another session")
        ledger.forget(server: "a")
        #expect(ledger.count == 1 && report("1", "11", .paused))
    }

    @Test func theLedgerIsBoundedAndEvictsAStoppedSessionBeforeALiveOne() {
        var ledger = PlexSessionLedger()
        func report(_ session: Int, _ state: PlexPlayState) {
            _ = ledger.observe(server: "a", session: PlexPlaySession(sessionKey: String(session), clientIdentifier: nil, ratingKey: "1", key: nil, viewOffsetMS: nil, state: state))
        }
        for id in 0..<PlexSessionLedger.sessionsMax { report(id, id == 30 ? .stopped : .playing) }
        report(1000, .playing)
        #expect(ledger.count == PlexSessionLedger.sessionsMax)
        let evictedStopped = ledger.observe(server: "a", session: PlexPlaySession(sessionKey: "30", clientIdentifier: nil, ratingKey: "1", key: nil, viewOffsetMS: nil, state: .stopped))
        let keptOldest = ledger.observe(server: "a", session: PlexPlaySession(sessionKey: "0", clientIdentifier: nil, ratingKey: "1", key: nil, viewOffsetMS: nil, state: .playing))
        #expect(evictedStopped, "the stopped one went")
        #expect(!keptOldest, "the quiet-longest live one stayed")
    }
}
