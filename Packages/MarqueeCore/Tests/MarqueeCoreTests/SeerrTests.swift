import Foundation
import Synchronization
import Testing
@testable import MarqueeCore

struct SeerrTests {
    static let address = URL(string: "https://seerr.example.net")!
    static var me: [String: Any] { ["id": 7, "displayName": "Nphil", "permissions": 32] }

    static func client(
        _ auth: SeerrConfig.Auth = .plex, token: String? = "plex-token", session: String? = nil,
        onSession: @escaping @Sendable (String) -> Void = { _ in },
        _ answer: @escaping @Sendable (PlexRequest, [PlexRequest]) -> PlexHTTPResponse
    ) -> (SeerrClient, FakeTransport) {
        let transport = FakeTransport { request, earlier in answer(request, earlier) }
        let config = SeerrConfig(address: address, auth: auth)
        return (SeerrClient(config: config, transport: transport, plexToken: token, session: session, onSession: onSession), transport)
    }

    static func signedIn(_ response: PlexHTTPResponse = json(me)) -> PlexHTTPResponse {
        var response = response
        response.headers = ["Set-Cookie": "connect.sid=s%3Aabc.def; Path=/; Expires=Thu, 10 Dec 2026 10:00:00 GMT; HttpOnly"]
        return response
    }

    static func body(_ request: PlexRequest) -> [String: Any] {
        request.body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
    }

    @Test func parseAcceptsHTTPSAnywhereAndHTTPOnlyAtHome() throws {
        #expect(try SeerrConfig.parse(address: " https://seerr.example.net ", apiKey: nil).get().auth == .plex)
        #expect((try? SeerrConfig.parse(address: "http://192.168.1.71:5055", apiKey: nil).get()) != nil)
        #expect(SeerrConfig.parse(address: "http://seerr.example.net", apiKey: nil) == .failure(.plaintext))
        #expect(SeerrConfig.parse(address: "seerr.example.net", apiKey: nil) == .failure(.scheme))
        let key = "MTczMDAwMDAwMDAwMGQ0ZjI5YjM0LTAwMDAtNDAwMC04MDAwLTAwMDAwMDAwMDAwMA=="
        #expect(try SeerrConfig.parse(address: "https://seerr.example.net", apiKey: " \(key) ").get().auth == .apiKey(key))
        #expect(SeerrConfig.parse(address: "https://seerr.example.net", apiKey: "short") == .failure(.key))
    }

    @Test func plexSignInPostsTheTokenAndSendsSeerrsCookieAfter() async throws {
        let kept = Mutex<String?>(nil)
        let (client, transport) = Self.client(onSession: { header in kept.withLock { $0 = header } }) { request, _ in
            request.url.path == "/api/v1/auth/plex" ? Self.signedIn() : json(["results": []])
        }
        #expect(try await client.me() == SeerrUser(id: 7, name: "Nphil", permissions: .request))
        _ = try await client.discover(.trending)
        let signIn = try #require(await transport.requests(to: "/api/v1/auth/plex").first)
        #expect(signIn.method == .post && Self.body(signIn)["authToken"] as? String == "plex-token")
        #expect(signIn.restrictToOrigin)
        let discover = try #require(await transport.requests(to: "/api/v1/discover/trending").first)
        #expect(discover.headers["Cookie"] == "connect.sid=s%3Aabc.def")
        #expect(discover.restrictToOrigin)
        #expect(kept.withLock { $0 } == "connect.sid=s%3Aabc.def")
    }

    @Test func redirectsStayOnTheOriginalOrigin() {
        let origin = URL(string: "https://seerr.example.net/path")!
        #expect(OriginRedirectDelegate.sameOrigin(origin, URL(string: "https://SEERR.example.net:443/other")!))
        #expect(!OriginRedirectDelegate.sameOrigin(origin, URL(string: "http://seerr.example.net/other")!))
        #expect(!OriginRedirectDelegate.sameOrigin(origin, URL(string: "https://other.example.net/other")!))
        #expect(!OriginRedirectDelegate.sameOrigin(origin, URL(string: "https://seerr.example.net:8443/other")!))
    }

    @Test func plexSignInNamesTheRefusal() async {
        await #expect(throws: SeerrError.plexAccountNotAllowed) {
            try await Self.client { _, _ in json(["message": "Access denied."], status: 403) }.0.signIn()
        }
        await #expect(throws: SeerrError.plexSignInFailed) {
            try await Self.client { _, _ in json(["message": "Unable to authenticate."], status: 500) }.0.signIn()
        }
        await #expect(throws: SeerrError.notSignedIn) { try await Self.client(token: nil) { _, _ in json(Self.me) }.0.signIn() }
        // A 200 without a session cookie leaves nothing to sign the next request with.
        await #expect(throws: SeerrError.notSeerr) { try await Self.client { _, _ in json(Self.me) }.0.signIn() }
    }

    @Test func aLapsedSessionSignsInAgainOnce() async throws {
        let (client, transport) = Self.client(session: "connect.sid=old") { request, earlier in
            if request.url.path == "/api/v1/auth/plex" { return Self.signedIn() }
            return earlier.contains { $0.url.path == "/api/v1/auth/plex" } ? json(["results": []]) : json([:], status: 403)
        }
        #expect(try await client.discover(.popularMovies).isEmpty)
        #expect(await transport.requests(to: "/api/v1/auth/plex").count == 1)
        #expect(await transport.requests(to: "/api/v1/discover/movies").last?.headers["Cookie"] == "connect.sid=s%3Aabc.def")

        let (refused, _) = Self.client(session: "connect.sid=old") { request, _ in
            request.url.path == "/api/v1/auth/plex" ? Self.signedIn() : json([:], status: 403)
        }
        await #expect(throws: SeerrError.notAllowed) { try await refused.discover(.trending) }
    }

    @Test func apiKeyGoesInItsHeader() async throws {
        let (client, transport) = Self.client(.apiKey("key-0123456789abcdef")) { _, _ in json(Self.me) }
        _ = try await client.signIn()
        #expect(await transport.requests(to: "/api/v1/auth/me").first?.headers["X-Api-Key"] == "key-0123456789abcdef")
        await #expect(throws: SeerrError.badKey) {
            try await Self.client(.apiKey("key-0123456789abcdef")) { _, _ in json([:], status: 403) }.0.signIn()
        }
    }

    @Test func csrfCookiesComeBackWithTheTokenHeaderButAreNotKept() async throws {
        let kept = Mutex<String?>(nil)
        let (client, transport) = Self.client(onSession: { header in kept.withLock { $0 = header } }) { request, _ in
            switch request.url.path {
            case "/api/v1/status":
                var response = json(["version": "3.0.1"])
                response.headers = ["set-cookie": "_csrf=sec; Path=/; HttpOnly, XSRF-TOKEN=tok%2B1; Path=/"]
                return response
            case "/api/v1/auth/plex": return Self.signedIn()
            default: return json([:], status: 404)
            }
        }
        #expect(try await client.version() == "3.0.1")
        _ = try await client.signIn()
        let signIn = try #require(await transport.requests(to: "/api/v1/auth/plex").first)
        #expect(signIn.headers["Cookie"] == "XSRF-TOKEN=tok%2B1; _csrf=sec")
        #expect(signIn.headers["X-XSRF-TOKEN"] == "tok+1")
        #expect(kept.withLock { $0 } == "connect.sid=s%3Aabc.def")
    }

    @Test func versionTellsSeerrFromAnotherServer() async {
        await #expect(throws: SeerrError.notSeerr) { try await Self.client { _, _ in json([:], status: 404) }.0.version() }
        await #expect(throws: SeerrError.notSeerr) {
            try await Self.client { _, _ in PlexHTTPResponse(status: 200, body: Data("<html>".utf8)) }.0.version()
        }
        await #expect(throws: SeerrError.unreachable) {
            try await SeerrClient(config: SeerrConfig(address: Self.address, auth: .plex), transport: FakeTransport { _, _ in
                throw NetworkFailure.cannotConnect
            }).version()
        }
    }

    @Test func discoverReadsTitlesAndLeavesPeopleOut() async throws {
        let (client, transport) = Self.client(session: "connect.sid=x") { _, _ in
            json(["page": 1, "results": [
                ["id": 603, "mediaType": "movie", "title": "The Matrix", "releaseDate": "1999-03-30", "posterPath": "/m.jpg",
                 "mediaInfo": ["status": 3, "downloadStatus": [["title": "x"]]]],
                ["id": 1399, "mediaType": "tv", "name": "Game of Thrones", "firstAirDate": "2011-04-17", "posterPath": "/g.jpg"],
                ["id": 287, "mediaType": "person", "name": "Brad Pitt"],
            ]])
        }
        let titles = try await client.search("the matrix")
        #expect(titles.map(\.id) == ["movie/603", "tv/1399"])
        #expect(titles[0].year == 1999 && titles[0].posterPath == "/m.jpg" && titles[0].badge == .processing)
        #expect(titles[1].name == "Game of Thrones" && titles[1].badge == nil)
        #expect(await transport.requests.first?.url.query == "query=the%20matrix&page=1")
    }

    // MARK: Browse

    static let noon = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 12))!

    static func pairs(_ items: [URLQueryItem]) -> [String] {
        items.map { "\($0.name)=\($0.value ?? "")" }
    }

    @Test func browseSendsEveryFilterToTheMoviesEndpointAndReadsHowFarTheListGoes() async throws {
        let query = SeerrBrowseQuery(
            kind: .movie, genre: 28, sort: .rating, era: .y2010s, language: "ja", minRating: 7, runtime: .medium,
            streaming: SeerrStreaming(provider: 8, region: "GB")
        )
        let (client, transport) = Self.client(session: "connect.sid=x") { _, _ in
            // The entry names no media type; the list's kind stands in.
            json(["page": 2, "totalPages": 5, "results": [["id": 603, "title": "The Matrix", "releaseDate": "1999-03-30", "posterPath": "/m.jpg"]]])
        }
        let page = try await client.browse(.discover(query), page: 2)
        #expect(page.titles.map(\.id) == ["movie/603"] && page.page == 2 && page.totalPages == 5 && page.hasMore)
        let sent = try #require(await transport.requests(to: "/api/v1/discover/movies").first)
        #expect(sent.url.query == "page=2&sortBy=vote_average.desc&genre=28&language=ja&primaryReleaseDateGte=2010-01-01"
            + "&primaryReleaseDateLte=2019-12-31&voteAverageGte=7&voteCountGte=200&withRuntimeGte=90&withRuntimeLte=120"
            + "&watchRegion=GB&watchProviders=8")
    }

    @Test func seriesUseTheirOwnEndpointDateAndTitleFields() async throws {
        let query = SeerrBrowseQuery(kind: .tv, sort: .release, reversed: true, era: .before1980, runtime: .short)
        #expect(Self.pairs(query.queryItems(page: 1)) == [
            "page=1", "sortBy=first_air_date.asc", "firstAirDateLte=1979-12-31", "withRuntimeLte=29",
        ])
        #expect(Self.pairs(SeerrBrowseQuery(kind: .tv, sort: .title).queryItems(page: 1)) == ["page=1", "sortBy=original_name.asc"])
        let movieTitles = SeerrBrowseQuery(kind: .movie, sort: .title, reversed: true)
        #expect(Self.pairs(movieTitles.queryItems(page: 1)) == ["page=1", "sortBy=original_title.desc"])

        let (client, transport) = Self.client(session: "connect.sid=x") { _, _ in
            json(["page": 1, "totalPages": 1, "results": [["id": 1399, "name": "Game of Thrones", "firstAirDate": "2011-04-17", "posterPath": "/g.jpg"]]])
        }
        let page = try await client.browse(.discover(query))
        #expect(page.titles.map(\.id) == ["tv/1399"] && !page.hasMore)
        #expect(await transport.requests(to: "/api/v1/discover/tv").count == 1)
    }

    @Test func upcomingMeansReleasedFromTodayOn() {
        let movies = SeerrBrowseQuery(kind: .movie, upcoming: true)
        #expect(Self.pairs(movies.queryItems(page: 1, today: Self.noon)) == [
            "page=1", "sortBy=popularity.desc", "primaryReleaseDateGte=2026-11-10",
        ])
        let series = SeerrBrowseQuery(kind: .tv, upcoming: true, era: .y2020s)
        #expect(Self.pairs(series.queryItems(page: 1, today: Self.noon)).suffix(2) == [
            "firstAirDateGte=2026-11-10", "firstAirDateLte=2029-12-31",
        ])
    }

    @Test func onlyTheViewMenusFiltersCountAsFilters() {
        #expect(!SeerrBrowseQuery(kind: .movie, genre: 28, sort: .rating, reversed: true).hasMenuFilters)
        #expect(SeerrBrowseQuery(kind: .movie, upcoming: true).hasMenuFilters)
        #expect(SeerrBrowseQuery(kind: .tv, runtime: .long).hasMenuFilters)
    }

    @Test func shelvesOpenTheirListInBrowse() {
        #expect(SeerrShelf.trending.feed == .trending)
        #expect(SeerrShelf.popularSeries.feed == .discover(SeerrBrowseQuery(kind: .tv)))
        #expect(SeerrShelf.upcomingMovies.feed == .discover(SeerrBrowseQuery(kind: .movie, upcoming: true)))
    }

    @Test func trendingPagesAndLeavesPeopleOut() async throws {
        let (client, transport) = Self.client(session: "connect.sid=x") { _, _ in
            json(["page": 3, "results": [
                ["id": 603, "mediaType": "movie", "title": "The Matrix", "posterPath": "/m.jpg"], ["id": 287, "mediaType": "person", "name": "Brad Pitt"],
            ]])
        }
        let page = try await client.browse(.trending, page: 3)
        #expect(page.titles.map(\.id) == ["movie/603"])
        // Without a page count the list ends where it is.
        #expect(page.page == 3 && !page.hasMore)
        #expect(await transport.requests(to: "/api/v1/discover/trending").first?.url.query == "page=3")
    }

    // MARK: What Discover leaves out

    static func film(_ id: Int, votes: Int = 900, _ extra: [String: Any] = [:]) -> [String: Any] {
        ["id": id, "mediaType": "movie", "title": "Film \(id)", "posterPath": "/p.jpg", "voteCount": votes,
         "releaseDate": "1999-03-30"].merging(extra) { _, new in new }
    }

    @Test func realFilmsOnlyLeavesOutShortOnVotesTVMoviesAndPosterlessTitles() async throws {
        let answer = json(["results": [
            Self.film(1), Self.film(2, votes: 199), Self.film(3, ["genreIds": [18, 10770]]),
            Self.film(4, ["posterPath": NSNull()]), Self.film(5, votes: 0, ["releaseDate": "2199-01-01"]),
            ["id": 6, "mediaType": "tv", "name": "Small series", "posterPath": "/s.jpg", "voteCount": 3],
        ]])
        let (client, _) = Self.client(session: "connect.sid=x") { _, _ in answer }
        #expect(try await client.discover(.trending).map(\.tmdbID) == [1, 5, 6])
        #expect(try await client.discover(.trending, realFilmsOnly: false).map(\.tmdbID) == [1, 2, 3, 5, 6])
    }

    @Test func searchShowsOnlyWhatPlexDoesNotHave() async throws {
        let (client, transport) = Self.client(session: "connect.sid=x") { request, _ in
            request.url.query?.hasSuffix("page=1") == true
                ? json(["page": 1, "totalPages": 2, "results": [
                    Self.film(1, ["mediaInfo": ["status": 5]]), Self.film(2, ["mediaInfo": ["status": 1, "status4k": 5]]),
                    ["id": 3, "mediaType": "tv", "name": "Some seasons", "posterPath": "/s.jpg", "mediaInfo": ["status": 4]],
                ]])
                // Searched for by name, a barely rated TV movie is found; a title without a poster is not.
                : json(["page": 2, "totalPages": 2, "results": [
                    Self.film(4, ["voteCount": 3, "genreIds": [10770]]), ["id": 5, "mediaType": "movie", "title": "No poster"],
                ]])
        }
        #expect(try await client.search("film").map(\.tmdbID) == [3, 4])
        #expect(await transport.requests(to: "/api/v1/search").count == 2)
    }

    @Test func realFilmFloorsGoToSeerrWhereRuntimeCanBeFiltered() async throws {
        let short = SeerrBrowseQuery(kind: .movie, runtime: .short)
        #expect(Self.pairs(short.queryItems(page: 1, realFilmsOnly: true)).suffix(3) == [
            "voteCountGte=200", "withRuntimeGte=70", "withRuntimeLte=89",
        ])
        for query in [SeerrBrowseQuery(kind: .tv), SeerrBrowseQuery(kind: .movie, upcoming: true)] {
            let names = query.queryItems(page: 1, realFilmsOnly: true).map(\.name)
            #expect(!names.contains("voteCountGte") && !names.contains("withRuntimeGte"))
        }
        let (client, transport) = Self.client(session: "connect.sid=x") { _, _ in json(["results": []]) }
        _ = try await client.discover(.popularMovies)
        _ = try await client.discover(.popularMovies, realFilmsOnly: false)
        let sent = await transport.requests(to: "/api/v1/discover/movies").map(\.url.query)
        #expect(sent == ["page=1&voteCountGte=200&withRuntimeGte=70", "page=1"])
    }

    @Test func genresReadTheirListOncePerKind() async throws {
        let (client, transport) = Self.client(session: "connect.sid=x") { request, _ in
            request.url.path == "/api/v1/genres/tv"
                ? json([["id": 18, "name": "Drama"]])
                : json([["id": 28, "name": "Action"], ["id": 12, "name": "Adventure"], ["name": "No id"]])
        }
        #expect(try await client.genres(.movie) == [SeerrGenre(id: 28, name: "Action"), SeerrGenre(id: 12, name: "Adventure")])
        _ = try await client.genres(.movie)
        #expect(try await client.genres(.tv).map(\.name) == ["Drama"])
        #expect(await transport.requests(to: "/api/v1/genres/movie").count == 1)
    }

    @Test func genreCardsTakeTheFirstBackdropSeerrSends() async throws {
        let (client, transport) = Self.client(session: "connect.sid=x") { _, _ in
            json([["id": 28, "name": "Action", "backdrops": ["/a.jpg", "/b.jpg"]], ["id": 99, "name": "Documentary", "backdrops": []]])
        }
        let cards = try await client.genreCards(.tv)
        #expect(cards == [SeerrGenre(id: 28, name: "Action", backdropPath: "/a.jpg"), SeerrGenre(id: 99, name: "Documentary")])
        #expect(await transport.requests.first?.url.path == "/api/v1/discover/genreslider/tv")
    }

    @Test func languagesAndRegionsAreListedByNameWithoutTheNoLanguageEntry() async throws {
        let (client, transport) = Self.client(session: "connect.sid=x") { request, _ in
            switch request.url.path {
            case "/api/v1/languages":
                json([
                    ["iso_639_1": "ja", "english_name": "Japanese", "name": "日本語"],
                    ["iso_639_1": "xx", "english_name": "No Language", "name": "No Language"],
                    ["iso_639_1": "en", "english_name": "English", "name": "English"],
                ])
            default:
                json([
                    ["iso_3166_1": "GB", "english_name": "United Kingdom", "native_name": "United Kingdom"],
                    ["iso_3166_1": "AU", "english_name": "Australia", "native_name": "Australia"],
                ])
            }
        }
        #expect(try await client.languages().map(\.code) == ["en", "ja"])
        #expect(try await client.languages().first?.name == "English")
        #expect(try await client.watchRegions().map(\.code) == ["AU", "GB"])
        #expect(await transport.requests.count == 2)
    }

    @Test func streamingServicesComeBestKnownFirstAndAreAskedOncePerKindAndRegion() async throws {
        let (client, transport) = Self.client(session: "connect.sid=x") { _, _ in
            json([
                ["id": 8, "name": "Netflix", "displayPriority": 3, "logoPath": "/n.jpg"],
                ["id": 337, "name": "Disney Plus", "displayPriority": 1],
                ["id": 8, "name": "Netflix", "displayPriority": 3],
                ["id": 9, "name": "Prime Video", "displayPriority": 3],
            ])
        }
        #expect(try await client.watchProviders(.movie, region: "GB").map(\.name) == ["Disney Plus", "Netflix", "Prime Video"])
        _ = try await client.watchProviders(.movie, region: "GB")
        _ = try await client.watchProviders(.tv, region: "GB")
        _ = try await client.watchProviders(.movie, region: "US")
        let sent = await transport.requests
        #expect(sent.map(\.url.path) == ["/api/v1/watchproviders/movies", "/api/v1/watchproviders/tv", "/api/v1/watchproviders/movies"])
        #expect(sent.map { $0.url.query("watchRegion") } == ["GB", "GB", "US"])
    }

    @Test func detailsReadSeasonsPlexLinkAndTVDBID() async throws {
        let (client, _) = Self.client(session: "connect.sid=x") { _, _ in
            json([
                "id": 1399, "name": "Game of Thrones", "firstAirDate": "2011-04-17", "tagline": "", "genres": [["name": "Drama"]],
                "externalIds": ["tvdbId": 121_361],
                "relatedVideos": [
                    ["site": "YouTube", "key": "clip0000", "name": "A Clip", "type": "Clip"],
                    ["site": "Vimeo", "key": "12345", "name": "Trailer", "type": "Trailer"],
                    ["site": "YouTube", "key": "tease000", "name": "Teaser", "type": "Teaser"],
                    ["site": "YouTube", "key": "trail000", "name": "Official Trailer", "type": "Trailer"],
                ],
                "seasons": [["seasonNumber": 1, "name": "Season 1", "episodeCount": 10], ["seasonNumber": 0, "name": "Specials"]],
                "mediaInfo": [
                    "status": 4, "ratingKey": "5512",
                    "iOSPlexUrl": "plex://preplay/?metadataKey=%2Flibrary%2Fmetadata%2F5512&server=abc123",
                    "seasons": [["seasonNumber": 1, "status": 5]],
                    "requests": [["id": 4, "status": 1, "is4k": false, "seasons": [["seasonNumber": 2]]]],
                ],
            ])
        }
        let details = try await client.details(.tv, tmdbID: 1399)
        #expect(details.title.kind == .tv && details.tagline == nil && details.genres == ["Drama"] && details.tvdbID == 121_361)
        #expect(details.seasons.map(\.number) == [0, 1])
        #expect(details.trailers == [
            TrailerVideo(youTubeID: "tease000", name: "Teaser", isTeaser: true), TrailerVideo(youTubeID: "trail000", name: "Official Trailer"),
        ])
        let media = try #require(details.title.media)
        #expect(media.status == .partiallyAvailable && media.seasons == [SeerrMedia.Season(number: 1, status: .available)])
        #expect(media.requests.map(\.seasons) == [[2]])
        #expect(media.plexLink(serverID: "abc123") == .item(ratingKey: "5512"))
    }

    @Test func requestPostsTheOrderAndNamesRefusals() async throws {
        let (client, transport) = Self.client(session: "connect.sid=x") { _, _ in
            json(["id": 31, "status": 1, "type": "tv", "is4k": false, "media": ["tmdbId": 1399, "status": 2]], status: 201)
        }
        try await client.request(SeerrOrder(kind: .tv, tmdbID: 1399, tvdbID: 121_361, seasons: [2, 3]))
        let sent = try #require(await transport.requests(to: "/api/v1/request").first)
        let body = Self.body(sent)
        #expect(body["mediaType"] as? String == "tv" && body["mediaId"] as? Int == 1399 && body["tvdbId"] as? Int == 121_361)
        #expect(body["seasons"] as? [Int] == [2, 3] && body["is4k"] as? Bool == false)
        #expect(sent.headers["Content-Type"] == "application/json")

        let movie = SeerrOrder(kind: .movie, tmdbID: 603)
        await #expect(throws: SeerrError.alreadyRequested) {
            try await Self.client(session: "connect.sid=x") { _, _ in json(["message": "Request exists"], status: 409) }.0.request(movie)
        }
        await #expect(throws: SeerrError.alreadyRequested) {
            try await Self.client(session: "connect.sid=x") { _, _ in json(["message": "No seasons"], status: 202) }.0.request(movie)
        }
        await #expect(throws: SeerrError.quotaReached) {
            try await Self.client(.apiKey("key-0123456789abcdef")) { _, _ in
                json(["message": "Movie Quota exceeded."], status: 403)
            }.0.request(movie)
        }
    }

    @Test func myRequestsAskForTheAccountsOwnAndLoadTitles() async throws {
        let (client, transport) = Self.client(session: "connect.sid=x") { request, _ in
            switch request.url.path {
            case "/api/v1/request":
                json(["results": [
                    ["id": 2, "status": 2, "type": "movie", "media": ["tmdbId": 603, "status": 5]],
                    ["id": 1, "status": 3, "type": "tv", "media": ["tmdbId": 1399, "status": 1]],
                ]])
            case "/api/v1/movie/603": json(["id": 603, "title": "The Matrix"])
            default: json([:], status: 500)
            }
        }
        let items = try await client.requests(of: SeerrUser(id: 7, name: "Nphil", permissions: .request))
        #expect(items.map(\.title?.name) == ["The Matrix", nil])
        #expect(items.map(\.request.badge) == [.available, .declined])
        #expect(await transport.requests(to: "/api/v1/request").first?.url.query("requestedBy") == "7")
    }

    // MARK: Rules

    @Test func mediaBadgeFollowsStatusThenTheLatestRequest() {
        #expect(SeerrMedia(status: .available).badge(is4K: false) == .available)
        #expect(SeerrMedia(status: .processing).badge(is4K: false) == .approved)
        #expect(SeerrMedia(status: .processing, isDownloading: true).badge(is4K: false) == .processing)
        #expect(SeerrMedia(status: .pending).badge(is4K: false) == .pending)
        let declined = SeerrMedia(status: .unknown, requests: [
            SeerrRequest(id: 1, status: .failed, kind: .movie), SeerrRequest(id: 2, status: .declined, kind: .movie),
        ])
        #expect(declined.badge(is4K: false) == .declined)
        #expect(declined.badge(is4K: true) == nil)
        #expect(SeerrMedia(status: .available, status4K: .pending).badge(is4K: true) == .pending)
    }

    @Test func requestBadgeShowsHowFarAnApprovedRequestGot() {
        let approved = SeerrRequest(id: 1, status: .approved, kind: .movie, media: SeerrMedia(status: .processing, isDownloading: true))
        #expect(approved.badge == .processing)
        #expect(SeerrRequest(id: 1, status: .approved, kind: .movie, media: SeerrMedia(status: .pending)).badge == .approved)
        #expect(SeerrRequest(id: 1, status: .completed, kind: .movie, media: SeerrMedia(status: .deleted)).badge == nil)
        #expect(SeerrRequest(id: 1, status: .failed, kind: .movie).badge == .failed)
    }

    static let series = SeerrDetails(
        title: SeerrTitle(kind: .tv, tmdbID: 1399, name: "Game of Thrones", media: SeerrMedia(
            status: .partiallyAvailable,
            seasons: [SeerrMedia.Season(number: 1, status: .available)],
            requests: [
                SeerrRequest(id: 4, status: .pending, kind: .tv, seasons: [2]),
                SeerrRequest(id: 5, status: .declined, kind: .tv, seasons: [3]),
                SeerrRequest(id: 6, status: .approved, kind: .tv, is4K: true, seasons: [3]),
            ]
        )),
        seasons: (0...3).map { SeerrSeason(number: $0, name: "Season \($0)", episodeCount: 10) },
        tvdbID: 121_361
    )
    static let requester = SeerrUser(id: 7, name: "Nphil", permissions: .request)

    @Test func openRequestIsTheLatestPendingOrApprovedOfThatQuality() {
        let media = Self.series.title.media
        #expect(media?.openRequest(is4K: false)?.id == 4)
        #expect(media?.openRequest(is4K: true)?.id == 6)
    }

    @Test func seasonChoicesSkipSpecialsAndTakenSeasons() {
        let settings = SeerrServerSettings()
        let choices = Self.series.seasonChoices(is4K: false, settings: settings)
        #expect(choices.map(\.season.number) == [1, 2, 3])
        #expect(choices.map(\.badge) == [.available, .pending, nil])
        #expect(Self.series.seasonChoices(is4K: true, settings: settings).map(\.badge) == [nil, nil, .approved])
        #expect(Self.series.seasonChoices(is4K: false, settings: SeerrServerSettings(specialEpisodesEnabled: true)).count == 4)
    }

    @Test func ordersTakeChosenOpenSeasonsOrAllWithoutPartialRequests() {
        let partial = Self.series.order(seasons: [1, 3], is4K: false, settings: SeerrServerSettings())
        #expect(partial == SeerrOrder(kind: .tv, tmdbID: 1399, tvdbID: 121_361, seasons: [3]))
        let whole = Self.series.order(seasons: [], is4K: true, settings: SeerrServerSettings(partialRequestsEnabled: false))
        #expect(whole.seasons == [1, 2] && whole.is4K)
    }

    @Test func canRequestNeedsPermissionOpenSeasonsAnd4KSettings() {
        let movie = SeerrDetails(title: SeerrTitle(kind: .movie, tmdbID: 603, name: "The Matrix"))
        let fourK = SeerrServerSettings(movie4KEnabled: true)
        #expect(movie.canRequest(is4K: false, user: Self.requester, settings: fourK))
        #expect(!movie.canRequest(is4K: false, user: SeerrUser(id: 8, name: "Guest", permissions: .requestTV), settings: fourK))
        #expect(!movie.canRequest(is4K: true, user: Self.requester, settings: fourK))
        let admin = SeerrUser(id: 1, name: "Admin", permissions: .admin)
        #expect(movie.canRequest(is4K: true, user: admin, settings: fourK))
        #expect(!movie.canRequest(is4K: true, user: admin, settings: SeerrServerSettings()))
        var pending = movie
        pending.title.media = SeerrMedia(status: .pending)
        #expect(!pending.canRequest(is4K: false, user: admin, settings: fourK))
        #expect(Self.series.canRequest(is4K: false, user: Self.requester, settings: SeerrServerSettings()))
    }

    @Test func theRequestButtonNames4KWhenOnlyThe4KCopyIsLeft() {
        let admin = SeerrUser(id: 1, name: "Admin", permissions: .admin)
        let fourK = SeerrServerSettings(movie4KEnabled: true)
        var movie = SeerrDetails(title: SeerrTitle(kind: .movie, tmdbID: 603, name: "The Matrix"))
        #expect(movie.requestLabel(user: admin, settings: fourK) == "Request")
        movie.title.media = SeerrMedia(status: .available)
        #expect(movie.requestLabel(user: admin, settings: fourK) == "Request in 4K")
        #expect(movie.requestLabel(user: admin, settings: SeerrServerSettings()) == nil)
    }

    @Test func plexLinkPrefersTheSignedInServer() {
        let media = SeerrMedia(status: .available, status4K: .available, ratingKey: "1", ratingKey4K: "2", plexServerID: "other", plexServerID4K: "mine")
        #expect(media.plexLink(serverID: "mine") == .item(ratingKey: "2"))
        #expect(media.plexLink(serverID: "third") == nil)
        #expect(SeerrMedia(status: .available, ratingKey: "1").plexLink(serverID: "mine") == .unconfirmed(ratingKey: "1"))
        #expect(SeerrMedia(status: .processing, ratingKey: "1", plexServerID: "mine").plexLink(serverID: "mine") == nil)
        #expect(SeerrMedia.plexServerID(app: nil, web: "https://app.plex.tv/desktop#!/server/abc/details?key=x") == "abc")
    }

    @Test func watchlistAddRequestsWithPulsarrOrAutoRequestUntilRequested() {
        let movie = SeerrDetails(title: SeerrTitle(kind: .movie, tmdbID: 603, name: "The Matrix"))
        #expect(!movie.watchlistAddRequests(user: Self.requester, pulsarr: false))
        #expect(movie.watchlistAddRequests(user: Self.requester, pulsarr: true))
        #expect(movie.watchlistAddRequests(user: SeerrUser(id: 7, name: "N", permissions: .autoRequestMovie), pulsarr: false))
        #expect(!movie.watchlistAddRequests(user: SeerrUser(id: 7, name: "N", permissions: .autoRequestTV), pulsarr: false))
        var requested = movie
        requested.title.media = SeerrMedia(status: .pending)
        #expect(!requested.watchlistAddRequests(user: Self.requester, pulsarr: true))
    }

    @Test func tmdbImagePicksTheSmallestSizeThatCovers() {
        #expect(TMDBImage.url("/p.jpg", pixels: 312)?.absoluteString == "https://image.tmdb.org/t/p/w342/p.jpg")
        #expect(TMDBImage.url("/p.jpg", pixels: 1200)?.absoluteString == "https://image.tmdb.org/t/p/original/p.jpg")
        #expect(TMDBImage.url(nil, pixels: 100) == nil)
    }
}
