import Foundation

/// Who a person page is about, as far as the place it was opened from knows them.
public struct PersonSubject: Sendable, Hashable, Codable {
    /// The film or show whose Plex cast listed the person. Its TMDB credits give the person's TMDB id.
    public struct PlexTitle: Sendable, Hashable, Codable {
        public var ratingKey: String
        public var kind: SeerrMediaKind

        public init(ratingKey: String, kind: SeerrMediaKind) {
            self.ratingKey = ratingKey
            self.kind = kind
        }

        /// An episode or season answers with its show.
        public init?(_ item: PlexMetadata) {
            switch item.type {
            case .movie: self.init(ratingKey: item.ratingKey, kind: .movie)
            case .show: self.init(ratingKey: item.ratingKey, kind: .tv)
            case .season:
                guard let show = item.parentRatingKey else { return nil }
                self.init(ratingKey: show, kind: .tv)
            case .episode:
                guard let show = item.grandparentRatingKey else { return nil }
                self.init(ratingKey: show, kind: .tv)
            default: return nil
            }
        }
    }

    public var name: String
    /// A Plex artwork path or an HTTPS picture, loaded like a cast photo.
    public var portrait: String?
    public var tmdbID: Int?
    /// The Plex tag id, for `PlexLibrary.titles(ofPerson:)`.
    public var plexPersonID: String?
    public var character: String?
    public var plexTitle: PlexTitle?
    /// `YYYY-MM-DD`; asks for photos by name when there is no TMDB id.
    public var born: String?

    public init(
        name: String, portrait: String? = nil, tmdbID: Int? = nil, plexPersonID: String? = nil,
        character: String? = nil, plexTitle: PlexTitle? = nil, born: String? = nil
    ) {
        self.name = name
        self.portrait = portrait
        self.tmdbID = tmdbID
        self.plexPersonID = plexPersonID
        self.character = character
        self.plexTitle = plexTitle
        self.born = born
    }

    /// From a Plex title's cast.
    public init(_ role: PlexRole, in item: PlexMetadata) {
        self.init(
            name: role.name, portrait: role.thumb, plexPersonID: role.id, character: role.character, plexTitle: PlexTitle(item)
        )
    }

    /// From M-Ray over `item`: a recognised person has a TMDB id, the title's own cast does not.
    public init(_ person: MRayPerson, playing item: PlexMetadata? = nil) {
        self.init(
            name: person.name, portrait: TMDBImage.portrait(person.photo), tmdbID: person.tmdbID, plexPersonID: person.plexPersonID,
            character: person.character, plexTitle: item.flatMap(PlexTitle.init)
        )
    }

    /// From the cast of a Seerr title.
    public init(_ member: SeerrCastMember) {
        self.init(
            name: member.name, portrait: TMDBImage.profile(member.profilePath), tmdbID: member.tmdbID,
            character: member.character
        )
    }

    /// The TMDB id of the one cast member with exactly this name. Two people of one name are told apart by the
    /// character; when that does not settle it either, nobody is picked.
    static func match(_ name: String, character: String?, in cast: [SeerrCastMember]) -> Int? {
        let named = cast.filter { same($0.name, name) }
        let ids = Set(named.map(\.tmdbID))
        if ids.count <= 1 { return ids.first }
        guard let character, !character.isEmpty else { return nil }
        let playing = Set(named.filter { same($0.character ?? "", character) }.map(\.tmdbID))
        return playing.count == 1 ? playing.first : nil
    }

    static func same(_ a: String, _ b: String) -> Bool {
        a.trimmingCharacters(in: .whitespaces).lowercased() == b.trimmingCharacters(in: .whitespaces).lowercased()
    }
}

extension TMDBImage {
    /// A person's picture at the size a portrait and a full-screen photo use.
    static func profile(_ path: String?) -> String? {
        guard let path, path.hasPrefix("/") else { return nil }
        return "https://image.tmdb.org/t/p/w780\(path)"
    }

    /// The same TMDB picture at portrait size, for the small headshots M-Ray sends; any other address as it is.
    static func portrait(_ address: String) -> String {
        let base = "https://image.tmdb.org/t/p/"
        guard address.hasPrefix(base), let slash = address.dropFirst(base.count).firstIndex(of: "/") else { return address }
        return profile(String(address[slash...])) ?? address
    }
}
