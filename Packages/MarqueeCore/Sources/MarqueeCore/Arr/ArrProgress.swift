import Foundation

/// What Radarr or Sonarr holds of a title, for its request status.
struct ArrHolding: Sendable {
    var id: Int
    /// A film's file, or every aired episode's.
    var complete: Bool
    var released: Bool
    var releaseDate: Date?
    var lastSearch: Date?
    /// A series' episodes on disk and aired.
    var have: Int?
    var total: Int?
}

/// One entry of the download queue.
struct ArrQueueItem: Sendable, Decodable {
    var id: Int?
    var movieId: Int?
    var seriesId: Int?
    var size: Double?
    var sizeleft: Double?
    /// `[d.]hh:mm:ss`.
    var timeleft: String?
    /// `queued`, `paused`, `downloading`, `warning`, `failed`, `completed`, `delay`…
    var status: String?
    /// `ok`, `warning`, `error`.
    var trackedDownloadStatus: String?
    /// `downloading`, `importPending`, `importBlocked`, `importing`, `failedPending`, `failed`…
    var trackedDownloadState: String?
    var statusMessages: [Message]?
    var errorMessage: String?
    /// The download client's own id.
    var downloadId: String?

    var quality: Quality?

    struct Quality: Sendable, Decodable {
        struct Name: Sendable, Decodable { var name: String? }
        var quality: Name?
    }

    struct Message: Sendable, Decodable {
        var title: String?
        var messages: [String]?
    }

    var secondsLeft: TimeInterval? {
        guard let timeleft else { return nil }
        let days = timeleft.split(separator: ".")
        guard let clock = days.last else { return nil }
        let parts = clock.split(separator: ":").compactMap { Double($0) }
        guard parts.count == 3 else { return nil }
        let day = days.count == 2 ? Double(days[0]) ?? 0 : 0
        return day * 86400 + parts[0] * 3600 + parts[1] * 60 + parts[2]
    }
}

extension ArrClient {
    /// The whole download queue: one call covers every title watched.
    func queue() async throws -> [ArrQueueItem] {
        try await read([ArrQueueItem].self, "/api/v3/queue/details")
    }

    /// Takes a download off the queue and out of its client, and marks that copy as one never to take again;
    /// the service then looks for another by itself.
    func replace(queueID: Int) async throws {
        let query = [("removeFromClient", "true"), ("blocklist", "true"), ("skipRedownload", "false")].map { URLQueryItem(name: $0, value: $1) }
        let response = try await send(.delete, "/api/v3/queue/\(queueID)", query: query)
        // Gone already is what was wanted.
        guard (200..<300).contains(response.status) || response.status == 404 else { throw failure(response) }
    }

    /// The film Radarr holds, or nil.
    func movie(tmdbID: Int) async throws -> ArrHolding? {
        struct Movie: Decodable {
            let id: Int
            let hasFile: Bool?
            let isAvailable: Bool?
            let inCinemas: String?
            let physicalRelease: String?
            let digitalRelease: String?
            let lastSearchTime: String?
        }
        let movies = try await read([Movie].self, "/api/v3/movie", query: [URLQueryItem(name: "tmdbId", value: String(tmdbID))])
        return movies.first.map {
            ArrHolding(
                id: $0.id, complete: $0.hasFile == true, released: $0.isAvailable != false,
                releaseDate: ($0.digitalRelease ?? $0.physicalRelease ?? $0.inCinemas).flatMap(Self.date),
                lastSearch: $0.lastSearchTime.flatMap(Self.date))
        }
    }

    /// The series Sonarr holds, or nil. When episodes are missing, its last search is the latest of
    /// theirs, which takes a second call.
    func series(tvdbID: Int) async throws -> ArrHolding? {
        struct Series: Decodable {
            struct Statistics: Decodable {
                let episodeFileCount: Int?
                let episodeCount: Int?
            }
            let id: Int
            let statistics: Statistics?
            let nextAiring: String?
        }
        struct Episode: Decodable {
            let monitored: Bool?
            let hasFile: Bool?
            let lastSearchTime: String?
        }
        let found = try await read([Series].self, "/api/v3/series", query: [URLQueryItem(name: "tvdbId", value: String(tvdbID))])
        guard let series = found.first else { return nil }
        let have = series.statistics?.episodeFileCount ?? 0
        let total = series.statistics?.episodeCount ?? 0
        var holding = ArrHolding(
            id: series.id, complete: total > 0 && have >= total, released: total > 0 || have > 0,
            releaseDate: series.nextAiring.flatMap(Self.date), have: have, total: total)
        guard !holding.complete, holding.released else { return holding }
        let episodes = try await read([Episode].self, "/api/v3/episode", query: [URLQueryItem(name: "seriesId", value: String(series.id))])
        holding.lastSearch = episodes.filter { $0.monitored == true && $0.hasFile != true }
            .compactMap { $0.lastSearchTime.flatMap(Self.date) }.max()
        return holding
    }

    private func read<T: Decodable>(_ type: T.Type, _ path: String, query: [URLQueryItem] = []) async throws -> T {
        let response = try await send(.get, path, query: query)
        guard (200..<300).contains(response.status) else { throw failure(response) }
        guard let value = try? JSONDecoder().decode(T.self, from: response.body) else { throw ArrError.notArr }
        return value
    }

    private static func date(_ text: String) -> Date? {
        (try? Date(text, strategy: .iso8601)) ?? (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    }
}
