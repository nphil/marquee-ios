import Foundation
import Testing
@testable import MarqueeCore

struct SeerrThemesTests {
    static func pairs(_ items: [URLQueryItem]) -> [String] { items.map { "\($0.name)=\($0.value ?? "")" } }

    static func client(_ answer: @escaping @Sendable (PlexRequest) -> PlexHTTPResponse) -> (SeerrClient, FakeTransport) {
        SeerrTests.client(.apiKey(String(repeating: "k", count: 20))) { request, _ in answer(request) }
    }

    // MARK: Real films and themes in the query

    @Test func realFilmsRaiseTheVoteAndRuntimeFloorsOfFilmsOnly() {
        let films = SeerrBrowseQuery(kind: .movie, realFilms: true)
        #expect(Self.pairs(films.queryItems(page: 1)) == ["page=1", "sortBy=popularity.desc", "voteCountGte=200", "withRuntimeGte=70"])
        let longer = SeerrBrowseQuery(kind: .movie, runtime: .long, realFilms: true)
        #expect(Self.pairs(longer.queryItems(page: 1)).contains("withRuntimeGte=121"))
        let shorter = SeerrBrowseQuery(kind: .movie, runtime: .short, realFilms: true)
        #expect(Self.pairs(shorter.queryItems(page: 1)).suffix(2) == ["withRuntimeGte=70", "withRuntimeLte=89"])
        let shows = SeerrBrowseQuery(kind: .tv, realFilms: true)
        #expect(Self.pairs(shows.queryItems(page: 1)) == ["page=1", "sortBy=popularity.desc"])
        #expect(Self.pairs(SeerrBrowseQuery(kind: .movie).queryItems(page: 1)) == ["page=1", "sortBy=popularity.desc"])
    }

    @Test func aLoneThemeMeansAnyOfItsRelatedOnesAndSeveralMeanAll() {
        func keywords(_ ids: [Int], _ kind: SeerrMediaKind = .movie) -> String? {
            SeerrBrowseQuery(kind: kind, keywords: ids).queryItems(page: 1).first { $0.name == "keywords" }?.value
        }
        #expect(keywords([10051]) == "10051|9728|10453|15363|191845")
        #expect(keywords([207_268]) == "207268|9807")
        #expect(keywords([4379]) == "4379|10854")
        #expect(keywords([9728]) == "9728")
        #expect(keywords([10051, 9728]) == "9728,10051", "several picks are ANDed, sorted, never expanded")
        #expect(keywords([10051], .tv) == "10051", "a show's themes are never expanded")
        #expect(keywords([]) == nil)
        let url = PlexURL.make(base: URL(string: "https://s.example.net")!, path: "/x", query: SeerrBrowseQuery(kind: .movie, keywords: [4379]).queryItems(page: 1))
        #expect(url?.query("keywords") == "4379|10854")
    }

    @Test func typedYearsAndTenthsAndTheVoteSortFillTheRestOfTheQuery() {
        let q = SeerrBrowseQuery(kind: .movie, mostVoted: true, fromYear: 1990, minScoreTenths: 75)
        #expect(Self.pairs(q.queryItems(page: 2)) == [
            "page=2", "sortBy=vote_count.desc", "primaryReleaseDateGte=1990-01-01", "primaryReleaseDateLte=9999-12-31",
            "voteAverageGte=7.5", "voteCountGte=100",
        ])
        let show = SeerrBrowseQuery(kind: .tv, toYear: 1999, minScoreTenths: 60)
        #expect(Self.pairs(show.queryItems(page: 1)).suffix(4) == ["firstAirDateGte=1800-01-01", "firstAirDateLte=1999-12-31", "voteAverageGte=6.0", "voteCountGte=100"])
        #expect(SeerrBrowseQuery(kind: .movie, keywords: [1]).hasMenuFilters)
    }

    // MARK: Moods

    @Test func thirteenMoodsStandEachUnderOneOfEightFamilies() {
        #expect(SeerrMoods.moods.count == 13 && SeerrMoods.families.count == 8 && SeerrMoods.themeCount == 49)
        let ids = SeerrMoods.families.flatMap(\.themes).map(\.id)
        #expect(Set(ids).count == ids.count, "no theme is listed twice")
        for mood in SeerrMoods.moods {
            #expect(SeerrMoods.family(of: mood) != nil, "\(mood.id)")
        }
        let counts = SeerrMoods.families.map { SeerrMoods.moods(in: $0).count }
        #expect(counts.reduce(0, +) == 13)
        #expect(SeerrMoods.moods(in: SeerrMoods.families[0]).map(\.id) == ["caper", "heist", "noir", "whodunit", "spy"])
        #expect(SeerrMoods.themeName(207_268) == "Neo-noir" && SeerrMoods.themeName(1) == nil)
    }

    @Test func aMoodOpensARealFilmsBrowseAndAShowDropsItsGenre() {
        let heist = SeerrMoods.moods[1]
        #expect(heist.genre == 53 && heist.genreName == "Thriller")
        #expect(Self.pairs(heist.query(.movie).queryItems(page: 1)).contains("genre=53"))
        #expect(Self.pairs(heist.query(.movie).queryItems(page: 1)).contains("voteCountGte=200"))
        let show = Self.pairs(heist.query(.tv).queryItems(page: 1))
        #expect(!show.contains { $0.hasPrefix("genre=") || $0.hasPrefix("voteCountGte") } && show.contains("keywords=10051"))
    }

    @Test func realFilmsRuleDropsTVMoviesAndThinVotes() {
        func film(votes: Int, genres: [Int] = [18]) -> SeerrTitle { SeerrTitle(kind: .movie, tmdbID: 1, name: "A", voteCount: votes, genreIDs: genres) }
        #expect(SeerrMoods.isReal(film(votes: 200)) && !SeerrMoods.isReal(film(votes: 199)))
        #expect(!SeerrMoods.isReal(film(votes: 900, genres: [18, 10770])))
        #expect(SeerrMoods.isReal(film(votes: 900), runtime: 70) && !SeerrMoods.isReal(film(votes: 900), runtime: 69))
        #expect(SeerrMoods.isReal(SeerrTitle(kind: .tv, tmdbID: 2, name: "B")))
        #expect(SeerrMoods.hidingTVMovies([film(votes: 1, genres: [10770]), film(votes: 1)]).count == 1)
    }

    // MARK: Client

    @Test func aTitleCarriesItsScoreVotesAndGenresAndADetailItsKeywords() async throws {
        let keywords = (1...15).map { ["id": $0, "name": "k\($0)"] } + [["id": 99, "name": "  "]]
        let answer = json(["id": 5, "title": "A", "voteAverage": 7.76, "voteCount": 4321, "genreIds": [18, 10770], "keywords": keywords])
        let (client, _) = Self.client { _ in answer }
        let details = try await client.details(.movie, tmdbID: 5)
        #expect(details.title.ratingTenths == 78 && details.title.voteCount == 4321 && details.title.isTVMovie)
        #expect(details.keywords.count == 12 && details.keywords[0] == SeerrKeyword(id: 1, name: "k1"))
        let bare = SeerrTitle(kind: .tv, tmdbID: 2, name: "B")
        #expect(bare.ratingTenths == 0 && bare.voteCount == 0 && !bare.isTVMovie)
    }

    @Test func aKeywordSearchPagesWithTMDBsOwnFieldsAndDropsBrokenEntries() async throws {
        let (client, transport) = Self.client { _ in
            json(["page": 2, "total_pages": 900, "results": [["id": 18, "name": "sea"], ["id": 0, "name": "zero"], ["id": 4, "name": " "], ["id": 5, "name": "a\u{0}b"]]])
        }
        let page = try await client.keywords(" sea & sand ", page: 2)
        #expect(page.keywords == [SeerrKeyword(id: 18, name: "sea")] && page.page == 2 && page.totalPages == 500 && page.hasMore)
        let request = try #require(await transport.requests(to: "/api/v1/search/keyword").first)
        #expect(request.url.query("query") == "sea & sand" && request.url.query("page") == "2")
        #expect(try await client.keywords("  ").keywords.isEmpty)
        #expect(await transport.requests.count == 1, "an empty search asks nothing")
    }

    @Test func aPersonReadsFromSeerrsFieldsAndAgeAtDeathCountsWholeYears() async throws {
        let (client, _) = Self.client { request in
            request.url.path.hasSuffix("/6384")
                ? json(["id": 6384, "name": "Keanu Reeves", "birthday": "1964-09-02", "deathday": NSNull(), "placeOfBirth": "Beirut, Lebanon",
                        "knownForDepartment": "Acting", "profilePath": "/abc.jpg", "alsoKnownAs": ["", "キアヌ"], "biography": "  Canadian actor.\n"])
                : json(["id": 0, "name": ""])
        }
        let person = try await client.person(id: 6384)
        #expect(person.name == "Keanu Reeves" && person.birthday == "1964-09-02" && person.deathday == "" && person.profilePath == "/abc.jpg")
        #expect(person.alsoKnownAs == ["キアヌ"] && person.biography == "Canadian actor." && person.ageAtDeath == nil)
        await #expect(throws: SeerrError.notFound) { try await client.person(id: 1) }

        func age(_ born: String, _ died: String) -> Int? { SeerrPerson(id: 1, name: "x", birthday: born, deathday: died).ageAtDeath }
        #expect(age("1930-05-31", "2022-05-30") == 91 && age("1930-05-31", "2022-05-31") == 92)
        #expect(age("1930-05", "2022-05-31") == nil && age("2022-05-31", "1930-05-31") == nil)
    }

    static func credit(_ kind: String, _ id: Int, _ votes: Int, _ extra: [String: Any] = [:]) -> [String: Any] {
        ["id": id, "mediaType": kind, "voteCount": votes, "posterPath": "/p.jpg", "title": "Movie \(id)", "name": "Show \(id)",
         "releaseDate": "2001-03-01", "firstAirDate": "2011-01-01"].merging(extra) { $1 }
    }

    @Test func creditsMergePerTitleAndListTheBestKnownFirst() async throws {
        let held: [String: Any] = ["status": 5, "ratingKey": "22192"]
        let body: [String: Any] = [
            "cast": [
                Self.credit("movie", 1, 50, ["character": "Neo", "mediaInfo": held]),
                Self.credit("tv", 2, 900, ["character": ""]),
                Self.credit("movie", 3, 5, ["character": "Self", "genreIds": [10767]]),
                Self.credit("movie", 4, 700, ["character": "Host", "posterPath": NSNull()]),
                Self.credit("movie", 5, 700, ["character": "Duke"]),
                ["id": 8, "mediaType": "person", "name": "Not a title"],
            ],
            "crew": [
                Self.credit("movie", 1, 50, ["job": "Director", "mediaInfo": held]),
                Self.credit("movie", 1, 50, ["job": "Screenplay"]), Self.credit("movie", 1, 50, ["job": "Story"]),
                Self.credit("movie", 6, 60, ["job": "Gaffer"]), Self.credit("tv", 7, 60, ["job": "Creator"]),
            ],
        ]
        let answer = json(body)
        let (client, transport) = Self.client { _ in answer }
        let credits = try await client.credits(personID: 6384)
        #expect(credits.map(\.id) == ["tv/2", "movie/5", "tv/7", "movie/1"])
        #expect(credits[3].jobs == [.played("Neo"), .director, .writer] && credits[3].isInPlex)
        #expect(credits[0].jobs.isEmpty && credits[2].jobs == [.creator] && credits[2].title.year == 2011)
        #expect(await transport.requests(to: "/api/v1/person/6384/combined_credits").count == 1)

        let heldNoPoster: [String: Any] = ["cast": [Self.credit("movie", 1, 0, ["posterPath": NSNull(), "mediaInfo": held])], "crew": []]
        let keptAnswer = json(heldNoPoster)
        let (kept, _) = Self.client { _ in keptAnswer }
        #expect(try await kept.credits(personID: 1).count == 1, "a title Plex holds stays without a poster")
    }
}
