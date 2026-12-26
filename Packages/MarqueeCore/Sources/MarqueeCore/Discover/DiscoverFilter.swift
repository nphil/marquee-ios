import Foundation

/// Release years, both ends included; a missing end is open.
public struct YearRange: Sendable, Hashable {
    public var from: Int?
    public var to: Int?

    public init(from: Int? = nil, to: Int? = nil) {
        self.from = from
        self.to = to
    }

    public static func thisYear(today: Date = Date()) -> YearRange {
        let year = year(today)
        return YearRange(from: year, to: year)
    }

    /// This year and the four before it.
    public static func lastFiveYears(today: Date = Date()) -> YearRange {
        let year = year(today)
        return YearRange(from: year - 4, to: year)
    }

    /// The decade starting in `first`, such as 1990.
    public static func decade(_ first: Int) -> YearRange {
        YearRange(from: first, to: first + 9)
    }

    static func year(_ date: Date) -> Int {
        Calendar(identifier: .gregorian).dateComponents(in: .current, from: date).year ?? 1970
    }
}

/// Where a score comes from. TMDB's is Seerr's own; the others need MDBList.
public enum RatingSource: String, Sendable, Hashable, CaseIterable {
    case tmdb, imdb, rottenTomatoes, rottenAudience, metacritic

    /// Critics and Audience are Rotten Tomatoes' two scores.
    public var title: String {
        switch self {
        case .tmdb: "TMDB"
        case .imdb: "IMDb"
        case .rottenTomatoes: "Critics"
        case .rottenAudience: "Audience"
        case .metacritic: "Metacritic"
        }
    }

    public var needsMDBList: Bool { self != .tmdb }

    /// TMDB and IMDb score out of 10, the others out of 100.
    public var isPercent: Bool { self != .tmdb && self != .imdb }

    /// The minimum scores offered.
    public var choices: [Double] { isPercent ? [60, 75, 90] : [6, 7, 8] }
}

/// At least `minimum` on `source`'s scale.
public struct RatingFloor: Sendable, Hashable {
    public var source: RatingSource
    public var minimum: Double

    public init(source: RatingSource = .tmdb, minimum: Double) {
        self.source = source
        self.minimum = minimum
    }

    /// `7+`, `6.5+`, `70+`.
    public var title: String { "\(minimum.formatted(.number.grouping(.never).locale(Locale(identifier: "en_US"))))+" }
}

/// Movie running time in three bands. Series have no length filter.
public enum MovieLength: Sendable, Hashable, CaseIterable {
    case short, medium, long

    public var title: String {
        switch self {
        case .short: "90 min or less"
        case .medium: "91–120 min"
        case .long: "121 min or more"
        }
    }

    var minutes: (min: Int?, max: Int?) {
        switch self {
        case .short: (nil, 90)
        case .medium: (91, 120)
        case .long: (121, nil)
        }
    }
}

/// The order of a Refine result list.
public enum DiscoverSort: Sendable, Hashable, CaseIterable {
    case popular, topRated, newest, mostVoted

    public var title: String {
        switch self {
        case .popular: "Popular"
        case .topRated: "Top rated"
        case .newest: "Newest"
        case .mostVoted: "Most voted"
        }
    }

    func sortBy(for kind: SeerrMediaKind) -> String {
        switch self {
        case .popular: "popularity.desc"
        case .topRated: "vote_average.desc"
        case .newest: kind == .movie ? "primary_release_date.desc" : "first_air_date.desc"
        case .mostVoted: "vote_count.desc"
        }
    }
}

/// One Refine choice: what Discover searches for and how the library narrows. A mood is one of these.
public struct DiscoverFilter: Sendable, Hashable {
    public var kind: SeerrMediaKind
    /// TMDB genre ids; a title needs one of them.
    public var genres: [Int]
    /// TMDB genre ids a title must have none of, unless the id is also in `genres`.
    public var excludedGenres: [Int]
    public var years: YearRange?
    /// One theme also matches its related keywords; several must all match.
    public var themes: [DiscoverTheme]
    /// At most one floor for each source; a title passes all of them.
    public private(set) var ratings: [RatingFloor]
    /// An ISO 639-1 code of the original language, `anyLanguage`, or nil for the Seerr account's own.
    public var language: String?
    public var length: MovieLength?
    /// A streaming service that has it.
    public var streaming: SeerrStreaming?
    /// Only titles not out yet.
    public var upcoming: Bool
    public var hideWatched: Bool
    /// At least 200 votes, and films at least 70 minutes and not made for TV.
    public var realFilmsOnly: Bool

    /// Every language, whatever the Seerr account limits itself to.
    public static let anyLanguage = "all"

    public init(
        kind: SeerrMediaKind, genres: [Int] = [], excludedGenres: [Int] = [], years: YearRange? = nil,
        themes: [DiscoverTheme] = [], ratings: [RatingFloor] = [], language: String? = nil, length: MovieLength? = nil,
        streaming: SeerrStreaming? = nil, upcoming: Bool = false, hideWatched: Bool = true, realFilmsOnly: Bool = true
    ) {
        self.kind = kind
        self.genres = genres
        self.excludedGenres = excludedGenres
        self.years = years
        self.themes = themes
        self.ratings = ratings
        self.language = language
        self.length = length
        self.streaming = streaming
        self.upcoming = upcoming
        self.hideWatched = hideWatched
        self.realFilmsOnly = realFilmsOnly
    }

    /// A choice that can narrow a list.
    public enum Field: Sendable, Hashable, CaseIterable {
        case genres, years, themes, rating, language, length, streaming, upcoming
    }

    /// The choices that are set; a filtered page shows "Filtered · Clear" while any is.
    public var fields: [Field] {
        Field.allCases.filter {
            switch $0 {
            case .genres: !genres.isEmpty || !excludedGenres.isEmpty
            case .years: years != nil
            case .themes: !themes.isEmpty
            case .rating: !ratings.isEmpty
            case .language: language != nil
            case .length: length != nil && kind == .movie
            case .streaming: streaming != nil
            case .upcoming: upcoming
            }
        }
    }

    public func minimum(_ source: RatingSource) -> Double? {
        ratings.first { $0.source == source }?.minimum
    }

    /// Sets the least score on one source; nil takes any.
    public mutating func setMinimum(_ minimum: Double?, _ source: RatingSource) {
        ratings.removeAll { $0.source == source }
        if let minimum { ratings.append(RatingFloor(source: source, minimum: minimum)) }
    }

    /// The floors only MDBList's scores can settle.
    var listFloors: [RatingFloor] { ratings.filter(\.source.needsMDBList) }

    /// The excluded genres in force: asking for one again, in Refine, takes it back.
    var droppedGenres: Set<Int> { Set(excludedGenres).subtracting(genres) }

    /// Seerr cannot exclude a genre, so results are dropped by the genre ids each one carries.
    func allowsGenres(of title: SeerrTitle) -> Bool {
        droppedGenres.isDisjoint(with: title.genreIDs)
    }

    /// Everything but the kind and the two switches goes back to unset.
    public mutating func clear() {
        self = DiscoverFilter(kind: kind, hideWatched: hideWatched, realFilmsOnly: realFilmsOnly)
    }

    /// The score sources Refine offers: series use TMDB alone, and MDBList's need MDBList set up.
    public static func ratingSources(for kind: SeerrMediaKind, mdblist: Bool) -> [RatingSource] {
        kind == .movie && mdblist ? RatingSource.allCases : [.tmdb]
    }
}
