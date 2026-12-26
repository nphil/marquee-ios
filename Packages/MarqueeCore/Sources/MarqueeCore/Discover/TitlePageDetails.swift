import Foundation

/// Everything one title page shows from Seerr (and MDBList), whether the title is in the library or not.
public struct TitlePageDetails: Sendable, Hashable {
    /// Title (with Seerr's media record for request status), tagline, genres, runtime and seasons.
    public var details: SeerrDetails
    /// TMDB's score from Seerr, IMDb and Rotten Tomatoes as Seerr gives them, MDBList's where Seerr has
    /// none. Metacritic only comes from MDBList.
    public var ratings: TitleScores
    /// TMDB keywords; the catalogue's themes first, so a tap can search for one.
    public var themes: [DiscoverTheme]
    /// Billing order, each with the TMDB id a person page needs.
    public var cast: [SeerrCastMember]
    /// A film's directors, a series' creators.
    public var directors: [String] = []
}

extension SeerrClient {
    /// The title page of a film or series. A score source that fails or has nothing leaves its field nil.
    public func titlePageDetails(_ kind: SeerrMediaKind, tmdbID: Int, scores: (any ScoreProvider)? = nil) async throws -> TitlePageDetails {
        let path = "/api/v1/\(kind.rawValue)/\(tmdbID)"
        async let page = get(TitlePageWire.self, path, query: [URLQueryItem(name: "language", value: "en")], kind: kind)
        async let seerrScores = try? self.scores(kind, tmdbID: tmdbID)
        async let other = try? scores?.scores(kind, tmdbIDs: [tmdbID])[tmdbID]
        let title = try await page
        var ratings = await seerrScores ?? TitleScores()
        ratings.tmdb = title.voteAverage
        if let found = await other { ratings = ratings.filling(from: found) }
        return TitlePageDetails(details: title.details, ratings: ratings, themes: title.themes, cast: title.cast, directors: title.directors)
    }

    /// Titles TMDB holds similar, with posters; owned ones are listed with their badge.
    public func similar(_ kind: SeerrMediaKind, tmdbID: Int, page: Int = 1) async throws -> SeerrTitlePage {
        var result = try await titlePage(
            "/api/v1/\(kind.rawValue)/\(tmdbID)/similar", [URLQueryItem(name: "page", value: String(page))],
            kind: kind, requested: page)
        result.titles = result.titles.filter { $0.showsInDiscover(realFilmsOnly: false) && $0.tmdbID != tmdbID }
        return result
    }

    /// A title's IMDb and Rotten Tomatoes scores, empty when Seerr has none; series have no IMDb score there.
    public func scores(_ kind: SeerrMediaKind, tmdbID: Int) async throws -> TitleScores {
        struct RottenTomatoes: Decodable {
            let criticsScore: Double?
            let audienceScore: Double?
        }
        struct Combined: Decodable {
            struct IMDb: Decodable { let criticsScore: Double? }
            let rt: RottenTomatoes?
            let imdb: IMDb?
        }
        let path = "/api/v1/\(kind.rawValue)/\(tmdbID)"
        var rottenTomatoes: RottenTomatoes?
        var scores = TitleScores()
        do {
            if kind == .movie {
                let combined = try await get(Combined.self, "\(path)/ratingscombined")
                rottenTomatoes = combined.rt
                scores.imdb = combined.imdb?.criticsScore
            } else {
                rottenTomatoes = try await get(RottenTomatoes.self, "\(path)/ratings")
            }
        } catch SeerrError.notFound {
            return scores
        }
        scores.rottenTomatoes = rottenTomatoes?.criticsScore.map { Int($0.rounded()) }
        scores.rottenAudience = rottenTomatoes?.audienceScore.map { Int($0.rounded()) }
        return scores
    }

    private struct TitlePageWire: Decodable {
        let details: SeerrDetails
        let voteAverage: Double?
        let themes: [DiscoverTheme]
        let cast: [SeerrCastMember]
        let directors: [String]

        enum CodingKeys: String, CodingKey { case voteAverage, keywords, credits, createdBy }

        struct Credits: Decodable { let crew: [Person]? }
        struct Person: Decodable {
            let name: String
            let job: String?
        }

        struct Keyword: Decodable {
            let id: Int
            let name: String
        }

        init(from decoder: any Decoder) throws {
            details = try DetailsWire(from: decoder).details
            cast = try TitleCast(from: decoder).members
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let crew = (try? c.decodeIfPresent(Credits.self, forKey: .credits))?.crew ?? []
            let creators = (try? c.decodeIfPresent([Person].self, forKey: .createdBy)) ?? []
            directors = crew.filter { $0.job == "Director" }.map(\.name) + creators.map(\.name)
            voteAverage = (try? c.decodeIfPresent(Double.self, forKey: .voteAverage)).flatMap { $0 > 0 ? $0 : nil }
            let keywords = (try? c.decodeIfPresent([Keyword].self, forKey: .keywords)) ?? []
            let themes = keywords.map { DiscoverTheme.catalogued($0.id) ?? DiscoverTheme(keywordID: $0.id, name: $0.name) }
            self.themes = themes.filter { $0.family != nil } + themes.filter { $0.family == nil }
        }
    }
}

extension DiscoverTheme {
    /// The TMDB id among a Plex item's external ids (`PlexLibrary.externalIDs`), to open an owned
    /// title's page.
    public static func tmdbID(inExternalIDs ids: [String]) -> Int? {
        ids.lazy.compactMap { $0.hasPrefix("tmdb://") ? Int($0.dropFirst(7)) : nil }.first
    }
}
