import Foundation

/// One poster on a person page, and where it opens.
public struct PersonTitle: Sendable, Hashable, Codable, Identifiable {
    public enum Target: Sendable, Hashable, Codable {
        /// The item's page in the library.
        case library(ratingKey: String)
        /// The Discover title page, through Seerr.
        case discover(kind: SeerrMediaKind, tmdbID: Int)
    }

    public var target: Target
    public var name: String
    public var year: Int?
    public var type: PlexMediaType
    /// A library title's Plex artwork path, or a Discover title's HTTPS poster.
    public var poster: String?
    /// A Discover title's state in Seerr, such as "Requested".
    public var badge: String?

    public var id: String {
        switch target {
        case .library(let ratingKey): "library/\(ratingKey)"
        case .discover(let kind, let tmdbID): "\(kind.rawValue)/\(tmdbID)"
        }
    }

    init(_ item: PlexMetadata) {
        target = .library(ratingKey: item.ratingKey)
        type = item.type
        year = item.year
        switch item.type {
        case .episode:
            name = item.grandparentTitle ?? item.title
            poster = item.grandparentThumb ?? item.parentThumb ?? item.thumb
        case .season:
            name = item.parentTitle ?? item.title
            poster = item.thumb ?? item.parentThumb
        default:
            name = item.title
            poster = item.thumb
        }
    }

    init(_ title: SeerrTitle) {
        target = .discover(kind: title.kind, tmdbID: title.tmdbID)
        type = title.kind == .movie ? .movie : .show
        name = title.name
        year = title.year
        poster = TMDBImage.url(title.posterPath, pixels: 342)?.absoluteString
        badge = title.badge?.title
    }
}

enum PersonTitles {
    static let otherLimit = 40
    private static let newsGenre = 10763
    private static let talkGenre = 10767

    /// The library's titles of a person, newest first.
    static func ownedOrder(_ items: [IdentifiedItem]) -> [IdentifiedItem] {
        items.sorted { released($0.item) > released($1.item) }
    }

    private static func released(_ item: PlexMetadata) -> String {
        item.originallyAvailableAt ?? "\(item.year ?? 0)"
    }

    /// The person's other titles: what they played in, plus their work in the department they are known for,
    /// without titles the library's list already holds and titles without a poster. Talk shows, news and parts
    /// as themselves come after everything else; within each group the most voted for comes first. At most 40.
    static func others(_ credits: SeerrPersonCredits, department: String?, owned: [IdentifiedItem]) -> [SeerrTitle] {
        var titles: [String: (title: SeerrTitle, asThemselves: Bool)] = [:]
        let work = credits.crew.filter { $0.department == department }
        for credit in credits.cast + work {
            let title = credit.title
            guard let poster = title.posterPath, !poster.isEmpty, !title.name.isEmpty else { continue }
            let asThemselves = credit.department == nil && isAppearance(credit)
            let kept = titles[title.id]?.asThemselves ?? true
            titles[title.id] = (title, kept && asThemselves)
        }
        let library = Owned(owned)
        return titles.values.filter { !library.holds($0.title) }
            .sorted { a, b in
                if a.asThemselves != b.asThemselves { return b.asThemselves }
                let (votesA, votesB) = (a.title.voteCount ?? 0, b.title.voteCount ?? 0)
                if votesA != votesB { return votesA > votesB }
                let (dateA, dateB) = (a.title.releaseDate ?? "", b.title.releaseDate ?? "")
                return dateA != dateB ? dateA > dateB : a.title.id < b.title.id
            }
            .prefix(otherLimit).map(\.title)
    }

    /// A talk or news programme, or a part credited as "Self", "Himself", "Herself" or "Themselves".
    private static func isAppearance(_ credit: SeerrPersonCredit) -> Bool {
        if credit.title.genreIDs.contains(where: { $0 == talkGenre || $0 == newsGenre }) { return true }
        let first = credit.character?.lowercased().split { !$0.isLetter }.first
        return first.map { ["self", "himself", "herself", "themselves"].contains($0) } ?? false
    }

    /// Which catalogue titles the library's list already shows: by TMDB id and Plex key, and by name and year
    /// for an item without an id.
    struct Owned {
        private var ids: Set<String> = []
        private var ratingKeys: Set<String> = []
        private var names: [String: [Int?]] = [:]

        init(_ items: [IdentifiedItem]) {
            for entry in items {
                let item = entry.item
                ratingKeys.insert(item.ratingKey)
                if let show = item.grandparentRatingKey { ratingKeys.insert(show) }
                if let show = item.parentRatingKey, item.type == .season { ratingKeys.insert(show) }
                let kind: SeerrMediaKind = item.type == .movie ? .movie : .tv
                let tmdb = item.type == .movie || item.type == .show
                    ? entry.externalIDs.first { $0.hasPrefix("tmdb://") }.flatMap { Int($0.dropFirst(7)) } : nil
                if let tmdb {
                    ids.insert("\(kind.rawValue)/\(tmdb)")
                } else {
                    let title = PersonTitle(item)
                    // An episode's year is not its show's.
                    names[Self.key(kind, title.name), default: []].append(item.type == .movie || item.type == .show ? item.year : nil)
                }
            }
        }

        func holds(_ title: SeerrTitle) -> Bool {
            if ids.contains(title.id) { return true }
            if [title.media?.ratingKey, title.media?.ratingKey4K].contains(where: { $0.map(ratingKeys.contains) ?? false }) {
                return true
            }
            return names[Self.key(title.kind, title.name)]?.contains { year in
                guard let year, let other = title.year else { return true }
                return abs(year - other) <= 1
            } ?? false
        }

        private static func key(_ kind: SeerrMediaKind, _ name: String) -> String {
            "\(kind.rawValue)/\(name.lowercased().filter { $0.isLetter || $0.isNumber })"
        }
    }
}

extension PlexLibrary {
    /// `titles(ofPerson:)` with each item's TMDB id, to tell the person's other titles from these.
    func identifiedTitles(ofPerson id: String) async throws -> [IdentifiedItem] {
        try await identified("/library/people/\(id)/media", [], headers: [:])
    }

    /// The tag ids the libraries hold under exactly this name, in the server's order: an actor and a director of
    /// one name have one each.
    func personIDs(named name: String) async throws -> [String] {
        var seen: Set<String> = []
        return try await search(name).flatMap(\.directories)
            .filter { PersonSubject.same($0.tag ?? $0.title, name) }
            .compactMap(\.id)
            .filter { seen.insert($0).inserted }
    }
}
