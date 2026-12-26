import Foundation

/// TMDB's fixed genres. Films and series have separate sets that share some ids.
public struct DiscoverGenre: Sendable, Hashable, Identifiable {
    public var id: Int
    public var title: String

    /// The genres titles of `kind` have, by name. TV Movie is left out: "Real films only" never shows one.
    public static func all(for kind: SeerrMediaKind) -> [DiscoverGenre] { kind == .movie ? films : series }

    public static func title(_ id: Int) -> String? {
        (films + series).first { $0.id == id }?.title
    }

    /// The nearest genre of the other kind, for a choice carried from films to series or back.
    static func id(_ id: Int, for kind: SeerrMediaKind) -> Int? {
        if all(for: kind).contains(where: { $0.id == id }) { return id }
        let nearest = kind == .tv ? [28: 10759, 12: 10759, 14: 10765, 878: 10765, 10752: 10768] : [10759: 28, 10765: 878, 10768: 10752, 10762: 10751]
        return nearest[id]
    }

    private static func genres(_ named: KeyValuePairs<Int, String>) -> [DiscoverGenre] {
        named.map { DiscoverGenre(id: $0.key, title: $0.value) }
    }

    private static let films = genres([
        28: "Action", 12: "Adventure", 16: "Animation", 35: "Comedy", 80: "Crime", 99: "Documentary", 18: "Drama",
        10751: "Family", 14: "Fantasy", 36: "History", 27: "Horror", 10402: "Music", 9648: "Mystery", 10749: "Romance",
        878: "Science Fiction", 53: "Thriller", 10752: "War", 37: "Western",
    ])

    private static let series = genres([
        10759: "Action & Adventure", 16: "Animation", 35: "Comedy", 80: "Crime", 99: "Documentary", 18: "Drama",
        10751: "Family", 10762: "Kids", 9648: "Mystery", 10763: "News", 10764: "Reality", 10765: "Sci-Fi & Fantasy",
        10766: "Soap", 10767: "Talk", 10768: "War & Politics", 37: "Western",
    ])
}
