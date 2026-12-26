import Foundation

/// A title not in the library that the profile marked.
public struct DiscoverMark: Sendable, Hashable, Codable, Identifiable {
    public enum Reason: String, Sendable, Hashable, Codable {
        case watched, notInterested
    }

    public var kind: SeerrMediaKind
    public var tmdbID: Int
    public var name: String
    public var year: Int?
    public var reason: Reason
    public var date: Date

    public var id: String { "\(kind.rawValue)/\(tmdbID)" }
}

/// What `DiscoverFeedback.undo` needs: the title and how it was marked before.
public struct DiscoverUndo: Sendable, Hashable {
    public var id: String
    public var previous: DiscoverMark?
}

/// One profile's "Mark watched" and "Not interested" marks, newest first, kept on the device and backed up
/// with the app's settings. Only the newest `limit` are kept.
public struct DiscoverFeedback: Sendable, Hashable, Codable {
    public private(set) var marks: [DiscoverMark] = []

    public static let limit = 500
    /// How long "Undo" stays on screen.
    public static let undoWindow: Duration = .seconds(8)

    public init() {}

    /// Where the marks are kept: one blob per profile under `marquee.discover.feedback.<uuid>`.
    public static func store(_ blobs: any SettingsBlobStore) -> ProfileSettingsStore<DiscoverFeedback> {
        ProfileSettingsStore(prefix: "marquee.discover.feedback.", blobs: blobs) { DiscoverFeedback() }
    }

    /// "Mark watched" is offered for films; a series is watched episode by episode.
    public static func offersWatched(_ kind: SeerrMediaKind) -> Bool { kind == .movie }

    public func reason(for title: SeerrTitle) -> DiscoverMark.Reason? {
        marks.first { $0.id == title.id }?.reason
    }

    /// Marks `title`, replacing an earlier mark of it.
    @discardableResult
    public mutating func mark(_ title: SeerrTitle, as reason: DiscoverMark.Reason, date: Date = Date()) -> DiscoverUndo {
        let undo = DiscoverUndo(id: title.id, previous: marks.first { $0.id == title.id })
        marks.removeAll { $0.id == title.id }
        marks.insert(DiscoverMark(kind: title.kind, tmdbID: title.tmdbID, name: title.name, year: title.year, reason: reason, date: date), at: 0)
        if marks.count > Self.limit { marks.removeLast(marks.count - Self.limit) }
        return undo
    }

    public mutating func undo(_ undo: DiscoverUndo) {
        marks.removeAll { $0.id == undo.id }
        guard let previous = undo.previous else { return }
        marks.insert(previous, at: marks.firstIndex { $0.date < previous.date } ?? marks.endIndex)
    }

    /// Watched by mark or in the profile's plex.tv history: the badge for lists that show it anyway.
    public func isWatched(_ title: SeerrTitle, history: Set<WatchedMovie> = []) -> Bool {
        reason(for: title) == .watched || title.kind == .movie && history.contains(WatchedMovie(name: title.name, year: title.year))
    }

    /// Whether Discover lists leave `title` out: "Not interested" always, watched while hide watched is
    /// on. Typed searches and My Requests never hide.
    public func hides(_ title: SeerrTitle, hideWatched: Bool, history: Set<WatchedMovie> = []) -> Bool {
        reason(for: title) == .notInterested || hideWatched && isWatched(title, history: history)
    }
}
