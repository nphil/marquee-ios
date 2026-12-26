import Foundation

/// A film in the profile's plex.tv watch history. The history names titles by Plex's own ids, so it is
/// matched with other lists by title and year.
public struct WatchedMovie: Sendable, Hashable {
    let title: String
    let year: Int?

    public init(name: String, year: Int?) {
        title = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en"))
            .filter { $0.isLetter || $0.isNumber }
        self.year = year
    }
}

/// The profile's watch history on plex.tv, across every server, from plex.tv's community GraphQL service
/// (not a published API). It takes the same account token as the watchlist and the profile's Plex uuid.
public struct PlexWatchHistory: Sendable {
    public static let url = URL(string: "https://community.plex.tv/api")!
    private static let query = """
        query GetWatchHistory($uuid: ID!, $first: PaginationInt!, $after: String) {
          user(id: $uuid) {
            watchHistory(first: $first, after: $after) {
              nodes { metadataItem { title type year } }
              pageInfo { hasNextPage endCursor }
            }
          }
        }
        """

    /// Carries the account token of the current profile.
    public let http: PlexHTTPClient
    public let userID: String

    public init(http: PlexHTTPClient, userID: String) {
        self.http = http
        self.userID = userID
    }

    /// Every film watched, newest entries first, reading at most `maxPages` pages of 100.
    public func movies(maxPages: Int = 20) async throws -> Set<WatchedMovie> {
        var movies: Set<WatchedMovie> = []
        var after: String?
        for _ in 0..<maxPages {
            let page = try await page(after: after)
            movies.formUnion(page.movies)
            guard let next = page.next else { break }
            after = next
        }
        return movies
    }

    private func page(after: String?) async throws -> (movies: [WatchedMovie], next: String?) {
        struct Body: Encodable {
            struct Variables: Encodable {
                let uuid: String
                let first: Int
                let after: String?
            }
            let query: String
            let variables: Variables
        }
        let body = Body(query: Self.query, variables: .init(uuid: userID, first: 100, after: after))
        let request = PlexRequest(
            method: .post, url: Self.url, headers: ["Content-Type": "application/json"],
            body: try JSONEncoder().encode(body), isIdempotent: true, restrictToOrigin: true)
        guard let history = try await http.decode(Answer.self, from: request).data?.user?.watchHistory else {
            throw PlexError.decoding("no watch history")
        }
        let movies = (history.nodes ?? []).compactMap(\.metadataItem)
            .filter { $0.type?.lowercased() == "movie" }
            .compactMap { item in item.title.map { WatchedMovie(name: $0, year: item.year) } }
        let page = history.pageInfo
        return (movies, page?.hasNextPage == true ? page?.endCursor : nil)
    }

    private struct Answer: Decodable {
        struct DataBox: Decodable { let user: User? }
        struct User: Decodable { let watchHistory: History? }
        struct History: Decodable {
            let nodes: [Node]?
            let pageInfo: PageInfo?
        }
        struct Node: Decodable { let metadataItem: Item? }
        struct Item: Decodable {
            let title: String?
            let type: String?
            let year: Int?
        }
        struct PageInfo: Decodable {
            let hasNextPage: Bool?
            let endCursor: String?
        }
        let data: DataBox?
    }
}
