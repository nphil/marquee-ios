import Foundation
import Testing
@testable import MarqueeCore

struct YatteeTests {
    static let relay = "https://yattee.example.net/proxy/relay?url=abc&sig=s&exp=1"
    static let login = BasicLogin(address: URL(string: "https://yattee.example.net")!, username: "u", password: "p")

    static func client(_ answer: @escaping @Sendable (PlexRequest) -> PlexHTTPResponse) -> (YatteeClient, FakeTransport) {
        let transport = FakeTransport { request, _ in answer(request) }
        return (YatteeClient(login: login, transport: transport), transport)
    }

    /// What `/api/v1/videos/{id}?proxy=true` answers: the 360p relay and an HLS manifest.
    static func detail(_ title: String, _ seconds: Int, live: Bool = false) -> [String: Any] {
        [
            "title": title, "lengthSeconds": seconds, "liveNow": live, "isUpcoming": false,
            "formatStreams": [
                ["itag": "602", "container": "hls", "type": "application/vnd.apple.mpegurl", "height": 144, "url": "https://manifest.googlevideo.com/x"],
                ["itag": "18", "container": "mp4", "type": "video/mp4; codecs=\"avc1.42001E, mp4a.40.2\"", "height": 360, "url": relay],
            ],
        ]
    }

    static func result(_ id: String, _ name: String, _ author: String, _ seconds: Int) -> [String: Any] {
        ["type": "video", "videoId": id, "title": name, "author": author, "lengthSeconds": seconds, "liveNow": false, "isUpcoming": false]
    }

    static func adaptive() -> [String: Any] {
        func f(_ container: String, _ type: String, _ height: Int, _ bitrate: String, _ name: String) -> [String: Any] {
            ["container": container, "type": type, "height": height, "bitrate": bitrate, "url": "https://yattee.example.net/proxy/relay?\(name)"]
        }
        return ["adaptiveFormats": [
            f("mp4", "video/mp4; codecs=\"avc1.640028\"", 1080, "1274820", "v1080"),
            f("mp4", "video/mp4; codecs=\"avc1.4D401F\"", 720, "498309", "v720"),
            f("mp4", "video/mp4; codecs=\"av01.0.12M.08\"", 2160, "9000000", "av1"),
            f("webm", "video/webm; codecs=\"vp9\"", 1080, "1500000", "vp9"),
            f("mp4", "video/mp4; codecs=\"avc1.640033\"", 1440, "3000000", "v1440"),
            f("m4a", "audio/m4a; codecs=\"mp4a.40.5\"", 0, "48000", "a48"),
            f("m4a", "audio/m4a; codecs=\"mp4a.40.2\"", 0, "129527", "a128"),
            f("webm", "audio/webm; codecs=\"opus\"", 0, "140000", "opus"),
        ]]
    }

    static func value(_ object: Any) -> JSONValue { JSONValue.parse(try! JSONSerialization.data(withJSONObject: object))! }

    // MARK: Streams

    @Test func theSharpPairIsTheTallestH264UpTo1080WithTheBestAACNeverVP9AV1OrOpus() throws {
        let (client, _) = Self.client { _ in json([:]) }
        let pair = try #require(client.split(in: Self.value(Self.adaptive())))
        #expect(pair.video.absoluteString.hasSuffix("?v1080") && pair.audio.absoluteString.hasSuffix("?a128"))

        var foreign = Self.adaptive()
        var formats = foreign["adaptiveFormats"] as! [[String: Any]]
        formats[0]["url"] = "https://rr1.googlevideo.com/videoplayback?x"
        foreign["adaptiveFormats"] = formats
        #expect(client.split(in: Self.value(foreign))?.video.absoluteString.hasSuffix("?v720") == true, "only the server's own relay is taken")

        var silent = Self.adaptive()
        silent["adaptiveFormats"] = formats.filter { $0["container"] as? String != "m4a" }
        #expect(client.split(in: Self.value(silent)) == nil, "no sound is no pair")
        #expect(client.split(in: Self.value(Self.detail("t", 100))) == nil)
        formats[5]["bitrate"] = 129_527
        formats[6]["bitrate"] = 48_000
        formats[0]["url"] = "https://yattee.example.net/proxy/relay?v1080"
        var numbers = Self.adaptive()
        numbers["adaptiveFormats"] = formats
        #expect(client.split(in: Self.value(numbers))?.audio.absoluteString.hasSuffix("?a128") == true, "a numeric bitrate reads too")
    }

    @Test func onlyTheServersOwnMP4WithSoundIsTakenNeverTheManifestOrAnotherHost() {
        let (client, _) = Self.client { _ in json([:]) }
        #expect(client.muxed360(in: Self.value(Self.detail("t", 100)))?.absoluteString == Self.relay)
        let direct: [String: Any] = ["formatStreams": [["container": "mp4", "type": "video/mp4; codecs=\"avc1.42001E, mp4a.40.2\"", "height": 360, "url": "https://rr1.googlevideo.com/videoplayback?x=1"]]]
        #expect(client.muxed360(in: Self.value(direct)) == nil)
        let silent: [String: Any] = ["formatStreams": [["container": "mp4", "type": "video/mp4; codecs=\"avc1.640028\"", "height": 1080, "url": Self.relay]]]
        #expect(client.muxed360(in: Self.value(silent)) == nil)
        let two: [String: Any] = ["formatStreams": [
            ["container": "mp4", "type": "video/mp4; codecs=\"avc1.42001E, mp4a.40.2\"", "height": 360, "url": "https://yattee.example.net/proxy/relay?a"],
            ["container": "mp4", "type": "video/mp4; codecs=\"avc1.64001F, mp4a.40.2\"", "height": 720, "url": "https://yattee.example.net/proxy/relay?b"],
        ]]
        #expect(client.muxed360(in: Self.value(two))?.absoluteString.hasSuffix("?b") == true)
        let elsewhere: [String: Any] = ["formatStreams": [["container": "mp4", "type": "avc1 mp4a", "height": 360, "url": "https://yattee.example.net.evil.com/proxy/x"]]]
        #expect(client.muxed360(in: Self.value(elsewhere)) == nil)
    }

    @Test func aClipNeedsAVideoIdAndAPlayableVideoAndAsksWithTheLoginAndProxy() async throws {
        var both = Self.detail("Weapons | Official Trailer", 116)
        both["adaptiveFormats"] = Self.adaptive()["adaptiveFormats"]
        let answer = json(both)
        let live = json(Self.detail("Live", 116, live: true))
        let long = json(Self.detail("Long", 3000))
        let (client, transport) = Self.client { request in
            switch request.url.path {
            case "/api/v1/videos/goodAAAAAAA": answer
            case "/api/v1/videos/liveAAAAAAA": live
            default: long
            }
        }
        let clip = try #require(try await client.clip(videoID: "goodAAAAAAA"))
        #expect(clip.title == "Weapons | Official Trailer" && clip.muxed.absoluteString == Self.relay && clip.split != nil)
        let request = try #require(await transport.requests.first)
        #expect(request.url.query("proxy") == "true" && request.headers["Authorization"] == Self.login.authorization)
        let notLive = try await client.clip(videoID: "liveAAAAAAA"), notLong = try await client.clip(videoID: "longAAAAAAA")
        let notAKey = try await client.clip(videoID: "short")
        #expect(notLive == nil && notLong == nil && notAKey == nil)
        #expect(await transport.requests.count == 3, "a bad id asks nothing")
    }

    // MARK: Choosing

    @Test func tmdbPicksAreTrailersThenTeasersOfficialNamesFirstAndNeverAReaction() {
        let videos = [
            YatteeCandidate(key: "teaser00001", name: "Official Teaser", kind: .teaser),
            YatteeCandidate(key: "plain000001", name: "Trailer", kind: .trailer),
            YatteeCandidate(key: "react000001", name: "Official Trailer Reaction", kind: .trailer),
            YatteeCandidate(key: "feat0000001", name: "Official Featurette", kind: .other),
            YatteeCandidate(key: "offic000001", name: "Official Trailer", kind: .trailer),
        ]
        #expect(YatteeClient.order(videos).map(\.key) == ["offic000001", "plain000001", "teaser00001"])
    }

    @Test func aSearchResultIsRefusedUnlessEveryCheckPasses() {
        func pick(_ name: String, _ author: String, _ seconds: Int, title: String = "Dune", year: Int = 2021) -> String? {
            YatteeClient.pick(Self.value([Self.result("abcdefghijk", name, author, seconds)]), title: title, year: year)
        }
        #expect(pick("Dune | Official Trailer", "Warner Bros. Pictures", 150) == "abcdefghijk")
        #expect(pick("DUNE \u{2013} Official Trailer (2021)", "Warner Bros. Pictures", 150) == "abcdefghijk")
        #expect(pick("Dune (1984) | Official Trailer", "Universal Pictures", 150) == nil, "another year's film")
        #expect(pick("Dune Official Trailer Reaction", "Warner Bros.", 150) == nil)
        #expect(pick("Dune | Official Trailer", "Rotten Tomatoes Trailers", 150) == nil, "an aggregator")
        #expect(pick("Dune | Official Trailer", "Some Fan Channel", 150) == nil, "not a studio's channel")
        #expect(pick("Dune | Official Trailer", "Warner Bros.", 5) == nil)
        #expect(pick("Dune: Part Two | Official Trailer", "Warner Bros.", 150) == nil, "a sequel shares the lead")
        #expect(pick("Making of Dune | Official Trailer", "Warner Bros.", 150) == nil, "the title must lead")
        #expect(pick("Dune | Official Trailer", "Warner Bros.", 150, title: "") == nil)
    }

    @Test func aDeadTMDBPickFallsToTheNextThenToASearchWhoseResultIsChecked() async {
        let results = json([
            Self.result("ignAAAAAAAA", "Weapons - Official Trailer #2 (2025)", "IGN", 121),
            Self.result("oldAAAAAAAA", "Weapons Official Trailer (1999)", "Warner Bros.", 100),
            Self.result("longAAAAAAA", "Weapons | Official Trailer", "Warner Bros.", 3000),
            Self.result("goodAAAAAAA", "Weapons | Official Trailer", "Warner Bros.", 116),
        ])
        let good = json(Self.detail("Weapons | Official Trailer", 116))
        let dead = json([:], status: 500)
        let (client, transport) = Self.client { request in
            if request.url.path == "/api/v1/search" { return results }
            return request.url.path == "/api/v1/videos/goodAAAAAAA" ? good : dead
        }
        let videos = ["dead0000001", "dead0000002", "dead0000003"].map { YatteeCandidate(key: $0, name: "Official Trailer", kind: .trailer) }
        let clip = await client.trailer(title: "Weapons", year: 2025, tmdb: videos)
        #expect(clip?.muxed.absoluteString == Self.relay)
        let asked = await transport.requests.map { $0.url.path }
        #expect(asked.count == 4 && !asked.contains("/api/v1/videos/dead0000003"), "two tries of TMDB's list, the search, the pick")
        let search = await transport.requests(to: "/api/v1/search").first
        #expect(search?.url.query("q") == "Weapons 2025 official trailer" && search?.url.query("type") == "video")
    }

    @Test func tmdbsOfficialTrailerNeedsNoSearch() async {
        let good = json(Self.detail("Weapons | Official Trailer", 116))
        let (client, transport) = Self.client { _ in good }
        let videos = [
            YatteeCandidate(key: "clip0000001", name: "Opening scene", kind: .other),
            YatteeCandidate(key: "offTrailer1", name: "Official Trailer", kind: .trailer),
        ]
        let clip = await client.trailer(title: "Weapons", year: 2025, tmdb: videos)
        #expect(clip?.title == "Weapons | Official Trailer" && clip?.split == nil)
        let asked = await transport.requests.count
        #expect(asked == 1)
    }

    // MARK: Test

    @Test func theTestTellsARefusedLoginFromSomethingThatIsNotYattee() async {
        func test(_ status: Int, _ body: Any) async -> YatteeError? {
            let answer = json(body, status: status)
            let (client, _) = Self.client { _ in answer }
            do { try await client.test() } catch { return error as? YatteeError }
            return nil
        }
        let ok = await test(200, [Any]()), refused = await test(401, ["detail": "Authentication required"])
        let notYattee = await test(200, ["hello": 1]), failed = await test(500, [String: Any]())
        #expect(ok == nil && refused == .refused && notYattee == .notYattee && failed == .failed)
        let down = YatteeClient(login: Self.login, transport: FakeTransport { _, _ in throw NetworkFailure.cannotConnect })
        await #expect(throws: YatteeError.unreachable) { try await down.test() }
    }
}
