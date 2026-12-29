import Foundation
import Testing
@testable import MarqueeCore

private func person(_ id: Int, order: Int? = nil, mentioned: Bool = false, voice: Bool = false) -> [String: Any] {
    var p: [String: Any] = [
        "tmdb_person_id": id, "name": "Person \(id) Example", "character": "Role \(id)",
        "headshot_url": "https://image.example/\(id).jpg", "voice": voice,
    ]
    if let order { p["order"] = order }
    if mentioned { p["mentioned"] = true }
    return p
}

private func face(_ id: Int, confidence: Double = 0.95, x: Double = 0.2, y: Double = 0.2, w: Double = 0.1, h: Double = 0.2) -> [String: Any] {
    var p = person(id)
    p["confidence"] = confidence
    p["box"] = ["x": x, "y": y, "w": w, "h": h]
    return p
}

private func reply(
    _ status: String, faces: [[String: Any]] = [], cast: [[String: Any]] = [], trivia: Int = 0, reason: String? = nil
) -> [String: Any] {
    var r: [String: Any] = [
        "status": status, "frame": ["position_ms": 1000, "width": 1920, "height": 800], "faces": faces, "cast": cast,
        "trivia": (0..<trivia).map { ["text": "Fact \($0).", "source": $0 == 0 ? "wikipedia" : "fandom", "url": "https://example.org/\($0)"] },
    ]
    if let reason { r["reason"] = reason }
    return r
}

private func scene(_ object: [String: Any]) throws -> MRayScene {
    try MRayScene.decode(JSONSerialization.data(withJSONObject: object))
}

private let title = MRayTitle(ratingKey: "123")!
private let config = MRayConfig(address: URL(string: "https://mray.example")!, token: "secret-token-value")
private let own = [MRayPerson(id: "plex:7", name: "person 3 example", photo: "/photo/7", plexPersonID: "7")]

struct MRayDecodingTests {
    @Test func weakOrMalformedEntriesAreDropped() throws {
        var noPhoto = person(20)
        noPhoto["headshot_url"] = nil
        var noName = person(21)
        noName["name"] = ""
        var noID = person(22)
        noID["tmdb_person_id"] = 0
        let decoded = try scene(reply("ready", faces: [
            face(1, confidence: 0.80), face(2, confidence: 0.79), face(3, x: 0.95, w: 0.1), face(4, y: -0.01),
            face(5, x: 0.9, w: 0.1005),
        ], cast: [noPhoto, noName, noID, person(23), person(1)], trivia: 13))
        #expect(decoded.faces.map(\.person.tmdbID) == [1, 5])
        #expect(decoded.cast.map(\.tmdbID) == [23])
        #expect(decoded.trivia.count == 12)
        #expect(decoded.frame == MRaySize(width: 1920, height: 800))
    }

    @Test func aFactNamesOnlyASourceItKnows() {
        let names = ["wikipedia", "fandom", "reddit", "mine", "elsewhere"].map { MRayTrivia(text: "A fact.", source: $0).sourceName }
        #expect(names == ["Wikipedia", "Fandom", "Reddit", nil, nil])
    }

    @Test func aListLeavesOutWhatRests() throws {
        func list(_ object: Any) throws -> [Int?] {
            try MRayTrivia.decode(JSONSerialization.data(withJSONObject: object)).map(\.id)
        }
        let lines: [[String: Any]] = [
            ["id": 4, "text": "One.", "source": "wikipedia", "fresh": true], ["id": 5, "text": "Two.", "source": "fandom", "fresh": false],
            ["id": 6, "text": "", "source": "fandom", "fresh": true], ["id": 7, "text": "Three.", "source": "mine", "fresh": true],
        ]
        #expect(try list(["status": "ready", "trivia": lines]) == [4, 7])
        #expect(try list(["status": "none", "trivia": []]).isEmpty)
        #expect(throws: MRayError.notMRay) { try list(["hello": "there"]) }
    }

    @Test func oneUnreadableEntryLeavesTheOthers() throws {
        var object = reply("no_faces")
        object["cast"] = ["nonsense", person(1)] as [Any]
        #expect(try scene(object).cast.map(\.tmdbID) == [1])
    }

    @Test func countsAreCappedAndTheCastLeadsWithNamedPeople() throws {
        let decoded = try scene(reply(
            "ready", faces: (1...7).map { face($0) },
            cast: (100..<150).map { person($0, order: 200 - $0, mentioned: $0 == 100) }
        ))
        #expect(decoded.faces.count == 5)
        #expect(decoded.cast.count == 40)
        #expect(decoded.cast.prefix(3).map(\.tmdbID) == [100, 149, 148])
    }

    @Test func anotherServersReplyIsRefused() {
        #expect(throws: MRayError.notMRay) { try scene(["status": "fine"]) }
        #expect(throws: MRayError.notMRay) { try MRayScene.decode(Data("<html>".utf8)) }
        var large = reply("ready")
        large["padding"] = String(repeating: "a", count: MRayScene.maxBytes)
        #expect(throws: MRayError.notMRay) { try scene(large) }
    }

    @Test func theOwnCastNeedsAPhotoAndAPersonAndFallsBackToTheShow() throws {
        let episode = try decode(PlexMetadata.self, ["ratingKey": "5", "type": "episode"])
        let show = try decode(PlexMetadata.self, ["ratingKey": "1", "type": "show", "Role": [
            ["id": 7, "tag": "Person A", "role": "Role A", "thumb": "https://metadata.example/a.jpg"],
            ["id": 8, "tag": "No Photo"], ["tag": "No Key", "thumb": "/x"],
        ]])
        let people = MRayPerson.ownCast(episode, show: show)
        #expect(people.map(\.name) == ["Person A"])
        #expect(people.first?.page(seerrConnected: true) == .library(personID: "7"))
        #expect(MRayPerson(id: "tmdb:2", name: "B", photo: "https://x", tmdbID: 2).page(seerrConnected: true) == .discover(tmdbID: 2))
        #expect(MRayPerson(id: "tmdb:2", name: "B", photo: "https://x", tmdbID: 2).page(seerrConnected: false) == nil)
        #expect(MRayTitle(try decode(PlexMetadata.self, ["ratingKey": "9", "type": "clip"])) == nil)
    }
}

struct MRayClientTests {
    @Test func theAddressIsHTTPSExceptAtHomeAndTheTokenStaysOutOfText() throws {
        func problem(_ address: String, _ token: String = "abc") -> MRayConfig.Problem? {
            if case .failure(let problem) = MRayConfig.parse(address: address, token: token) { problem } else { nil }
        }
        #expect(problem("http://mray.example.com") == .plaintext)
        #expect(problem("http://192.168.1.5:8000") == nil)
        #expect(problem("mray.example.com") == .scheme)
        #expect(problem("https://mray.example.com", "two words") == .token)
        #expect(problem("https://mray.example.com", String(repeating: "a", count: 257)) == .token)
        let parsed = try MRayConfig.parse(address: " https://mray.example.com/ ", token: "tok-123\n").get()
        #expect(parsed.address.absoluteString == "https://mray.example.com")
        #expect(parsed.token == "tok-123")
        var dumped = ""
        dump(parsed, to: &dumped)
        #expect(!"\(parsed) \(String(reflecting: parsed)) \(dumped)".contains("tok-123"))
    }

    @Test func requestsCarryTheTokenTheWaitAndTheKeyframe() async throws {
        let transport = FakeTransport { request, _ in
            request.url.path == "/v1/scene" ? json(reply("no_faces")) : json(["status": "preparing"], status: 202)
        }
        let client = MRayClient(config: config, transport: transport)
        _ = try await client.scene(item: title, positionMs: 61_000, keyframe: MRayKeyframe(ms: 60_000, size: 4321))
        try await client.prepare(item: title)
        _ = try await client.trivia(item: title)
        try await client.shown([4, 7])
        let sent = await transport.requests
        #expect(sent.allSatisfy { $0.headers["Authorization"] == "Bearer secret-token-value" && $0.restrictToOrigin })
        #expect(sent[0].url.absoluteString == "https://mray.example/v1/scene?item=123&t=61000&wait=1500&kf=60000&kfsize=4321")
        #expect(sent[1].method == .post)
        #expect(sent[1].url.absoluteString == "https://mray.example/v1/prepare?item=123")
        #expect(sent[2].url.absoluteString == "https://mray.example/v1/trivia?item=123&limit=12")
        #expect(sent[3].method == .post)
        #expect(sent[3].url.absoluteString == "https://mray.example/v1/trivia/shown")
        #expect(sent[3].body == Data(#"{"ids":[4,7]}"#.utf8))
    }

    @Test func failuresAreNamedInThePagesWords() async {
        func error(_ answer: @escaping @Sendable () throws -> PlexHTTPResponse) async -> MRayError? {
            do {
                _ = try await MRayClient(config: config, transport: FakeTransport { _, _ in try answer() }).status()
                return nil
            } catch {
                return error as? MRayError
            }
        }
        #expect(await error { json([:], status: 401) } == .refusedToken)
        #expect(await error { json([:], status: 403) }?.message == "The server refused the token.")
        #expect(await error { json([:], status: 500) } == .failed(status: 500))
        #expect(await error { throw NetworkFailure.timedOut }?.message == "Can't reach the server.")
        #expect(await error { json(["hello": "there"]) }?.message == "That address is not an M-Ray server.")
    }

    @Test func theStatusReadsTheAmazonUse() async throws {
        let transport = FakeTransport { _, _ in
            json(["ok": true, "version": "1.0.0", "enabled": true,
                  "amazon": ["configured": true, "enabled": true, "used": 1000, "limit": 1000, "stopped": true]])
        }
        let status = try await MRayClient(config: config, transport: transport).status()
        #expect(status.enabled)
        #expect(status.amazon?.label == "At the limit")
        #expect(status.amazon?.usageLine == "Used this month 1000 of 1000 frames")
    }
}

/// Drives the session's rules with times in milliseconds, as a player would.
private struct Run {
    var session = MRaySession()
    var sent: [MRaySession.Effect] = []

    /// Ticks at every wake-up up to `time`.
    mutating func advance(to time: Int) {
        while let due = session.nextWakeup, due <= time { sent += session.tick(now: due) }
    }

    mutating func pause(_ position: Int, at time: Int, ownCast: [MRayPerson] = own) {
        advance(to: time)
        sent += session.paused(title, positionMs: position, keyframe: nil, ownCast: ownCast, now: time)
    }

    var requests: [Int] {
        sent.compactMap { if case .scene(let id, _, _, _, _) = $0 { id } else { nil } }
    }

    /// How long each request lets the server hold its answer.
    var waits: [Int] {
        sent.compactMap { if case .scene(_, _, _, _, let wait) = $0 { wait } else { nil } }
    }

    mutating func answer(_ object: [String: Any]?, at time: Int) throws {
        advance(to: time)
        session.replied(requests.last!, scene: try object.map(scene), now: time)
    }

    /// The answer to the last request for the title's facts; nil from a server without a list.
    mutating func list(_ facts: [MRayTrivia]?, at time: Int) {
        advance(to: time)
        session.replied(trivia: sent.compactMap { if case .trivia(let id, _) = $0 { id } else { nil } }.last!, facts)
    }
}

struct MRaySessionTests {
    @Test func theRequestWaitsForTheDebounceAndTheContentForASecond() throws {
        var run = Run()
        run.pause(5000, at: 0)
        run.advance(to: 249)
        #expect(run.sent.isEmpty)
        run.advance(to: 250)
        #expect(run.requests.count == 1)
        try run.answer(reply("ready", faces: [face(1)], cast: [person(3)]), at: 600)
        run.advance(to: 999)
        #expect(run.session.state == .hidden)
        run.advance(to: 1000)
        #expect(run.session.state.phase == .ready)
        // M-Ray's people get the Plex person page of the same name in the title's cast.
        #expect(run.session.state.cast.first?.plexPersonID == "7")
    }

    /// The first request does not wait for faces, so the trivia is there when the screen appears; the next does, at
    /// once, and later ones a second apart.
    @Test func aLoadingReplyShowsItsCastAndTheFacesAreWaitedFor() throws {
        var run = Run()
        run.pause(5000, at: 0)
        try run.answer(reply("loading", cast: [person(1)], trivia: 1), at: 400)
        run.advance(to: 1000)
        #expect(run.session.state.phase == .finding)
        #expect(run.session.state.cast.map(\.tmdbID) == [1])
        // The scene's own fact stands in only once there is no list to wait for.
        #expect(run.session.state.trivia.isEmpty)
        run.list(nil, at: 1100)
        #expect(run.session.state.trivia.count == 1)
        #expect(run.requests.count == 2)
        try run.answer(reply("loading", cast: [person(1)], trivia: 1), at: 1900)
        run.advance(to: 2899)
        #expect(run.requests.count == 2)
        run.advance(to: 2900)
        #expect(run.waits == [0, 1500, 1500])
        try run.answer(reply("ready", faces: [face(2)], cast: [person(1)]), at: 3000)
        #expect(run.session.state.phase == .ready)
    }

    /// Read facts are gone at the next pause, on the same frame too; until then the page they are on does not change.
    @Test func aReadFactDoesNotComeBack() throws {
        let facts = (1...3).map { MRayTrivia(id: $0, text: "Fact \($0).", source: "fandom") }
        var run = Run()
        run.pause(5000, at: 0)
        run.list(facts, at: 300)
        try run.answer(reply("ready", faces: [face(1)], trivia: 2), at: 500)
        run.advance(to: 1000)
        #expect(run.session.state.trivia == facts)
        #expect(run.session.read(1) == [.read([1])])
        #expect(run.session.read(1).isEmpty)
        #expect(run.session.state.trivia == facts)

        _ = run.session.playing(title, keyframe: nil, now: 5000)
        run.pause(5000, at: 6000)
        run.list(facts, at: 6300)
        run.advance(to: 7000)
        #expect(run.requests.count == 1)
        #expect(run.session.state.trivia.map(\.id) == [2, 3])
        // The server has not taken the first report, so it goes along with the next.
        #expect(run.session.read(2) == [.read([1, 2])])
        run.session.told([1, 2])
        #expect(run.session.read(3) == [.read([3])])

        _ = run.session.playing(title, keyframe: nil, now: 9000)
        run.pause(5000, at: 10_000)
        run.list(facts, at: 10_300)
        run.advance(to: 11_000)
        #expect(run.session.state.phase == .ready)
        #expect(run.session.state.trivia.isEmpty)
    }

    @Test func askingStopsAt45SecondsKeepingWhatIsShown() throws {
        var run = Run()
        run.pause(5000, at: 0)
        try run.answer(reply("loading", cast: [person(1)]), at: 500)
        run.advance(to: 44_999)
        #expect(run.session.state.phase == .finding)
        run.advance(to: 45_000)
        #expect(run.session.state.phase == .noFaces)
        #expect(run.session.state.cast.map(\.tmdbID) == [1])
        #expect(run.session.nextWakeup == nil)

        var silent = Run()
        silent.pause(5000, at: 0)
        silent.advance(to: 45_000)
        #expect(silent.sent.last == .cancelScene)
        #expect(silent.session.state.phase == .ownCast)
    }

    @Test func withoutAnAnswerTheTitlesOwnCastStandsIn() throws {
        for answer in [nil, reply("unavailable", reason: "unknown_item"), reply("unavailable", reason: "disabled")] {
            var run = Run()
            run.pause(5000, at: 0)
            try run.answer(answer, at: 500)
            run.advance(to: 1000)
            #expect(run.session.state.phase == .ownCast)
            #expect(run.session.state.cast == own)
            #expect(run.session.state.trivia.isEmpty)

            var empty = Run()
            empty.pause(5000, at: 0, ownCast: [])
            try empty.answer(answer, at: 500)
            empty.advance(to: 1000)
            #expect(empty.session.state == .hidden)
        }
        var kept = Run()
        kept.pause(5000, at: 0)
        try kept.answer(reply("unavailable", cast: [person(1)], reason: "error"), at: 500)
        kept.advance(to: 1000)
        #expect(kept.session.state.phase == .noFaces)
        #expect(kept.session.state.cast.map(\.tmdbID) == [1])
    }

    @Test func resumingSeekingAndClosingCancelAndHide() {
        for stop in 0..<3 {
            var run = Run()
            run.pause(5000, at: 0)
            run.advance(to: 1500)
            let effects = switch stop {
            case 0: run.session.playing(title, keyframe: nil, now: 1500)
            case 1: run.session.seeking()
            default: run.session.closed(now: 1500)
            }
            #expect(effects == [.cancelScene])
            #expect(run.session.state == .hidden)
            // A late answer changes nothing.
            run.session.replied(run.requests[0], scene: MRayScene(status: .ready), now: 1600)
            #expect(run.session.state == .hidden)
        }
        var quick = Run()
        quick.pause(5000, at: 0)
        _ = quick.session.playing(title, keyframe: nil, now: 200)
        quick.advance(to: 3000)
        #expect(quick.sent.isEmpty)
    }

    @Test func theSameFrameIsNotAskedTwice() throws {
        var run = Run()
        run.pause(5000, at: 0)
        try run.answer(reply("ready", faces: [face(1)]), at: 500)
        _ = run.session.playing(title, keyframe: nil, now: 2000)
        run.pause(5120, at: 2100)
        run.advance(to: 3100)
        #expect(run.requests.count == 1)
        #expect(run.session.state.phase == .ready)
        _ = run.session.playing(title, keyframe: nil, now: 3200)
        run.pause(5121, at: 3300)
        run.advance(to: 3600)
        #expect(run.requests.count == 2)
    }

    @Test func eightFinishedScenesAreRemembered() throws {
        var run = Run()
        var time = 0
        func visit(_ position: Int, _ answer: String = "no_faces") throws -> Bool {
            let before = run.requests.count
            run.pause(position, at: time)
            run.advance(to: time + 300)
            let asked = run.requests.count > before
            if asked { try run.answer(reply(answer, cast: [person(1)]), at: time + 400) }
            _ = run.session.playing(title, keyframe: nil, now: time + 500)
            time += 1000
            return asked
        }
        // An unfinished answer is not remembered.
        #expect(try visit(100, "unavailable"))
        #expect(try visit(100, "unavailable"))
        for i in 1...9 { #expect(try visit(i * 1000)) }
        #expect(try !visit(9000))
        #expect(try !visit(2000))
        #expect(try visit(1000))
    }

    @Test func aTitleIsPreparedOnceAfterFiveSecondsOfPlayback() {
        var run = Run()
        func prepares() -> [MRaySession.Effect] { run.sent.filter { if case .prepare = $0 { true } else { false } } }
        run.sent += run.session.playing(title, keyframe: nil, now: 0)
        run.pause(3000, at: 3000)
        run.advance(to: 60_000)
        #expect(prepares().isEmpty)
        run.sent += run.session.playing(title, keyframe: nil, now: 60_000)
        run.advance(to: 61_999)
        #expect(prepares().isEmpty)
        run.advance(to: 62_000)
        #expect(prepares() == [.prepare(title, nil)])
        run.sent += run.session.playing(title, keyframe: nil, now: 70_000)
        run.advance(to: 90_000)
        #expect(prepares().count == 1)
        // A conversion restarted on a new keyframe.
        let restart = MRayKeyframe(ms: 80_000, size: 99)
        #expect(run.session.playing(title, keyframe: restart, now: 90_000) == [.prepare(title, restart)])
        #expect(run.session.playing(title, keyframe: restart, now: 91_000) == [])
    }
}

/// Time that moves only when the test says so.
private final class ManualClock: @unchecked Sendable {
    private typealias Sleeper = (until: Int, continuation: CheckedContinuation<Void, any Error>)

    // Everything below is read and written under the lock.
    private let lock = NSLock()
    private var now = 0
    private var sleepers: [UUID: Sleeper] = [:]
    private var cancelled: Set<UUID> = []

    var clock: MRayClock {
        MRayClock(now: { self.lock.withLock { self.now } }, sleep: { try await self.sleep(until: $0) })
    }

    func advance(to time: Int) {
        let due = lock.withLock {
            now = time
            let due = sleepers.filter { $0.value.until <= time }
            for id in due.keys { sleepers[id] = nil }
            return due.values.map(\.continuation)
        }
        due.forEach { $0.resume() }
    }

    private func sleep(until: Int) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                lock.lock()
                defer { lock.unlock() }
                if cancelled.remove(id) != nil {
                    continuation.resume(throwing: CancellationError())
                } else if now >= until {
                    continuation.resume()
                } else {
                    sleepers[id] = (until, continuation)
                }
            }
        } onCancel: {
            let sleeper = lock.withLock {
                let sleeper = sleepers.removeValue(forKey: id)
                if sleeper == nil { cancelled.insert(id) }
                return sleeper
            }
            sleeper?.continuation.resume(throwing: CancellationError())
        }
    }
}

struct MRayEngineTests {
    private func server() -> FakeTransport {
        FakeTransport { request, _ in
            switch request.url.path {
            case "/v1/scene": json(reply("ready", faces: [face(1)]))
            case "/v1/prepare": json(["status": "ready"], status: 202)
            default: json(["ok": true, "enabled": true])
            }
        }
    }

    /// Everything a player and a settings page can report, with time passing.
    private func use(_ engine: MRayEngine, _ time: ManualClock) async throws {
        await engine.playing(title)
        time.advance(to: 10_000)
        await engine.paused(title, positionMs: 10_000, ownCast: own)
        time.advance(to: 20_000)
        await engine.read(1)
        await engine.seeking()
        await engine.closed()
    }

    @Test func nothingIsSentWhileOff() async throws {
        let transport = server()
        let time = ManualClock()
        let engine = MRayEngine(transport: transport, clock: time.clock)
        try await use(engine, time)
        await engine.apply(MRaySettings(config: config))
        try await use(engine, time)
        #expect(try await engine.status() == nil)
        await engine.turnOff()
        #expect(await transport.requests.isEmpty)
        #expect(await engine.state == .hidden)
    }

    @Test func switchingOnEnablesAndSwitchingOffSendsNothing() async throws {
        let transport = server()
        let time = ManualClock()
        let engine = MRayEngine(transport: transport, clock: time.clock)
        _ = try await engine.turnOn(config)
        await engine.turnOff()
        try await use(engine, time)
        #expect(await transport.requests.map(\.url.path) == ["/v1/enable"])
    }

    @Test func aPauseAsksTheServerAndPublishesTheScene() async throws {
        let transport = server()
        let time = ManualClock()
        let engine = MRayEngine(transport: transport, clock: time.clock)
        await engine.apply(MRaySettings(isOn: true, config: config))
        await engine.paused(title, positionMs: 10_000)
        time.advance(to: 1000)
        for await state in engine.updates where state.phase == .ready { break }
        #expect(await engine.state.faces.map(\.person.tmdbID) == [1])
        #expect(await transport.requests(to: "/v1/scene").count == 1)
        await engine.playing(title)
        #expect(await engine.state == .hidden)
    }

    @Test func whatWasReadIsToldAndSurvivesALaunch() async throws {
        let told = Gate()
        let transport = FakeTransport { request, _ in
            switch request.url.path {
            case "/v1/scene": return json(reply("ready", faces: [face(1)]))
            case "/v1/trivia":
                return json(["status": "ready", "trivia": (1...2).map { ["id": $0, "text": "Fact \($0).", "source": "fandom", "fresh": true] }])
            default:
                await told.open()
                return json(["ok": true])
            }
        }
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "read.json")

        /// A launch of the app up to its first pause, and the facts it shows.
        func launch() async -> (MRayEngine, [MRayTrivia]) {
            let time = ManualClock()
            let engine = MRayEngine(transport: transport, clock: time.clock)
            await engine.remember(in: file)
            await engine.apply(MRaySettings(isOn: true, config: config))
            await engine.paused(title, positionMs: 10_000)
            time.advance(to: 1000)
            for await state in engine.updates where state.phase == .ready && !state.trivia.isEmpty { return (engine, state.trivia) }
            return (engine, [])
        }
        let (first, facts) = await launch()
        #expect(facts.map(\.id) == [1, 2])
        await first.read(1)
        await told.wait()
        #expect(await transport.requests(to: "/v1/trivia/shown").map(\.body) == [Data(#"{"ids":[1]}"#.utf8)])
        #expect(await launch().1.map(\.id) == [2])
        await first.forget()
        #expect(await launch().1.map(\.id) == [1, 2])
    }

    @Test func theSettingsTravelInABackup() {
        let d = BackupScope.Phone.defaults
        let entries = [
            BackupEntry(store: d, key: "marquee.mray.address", group: .integrations, item: "M-Ray", value: .string("https://mray.example")),
            BackupEntry(store: d, key: "marquee.mray.enabled", group: .integrations, item: "M-Ray", value: .bool(true)),
            BackupEntry(store: BackupScope.Phone.secret, key: "marquee.mray.token", group: .integrations, item: "M-Ray", value: .string("t")),
        ]
        let integrations = BackupScope.integrations(fromPhone: entries)
        #expect(integrations["mray"] == BackupIntegration(address: "https://mray.example", secret: "t", options: ["enabled": "true"]))
        let back = BackupScope.phoneEntries(from: integrations)
        #expect(Set(back.map(\.id)) == Set(entries.map(\.id)))
        #expect(back.first { $0.key == "marquee.mray.enabled" }?.value == .bool(true))
    }
}
