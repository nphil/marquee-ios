import Foundation

/// The movies an account has watched, as folded title and year, so the Requests page can hide them. At
/// most `PlexWatchHistory.pagesMax` pages of history feed it, so it holds a few thousand entries.
public struct WatchedSet: Sendable, Equatable, Codable {
    private struct Key: Sendable, Hashable, Codable {
        var title: String
        var year: Int
    }

    private var seen: Set<Key> = []

    public init() {}

    public var count: Int { seen.count }
    public var isEmpty: Bool { seen.isEmpty }

    /// Letters and digits only, lowercased, so `Spider-Man: No Way Home` and `spider man no way home` agree.
    public static func fold(_ title: String) -> String {
        String(title.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init)).lowercased()
    }

    /// A year of 0 is unknown and is not kept.
    public mutating func insert(_ title: String, year: Int) {
        let folded = Self.fold(title)
        if year > 0, !folded.isEmpty { seen.insert(Key(title: folded, year: year)) }
    }

    /// Whether a movie with this title was watched in `year`, give or take one: catalogues disagree about a
    /// film's year by a release or festival season.
    public func contains(_ title: String, year: Int) -> Bool {
        let folded = Self.fold(title)
        guard year > 0, !folded.isEmpty else { return false }
        return (year - 1...year + 1).contains { seen.contains(Key(title: folded, year: $0)) }
    }
}

/// One account's watched set as kept on disk, so a page can filter on its first frame. Serving it is the
/// app's; this is the rule for when it may be served: to the same profile (user and stamp) and for less
/// than a day, after which plex.tv is read again.
public struct SavedWatched: Sendable, Equatable, Codable {
    public static let format = 1
    public static let keepSeconds = 24 * 60 * 60
    /// Eighty pages of history are about 200 KB; a larger file is not ours.
    public static let maxBytes = 1 << 20

    private var format = SavedWatched.format
    public var user: String
    /// Whatever else must match, such as the profile's own change stamp.
    public var stamp: String
    /// Seconds since 1970 when plex.tv was read.
    public var at: Int
    public var set: WatchedSet

    public init(user: String, stamp: String, at: Int, set: WatchedSet) {
        self.user = user
        self.stamp = stamp
        self.at = at
        self.set = set
    }

    /// The file's bytes; nil when it would pass `maxBytes`.
    public func encoded() -> Data? {
        guard let data = try? JSONEncoder().encode(self), data.count <= Self.maxBytes else { return nil }
        return data
    }

    /// A saved set for this user and stamp that is less than a day old. A copy stamped in the future is not
    /// served either.
    public static func load(_ data: Data, user: String, stamp: String, now: Int) -> SavedWatched? {
        guard data.count <= maxBytes, let saved = try? JSONDecoder().decode(SavedWatched.self, from: data),
              saved.format == format, saved.user == user, saved.stamp == stamp, saved.at <= now, now - saved.at < keepSeconds
        else { return nil }
        return saved
    }
}

/// A title found in plex.tv's catalogue by its TMDB id.
public struct PlexDiscoverMatch: Sendable, Equatable {
    /// The catalogue id (24 hex digits), which marking watched takes.
    public var ratingKey: String
    /// Scores in tenths (7.8 is 78); Rotten Tomatoes' in percent. nil when the service holds none.
    public var imdb: Int?
    public var tmdb: Int?
    public var tomatoesCritic: Int?
    public var tomatoesAudience: Int?
}

/// The account's watch history (plex.tv's community GraphQL) and the watched mark (the discover service).
public struct PlexWatchHistory: Sendable {
    public static let community = URL(string: "https://community.plex.tv/api")!
    /// Pages of history read at most, of `pageSize` entries each.
    public static let pagesMax = 80
    public static let pageSize = 100
    static let query = "query($u: ID!, $a: String) { user(id: $u) { watchHistory(first: 100, after: $a) { nodes { date metadataItem { id title year type } } pageInfo { hasNextPage endCursor } } } }"

    /// Carries the account token of the current profile.
    public let http: PlexHTTPClient

    public init(http: PlexHTTPClient) {
        self.http = http
    }

    /// The movies watched, newest history first, at most `pagesMax` pages. A page that fails after the first
    /// ends the read with what was gathered; the first failing is the error.
    public func watchedMovies() async throws -> WatchedSet {
        let uuid = try await PlexTV(http: http).account().uuid
        guard !uuid.isEmpty else { throw PlexError.decoding("no account id") }
        var set = WatchedSet()
        var cursor: String?
        for page in 0..<Self.pagesMax {
            let read: Page
            do {
                read = try await self.page(uuid: uuid, after: cursor)
            } catch is PlexError where page > 0 {
                break
            }
            for (title, year) in read.movies { set.insert(title, year: year) }
            guard let next = read.next else { break }
            cursor = next
        }
        return set
    }

    /// The discover title with this TMDB id; nil when the catalogue has no match.
    public func match(_ kind: SeerrMediaKind, tmdbID: Int) async throws -> PlexDiscoverMatch? {
        let request = PlexRequest(
            url: PlexURL.make(
                base: PlexWatchlist.base, path: "/library/metadata/matches",
                query: [URLQueryItem(name: "type", value: kind == .movie ? "1" : "2"), URLQueryItem(name: "guid", value: "tmdb://\(tmdbID)")])!)
        let body = try await http.send(request).body
        guard let value = JSONValue.parse(body), value["MediaContainer"].isObject else { throw PlexError.decoding("matches") }
        guard let first = value["MediaContainer"]["Metadata"].items.first, let key = first["ratingKey"].string, Self.isCatalogueID(key)
        else { return nil }
        var match = PlexDiscoverMatch(ratingKey: key)
        for rating in first["Rating"].items {
            guard let image = rating["image"].string, let score = rating["value"].double, (0...10).contains(score) else { continue }
            let tenths = Int((score * 10).rounded())
            if image.hasPrefix("imdb://") {
                match.imdb = tenths
            } else if image.hasPrefix("themoviedb://") {
                match.tmdb = tenths
            } else if image.hasPrefix("rottentomatoes://image.rating.") {
                // The `type` tells critic from audience; with none, the mark does.
                let mark = image.dropFirst("rottentomatoes://image.rating.".count)
                let critic = switch rating["type"].string {
                case "critic": true
                case "audience": false
                default: mark != "spilled" && mark != "upright"
                }
                if critic { match.tomatoesCritic = tenths } else { match.tomatoesAudience = tenths }
            }
        }
        return match
    }

    /// Marks a discover title watched or not watched on the account.
    public func mark(ratingKey: String, watched: Bool) async throws {
        guard Self.isCatalogueID(ratingKey) else { throw PlexError.decoding("not a catalogue id") }
        let url = PlexURL.make(
            base: PlexWatchlist.base, path: "/actions/\(watched ? "scrobble" : "unscrobble")",
            query: [URLQueryItem(name: "identifier", value: "tv.plex.provider.discover"), URLQueryItem(name: "key", value: ratingKey)])!
        _ = try await http.send(PlexRequest(method: .put, url: url))
    }

    static func isCatalogueID(_ text: String) -> Bool {
        text.utf8.count == 24 && text.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 70) || ($0 >= 97 && $0 <= 102) }
    }

    private struct Page {
        var movies: [(title: String, year: Int)]
        var next: String?
    }

    private func page(uuid: String, after cursor: String?) async throws -> Page {
        var variables: [String: Any] = ["u": uuid]
        if let cursor { variables["a"] = cursor }
        guard let body = try? JSONSerialization.data(withJSONObject: ["query": Self.query, "variables": variables]) else {
            throw PlexError.decoding("history request")
        }
        let request = PlexRequest(
            method: .post, url: Self.community, headers: ["Content-Type": "application/json", "Accept": "application/json"],
            body: body, isIdempotent: true, restrictToOrigin: true)
        let answer = try await http.send(request).body
        guard let value = JSONValue.parse(answer) else { throw PlexError.decoding("history") }
        if !value["errors"].isNull { throw PlexError.decoding("graphql") }
        let history = value["data"]["user"]["watchHistory"]
        guard history.isObject, let nodes = history["nodes"].array else { throw PlexError.decoding("history") }
        let movies: [(title: String, year: Int)] = nodes.compactMap { node in
            let item = node["metadataItem"]
            guard item["type"].string == "MOVIE", let title = item["title"].string, let year = item["year"].integer, year > 0 else { return nil }
            return (title, year)
        }
        let more = history["pageInfo"]["hasNextPage"].bool ?? false
        return Page(movies: movies, next: more ? history["pageInfo"]["endCursor"].string : nil)
    }
}
