import Foundation

/// Radarr's and Sonarr's lookups and queues, asked for exact ids only: Radarr by TMDB id, Sonarr by the
/// TVDB id Seerr gives the show. Each answer is checked against the id asked for, and the app's own id then
/// selects its queue, so a title is never matched by name.
extension ArrClient {
    /// The title's record: its app id, files, seasons, release state and last search. Nil when the app does
    /// not hold it. A show needs `tvdbID`.
    public func held(tmdbID: Int, tvdbID: Int? = nil) async throws -> ArrHeld? {
        let query: URLQueryItem
        let path: String
        switch kind {
        case .radarr:
            (path, query) = ("/api/v3/movie", URLQueryItem(name: "tmdbId", value: String(tmdbID)))
        case .sonarr:
            guard let tvdbID else { throw ArrError.failed(status: 0, message: nil) }
            (path, query) = ("/api/v3/series", URLQueryItem(name: "tvdbId", value: String(tvdbID)))
        }
        let answer = try await read(path, [query])
        guard answer.array != nil else { throw ArrError.failed(status: 200, message: nil) }
        return ArrHeld(lookup: answer, kind: kind == .radarr ? .movie : .tv, tmdbID: tmdbID, tvdbID: tvdbID)
    }

    /// The title's downloads, by the id `held` returned. A season pack is one download.
    public func queue(titleID id: Int) async throws -> [ArrDownload] {
        let (path, query, owner): (String, [URLQueryItem], String)
        switch kind {
        case .radarr: (path, query, owner) = ("/api/v3/queue/details", [URLQueryItem(name: "movieId", value: String(id))], "movieId")
        case .sonarr:
            (path, query, owner) = (
                "/api/v3/queue/details",
                [URLQueryItem(name: "seriesId", value: String(id)), URLQueryItem(name: "includeEpisode", value: "true")], "seriesId")
        }
        let answer = try await read(path, query)
        let rows = try Self.records(answer)
        return ArrDownload.group(rows.filter { $0[owner].integer.map { $0 == id } ?? true })
    }

    /// The first page of the whole queue, summed per title by its exact TMDB id (`movie.tmdbId` in Radarr,
    /// `series.tmdbId` on Sonarr versions that carry it). A title without an id is never guessed. When the
    /// page does not hold the whole queue, no percent or time left is given.
    public func liveTitles() async throws -> [ArrLiveTitle] {
        let owner = kind == .radarr ? "movie" : "series"
        let query = [
            URLQueryItem(name: "page", value: "1"), URLQueryItem(name: "pageSize", value: "100"),
            URLQueryItem(name: kind == .radarr ? "includeMovie" : "includeSeries", value: "true"),
        ]
        let answer = try await read("/api/v3/queue", query)
        let rows = try Self.records(answer)
        let clipped = (answer["totalRecords"].integer ?? 0) > rows.count
        var byTitle: [Int: [JSONValue]] = [:]
        for rec in rows {
            guard let tmdb = rec[owner]["tmdbId"].integer, tmdb > 0 else { continue }
            byTitle[tmdb, default: []].append(rec)
        }
        return byTitle.keys.sorted().compactMap { tmdb in
            guard var sum = DownloadSum(ArrDownload.group(byTitle[tmdb] ?? [])) else { return nil }
            if clipped {
                sum.percent = nil
                sum.etaSeconds = nil
            }
            return ArrLiveTitle(tmdbID: tmdb, sum: sum)
        }
    }

    private func read(_ path: String, _ query: [URLQueryItem]) async throws -> JSONValue {
        let response = try await send(.get, path, query: query)
        guard (200..<300).contains(response.status) else { throw failure(response) }
        guard let value = JSONValue.parse(response.body) else { throw ArrError.notArr }
        return value
    }

    /// A queue answers as a list or as `{records: [...]}`.
    private static func records(_ answer: JSONValue) throws -> [JSONValue] {
        if let rows = answer.array ?? answer["records"].array { return rows }
        throw ArrError.failed(status: 200, message: nil)
    }
}
