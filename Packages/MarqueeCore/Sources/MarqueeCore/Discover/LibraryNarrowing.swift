import Foundation

/// A library list narrowed by a Refine choice, and what of the choice Plex could not apply.
public struct LibraryNarrowing: Sendable, Hashable {
    /// The list to read.
    public var query: SectionQuery
    /// Choices Plex filtered by.
    public var applied: [DiscoverFilter.Field]
    /// Chosen but not filtered by: themes, streaming services and MDBList's scores are not in Plex.
    public var unapplied: [DiscoverFilter.Field]
    /// The library has no such genre or language, so nothing in it matches; do not read `query`.
    public var matchesNothing: Bool
}

extension DiscoverFilter {
    /// Choices a Plex library cannot filter by.
    public var libraryUnapplied: [Field] {
        fields.filter {
            switch $0 {
            case .themes, .streaming, .upcoming: true
            case .rating: !listFloors.isEmpty
            case .genres, .years, .language, .length: false
            }
        }
    }

    /// With Seerr, take both halves from `DiscoverScan`; without it, narrow and say what was left out.
    public var libraryNeedsScan: Bool { !libraryUnapplied.isEmpty }

    /// Whether a film has an audio track in the chosen language. Series, and items listing no tracks, pass.
    func hasAudio(for item: PlexMetadata) -> Bool {
        guard kind == .movie, let language, language != Self.anyLanguage else { return true }
        let tracks = item.media.flatMap(\.parts).flatMap(\.streams).filter { $0.kind == .audio }
        let wanted = Self.languageCodes(language)
        return tracks.isEmpty || tracks.contains { track in
            [track.languageCode, track.languageTag?.split(separator: "-").first.map(String.init)]
                .contains { $0.map { wanted.contains($0.lowercased()) } == true }
        }
    }

    /// An ISO 639-1 code as Plex may write it.
    private static func languageCodes(_ code: String) -> Set<String> {
        var codes: Set<String> = [code.lowercased()]
        if let alpha3 = Locale.LanguageCode(code).identifier(.alpha3) { codes.insert(alpha3) }
        return codes
    }

    /// `base` narrowed by this choice. `genres` and `languages` are the library's own, from
    /// `PlexLibrary.genres(in:)` and `audioLanguages(in:type:)`.
    ///
    /// Plex has no TMDB ids or original language on its tags: genres are matched by name, language by the
    /// audio track, and the TMDB score floor by Plex's audience score, which its agent may take elsewhere.
    public func narrowing(_ base: SectionQuery, genres sectionGenres: [PlexDirectory] = [], languages: [PlexDirectory] = []) -> LibraryNarrowing {
        var query = base
        var matchesNothing = false
        let unapplied = libraryUnapplied
        func add(_ name: String, _ value: String) { query.filters.append(URLQueryItem(name: name, value: value)) }

        if !genres.isEmpty {
            let wanted = Set(genres.flatMap(Self.plexGenreNames(tmdbID:)))
            let keys = sectionGenres.filter { wanted.contains(Self.folded($0.title)) }.map(\.key)
            if keys.isEmpty { matchesNothing = true } else { add("genre", keys.joined(separator: ",")) }
        }
        if !droppedGenres.isEmpty {
            let unwanted = Set(droppedGenres.flatMap(Self.plexGenreNames(tmdbID:)))
            let keys = sectionGenres.filter { unwanted.contains(Self.folded($0.title)) }.map(\.key)
            if !keys.isEmpty { add("genre!", keys.joined(separator: ",")) }
        }
        // Plex's `>>=` and `<<=` are strictly greater and less.
        if let from = years?.from { add("year>>", String(from - 1)) }
        if let to = years?.to { add("year<<", String(to + 1)) }
        if let floor = minimum(.tmdb) {
            add("audienceRating>>", String(format: "%.1f", floor - 0.1))
        }
        if let language, language != Self.anyLanguage {
            if let key = Self.languageKey(language, in: languages) {
                add(kind == .movie ? "audioLanguage" : "episode.audioLanguage", key)
            } else {
                matchesNothing = true
            }
        }
        if kind == .movie, let length {
            let minutes = length.minutes
            if let low = minutes.min { add("duration>>", String(low * 60_000 - 1)) }
            // Whole minutes: "90 or less" includes 90 minutes and 59 seconds.
            if let high = minutes.max { add("duration<<", String((high + 1) * 60_000)) }
        }
        if hideWatched { query.unwatchedOnly = true }
        let applied = fields.filter { !unapplied.contains($0) && !($0 == .language && language == Self.anyLanguage) }
        return LibraryNarrowing(query: query, applied: applied, unapplied: unapplied, matchesNothing: matchesNothing)
    }

    /// The Plex genre names, folded, that stand for a TMDB genre id of films or series.
    static func plexGenreNames(tmdbID: Int) -> [String] {
        switch tmdbID {
        case 28: ["action", "actionadventure"]
        case 12: ["adventure", "actionadventure"]
        case 16: ["animation", "anime"]
        case 35: ["comedy"]
        case 80: ["crime"]
        case 99: ["documentary"]
        case 18: ["drama"]
        case 10751: ["family"]
        case 14: ["fantasy", "scififantasy", "sciencefictionfantasy"]
        case 36: ["history"]
        case 27: ["horror"]
        case 10402: ["music", "musical"]
        case 9648: ["mystery"]
        case 10749: ["romance"]
        case 878: ["sciencefiction", "scifi", "scififantasy", "sciencefictionfantasy"]
        case 10770: ["tvmovie"]
        case 53: ["thriller"]
        case 10752: ["war", "warpolitics"]
        case 37: ["western"]
        case 10759: ["actionadventure", "action", "adventure"]
        case 10762: ["kids", "children"]
        case 10763: ["news"]
        case 10764: ["reality"]
        case 10765: ["scififantasy", "sciencefictionfantasy", "sciencefiction", "scifi", "fantasy"]
        case 10766: ["soap"]
        case 10767: ["talk", "talkshow"]
        case 10768: ["warpolitics", "war"]
        default: []
        }
    }

    private static func folded(_ name: String) -> String {
        name.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// The library's audio-language choice for an ISO 639-1 code: by either code or the English name.
    private static func languageKey(_ code: String, in languages: [PlexDirectory]) -> String? {
        let locale = Locale(identifier: "en")
        let wanted = languageCodes(code)
        let name = locale.localizedString(forLanguageCode: code)?.lowercased()
        return languages.first { wanted.contains($0.key.lowercased()) || $0.title.lowercased() == name }?.key
    }
}

extension PlexLibrary {
    /// `base` narrowed by `filter`, reading the library's genres and languages only when it asks for them.
    public func narrowing(in sectionKey: String, base: SectionQuery, by filter: DiscoverFilter) async throws -> LibraryNarrowing {
        async let genres = filter.genres.isEmpty && filter.droppedGenres.isEmpty ? [] : self.genres(in: sectionKey)
        let needsLanguages = filter.language != nil && filter.language != DiscoverFilter.anyLanguage
        async let languages = needsLanguages
            ? audioLanguages(in: sectionKey, type: filter.kind == .movie ? .movie : .episode) : []
        return filter.narrowing(base, genres: try await genres, languages: try await languages)
    }
}
