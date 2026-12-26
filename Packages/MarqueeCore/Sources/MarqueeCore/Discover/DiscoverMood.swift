import Foundation

/// A ready-made search: a theme, with a genre for some, preset as a Refine choice.
public struct DiscoverMood: Sendable, Hashable, Identifiable {
    public var name: String
    public var family: DiscoverTheme.Family
    /// The TMDB film genre the mood also asks for.
    public var genre: Genre?
    /// Its related keywords count too, while it is the only theme chosen.
    public var theme: DiscoverTheme

    public enum Genre: Sendable, Hashable {
        case comedy, thriller, mystery, scienceFiction, drama, horror

        public var title: String {
            switch self {
            case .comedy: "Comedy"
            case .thriller: "Thriller"
            case .mystery: "Mystery"
            case .scienceFiction: "Science Fiction"
            case .drama: "Drama"
            case .horror: "Horror"
            }
        }

        /// TMDB's id for films or series; series have no Thriller or Horror genre.
        public func tmdbID(for kind: SeerrMediaKind) -> Int? {
            switch self {
            case .comedy: 35
            case .thriller: kind == .movie ? 53 : nil
            case .mystery: 9648
            case .scienceFiction: kind == .movie ? 878 : 10765
            case .drama: 18
            case .horror: kind == .movie ? 27 : nil
            }
        }
    }

    public var id: String { name }

    /// The Refine choice this mood presets. It keeps the two switches at their defaults.
    public func filter(for kind: SeerrMediaKind) -> DiscoverFilter {
        DiscoverFilter(kind: kind, genres: genre?.tmdbID(for: kind).map { [$0] } ?? [], themes: [theme])
    }

    /// Whether a Plex library of that kind can be narrowed at all: Plex has genres, not themes.
    public func narrowsLibrary(for kind: SeerrMediaKind) -> Bool { genre?.tmdbID(for: kind) != nil }

    /// What the mood does to the library, to show under it.
    public func libraryNote(for kind: SeerrMediaKind) -> String {
        guard let genre, narrowsLibrary(for: kind) else {
            return "Cannot narrow your library. Only More to download follows this mood."
        }
        return "Narrows your library to \(genre.title) only. The theme narrows More to download."
    }

    /// Moods grouped by family, in the themes' order; families without a mood are left out.
    public static var families: [(family: DiscoverTheme.Family, moods: [DiscoverMood])] {
        DiscoverTheme.Family.allCases.compactMap { family in
            let moods = all.filter { $0.family == family }
            return moods.isEmpty ? nil : (family, moods)
        }
    }

    public static let all: [DiscoverMood] = [
        DiscoverMood(name: "Capers", family: .capers, genre: .comedy, theme: .heist),
        DiscoverMood(name: "Heists", family: .capers, genre: .thriller, theme: .heist),
        DiscoverMood(name: "Noir", family: .capers, genre: nil, theme: .neoNoir),
        DiscoverMood(name: "Whodunits", family: .capers, genre: .mystery, theme: .whodunit),
        DiscoverMood(name: "Time travel", family: .mindBenders, genre: .scienceFiction, theme: .timeTravel),
        DiscoverMood(name: "Dark comedies", family: .laughs, genre: nil, theme: .darkComedy),
        DiscoverMood(name: "Road trips", family: .laughs, genre: nil, theme: .roadTrip),
        DiscoverMood(name: "True stories", family: .realLife, genre: .drama, theme: .trueStory),
        DiscoverMood(name: "Coming of age", family: .realLife, genre: nil, theme: .comingOfAge),
        DiscoverMood(name: "Survival", family: .thrills, genre: nil, theme: .survival),
        DiscoverMood(name: "Haunted houses", family: .scares, genre: .horror, theme: .hauntedHouse),
        DiscoverMood(name: "Spy games", family: .capers, genre: nil, theme: .spy),
        DiscoverMood(name: "Christmas", family: .times, genre: nil, theme: .christmas),
    ]
}
