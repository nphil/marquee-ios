import Foundation
import Testing
@testable import MarqueeCore

private let day1 = Date(timeIntervalSince1970: 1_790_000_000)

private final class Clock: @unchecked Sendable {
    var now = day1
}

private func mdblist(_ transport: FakeTransport, clock: Clock = Clock(), cache: URL? = nil) -> MDBListClient {
    MDBListClient(apiKey: "abc123", userAgent: "Marquee", cache: cache, transport: transport, now: { clock.now })
}

private func batch(_ id: Int) -> PlexHTTPResponse {
    json([["ids": ["tmdb": id], "ratings": [
        ["source": "imdb", "score": 81], ["source": "tomatoes", "score": 93], ["source": "metacritic", "score": 77],
    ]]])
}

struct TitlePageTests {
    @Test func oneReadGivesDetailsThemesCastAndScoresWithMDBListFillingGaps() async throws {
        let transport = FakeTransport { request, _ in
            switch request.url.path {
            case "/api/v1/movie/1":
                return json(["id": 1, "title": "Film", "voteAverage": 7.4,
                             "keywords": [["id": 5, "name": "desert"], ["id": 10051, "name": "heist"]],
                             "credits": ["cast": [["id": 9, "name": "A Player", "character": "Lead"]],
                                         "crew": [["id": 3, "name": "A Director", "job": "Director"], ["id": 4, "name": "A Writer", "job": "Writer"]]]])
            case "/api/v1/movie/1/ratingscombined":
                return json(["rt": ["criticsScore": 88, "audienceScore": 70], "imdb": ["criticsScore": 7.9]])
            default:
                return batch(1)
            }
        }
        let seerr = SeerrClient(config: SeerrConfig(address: URL(string: "http://seerr.test")!, auth: .apiKey("k")), transport: transport)
        let page = try await seerr.titlePageDetails(.movie, tmdbID: 1, scores: mdblist(transport))
        #expect(page.ratings == TitleScores(tmdb: 7.4, imdb: 7.9, rottenTomatoes: 88, rottenAudience: 70, metacritic: 77))
        #expect(page.themes.map(\.keywordID) == [10051, 5])
        #expect(page.cast.map(\.tmdbID) == [9])
        #expect(page.directors == ["A Director"])
    }

    @Test func seriesWithoutScoresStillOpenAndAskNoOneElse() async throws {
        let transport = FakeTransport { request, _ in
            request.url.path == "/api/v1/tv/2" ? json(["id": 2, "name": "Show"]) : json(["message": "none"], status: 404)
        }
        let seerr = SeerrClient(config: SeerrConfig(address: URL(string: "http://seerr.test")!, auth: .apiKey("k")), transport: transport)
        let page = try await seerr.titlePageDetails(.tv, tmdbID: 2)
        #expect(page.ratings == TitleScores())
        #expect(await transport.requests.allSatisfy { $0.url.host == "seerr.test" })
    }

    @Test func mdblistAsksOncePerWeekAndOncePerDayForUnknownTitles() async throws {
        let cache = FileManager.default.temporaryDirectory.appending(path: "mdblist-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: cache) }
        let clock = Clock()
        let transport = FakeTransport { _, _ in batch(1) }
        #expect(try await mdblist(transport, clock: clock, cache: cache).scores(.movie, tmdbIDs: [1, 2])[1]?.imdb == 8.1)
        let again = mdblist(transport, clock: clock, cache: cache)
        #expect(try await again.scores(.movie, tmdbIDs: [1, 2]).keys.sorted() == [1])
        #expect(await transport.requests.count == 1)
        clock.now = day1.addingTimeInterval(2 * 86400)
        _ = try await again.scores(.movie, tmdbIDs: [1, 2])
        let body = await transport.requests.last?.body
        #expect(body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: [Int]] } == ["ids": [2]])
        #expect(await transport.requests.last?.headers["User-Agent"] == "Marquee")
    }

    @Test func mdblistStopsAtTheDailyLimitUntilMidnightUTC() async throws {
        let clock = Clock()
        let transport = FakeTransport { _, earlier in
            earlier.isEmpty ? json(["error": "Daily API limit exceeded!"], status: 429) : batch(1)
        }
        let client = mdblist(transport, clock: clock)
        await #expect(throws: MDBListError.limit) { try await client.scores(.movie, tmdbIDs: [1]) }
        await #expect(throws: MDBListError.limit) { try await client.scores(.movie, tmdbIDs: [1]) }
        #expect(await transport.requests.count == 1)
        clock.now = day1.addingTimeInterval(86400)
        #expect(try await client.scores(.movie, tmdbIDs: [1])[1]?.rottenTomatoes == 93)
    }

    @Test func aRefusedKeySaysSo() async {
        let transport = FakeTransport { _, _ in json(["error": "Invalid API key"], status: 403) }
        await #expect(throws: MDBListError.badKey) { try await mdblist(transport).account() }
    }

    @Test func ownedTitlesOpenByTheirTMDBId() {
        #expect(DiscoverTheme.tmdbID(inExternalIDs: ["imdb://tt1", "tmdb://603"]) == 603)
        #expect(DiscoverTheme.tmdbID(inExternalIDs: ["imdb://tt1"]) == nil)
    }
}
