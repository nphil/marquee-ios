import Foundation

/// Which catalogue title an item is: the server's Guid list, and for an item it has none for, the
/// `{tmdb-603}` its folder is named with.
extension PlexLibrary {
    /// How many of each library's latest additions a title is looked for among.
    static let latestCount = 40

    /// The item's ids at IMDb, TMDB and TVDB, as `imdb://tt0133093`. A film the server lists without any
    /// gets the TMDB id its folder names.
    public func externalIDs(_ ratingKey: String) async throws -> [String] {
        try await identified(ratingKey)?.externalIDs ?? []
    }

    /// Several items in one request; keys the server no longer has are missing from the answer.
    func identified(ratingKeys: [String]) async throws -> [IdentifiedItem] {
        do {
            return try await identified("/library/metadata/\(ratingKeys.joined(separator: ","))", [], headers: [:])
        } catch PlexError.server(status: 404, message: _) {
            return []
        }
    }

    func identified(_ ratingKey: String) async throws -> IdentifiedItem? {
        try await identified("/library/metadata/\(ratingKey)", [], headers: [:]).first
    }

    /// The movie or show among what its libraries added last, by TMDB id, else by the folder's name. A show
    /// has no files of its own, so its folder is read from the latest episodes.
    func latestAddition(_ kind: SeerrMediaKind, tmdbID: Int) async throws -> IdentifiedItem? {
        let libraries = try await sections().filter { $0.type == (kind == .movie ? .movie : .show) }
        let titles = try await latest(kind == .movie ? .movie : .show, in: libraries)
        if let match = titles.first(where: { $0.guids.contains("tmdb://\(tmdbID)") })
            ?? titles.first(where: { $0.item.folderTMDBID == tmdbID }) {
            return match
        }
        guard kind == .tv else { return nil }
        let episodes = try await latest(.episode, in: libraries)
        guard let show = episodes.first(where: { $0.item.folderTMDBID == tmdbID })?.item.grandparentRatingKey else { return nil }
        return try await identified(show)
    }

    /// Has the server finish a record it added without ids: an unmatched one is matched to the TMDB title,
    /// any other is refreshed. Only the server's owner may; a refusal or failure is left at that.
    func finishRecord(_ entry: IdentifiedItem, kind: SeerrMediaKind, tmdbID: Int) async {
        guard server.isOwned else { return }
        let key = entry.item.ratingKey
        let guid = entry.item.guid ?? ""
        guard guid.isEmpty || guid.hasPrefix("local://") || guid.contains("agents.none") else {
            try? await refresh(key)
            return
        }
        let search = [
            URLQueryItem(name: "manual", value: "1"),
            URLQueryItem(name: "title", value: "tmdb-\(tmdbID)"),
            URLQueryItem(name: "agent", value: kind == .movie ? "tv.plex.agents.movie" : "tv.plex.agents.series"),
        ]
        guard let response = try? await send(.get, "/library/metadata/\(key)/matches", search, headers: [:]),
              let results = try? PlexJSON.decode(MatchEnvelope.self, from: response.body).results,
              results.count == 1 else { return }
        let match = [URLQueryItem(name: "guid", value: results[0].guid), URLQueryItem(name: "name", value: results[0].name)]
        _ = try? await send(.put, "/library/metadata/\(key)/match", match, headers: [:], idempotent: false)
    }

    private func latest(_ type: PlexMediaType, in libraries: [PlexLibrarySection]) async throws -> [IdentifiedItem] {
        let query = SectionQuery(type: type, sort: .recentlyAdded).queryItems
        let paging = [PlexHeader.containerStart: "0", PlexHeader.containerSize: String(Self.latestCount)]
        var items: [IdentifiedItem] = []
        for library in libraries {
            items += try await identified("/library/sections/\(library.key)/all", query, headers: paging)
        }
        return items
    }

    func identified(_ path: String, _ query: [URLQueryItem], headers: [String: String]) async throws -> [IdentifiedItem] {
        let query = query + [URLQueryItem(name: "includeGuids", value: "1")]
        let response = try await send(.get, path, query, headers: headers)
        return try PlexJSON.decode(IdentifiedEnvelope.self, from: response.body).items
    }
}

extension PlexMetadata {
    /// The TMDB id in the name of a folder the item's file is in, as `Title (1999) {tmdb-603}`.
    var folderTMDBID: Int? {
        for file in media.lazy.flatMap(\.parts).compactMap(\.file) {
            for folder in file.split(whereSeparator: { $0 == "/" || $0 == "\\" }).dropLast().reversed() {
                guard folder.hasSuffix("}"), let tag = folder.range(of: "{tmdb-", options: .backwards),
                      let id = Int(folder[tag.upperBound...].dropLast()) else { continue }
                return id
            }
        }
        return nil
    }
}

/// An item with the ids `includeGuids=1` adds to it.
struct IdentifiedItem: Decodable {
    let item: PlexMetadata
    /// The server's own list; empty for a record it has not finished.
    let guids: [String]

    var externalIDs: [String] {
        guard guids.isEmpty, item.type == .movie, let id = item.folderTMDBID else { return guids }
        return ["tmdb://\(id)"]
    }

    private struct Guid: Decodable {
        let id: String
    }

    private enum CodingKeys: String, CodingKey { case guids = "Guid" }

    init(from decoder: any Decoder) throws {
        item = try PlexMetadata(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let list: [Guid] = c.list(.guids)
        guids = list.map(\.id)
    }
}

private struct IdentifiedEnvelope: Decodable {
    let items: [IdentifiedItem]

    private struct Container: Decodable {
        let items: [IdentifiedItem]

        enum CodingKeys: String, CodingKey { case items = "Metadata" }

        init(from decoder: any Decoder) throws {
            items = try decoder.container(keyedBy: CodingKeys.self).list(.items)
        }
    }

    enum CodingKeys: String, CodingKey { case container = "MediaContainer" }

    init(from decoder: any Decoder) throws {
        items = try decoder.container(keyedBy: CodingKeys.self).decode(Container.self, forKey: .container).items
    }
}

/// The titles a manual match search offers for an item.
private struct MatchEnvelope: Decodable {
    let results: [Result]

    struct Result: Decodable {
        let guid: String
        let name: String
    }

    private struct Container: Decodable {
        let results: [Result]

        enum CodingKeys: String, CodingKey { case results = "SearchResult" }

        init(from decoder: any Decoder) throws {
            results = try decoder.container(keyedBy: CodingKeys.self).list(.results)
        }
    }

    enum CodingKeys: String, CodingKey { case container = "MediaContainer" }

    init(from decoder: any Decoder) throws {
        results = try decoder.container(keyedBy: CodingKeys.self).decode(Container.self, forKey: .container).results
    }
}
