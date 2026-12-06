import Foundation

/// One of the mood cards on the Find screen: a theme, often narrowed to a genre.
public struct SeerrMood: Sendable, Hashable, Identifiable {
    public var id: String
    public var title: String
    /// TMDB's genre id, for films only (a show's genre ids differ); nil when the mood is its theme alone.
    public var genre: Int?
    public var theme: SeerrKeyword

    /// The browse a mood opens. Films ask for real films only; a show takes the theme alone.
    public func query(_ kind: SeerrMediaKind) -> SeerrBrowseQuery {
        SeerrBrowseQuery(
            kind: kind, genre: kind == .movie ? genre : nil, keywords: [theme.id], realFilms: kind == .movie)
    }

    /// The genre's English name, which the library's own genres share.
    public var genreName: String? { genre.flatMap { SeerrMoods.genreNames[$0] } }
}

/// A group of themes that feel alike, as the theme sheet lists them.
public struct SeerrThemeFamily: Sendable, Hashable, Identifiable {
    public var title: String
    public var themes: [SeerrKeyword]

    public var id: String { title }
}

/// The 13 moods, the 49 themes under 8 families, the themes a lone theme stands for, and the rule
/// for "Real films only", as data. The names are English wordings of the ones the apps carry.
public enum SeerrMoods {
    /// Titles with fewer votes than this have scores too thin to rank by.
    public static let realVotes = 200
    /// Films shorter than this many minutes are shorts and clips.
    public static let realMinutes = 70
    /// TMDB's TV Movie genre. Seerr's discover takes `genre` as `with_genres` only, so it cannot leave it
    /// out; `SeerrTitle.isTVMovie` lets a page hide those titles itself.
    public static let tvMovieGenre = 10770

    /// What a lone theme stands for, each an id TMDB lists under its own name.
    public static let related: [Int: [Int]] = [
        // heist, caper, con artist, bank robbery, bank heist
        10051: [10051, 9728, 10453, 15363, 191_845],
        // neo-noir, film noir
        207_268: [207_268, 9807],
        // time travel, time loop
        4379: [4379, 10854],
    ]

    /// The real-films rule on a list of films: no TV movies, at least the vote and runtime floors. The
    /// first two are what a `realFilms` query asks Seerr for; the TV Movie genre is left to the page.
    public static func isReal(_ title: SeerrTitle, runtime: Int? = nil) -> Bool {
        guard title.kind == .movie else { return true }
        return !title.isTVMovie && title.voteCount >= realVotes && (runtime.map { $0 >= realMinutes } ?? true)
    }

    /// The titles of a real-films list that a page shows.
    public static func hidingTVMovies(_ titles: [SeerrTitle]) -> [SeerrTitle] {
        titles.filter { !$0.isTVMovie }
    }

    static func theme(_ id: Int, _ name: String) -> SeerrKeyword { SeerrKeyword(id: id, name: name) }

    public static let moods: [SeerrMood] = [
        SeerrMood(id: "caper", title: "Caper", genre: 35, theme: theme(10051, "Heist")),
        SeerrMood(id: "heist", title: "Heist", genre: 53, theme: theme(10051, "Heist")),
        SeerrMood(id: "noir", title: "Noir", genre: nil, theme: theme(207_268, "Neo-noir")),
        SeerrMood(id: "whodunit", title: "Whodunit", genre: 9648, theme: theme(12570, "Whodunit")),
        SeerrMood(id: "time", title: "Time travel", genre: 878, theme: theme(4379, "Time travel")),
        SeerrMood(id: "dark", title: "Dark comedy", genre: nil, theme: theme(10123, "Dark comedy")),
        SeerrMood(id: "road", title: "Road trip", genre: nil, theme: theme(7312, "Road trip")),
        SeerrMood(id: "true", title: "True story", genre: 18, theme: theme(9672, "True story")),
        SeerrMood(id: "coming", title: "Coming of age", genre: nil, theme: theme(10683, "Coming of age")),
        SeerrMood(id: "survival", title: "Survival", genre: nil, theme: theme(10349, "Survival")),
        SeerrMood(id: "haunted", title: "Haunted house", genre: 27, theme: theme(3358, "Haunted house")),
        SeerrMood(id: "spy", title: "Spy", genre: nil, theme: theme(470, "Spy")),
        SeerrMood(id: "xmas", title: "Christmas", genre: nil, theme: theme(207_317, "Christmas")),
    ]

    public static let families: [SeerrThemeFamily] = [
        SeerrThemeFamily(title: "Capers", themes: [
            theme(10051, "Heist"), theme(9728, "Caper"), theme(10453, "Con artist"), theme(3149, "Gangster"),
            theme(207_268, "Neo-noir"), theme(9807, "Film noir"), theme(12570, "Whodunit"), theme(470, "Spy"),
            theme(33519, "Courtroom"),
        ]),
        SeerrThemeFamily(title: "Laughs", themes: [
            theme(10123, "Dark comedy"), theme(8201, "Satire"), theme(167_541, "Buddy comedy"),
            theme(7312, "Road trip"), theme(9755, "Parody"), theme(9799, "Rom-com"),
        ]),
        SeerrThemeFamily(title: "Mind", themes: [
            theme(4379, "Time travel"), theme(10854, "Time loop"), theme(4565, "Dystopia"), theme(12190, "Cyberpunk"),
            theme(14544, "Robots"), theme(14909, "Alien invasion"),
        ]),
        SeerrThemeFamily(title: "Thrills", themes: [
            theme(10349, "Survival"), theme(10617, "Disaster"), theme(4458, "Post-apocalyptic"),
            theme(779, "Martial arts"), theme(9715, "Superhero"), theme(292_185, "Hostage"),
            theme(6956, "Treasure hunt"), theme(9748, "Revenge"),
        ]),
        SeerrThemeFamily(title: "Scares", themes: [
            theme(12339, "Slasher"), theme(3358, "Haunted house"), theme(163_053, "Found footage"),
            theme(12377, "Zombie"), theme(3133, "Vampire"), theme(161_261, "Possession"),
            theme(209_568, "Folk horror"), theme(12565, "Psychological thriller"),
        ]),
        SeerrThemeFamily(title: "Real", themes: [
            theme(9672, "True story"), theme(5565, "Biography"), theme(10683, "Coming of age"),
            theme(6270, "High school"),
        ]),
        SeerrThemeFamily(title: "Places", themes: [
            theme(9882, "Space"), theme(1415, "Small town"), theme(2041, "Island"), theme(155_573, "Wild west"),
        ]),
        SeerrThemeFamily(title: "Times", themes: [
            theme(207_317, "Christmas"), theme(3335, "Halloween"), theme(1956, "World War II"),
            theme(2106, "Cold war"),
        ]),
    ]

    /// How many themes the sheet lists without typing.
    public static var themeCount: Int { families.reduce(0) { $0 + $1.themes.count } }

    /// A listed theme's name.
    public static func themeName(_ id: Int) -> String? {
        families.lazy.flatMap(\.themes).first { $0.id == id }?.name
    }

    /// The family a mood stands under: the one that lists its theme.
    public static func family(of mood: SeerrMood) -> SeerrThemeFamily? {
        families.first { $0.themes.contains { $0.id == mood.theme.id } }
    }

    /// The moods that stand under a family.
    public static func moods(in family: SeerrThemeFamily) -> [SeerrMood] {
        moods.filter { mood in family.themes.contains { $0.id == mood.theme.id } }
    }

    /// TMDB's film genre names, which the library's own genres share.
    public static let genreNames: [Int: String] = [
        28: "Action", 12: "Adventure", 16: "Animation", 35: "Comedy", 80: "Crime", 99: "Documentary", 18: "Drama",
        10751: "Family", 14: "Fantasy", 36: "History", 27: "Horror", 10402: "Music", 9648: "Mystery",
        10749: "Romance", 878: "Science Fiction", 53: "Thriller", 10752: "War", 37: "Western",
    ]
}
