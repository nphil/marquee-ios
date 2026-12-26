import Foundation
import Testing
@testable import MarqueeCore

private let seerrConfig = SeerrConfig(address: URL(string: "http://seerr.test:5055")!, auth: .apiKey("key"))
private let today = Date(timeIntervalSince1970: 1_790_000_000) // 2026

private func movie(_ id: Int, votes: Int = 500, poster: String? = "/p.jpg", genres: [Int] = [53], status: Int? = nil) -> [String: Any] {
    var entry: [String: Any] = [
        "id": id, "mediaType": "movie", "title": "Film \(id)", "voteCount": votes, "genreIds": genres, "releaseDate": "2001-05-05",
    ]
    if let poster { entry["posterPath"] = poster }
    if let status { entry["mediaInfo"] = ["status": status] }
    return entry
}

private func tag(_ key: String, _ title: String) throws -> PlexDirectory {
    try decode(PlexDirectory.self, ["key": key, "title": title])
}

private struct Scores: ScoreProvider {
    let known: [Int: TitleScores]
    func scores(_ kind: SeerrMediaKind, tmdbIDs: [Int]) async throws -> [Int: TitleScores] { known.filter { tmdbIDs.contains($0.key) } }
}

private func seerr(_ results: [[String: Any]], totalPages: Int = 1) -> (FakeTransport, SeerrClient) {
    let response = json(["page": 1, "totalPages": totalPages, "results": results])
    let transport = FakeTransport { _, _ in response }
    return (transport, SeerrClient(config: seerrConfig, transport: transport))
}

struct DiscoverRefineTests {
    @Test func asksTMDBToFilterEverythingItCan() async throws {
        let (transport, client) = seerr([])
        var filter = DiscoverFilter(kind: .movie, genres: [35, 53], years: YearRange(from: 1990, to: 1999))
        filter.setMinimum(7, .tmdb)
        filter.language = "fr"
        filter.length = .short
        _ = try await client.discover(filter, sort: .topRated, page: 2, today: today)

        let url = try #require(await transport.requests.first?.url)
        #expect(url.path == "/api/v1/discover/movies")
        #expect(url.query("page") == "2")
        #expect(url.query("sortBy") == "vote_average.desc")
        #expect(url.query("genre") == "35|53")
        #expect(url.query("primaryReleaseDateGte") == "1990-01-01")
        #expect(url.query("primaryReleaseDateLte") == "1999-12-31")
        #expect(url.query("voteAverageGte") == "7.0")
        #expect(url.query("language") == "fr")
        #expect(url.query("voteCountGte") == "200")
        #expect(url.query("withRuntimeGte") == "70")
        #expect(url.query("withRuntimeLte") == "90")
    }

    @Test func upcomingMeansReleasedFromTodayOnWithoutTheRealFilmFloors() async throws {
        let (transport, client) = seerr([])
        var filter = DiscoverFilter(kind: .movie, streaming: SeerrStreaming(provider: 8, region: "GB", name: "Netflix"), upcoming: true)
        _ = try await client.discover(filter, sort: .newest, today: today)
        let url = try #require(await transport.requests.last?.url)
        #expect(url.query("primaryReleaseDateGte") == "2026-09-21" && url.query("primaryReleaseDateLte") == nil)
        #expect(url.query("voteCountGte") == nil && url.query("withRuntimeGte") == nil)
        #expect(url.query("watchRegion") == "GB" && url.query("watchProviders") == "8")
        filter = DiscoverFilter(kind: .tv, years: .decade(2020), upcoming: true)
        _ = try await client.discover(filter, today: today)
        let series = try #require(await transport.requests.last?.url)
        #expect(series.query("firstAirDateGte") == "2026-09-21" && series.query("firstAirDateLte") == "2029-12-31")
    }

    /// Seerr refuses a bare `,` or `|` in a list value, so the string it receives is what counts.
    @Test func sendsListValuesPercentEncoded() async throws {
        let (transport, client) = seerr([])
        var filter = DiscoverFilter(kind: .movie, genres: [35, 10751], themes: [.heist])
        _ = try await client.discover(filter, today: today)
        filter.themes.append(.christmas)
        _ = try await client.discover(filter, today: today)
        let sent = await transport.requests.map(\.url.absoluteString)
        #expect(sent[0].contains("genre=35%7C10751") && sent[0].contains("keywords=10051%7C9728%7C10453%7C15363"))
        #expect(sent[1].contains("keywords=10051%2C207317"))
    }

    @Test func dropsTitlesInAnExcludedGenreUnlessThatGenreIsAskedFor() async throws {
        let (_, client) = seerr([movie(1, genres: [35]), movie(2, genres: [35, 80])])
        var filter = DiscoverFilter(kind: .movie, genres: [35], excludedGenres: [80])
        #expect(try await client.discover(filter, today: today).titles.map(\.tmdbID) == [1])
        filter.genres.append(80)
        #expect(try await client.discover(filter, today: today).titles.map(\.tmdbID) == [1, 2])
    }

    @Test func realFilmsOnlySetsNoVoteFloorOnSeries() async throws {
        let (transport, client) = seerr([])
        _ = try await client.discover(DiscoverFilter(kind: .tv), today: today)
        let url = try #require(await transport.requests.first?.url)
        #expect(url.query("voteCountGte") == nil && url.query("withRuntimeGte") == nil)
    }

    @Test func oneThemeTakesItsRelatedOnesAndSeveralMustAllMatch() throws {
        var filter = DiscoverFilter(kind: .movie, themes: [.heist])
        #expect(filter.keywordParameter == "10051|9728|10453|15363")
        filter.themes.append(.christmas)
        #expect(filter.keywordParameter == "10051,207317")
    }

    @Test func fallsBackToTheThemeAloneWhenSeerrRefusesTheAnyOfList() async throws {
        let transport = FakeTransport { request, _ in
            request.url.query("keywords")?.contains("|") == true
                ? json(["message": "Unable to retrieve popular movies."], status: 500)
                : json(["page": 1, "totalPages": 1, "results": [movie(1)]])
        }
        let page = try await SeerrClient(config: seerrConfig, transport: transport).discover(DiscoverFilter(kind: .movie, themes: [.heist]))
        #expect(page.titles.map(\.tmdbID) == [1])
        #expect(await transport.requests.last?.url.query("keywords") == "10051")
    }

    @Test func dropsOwnedPosterlessTVMoviesAndHiddenTitles() async throws {
        let (_, client) = seerr([
            movie(1), movie(2, status: 5), movie(3, poster: nil), movie(4, genres: [10770]), movie(5, votes: 10), movie(6),
        ])
        let filter = DiscoverFilter(kind: .movie)
        let page = try await client.discover(filter, hiding: { $0.tmdbID == 6 }, today: today)
        #expect(page.titles.map(\.tmdbID) == [1])
        var all = filter
        all.realFilmsOnly = false
        #expect(try await client.discover(all, today: today).titles.map(\.tmdbID) == [1, 4, 5, 6])
    }

    @Test func appliesAnMDBListFloorAndLeavesUnscoredTitlesOut() async throws {
        let (transport, client) = seerr([movie(1), movie(2), movie(3)])
        var filter = DiscoverFilter(kind: .movie, ratings: [RatingFloor(source: .imdb, minimum: 7)])
        let scores = Scores(known: [1: TitleScores(imdb: 7.0), 2: TitleScores(imdb: 6.9)])
        #expect(try await client.discover(filter, scores: scores, today: today).titles.map(\.tmdbID) == [1])
        #expect(await transport.requests.first?.url.query("voteAverageGte") == nil)

        filter.setMinimum(60, .rottenAudience)
        let both = Scores(known: [1: TitleScores(imdb: 8, rottenAudience: 59), 3: TitleScores(imdb: 8, rottenAudience: 60)])
        #expect(try await client.discover(filter, scores: both, today: today).titles.map(\.tmdbID) == [3])
        await #expect(throws: DiscoverError.ratingSourceOff) { try await client.discover(filter) }
        #expect(await transport.requests.count == 2)
    }

    @MainActor @Test func countsExactlyOnlyOnceEveryPageWasRead() async throws {
        let transport = FakeTransport { request, _ in
            let page = Int(request.url.query("page") ?? "1") ?? 1
            return json(["page": page, "totalPages": 2, "results": [movie(page)]])
        }
        let client = SeerrClient(config: seerrConfig, transport: transport)
        let pager = SeerrPager()
        #expect(pager.count == nil)
        await pager.reload { try await client.discover(DiscoverFilter(kind: .movie), page: $0) }
        #expect(pager.count == .atLeast(1))
        await pager.loadMore()
        #expect(pager.count == .exact(2))
    }

    @Test func narrowsALibraryByWhatPlexCanFilter() throws {
        var filter = DiscoverFilter(kind: .movie, genres: [878], years: YearRange(from: 1990, to: 1999), themes: [.heist])
        filter.setMinimum(7, .tmdb)
        filter.language = "fr"
        filter.length = .medium
        let narrowing = filter.narrowing(
            SectionQuery(type: .movie),
            genres: [try tag("12", "Science Fiction"), try tag("13", "Drama")],
            languages: [try tag("fre", "French")])
        let items = Dictionary(uniqueKeysWithValues: narrowing.query.queryItems.map { ($0.name, $0.value) })
        #expect(items["genre"] == "12")
        #expect(items["year>>"] == "1989")
        #expect(items["year<<"] == "2000")
        #expect(items["audienceRating>>"] == "6.9")
        #expect(items["audioLanguage"] == "fre")
        #expect(items["duration>>"] == "5459999")
        #expect(items["duration<<"] == "7260000")
        #expect(items["unwatched"] == "1")
        #expect(narrowing.unapplied == [.themes])
        #expect(narrowing.applied == [.genres, .years, .rating, .language, .length])
        #expect(!narrowing.matchesNothing)
    }

    @Test func saysWhenNothingInTheLibraryCanMatchAndWhatItCannotFilter() throws {
        let filter = DiscoverFilter(kind: .tv, genres: [10762], ratings: [RatingFloor(source: .imdb, minimum: 7)], length: .short)
        let narrowing = filter.narrowing(SectionQuery(type: .show), genres: [try tag("1", "Drama")])
        #expect(narrowing.matchesNothing)
        #expect(narrowing.unapplied == [.rating])
        #expect(!narrowing.query.queryItems.contains { $0.name.hasPrefix("duration") || $0.name.hasPrefix("audienceRating") })
    }

    @Test func readsTheLibrarysGenresOnlyWhenAsked() async throws {
        let (library, transport) = PlexLibraryTests.library { _ in container(["Directory": [["key": "7", "title": "Comedy"]]]) }
        _ = try await library.narrowing(in: "1", base: SectionQuery(type: .movie), by: DiscoverFilter(kind: .movie, themes: [.heist]))
        #expect(await transport.requests.isEmpty)
        let narrowed = try await library.narrowing(in: "1", base: SectionQuery(type: .movie), by: DiscoverFilter(kind: .movie, genres: [35]))
        #expect(narrowed.query.queryItems.contains(URLQueryItem(name: "genre", value: "7")))
    }
}
