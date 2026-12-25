import Foundation

/// Where the Plex item behind a title Seerr calls available stands.
public enum SeerrPlexLookup: Sendable, Hashable {
    case found(PlexMetadata)
    /// The library does not list it yet: ask again after this long.
    case waiting(retryAfter: Duration)

    public var item: PlexMetadata? {
        if case .found(let item) = self { item } else { nil }
    }
}

/// Finds that item. Seerr asks Radarr and Sonarr every few minutes, so it can call a title available before
/// it has, or the server has finished, a record of it: the key Seerr gives is used when it works, else the
/// title is looked for among what the library added last. One finder serves every title page, so that a
/// title is looked for at most once in `interval` and a record is asked to be finished once.
public actor SeerrPlexFinder {
    public static let interval: Duration = .seconds(20)

    private struct Title: Hashable {
        let server: String
        let kind: SeerrMediaKind
        let tmdbID: Int
    }

    private let now: @Sendable () -> ContinuousClock.Instant
    private var looked: [Title: ContinuousClock.Instant] = [:]
    /// Keys this finder found, which Seerr may not give for a while.
    private var found: [Title: String] = [:]
    /// Records already asked to be finished, by server and key.
    private var finished: Set<String> = []

    public init(now: @escaping @Sendable () -> ContinuousClock.Instant = { .now }) {
        self.now = now
    }

    public func find(_ kind: SeerrMediaKind, tmdbID: Int, link: SeerrPlexLink?, in library: PlexLibrary) async -> SeerrPlexLookup {
        switch link {
        case .item(let key):
            if let item = try? await library.metadata(key) { return .found(item) }
        case .unconfirmed(let key):
            if let ids = try? await library.externalIDs(key), ids.contains("tmdb://\(tmdbID)"),
               let item = try? await library.metadata(key) { return .found(item) }
        case nil:
            break
        }
        let title = Title(server: library.server.id, kind: kind, tmdbID: tmdbID)
        if let key = found[title], let item = try? await library.metadata(key) { return .found(item) }
        let time = now()
        if let last = looked[title], last.duration(to: time) < Self.interval {
            return .waiting(retryAfter: Self.interval - last.duration(to: time))
        }
        looked[title] = time
        guard let entry = try? await library.latestAddition(kind, tmdbID: tmdbID),
              let item = try? await library.metadata(entry.item.ratingKey) else {
            return .waiting(retryAfter: Self.interval)
        }
        found[title] = item.ratingKey
        if entry.guids.isEmpty, finished.insert("\(title.server) \(item.ratingKey)").inserted {
            // The item opens whether or not the server is done with it.
            _ = await TimeLimit.answer(within: .seconds(5)) {
                await library.finishRecord(entry, kind: kind, tmdbID: tmdbID)
                return true
            }
        }
        return .found(item)
    }
}
