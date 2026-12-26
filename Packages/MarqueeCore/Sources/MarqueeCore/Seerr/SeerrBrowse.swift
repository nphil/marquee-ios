import Foundation

/// A TMDB genre as Seerr lists it. `backdropPath` is set only for the cards of Seerr's genre slider.
public struct SeerrGenre: Sendable, Hashable, Identifiable {
    public var id: Int
    public var name: String
    public var backdropPath: String?

    public init(id: Int, name: String, backdropPath: String? = nil) {
        self.id = id
        self.name = name
        self.backdropPath = backdropPath
    }
}

/// A language titles are made in, by ISO 639-1 code.
public struct SeerrLanguage: Sendable, Hashable, Identifiable {
    public var code: String
    public var name: String

    public init(code: String, name: String) {
        self.code = code
        self.name = name
    }

    public var id: String { code }
}

/// A country whose streaming services TMDB lists, by ISO 3166-1 code.
public struct SeerrRegion: Sendable, Hashable, Identifiable {
    public var code: String
    public var name: String

    public init(code: String, name: String) {
        self.code = code
        self.name = name
    }

    public var id: String { code }
}

/// A streaming service in one region.
public struct SeerrWatchProvider: Sendable, Hashable, Identifiable {
    public var id: Int
    public var name: String

    public init(id: Int, name: String) {
        self.id = id
        self.name = name
    }
}

/// One page of a Discover list, with how far the list goes.
public struct SeerrTitlePage: Sendable, Hashable {
    public var titles: [SeerrTitle]
    public var page: Int
    public var totalPages: Int

    public init(titles: [SeerrTitle], page: Int, totalPages: Int) {
        self.titles = titles
        self.page = page
        self.totalPages = totalPages
    }

    public var hasMore: Bool { page < totalPages }
}

/// A streaming service in a region. TMDB's provider filter needs both.
public struct SeerrStreaming: Sendable, Hashable {
    public var provider: Int
    public var region: String
    public var name: String

    public init(provider: Int, region: String, name: String) {
        self.provider = provider
        self.region = region
        self.name = name
    }
}

/// A row of the Discover page: a poster shelf, or the genre cards of movies or series.
public enum SeerrDiscoverRow: Sendable, Hashable, Identifiable {
    case shelf(SeerrShelf)
    case genres(SeerrMediaKind)

    /// Seerr's own order: trending, then each kind's popular shelf, genre cards and upcoming shelf.
    public static let all: [SeerrDiscoverRow] = [
        .shelf(.trending),
        .shelf(.popularMovies), .genres(.movie), .shelf(.upcomingMovies),
        .shelf(.popularSeries), .genres(.tv), .shelf(.upcomingSeries),
    ]

    public var id: String {
        switch self {
        case .shelf(let shelf): shelf.id
        case .genres(let kind): "genres.\(kind.rawValue)"
        }
    }

    public var title: String {
        switch self {
        case .shelf(let shelf): shelf.title
        case .genres(let kind): kind == .movie ? "Movie Genres" : "Series Genres"
        }
    }
}
