import Foundation
import Synchronization
import Testing
@testable import MarqueeCore

private let film = TrailerTitle(kind: .movie, name: "Night Harbor", year: 2024, externalID: "tmdb://603")
private let server = YatteeConfig(address: URL(string: "https://tube.example")!, username: "viewer", password: "secret-word")
private let accountToken = "account-token"

private final class Clock: Sendable {
    private let time = Mutex(ContinuousClock.now)
    func advance(_ duration: Duration) { time.withLock { $0 = $0.advanced(by: duration) } }
    var now: @Sendable () -> ContinuousClock.Instant { { self.time.withLock { $0 } } }
}

private func trailer(_ id: String, _ resolution: String, title: String = "Night Harbor") -> [String: Any] {
    ["ratingKey": id, "type": "clip", "subtype": "trailer", "extraType": 1, "title": title,
     "Media": [["videoResolution": resolution, "Part": [["key": "/library/metadata/cat1/extras/\(id)/parts/hls.m3u8"]]]]]
}

/// The catalogue, the video host and a Yattee server in one. Anything else is unreachable.
private struct Sources: Sendable {
    var extras: @Sendable () -> PlexHTTPResponse = { container(["Metadata": [trailer("t1", "1080")]]) }
    var playlist = """
    #EXTM3U
    #EXT-X-STREAM-INF:BANDWIDTH=300000,RESOLUTION=480x201,CODECS="mp4a.40.2,avc1.4D401F"
    low.m3u8
    #EXT-X-STREAM-INF:BANDWIDTH=4400000,CODECS="mp4a.40.2,avc1.4D4029",RESOLUTION=1920x804
    full.m3u8
    #EXT-X-STREAM-INF:BANDWIDTH=1900000,RESOLUTION=1280x536
    mid.m3u8
    #EXT-X-STREAM-INF:BANDWIDTH=64000,CODECS="mp4a.40.2"
    sound.m3u8
    """
    /// By YouTube id.
    var videos: [String: PlexHTTPResponse] = [:]

    func transport() -> FakeTransport {
        let sources = self
        return FakeTransport { request, _ in
            switch (request.url.host, request.url.path) {
            case ("discover.provider.plex.tv", "/library/metadata/matches"):
                return container(["Metadata": [["ratingKey": "cat1", "type": "movie", "title": "Night Harbor"]]])
            case ("discover.provider.plex.tv", "/library/metadata/cat1/extras"):
                return sources.extras()
            case ("discover.provider.plex.tv", let path) where path.hasSuffix("/hls.m3u8"):
                let id = path.split(separator: "/")[4]
                return PlexHTTPResponse(status: 302, body: Data(), headers: ["location": "https://video.example/\(id)/main.m3u8"])
            case ("video.example", _):
                return PlexHTTPResponse(status: 200, body: Data(sources.playlist.utf8))
            case ("tube.example", "/api/v1/search"):
                return json([] as [Any])
            case ("tube.example", let path) where path.hasPrefix("/api/v1/videos/"):
                return sources.videos[String(path.split(separator: "/").last!)] ?? json(["detail": "gone"], status: 404)
            default:
                throw NetworkFailure.cannotConnect
            }
        }
    }
}

private func none() -> PlexHTTPResponse { container(["size": 0]) }

private func video(_ lines: Int, id: String = "v") -> PlexHTTPResponse {
    json(["adaptiveFormats": [
        ["type": "video/mp4; codecs=\"avc1.64\"", "width": lines * 16 / 9, "height": lines, "bitrate": "9", "url": "https://tube.example/proxy/relay?url=\(id)\(lines)"],
        ["type": "video/webm; codecs=\"vp9\"", "width": 1920, "height": 1080, "bitrate": "9", "url": "https://tube.example/proxy/relay?url=vp9"],
        ["type": "video/mp4; codecs=\"avc1.64\"", "width": 2560, "height": 1440, "bitrate": "9", "url": "https://tube.example/proxy/relay?url=1440"],
        ["type": "audio/mp4; codecs=\"mp4a.40.2\"", "bitrate": "128", "url": "https://tube.example/proxy/relay?url=dub",
         "audioTrack": ["displayName": "French, medium", "isDefault": false]],
        ["type": "audio/mp4; codecs=\"mp4a.40.2\"", "bitrate": "96", "url": "https://tube.example/proxy/relay?url=own",
         "audioTrack": ["displayName": "English original (default), medium", "isDefault": true]],
    ]])
}

private func finder(_ transport: FakeTransport, youTube: YatteeConfig? = nil, clock: Clock = Clock()) async -> TrailerFinder {
    let finder = TrailerFinder(transport: transport, now: clock.now)
    await finder.setPlex(PlexHTTPClient(identity: testIdentity, token: accountToken, transport: transport, retryDelay: .zero))
    await finder.setYouTube(youTube)
    return finder
}

private extension TrailerFinder {
    func next(_ title: TrailerTitle = film, library: Bool = false, listed: [TrailerVideo] = []) async -> TrailerPick? {
        await next(for: title, library: library) { listed }
    }

    func stream(_ title: TrailerTitle = film, listed: [TrailerVideo] = []) async -> TrailerStream? {
        if case .online(let stream)? = await next(title, listed: listed) { stream } else { nil }
    }
}

struct TrailerFinderTests {
    @Test func theLibrarysTrailerIsFirstThenPlexThenYouTube() async {
        var sources = Sources()
        sources.videos = ["listed00": video(1080)]
        let finder = await finder(sources.transport(), youTube: server)
        let listed = [TrailerVideo(youTubeID: "listed00", name: "Official Trailer")]
        #expect(await finder.next(library: true, listed: listed) == .library)
        await finder.drop(.library, for: film)
        #expect(await finder.next(library: true, listed: listed)?.source == .plex)
        await finder.drop(.plex, for: film)
        #expect(await finder.next(library: true, listed: listed)?.source == .youtube)
        await finder.drop(.youtube, for: film)
        #expect(await finder.next(library: true, listed: listed) == nil)
    }

    @Test func plexIsPlayedFromItsOwnAddressWithoutTheToken() async throws {
        let transport = Sources().transport()
        let stream = try #require(await finder(transport).stream())
        #expect(stream.video.absoluteString == "https://video.example/t1/full.m3u8")
        #expect(stream.lines == 1080 && stream.audio == nil)
        for request in await transport.requests {
            let carries = "\(request.headers) \(request.url)".contains(accountToken)
            #expect(carries == (request.url.host == "discover.provider.plex.tv"), "\(request)")
            #expect(request.url.port == nil)
        }
    }

    @Test func aTitleTheServerKnowsByItsCatalogueKeyNeedsNoLookup() async {
        let transport = Sources().transport()
        let title = TrailerTitle(kind: .movie, name: "Night Harbor", year: 2024, catalogueKey: "cat1")
        #expect(await finder(transport).stream(title) != nil)
        #expect(await transport.requests(to: "/library/metadata/matches").isEmpty)
    }

    @Test func aSharpTrailerFurtherDownBeatsASmallFirstOneAndSeasonsAreLeftOut() async {
        var sources = Sources()
        sources.extras = { container(["Metadata": [
            trailer("small", "480"), trailer("s2", "1080", title: "Night Harbor: Season 2"), trailer("sharp", "1080"),
        ]]) }
        #expect(await finder(sources.transport()).stream()?.video.path == "/sharp/full.m3u8")
    }

    @Test func aSmallPlexTrailerWaitsForYouTubeAndPlaysWhenItHasNothingBetter() async {
        var sources = Sources()
        sources.extras = { container(["Metadata": [trailer("t1", "sd")]]) }
        sources.playlist = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=720x312\nsmall.m3u8"
        #expect(await finder(sources.transport()).stream()?.lines == 405)
        let listed = [TrailerVideo(youTubeID: "listed00", name: "Trailer")]
        sources.videos = ["listed00": video(720)]
        #expect(await finder(sources.transport(), youTube: server).stream(listed: listed)?.source == .youtube)
        sources.videos = ["listed00": video(360)]
        #expect(await finder(sources.transport(), youTube: server).stream(listed: listed)?.source == .plex)
    }

    @Test func tmdbsVideosAreTriedBeforeASearch() async throws {
        var sources = Sources()
        sources.extras = none
        sources.videos = ["good0000": video(1080)]
        let transport = sources.transport()
        let stream = try #require(await finder(transport, youTube: server).stream(listed: [
            TrailerVideo(youTubeID: "teaser00", name: "Teaser", isTeaser: true),
            TrailerVideo(youTubeID: "season20", name: "Season 2 Official Trailer"),
            TrailerVideo(youTubeID: "gone0000", name: "Official Trailer"),
            TrailerVideo(youTubeID: "good0000", name: "Trailer 2"),
        ]))
        #expect(stream.video.query == "url=v1080" && stream.audio?.query == "url=own" && stream.lines == 1080)
        let asked = await transport.requests.filter { $0.url.host == "tube.example" }
        #expect(asked.map(\.url.path) == ["/api/v1/videos/gone0000", "/api/v1/videos/good0000"])
        #expect(asked.allSatisfy { $0.headers["Authorization"] == "Basic " + Data("viewer:secret-word".utf8).base64EncodedString() })
    }

    @Test func aSearchKeepsToThisTitlesTrailer() {
        func result(_ id: String, _ title: String, _ length: Int = 120) -> YatteeClient.Found { .init(id: id, title: title, length: length) }
        let results = [
            result("reaction", "Night Harbor Trailer REACTION"), result("season", "Night Harbor Season 2 Official Trailer"),
            result("other", "Harbor Night Official Trailer"), result("older", "Night Harbor (1987) Official Trailer"),
            result("long", "Night Harbor Official Trailer", 5400), result("clip", "Night Harbor Official Clip"),
            result("plain", "NIGHT HARBOR Trailer (2024)"), result("best", "Night Harbor | Official Trailer"),
        ]
        #expect(YouTubeTrailers.trailers(in: results, for: film).map(\.id) == ["best", "plain"])
    }

    @Test func aDroppedSourceIsOutForThatTitleAloneAndForAMinute() async {
        let clock = Clock()
        let transport = Sources().transport()
        let finder = await finder(transport, clock: clock)
        var other = film
        other.name = "Another"
        #expect(await finder.stream() != nil)
        await finder.drop(.plex, for: film)
        #expect(await finder.stream() == nil)
        #expect(await finder.stream(other) != nil)
        clock.advance(.seconds(61))
        #expect(await finder.stream() != nil)
        // Dropping forgot the address, so it was looked up afresh.
        #expect(await transport.requests(to: "/library/metadata/cat1/extras").count == 3)
    }

    @Test func answersAreKeptForTheirTimeAndFailuresNotAtAll() async {
        let clock = Clock()
        let answer = Mutex(PlexHTTPResponse(status: 503, body: Data()))
        var sources = Sources()
        sources.extras = { answer.withLock { $0 } }
        sources.videos = ["listed00": video(1080)]
        let transport = sources.transport()
        let finder = await finder(transport, youTube: server, clock: clock)
        let listed = [TrailerVideo(youTubeID: "listed00", name: "Trailer")]
        func asked() async -> [Int] {
            [await transport.requests(to: "/library/metadata/cat1/extras").count, await transport.requests(to: "/api/v1/videos/listed00").count]
        }

        #expect(await finder.stream(listed: listed)?.source == .youtube)
        answer.withLock { $0 = none() }
        #expect(await finder.stream(listed: listed)?.source == .youtube)
        #expect(await asked() == [2, 1])
        clock.advance(.seconds(599))
        _ = await finder.stream(listed: listed)
        #expect(await asked() == [2, 1])
        // "None" is asked again after ten minutes, and what Plex then has is kept for a day.
        clock.advance(.seconds(2))
        answer.withLock { $0 = container(["Metadata": [trailer("t1", "1080")]]) }
        #expect(await finder.stream(listed: listed)?.source == .plex)
        clock.advance(.seconds(23 * 3600))
        #expect(await finder.stream(listed: listed)?.source == .plex)
        #expect(await asked() == [3, 1])
        // YouTube's address ran out after five hours.
        await finder.drop(.plex, for: film)
        #expect(await finder.stream(listed: listed)?.source == .youtube)
        #expect(await asked() == [3, 2])
    }

    @Test func nothingContactsTheYatteeServerWhileItIsOffOrPlexHasATrailer() async {
        var sources = Sources()
        let transport = sources.transport()
        #expect(await finder(transport, youTube: server).stream()?.source == .plex)
        sources.extras = none
        let off = sources.transport()
        #expect(await finder(off).stream(listed: [TrailerVideo(youTubeID: "listed00", name: "Trailer")]) == nil)
        for transport in [transport, off] {
            #expect(await transport.requests.allSatisfy { $0.url.host != "tube.example" })
        }
    }

    @Test func aRefusedLoginEndsTheSearchAtOnce() async {
        let transport = FakeTransport { request, _ in
            request.url.host == "tube.example" ? json([:] as [String: Any], status: 401) : none()
        }
        let listed = (1...3).map { TrailerVideo(youTubeID: "listed0\($0)", name: "Trailer") }
        #expect(await finder(transport, youTube: server).stream(listed: listed) == nil)
        #expect(await transport.requests.filter { $0.url.host == "tube.example" }.count == 1)
    }

    @Test func aPageOpeningAsksPlexOnceForEveryoneWaiting() async {
        let gate = Gate()
        let transport = FakeTransport { request, _ in
            await gate.wait()
            return try await Sources().transport().send(request)
        }
        let finder = await finder(transport)
        await finder.prepare(film)
        async let first = finder.stream()
        async let second = finder.stream()
        await gate.open()
        let found = await [first, second]
        #expect(found[0] != nil && found[0] == found[1])
        #expect(await transport.requests(to: "/library/metadata/cat1/extras").count == 1)
    }
}

struct TrailerAddressTests {
    @Test func aFullAddressIsNeverJoinedToTheServers() {
        #expect(TrailerAddress.absolute("https://video.example/a.mp4?x=1")?.absoluteString == "https://video.example/a.mp4?x=1")
        for path in ["/library/parts/7/file.mp4", "http://video.example/a.mp4", "https://user:pw@video.example/a.mp4", ""] {
            #expect(TrailerAddress.absolute(path) == nil, "\(path)")
        }
    }

    @Test func aTitleIsKnownByItsGuidAndASeasonHasNoTrailer() {
        func title(_ type: PlexMediaType, _ guid: String) -> TrailerTitle? { TrailerTitle(type: type, guid: guid, name: "A", year: nil) }
        #expect(title(.movie, "plex://movie/abc")?.catalogueKey == "abc")
        #expect(title(.movie, "com.plexapp.agents.imdb://tt0133093?lang=en")?.externalID == "imdb://tt0133093")
        #expect(title(.show, "com.plexapp.agents.thetvdb://121361?lang=en")?.externalID == "tvdb://121361")
        #expect(title(.season, "plex://season/abc") == nil && title(.episode, "plex://episode/abc") == nil)
    }
}

struct YatteeClientTests {
    @Test func theAddressIsHTTPSExceptAtHomeAndThePasswordStaysOutOfText() throws {
        func problem(_ address: String, _ name: String = "a", _ password: String = "b") -> YatteeConfig.Problem? {
            if case .failure(let problem) = YatteeConfig.parse(address: address, username: name, password: password) { problem } else { nil }
        }
        #expect(problem("tube.example") == .scheme && problem("https://") == .host && problem("http://tube.example.com") == .plaintext)
        #expect(problem("http://192.168.1.5:8085") == nil)
        #expect(problem("https://tube.example", "a:b") == .username && problem("https://tube.example", "a", "") == .password)
        let config = try YatteeConfig.parse(address: "https://tube.example/ ", username: " viewer ", password: "secret-word").get()
        #expect(config == server)
        var dumped = ""
        dump(config, to: &dumped)
        #expect(!"\(config) \(String(reflecting: config)) \(dumped)".contains("secret-word"))
    }

    @Test func theCheckTellsARefusedLoginFromAnotherServer() async throws {
        func check(_ response: PlexHTTPResponse) async -> YatteeError? {
            do { try await YatteeClient(config: server, transport: FakeTransport { _, _ in response }).check() } catch { return error as? YatteeError }
            return nil
        }
        #expect(await check(json(["a trailer"])) == nil)
        #expect(await check(json([:] as [String: Any], status: 401)) == .refusedLogin)
        #expect(await check(json(["status": "fine"])) == .notYattee)
        #expect(await check(json([:] as [String: Any], status: 502)) == .failed(status: 502))
    }
}
