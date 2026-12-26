import Foundation

/// A ready-made search: a theme, with a genre for some, preset as a Refine choice. With Seerr it narrows
/// the library too (`DiscoverScan`).
public struct DiscoverMood: Sendable, Hashable, Identifiable {
    public var name: String
    public var family: DiscoverTheme.Family
    /// The TMDB film genre the mood also asks for.
    public var genre: Genre?
    /// Its related keywords count too, while it is the only theme chosen.
    public var theme: DiscoverTheme
    /// Its keywords have not been checked against real result counts; hidden unless asked for.
    public var toVerify = false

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

    /// Whether a Plex library of that kind can be narrowed at all. Without Seerr, Plex has genres only.
    public func narrowsLibrary(for kind: SeerrMediaKind, seerr: Bool) -> Bool { seerr || genre?.tmdbID(for: kind) != nil }

    /// What to show under the mood when the library cannot follow all of it.
    public func libraryNote(for kind: SeerrMediaKind, seerr: Bool) -> String? {
        guard !seerr else { return nil }
        guard let genre, narrowsLibrary(for: kind, seerr: false) else { return "Cannot narrow your library without Seerr." }
        return "Narrows your library to \(genre.title) only. The theme needs Seerr."
    }

    /// The moods on offer, with the ones still to verify only when `includingUnverified`.
    public static func moods(includingUnverified: Bool = false) -> [DiscoverMood] {
        includingUnverified ? every : every.filter { !$0.toVerify }
    }

    /// Those moods grouped by family, in `Family`'s order; families without one are left out.
    public static func families(includingUnverified: Bool = false) -> [(family: DiscoverTheme.Family, moods: [DiscoverMood])] {
        let offered = moods(includingUnverified: includingUnverified)
        return DiscoverTheme.Family.allCases.compactMap { family in
            let moods = offered.filter { $0.family == family }
            return moods.isEmpty ? nil : (family, moods)
        }
    }

    private static let every: [DiscoverMood] = [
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
        DiscoverMood(name: "Cosy", family: .feelGood, genre: nil, theme: .cosy, toVerify: true),
        DiscoverMood(name: "Joyful", family: .feelGood, genre: nil, theme: .joyful, toVerify: true),
        DiscoverMood(name: "Calm", family: .feelGood, genre: nil, theme: .calm, toVerify: true),
        DiscoverMood(name: "Relaxed", family: .feelGood, genre: nil, theme: .relaxed, toVerify: true),
    ]
}
