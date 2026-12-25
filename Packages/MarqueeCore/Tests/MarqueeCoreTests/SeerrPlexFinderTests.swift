import Foundation
import Synchronization
import Testing
@testable import MarqueeCore

struct SeerrPlexFinderTests {
    /// A clock the test moves by hand.
    final class Clock: Sendable {
        private let time = Mutex(ContinuousClock.now)
        func advance(_ by: Duration) { time.withLock { $0 = $0.advanced(by: by) } }
        var finder: SeerrPlexFinder { SeerrPlexFinder { self.time.withLock { $0 } } }
    }

    static func library(
        owned: Bool = true, _ answer: @escaping @Sendable (PlexRequest) -> PlexHTTPResponse
    ) -> (PlexLibrary, FakeTransport) {
        let transport = FakeTransport { request, _ in
            request.url.path == "/identity" ? container(["machineIdentifier": "machine-1"]) : answer(request)
        }
        var server = PlexServer(
            name: "Home", clientIdentifier: "machine-1", accessToken: "server-token", connections: [PlexLibraryTests.address]
        )
        server.isOwned = owned
        return (PlexLibrary(server: server, identity: testIdentity, transport: transport), transport)
    }

    static func film(_ key: String, guid: String = "plex://movie/a", tmdb: Int? = nil, folder: String = "Film (2026)") -> [String: Any] {
        var item: [String: Any] = [
            "ratingKey": key, "type": "movie", "guid": guid, "title": "Film",
            "Media": [["id": 1, "Part": [["id": 2, "file": "/movies/\(folder)/Film.mkv"]]]],
        ]
        if let tmdb { item["Guid"] = [["id": "imdb://tt1"], ["id": "tmdb://\(tmdb)"]] }
        return item
    }

    /// A movie library listing `latest`, whose items also answer on their own.
    static func movies(_ request: PlexRequest, _ latest: [[String: Any]]) -> PlexHTTPResponse {
        switch request.url.path {
        case "/library/sections": return container(["Directory": [["key": "1", "type": "movie"], ["key": "2", "type": "show"]]])
        case "/library/sections/1/all": return container(["Metadata": latest])
        default:
            if let item = latest.first(where: { "/library/metadata/\($0["ratingKey"]!)" == request.url.path }) {
                return container(["Metadata": [item]])
            }
            return json([:], status: request.method == .put ? 200 : 404)
        }
    }

    static func writes(_ transport: FakeTransport) async -> [String] {
        await transport.requests.filter { $0.method == .put }.map(\.url.path)
    }

    @Test func aKeySeerrGivesOpensWithoutLooking() async throws {
        let (library, transport) = Self.library { _ in container(["Metadata": [["ratingKey": "9", "type": "movie"]]]) }
        let found = await SeerrPlexFinder().find(.movie, tmdbID: 603, link: .item(ratingKey: "9"), in: library)
        #expect(found.item?.ratingKey == "9")
        #expect(await transport.requests(to: "/library/sections").isEmpty)
    }

    @Test func aTitleOnlyIn4KLinksItsOwnKey() async throws {
        let (client, _) = SeerrTests.client(session: "connect.sid=x") { _, _ in
            json([
                "id": 603, "title": "Film",
                "mediaInfo": [
                    "status": 1, "status4k": 5, "ratingKey4k": "44",
                    "mediaUrl4k": "https://app.plex.tv/desktop#!/server/machine-1/details?key=%2Flibrary%2Fmetadata%2F44",
                ],
            ])
        }
        let media = try #require(try await client.details(.movie, tmdbID: 603).title.media)
        #expect(media.isAvailable && media.plexLink(serverID: "machine-1") == .item(ratingKey: "44"))
    }

    @Test func withoutAKeyTheLatestAdditionsAreSearchedByID() async throws {
        let (library, transport) = Self.library { request in
            Self.movies(request, [Self.film("1", tmdb: 1), Self.film("2", tmdb: 603)])
        }
        let found = await SeerrPlexFinder().find(.movie, tmdbID: 603, link: nil, in: library)
        #expect(found.item?.ratingKey == "2")
        let list = try #require(await transport.requests(to: "/library/sections/1/all").first)
        #expect(list.url.query("sort") == "addedAt:desc" && list.url.query("includeGuids") == "1" && list.url.query("type") == "1")
        #expect(list.headers[PlexHeader.containerSize] == "40")
        #expect(await Self.writes(transport).isEmpty)
    }

    @Test func aStaleKeyFallsBackToTheLatestAdditions() async {
        let (library, _) = Self.library { Self.movies($0, [Self.film("2", tmdb: 603)]) }
        let found = await SeerrPlexFinder().find(.movie, tmdbID: 603, link: .item(ratingKey: "77"), in: library)
        #expect(found.item?.ratingKey == "2")
    }

    @Test func anUnfinishedRecordIsFoundByItsFolderAndRefreshedOnce() async {
        let (library, transport) = Self.library { Self.movies($0, [Self.film("5", folder: "Film (2026) {tmdb-603}")]) }
        let finder = SeerrPlexFinder()
        for _ in 0..<2 {
            #expect(await finder.find(.movie, tmdbID: 603, link: nil, in: library).item?.ratingKey == "5")
        }
        #expect(await Self.writes(transport) == ["/library/metadata/5/refresh"])
    }

    @Test func anUnmatchedRecordIsMatchedToItsTMDBTitle() async throws {
        let (library, transport) = Self.library { request in
            if request.url.path == "/library/metadata/5/matches" {
                return container(["SearchResult": [["guid": "plex://movie/b", "name": "Film", "year": 2026]]])
            }
            return Self.movies(request, [Self.film("5", guid: "local://5", folder: "Film (2026) {tmdb-603}")])
        }
        _ = await SeerrPlexFinder().find(.movie, tmdbID: 603, link: nil, in: library)
        let search = try #require(await transport.requests(to: "/library/metadata/5/matches").first)
        #expect(search.url.query("title") == "tmdb-603" && search.url.query("agent") == "tv.plex.agents.movie")
        let match = try #require(await transport.requests(to: "/library/metadata/5/match").first)
        #expect(match.method == .put && match.url.query("guid") == "plex://movie/b" && match.url.query("name") == "Film")
    }

    @Test func someoneElsesServerIsOnlyRead() async {
        let (library, transport) = Self.library(owned: false) {
            Self.movies($0, [Self.film("5", folder: "Film (2026) {tmdb-603}")])
        }
        #expect(await SeerrPlexFinder().find(.movie, tmdbID: 603, link: nil, in: library).item?.ratingKey == "5")
        #expect(await Self.writes(transport).isEmpty)
    }

    @Test func aShowIsFoundByTheFolderOfItsLatestEpisodes() async {
        let (library, _) = Self.library { request in
            switch request.url.path {
            case "/library/sections": return container(["Directory": [["key": "2", "type": "show"]]])
            case "/library/sections/2/all":
                guard request.url.query("type") == "4" else {
                    return container(["Metadata": [["ratingKey": "30", "type": "show"]]])
                }
                let file = "/tv/Show {tmdb-1399}/Season 01/Show S01E01.mkv"
                return container(["Metadata": [
                    ["ratingKey": "31", "type": "episode", "grandparentRatingKey": "30", "Media": [["Part": [["file": file]]]]],
                ]])
            case "/library/metadata/30": return container(["Metadata": [["ratingKey": "30", "type": "show", "Guid": [["id": "tvdb://1"]]]]])
            default: return json([:], status: 404)
            }
        }
        #expect(await SeerrPlexFinder().find(.tv, tmdbID: 1399, link: nil, in: library).item?.ratingKey == "30")
    }

    @Test func aTitleNotThereIsLookedForAtMostEveryTwentySeconds() async {
        let (library, transport) = Self.library { Self.movies($0, [Self.film("1", tmdb: 1)]) }
        let clock = Clock()
        let finder = clock.finder
        let looks = { await transport.requests(to: "/library/sections/1/all").count }
        #expect(await finder.find(.movie, tmdbID: 603, link: nil, in: library) == .waiting(retryAfter: .seconds(20)))
        clock.advance(.seconds(5))
        #expect(await finder.find(.movie, tmdbID: 603, link: nil, in: library) == .waiting(retryAfter: .seconds(15)))
        #expect(await looks() == 1)
        clock.advance(.seconds(15))
        #expect(await finder.find(.movie, tmdbID: 603, link: nil, in: library) == .waiting(retryAfter: .seconds(20)))
        #expect(await looks() == 2)
    }

    @Test func onlyAFilmWithoutAGuidListTakesItsIDFromTheFolder() async throws {
        let folder = "Film (2026) {tmdb-603}"
        let (library, _) = Self.library { request in
            switch request.url.path {
            case "/library/metadata/1": container(["Metadata": [Self.film("1", folder: folder)]])
            case "/library/metadata/2": container(["Metadata": [Self.film("2", tmdb: 7, folder: folder)]])
            default: container(["Metadata": [["ratingKey": "3", "type": "show"]]])
            }
        }
        #expect(try await library.externalIDs("1") == ["tmdb://603"])
        #expect(try await library.externalIDs("2") == ["imdb://tt1", "tmdb://7"])
        #expect(try await library.externalIDs("3").isEmpty)
    }
}
