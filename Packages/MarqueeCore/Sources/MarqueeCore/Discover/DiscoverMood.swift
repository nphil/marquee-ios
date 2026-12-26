import Foundation

/// A ready-made search: a theme, with genres for some, preset as a Refine choice. With Seerr it narrows
/// the library too (`DiscoverScan`).
public struct DiscoverMood: Sendable, Hashable, Identifiable {
    public var name: String
    public var family: DiscoverTheme.Family
    /// A title needs one of these genres; none asks for no genre.
    public var genres: [Genre]
    /// Titles in one of these are left out: a tone keyword alone also matches thrillers and war films.
    public var excluded: [Genre] = []
    /// Its related keywords count too, while it is the only theme chosen.
    public var theme: DiscoverTheme

    public enum Genre: Sendable, Hashable {
        case comedy, thriller, mystery, scienceFiction, drama, horror, family, romance, music, war, crime

        public var title: String {
            switch self {
            case .comedy: "Comedy"
            case .thriller: "Thriller"
            case .mystery: "Mystery"
            case .scienceFiction: "Science Fiction"
            case .drama: "Drama"
            case .horror: "Horror"
            case .family: "Family"
            case .romance: "Romance"
            case .music: "Music"
            case .war: "War"
            case .crime: "Crime"
            }
        }

        /// TMDB's id for films or series; series have no Thriller, Horror, Romance or Music genre.
        public func tmdbID(for kind: SeerrMediaKind) -> Int? {
            let film = kind == .movie
            return switch self {
            case .comedy: 35
            case .thriller: film ? 53 : nil
            case .mystery: 9648
            case .scienceFiction: film ? 878 : 10765
            case .drama: 18
            case .horror: film ? 27 : nil
            case .family: 10751
            case .romance: film ? 10749 : nil
            case .music: film ? 10402 : nil
            case .war: film ? 10752 : 10768
            case .crime: 80
            }
        }
    }

    public var id: String { name }

    /// The Refine choice this mood presets. It keeps the two switches at their defaults.
    public func filter(for kind: SeerrMediaKind) -> DiscoverFilter {
        DiscoverFilter(
            kind: kind, genres: genres.compactMap { $0.tmdbID(for: kind) },
            excludedGenres: excluded.compactMap { $0.tmdbID(for: kind) }, themes: [theme])
    }

    /// Whether a Plex library of that kind can be narrowed at all. Without Seerr, Plex has genres only.
    public func narrowsLibrary(for kind: SeerrMediaKind, seerr: Bool) -> Bool {
        seerr || genres.contains { $0.tmdbID(for: kind) != nil }
    }

    /// What to show under the mood when the library cannot follow all of it.
    public func libraryNote(for kind: SeerrMediaKind, seerr: Bool) -> String? {
        guard !seerr else { return nil }
        let titles = genres.filter { $0.tmdbID(for: kind) != nil }.map(\.title)
        guard let last = titles.last else { return "Cannot narrow your library without Seerr." }
        let listed = titles.count == 1 ? last : titles.dropLast().joined(separator: ", ") + " or " + last
        return "Narrows your library to \(listed) only. The theme needs Seerr."
    }

    /// The moods grouped by family, in `Family`'s order; families without one are left out.
    public static var families: [(family: DiscoverTheme.Family, moods: [DiscoverMood])] {
        DiscoverTheme.Family.allCases.compactMap { family in
            let moods = all.filter { $0.family == family }
            return moods.isEmpty ? nil : (family, moods)
        }
    }

    private static let serious: [Genre] = [.horror, .war, .crime, .thriller]

    public static let all: [DiscoverMood] = [
        DiscoverMood(name: "Capers", family: .capers, genres: [.comedy], theme: .heist),
        DiscoverMood(name: "Heists", family: .capers, genres: [.thriller], theme: .heist),
        DiscoverMood(name: "Noir", family: .capers, genres: [], theme: .neoNoir),
        DiscoverMood(name: "Whodunits", family: .capers, genres: [.mystery], theme: .whodunit),
        DiscoverMood(name: "Time travel", family: .mindBenders, genres: [.scienceFiction], theme: .timeTravel),
        DiscoverMood(name: "Dark comedies", family: .laughs, genres: [], theme: .darkComedy),
        DiscoverMood(name: "Road trips", family: .laughs, genres: [], theme: .roadTrip),
        DiscoverMood(name: "True stories", family: .realLife, genres: [.drama], theme: .trueStory),
        DiscoverMood(name: "Coming of age", family: .realLife, genres: [], theme: .comingOfAge),
        DiscoverMood(name: "Survival", family: .thrills, genres: [], theme: .survival),
        DiscoverMood(name: "Haunted houses", family: .scares, genres: [.horror], theme: .hauntedHouse),
        DiscoverMood(name: "Spy games", family: .capers, genres: [], theme: .spy),
        DiscoverMood(name: "Christmas", family: .times, genres: [], theme: .christmas),
        DiscoverMood(name: "Cosy", family: .feelGood, genres: [.family, .romance, .comedy], excluded: serious, theme: .cosy),
        DiscoverMood(name: "Feel good", family: .feelGood, genres: [.comedy, .family, .music], excluded: serious, theme: .feelGood),
        DiscoverMood(name: "Rom-coms", family: .feelGood, genres: [], theme: .romCom),
    ]
}
