import Foundation

/// Where a title page's trailer comes from, in the order they are tried.
public enum TrailerSource: String, Sendable, Hashable, Codable {
    /// A trailer the server keeps beside the title.
    case library
    /// Plex's own online trailers, from its public catalogue.
    case plex
    /// YouTube, through the viewer's Yattee server.
    case youtube
}

/// The movie or show a trailer is wanted for, by the ids Plex's catalogue knows it by. A season or an episode has
/// none: there are no season trailers.
public struct TrailerTitle: Sendable, Hashable {
    public var kind: SeerrMediaKind
    public var name: String
    public var year: Int?
    /// The catalogue key of a `plex://` guid.
    public var catalogueKey: String?
    /// `tmdb://603`, `imdb://tt0133093` or `tvdb://121361`, for a title without a catalogue key.
    public var externalID: String?

    public init(kind: SeerrMediaKind, name: String, year: Int?, catalogueKey: String? = nil, externalID: String? = nil) {
        self.kind = kind
        self.name = name
        self.year = year
        self.catalogueKey = catalogueKey
        self.externalID = externalID
    }

    /// A title on the server; nil for anything but a movie or a show.
    public init?(_ item: PlexMetadata) {
        self.init(type: item.type, guid: item.guid, name: item.title, year: item.year)
    }

    /// The same from the fields alone, for a client that keeps its own copy of the item.
    public init?(type: PlexMediaType, guid: String?, name: String, year: Int?) {
        let kind: SeerrMediaKind
        switch type {
        case .movie: kind = .movie
        case .show: kind = .tv
        default: return nil
        }
        self.init(kind: kind, name: name, year: year, catalogueKey: PlexWatchlist.catalogueKey(guid: guid),
                  externalID: Self.externalID(legacyGuid: guid))
    }

    public init(_ title: SeerrTitle) {
        self.init(kind: title.kind, name: title.name, year: title.year, externalID: "tmdb://\(title.tmdbID)")
    }

    /// The id inside an older agent's guid, `com.plexapp.agents.imdb://tt0133093?lang=en`.
    private static func externalID(legacyGuid guid: String?) -> String? {
        guard let guid, let scheme = guid.range(of: "://") else { return nil }
        let id = guid[scheme.upperBound...].prefix { $0 != "?" && $0 != "/" }
        guard !id.isEmpty else { return nil }
        return switch guid[..<scheme.lowerBound] {
        case "com.plexapp.agents.imdb": "imdb://\(id)"
        case "com.plexapp.agents.themoviedb": "tmdb://\(id)"
        case "com.plexapp.agents.thetvdb": "tvdb://\(id)"
        default: nil
        }
    }
}

/// A video to play as it is: complete addresses that need no header and carry no token of the app's.
public struct TrailerStream: Sendable, Hashable, CustomStringConvertible, CustomReflectable {
    public var source: TrailerSource
    public var video: URL
    /// The sound, when it is a file of its own to play along with `video`.
    public var audio: URL?
    /// How sharp it is, as the height of a 16:9 picture as wide: 1080 for 1920x804.
    public var lines: Int

    public init(source: TrailerSource, video: URL, audio: URL? = nil, lines: Int) {
        self.source = source
        self.video = video
        self.audio = audio
        self.lines = lines
    }

    /// The addresses are signed, so they stay out of logs.
    public var description: String { "TrailerStream(\(source.rawValue), \(lines))" }
    public var customMirror: Mirror { Mirror(self, children: ["source": source.rawValue, "lines": lines]) }

    /// What a trailer may be: never above 1080 lines, and below 720 only when nothing else exists.
    static let most = 1080
    static let least = 720

    static func lines(width: Int, height: Int) -> Int {
        max(height, (width * 9 + 8) / 16)
    }
}

/// What a title page plays next.
public enum TrailerPick: Sendable, Hashable {
    /// The trailer the server keeps, which the page already holds.
    case library
    case online(TrailerStream)

    public var source: TrailerSource {
        switch self {
        case .library: .library
        case .online(let stream): stream.source
        }
    }
}

/// A video TMDB lists for a title.
public struct TrailerVideo: Sendable, Hashable {
    /// The part after `watch?v=`.
    public var youTubeID: String
    public var name: String
    public var isTeaser: Bool

    public init(youTubeID: String, name: String, isTeaser: Bool = false) {
        self.youTubeID = youTubeID
        self.name = name
        self.isTeaser = isTeaser
    }
}

/// What the titles of trailers say about them.
enum TrailerName {
    /// Whether a video is for one season rather than the title, unless the title itself says so ("Season of the Witch").
    static func isSeason(_ text: String, of title: TrailerTitle) -> Bool {
        let words = words(text)
        let name = Set(Self.words(title.name))
        if !name.isDisjoint(with: seasons) { return false }
        return zip(words, words.dropFirst() + [""]).contains { word, next in
            seasons.contains(word) || (word == "series" && Int(next) != nil && !name.contains(next))
        }
    }

    private static let seasons: Set<String> = ["season", "seasons", "temporada", "staffel", "saison"]

    /// Lowercase words without accents or punctuation, so "Tár: Official Trailer" and "tar official trailer" match.
    static func words(_ text: String) -> [String] {
        text.replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "’", with: "")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }

    static func contains(_ words: [String], run: [String]) -> Bool {
        guard !run.isEmpty, words.count >= run.count else { return false }
        return (0...(words.count - run.count)).contains { words[$0..<($0 + run.count)].elementsEqual(run) }
    }
}
