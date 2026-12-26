import Foundation

/// A title's scores, each on its source's own scale; nil where none is known.
public struct TitleScores: Sendable, Hashable, Codable {
    public var tmdb: Double?
    public var imdb: Double?
    public var rottenTomatoes: Int?
    public var rottenAudience: Int?
    public var metacritic: Int?

    public init(tmdb: Double? = nil, imdb: Double? = nil, rottenTomatoes: Int? = nil, rottenAudience: Int? = nil, metacritic: Int? = nil) {
        self.tmdb = tmdb
        self.imdb = imdb
        self.rottenTomatoes = rottenTomatoes
        self.rottenAudience = rottenAudience
        self.metacritic = metacritic
    }

    public func value(_ source: RatingSource) -> Double? {
        switch source {
        case .tmdb: tmdb
        case .imdb: imdb
        case .rottenTomatoes: rottenTomatoes.map(Double.init)
        case .rottenAudience: rottenAudience.map(Double.init)
        case .metacritic: metacritic.map(Double.init)
        }
    }

    /// These scores, taking `other`'s where these have none.
    public func filling(from other: TitleScores) -> TitleScores {
        TitleScores(
            tmdb: tmdb ?? other.tmdb, imdb: imdb ?? other.imdb, rottenTomatoes: rottenTomatoes ?? other.rottenTomatoes,
            rottenAudience: rottenAudience ?? other.rottenAudience, metacritic: metacritic ?? other.metacritic
        )
    }
}

/// Scores Seerr does not have, by TMDB id. MDBList is one.
public protocol ScoreProvider: Sendable {
    /// Titles it has no scores for are absent from the answer.
    func scores(_ kind: SeerrMediaKind, tmdbIDs: [Int]) async throws -> [Int: TitleScores]
}

public enum DiscoverError: Error, Sendable, Equatable {
    /// The score floor's source needs MDBList, which is not set up.
    case ratingSourceOff
}

extension DiscoverFilter {
    /// TMDB takes a theme and its related keywords as any-of (`|`), several chosen themes as all-of (`,`).
    var keywordParameter: String? {
        guard !themes.isEmpty else { return nil }
        guard themes.count == 1 else { return themes.map { String($0.keywordID) }.joined(separator: ",") }
        return ([themes[0].keywordID] + themes[0].related).map(String.init).joined(separator: "|")
    }

    var seerrPath: String { kind == .movie ? "/api/v1/discover/movies" : "/api/v1/discover/tv" }

    /// Seerr's discover parameters for one page. Everything TMDB can filter is filtered there; score
    /// floors from MDBList are not, nor are TV movies, which TMDB cannot leave out.
    func seerrQueryItems(sort: DiscoverSort, page: Int, today: Date) -> [URLQueryItem] {
        var items = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "sortBy", value: sort.sortBy(for: kind)),
        ]
        func add(_ name: String, _ value: (some CustomStringConvertible)?) {
            if let value { items.append(URLQueryItem(name: name, value: value.description)) }
        }
        add("genre", genres.isEmpty ? nil : genres.map(String.init).joined(separator: "|"))
        add("keywords", keywordParameter)
        add("language", language)
        let now = Self.isoDate(today)
        var from = years?.from.map { "\($0)-01-01" }
        // TMDB wants both ends of a date range or none; Seerr fills in the missing one.
        var to = years?.to.map { "\($0)-12-31" }
        if upcoming {
            from = max(from ?? now, now)
        } else if sort == .newest {
            // "Newest" is the newest out, not the furthest announced.
            to = min(to ?? now, now)
        }
        let dates = kind == .movie ? ("primaryReleaseDateGte", "primaryReleaseDateLte") : ("firstAirDateGte", "firstAirDateLte")
        add(dates.0, from)
        add(dates.1, to)
        // A film not out yet has few votes and often no running time.
        let realFilms = realFilmsOnly && kind == .movie && !upcoming
        let floor = minimum(.tmdb)
        add("voteAverageGte", floor)
        let votes = sort == .topRated || floor != nil ? Self.voteFloor : nil
        add("voteCountGte", realFilms ? SeerrTitle.realFilmVotes : votes)
        if kind == .movie {
            let minutes = length?.minutes
            add("withRuntimeGte", realFilms ? max(minutes?.min ?? 0, SeerrTitle.realFilmMinutes) : minutes?.min)
            add("withRuntimeLte", minutes?.max)
        }
        add("watchRegion", streaming?.region)
        add("watchProviders", streaming?.provider)
        return items
    }

    /// A score from a few votes says little, so rating sorts and rating floors ignore titles with fewer.
    static let voteFloor = 100

    /// `YYYY-MM-DD` in the device's calendar, which is where "today" is meant.
    static func isoDate(_ date: Date) -> String {
        let parts = Calendar(identifier: .gregorian).dateComponents(in: .current, from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 1970, parts.month ?? 1, parts.day ?? 1)
    }
}

extension SeerrClient {
    /// One page of titles matching `filter` that Plex does not have. Pages can come back short or empty
    /// once owned, poster-less and hidden titles are gone; `SeerrPager` reads past them.
    ///
    /// `hiding` drops titles the profile marked, and `scores` supplies MDBList's for a floor from one of its
    /// sources; errors it throws are passed on, since a floor silently dropped would mislead.
    public func discover(
        _ filter: DiscoverFilter, sort: DiscoverSort = .popular, page: Int = 1, scores: (any ScoreProvider)? = nil,
        hiding: @Sendable (SeerrTitle) -> Bool = { _ in false }, today: Date = Date()
    ) async throws -> SeerrTitlePage {
        try await matching(filter, sort: sort, page: page, scores: scores, today: today) {
            !$0.isInPlex && !hiding($0)
        }
    }

    /// Themes by name, for "Find a theme".
    public func themes(matching text: String) async throws -> [DiscoverTheme] {
        struct Body: Decodable {
            struct Keyword: Decodable {
                let id: Int
                let name: String
            }
            let results: [Keyword]
        }
        let body = try await get(Body.self, "/api/v1/search/keyword", query: [URLQueryItem(name: "query", value: text)])
        return body.results.map { DiscoverTheme.catalogued($0.id) ?? DiscoverTheme(keywordID: $0.id, name: $0.name) }
    }

    /// The titles of one discover page that have a poster, no excluded genre, pass "Real films only",
    /// `keeps` and any MDBList floor.
    func matching(
        _ filter: DiscoverFilter, sort: DiscoverSort, page: Int, scores: (any ScoreProvider)?, today: Date,
        keeps: (SeerrTitle) -> Bool
    ) async throws -> SeerrTitlePage {
        try filter.requireScores(scores)
        var result = try await unfilteredPage(filter, sort: sort, page: page, today: today)
        result.titles = try await filter.aboveFloor(result.titles.filter {
            filter.allowsGenres(of: $0) && $0.showsInDiscover(realFilmsOnly: filter.realFilmsOnly, today: today) && keeps($0)
        }, scores: scores)
        return result
    }

    /// One discover page as Seerr filtered it, owned titles and all.
    func unfilteredPage(_ filter: DiscoverFilter, sort: DiscoverSort, page: Int, today: Date) async throws -> SeerrTitlePage {
        let query = filter.seerrQueryItems(sort: sort, page: page, today: today)
        do {
            return try await titlePage(filter.seerrPath, query, kind: filter.kind, requested: page)
        } catch SeerrError.failed where filter.themes.count == 1 && !filter.themes[0].related.isEmpty {
            // Seerr looks up each keyword's name before answering, and a release that cannot take the
            // any-of list fails there; the theme alone still works.
            var narrower = filter
            narrower.themes[0].related = []
            return try await titlePage(
                filter.seerrPath, narrower.seerrQueryItems(sort: sort, page: page, today: today), kind: filter.kind, requested: page)
        }
    }
}

extension DiscoverFilter {
    /// Throws before anything is read when the floor's source is off: a floor silently dropped would mislead.
    func requireScores(_ scores: (any ScoreProvider)?) throws {
        if !listFloors.isEmpty, scores == nil { throw DiscoverError.ratingSourceOff }
    }

    /// The titles that pass every floor from an MDBList source; Seerr has applied TMDB's.
    func aboveFloor(_ titles: [SeerrTitle], scores: (any ScoreProvider)?) async throws -> [SeerrTitle] {
        let floors = listFloors
        guard !floors.isEmpty else { return titles }
        guard let scores else { throw DiscoverError.ratingSourceOff }
        guard !titles.isEmpty else { return [] }
        let found = try await scores.scores(kind, tmdbIDs: titles.map(\.tmdbID))
        return titles.filter { title in
            floors.allSatisfy { (found[title.tmdbID]?.value($0.source) ?? -1) >= $0.minimum }
        }
    }
}
