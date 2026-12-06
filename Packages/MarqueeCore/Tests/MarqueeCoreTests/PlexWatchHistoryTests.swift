import Foundation
import Testing
@testable import MarqueeCore

struct PlexWatchHistoryTests {
    static let hex = "5d776b59ad5437001f79c6f8"

    static func history(_ transport: FakeTransport) -> PlexWatchHistory {
        PlexWatchHistory(http: PlexHTTPClient(identity: testIdentity, token: "account-token", transport: transport, retryDelay: .zero))
    }

    static func page(_ nodes: [(String, Any, String)], next: String?) -> PlexHTTPResponse {
        let items: [[String: Any]] = nodes.map { ["date": "2025-01-01", "metadataItem": ["id": "x", "title": $0.0, "year": $0.1, "type": $0.2]] }
        let info: [String: Any] = next.map { ["hasNextPage": true, "endCursor": $0] } ?? ["hasNextPage": false, "endCursor": NSNull()]
        return json(["data": ["user": ["watchHistory": ["nodes": items, "pageInfo": info]]]])
    }

    static func variables(_ request: PlexRequest) -> [String: String] {
        let body = request.body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        return (body?["variables"] as? [String: String]) ?? [:]
    }

    @Test func titlesMatchByLettersAndDigitsAndAYearEitherSideButNeverYearZero() {
        var set = WatchedSet()
        set.insert("Spider-Man: No Way Home", year: 2021)
        set.insert("Unknown Year", year: 0)
        set.insert("!!!", year: 2000)
        #expect(set.count == 1)
        #expect(set.contains("spider man no way home", year: 2022) && set.contains("SPIDER-MAN NO WAY HOME", year: 2020))
        #expect(!set.contains("spider man no way home", year: 2023) && !set.contains("spider man", year: 2021))
        #expect(!set.contains("Unknown Year", year: 0) && !set.contains("!!!", year: 2000))
    }

    @Test func historyFollowsTheCursorKeepsOnlyMoviesAndAsksForTheAccountsUuid() async throws {
        let account = json(["id": 1, "uuid": "abc-uuid", "title": "N", "username": "n"])
        let first = Self.page([("Heat", 1995, "MOVIE"), ("Some Show", 2020, "SHOW"), ("Ep", 2020, "EPISODE")], next: "cursor-2")
        let last = Self.page([("Alien", 1979, "MOVIE"), ("No Year", NSNull(), "MOVIE")], next: nil)
        let transport = FakeTransport { request, earlier in
            if request.url.host() == "plex.tv" { return account }
            return earlier.contains { $0.url.host() == "community.plex.tv" } ? last : first
        }
        let set = try await Self.history(transport).watchedMovies()
        #expect(set.count == 2 && set.contains("heat", year: 1995) && set.contains("Alien", year: 1979))
        let reads = await transport.requests.filter { $0.url.host() == "community.plex.tv" }
        #expect(reads.count == 2 && reads[0].method == .post && reads[0].headers[PlexHeader.token] == "account-token")
        #expect(Self.variables(reads[0]) == ["u": "abc-uuid"] && Self.variables(reads[1]) == ["u": "abc-uuid", "a": "cursor-2"])
    }

    @Test func aLaterPageFailingKeepsWhatWasReadButTheFirstFailingIsTheError() async throws {
        let account = json(["id": 1, "uuid": "u", "title": "N", "username": "n"])
        let first = Self.page([("Heat", 1995, "MOVIE")], next: "c")
        let errors = json(["errors": [["message": "boom"]], "data": NSNull()])
        let partial = FakeTransport { request, earlier in
            request.url.host() == "plex.tv" ? account : earlier.contains { $0.url.host() == "community.plex.tv" } ? errors : first
        }
        #expect(try await Self.history(partial).watchedMovies().count == 1)
        let broken = FakeTransport { request, _ in request.url.host() == "plex.tv" ? account : errors }
        await #expect(throws: PlexError.decoding("graphql")) { try await Self.history(broken).watchedMovies() }
        let unreadable = json(["data": ["user": NSNull()]])
        let noUser = FakeTransport { request, _ in request.url.host() == "plex.tv" ? account : unreadable }
        await #expect(throws: PlexError.self) { try await Self.history(noUser).watchedMovies() }
        let noUUID = json(["id": 1, "title": "N"])
        let anonymous = FakeTransport { _, _ in noUUID }
        await #expect(throws: PlexError.self) { try await Self.history(anonymous).watchedMovies() }
    }

    @Test func historyStopsAtThePageCapEvenWhenMoreIsClaimed() async throws {
        let account = json(["id": 1, "uuid": "u", "title": "N", "username": "n"])
        let endless = Self.page([("Heat", 1995, "MOVIE")], next: "again")
        let transport = FakeTransport { request, _ in request.url.host() == "plex.tv" ? account : endless }
        _ = try await Self.history(transport).watchedMovies()
        #expect(await transport.requests.filter { $0.url.host() == "community.plex.tv" }.count == PlexWatchHistory.pagesMax)
    }

    @Test func markingPutsTheActionForTheDirectionAndOnlyForACatalogueId() async throws {
        let transport = FakeTransport { _, _ in json([:]) }
        let history = Self.history(transport)
        try await history.mark(ratingKey: Self.hex, watched: true)
        try await history.mark(ratingKey: Self.hex, watched: false)
        let sent = await transport.requests
        #expect(sent.map(\.method) == [.put, .put] && sent.map(\.url.path) == ["/actions/scrobble", "/actions/unscrobble"])
        #expect(sent[0].url.host() == "discover.provider.plex.tv" && sent[0].url.query("key") == Self.hex)
        #expect(sent[0].url.query("identifier") == "tv.plex.provider.discover")
        await #expect(throws: PlexError.self) { try await history.mark(ratingKey: "not-a-key", watched: true) }
        #expect(await transport.requests.count == 2)
    }

    @Test func aMatchGivesTheCatalogueIdAndTellsCriticFromAudience() async throws {
        let answer = container(["Metadata": [[
            "ratingKey": Self.hex,
            "Rating": [
                ["image": "imdb://image.rating", "value": 7.8], ["image": "themoviedb://image.rating", "value": 7.1],
                ["image": "rottentomatoes://image.rating.ripe", "value": 9.1],
                ["image": "rottentomatoes://image.rating.upright", "value": 8.8],
                ["image": "imdb://image.rating", "value": 99],
            ],
        ]]])
        let transport = FakeTransport { _, _ in answer }
        let match = try await #require(Self.history(transport).match(.movie, tmdbID: 603))
        #expect(match == PlexDiscoverMatch(ratingKey: Self.hex, imdb: 78, tmdb: 71, tomatoesCritic: 91, tomatoesAudience: 88))
        let request = try #require(await transport.requests.first)
        #expect(request.url.query("type") == "1" && request.url.query("guid") == "tmdb://603")
        let none = FakeTransport { _, _ in container(["Metadata": []]) }
        #expect(try await Self.history(none).match(.tv, tmdbID: 1) == nil)
        let odd = FakeTransport { _, _ in container(["Metadata": [["ratingKey": "short"]]]) }
        #expect(try await Self.history(odd).match(.tv, tmdbID: 1) == nil)
    }

    @Test func aSavedSetIsServedOnlyToItsOwnProfileForLessThanADay() throws {
        var set = WatchedSet()
        set.insert("Heat", year: 1995)
        let saved = try #require(SavedWatched(user: "kid", stamp: "s1", at: 1_000, set: set).encoded())
        let day = SavedWatched.keepSeconds
        #expect(SavedWatched.load(saved, user: "kid", stamp: "s1", now: 1_000 + day - 1)?.set.contains("heat", year: 1995) == true)
        #expect(SavedWatched.load(saved, user: "kid", stamp: "s1", now: 1_000 + day) == nil)
        #expect(SavedWatched.load(saved, user: "kid", stamp: "s1", now: 999) == nil)
        #expect(SavedWatched.load(saved, user: "other", stamp: "s1", now: 2_000) == nil)
        #expect(SavedWatched.load(saved, user: "kid", stamp: "s2", now: 2_000) == nil)
        #expect(SavedWatched.load(Data(repeating: 32, count: SavedWatched.maxBytes + 1), user: "kid", stamp: "s1", now: 2_000) == nil)
    }
}
