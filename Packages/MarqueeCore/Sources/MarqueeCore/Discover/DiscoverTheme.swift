import Foundation

/// A TMDB keyword to search by. The catalogue themes come in families; one found by name has none.
public struct DiscoverTheme: Sendable, Hashable, Identifiable {
    public var keywordID: Int
    public var name: String
    public var family: Family?
    /// Other keywords that count as this theme when it is the only one chosen.
    public var related: [Int]

    public init(keywordID: Int, name: String, family: Family? = nil, related: [Int] = []) {
        self.keywordID = keywordID
        // TMDB writes its keywords in lower case.
        self.name = name.prefix(1).uppercased() + name.dropFirst()
        self.family = family
        self.related = related
    }

    public var id: Int { keywordID }

    public enum Family: Sendable, Hashable, CaseIterable {
        /// `feelGood` holds moods only, so far: it has no catalogue themes to list.
        case capers, feelGood, laughs, mindBenders, thrills, scares, realLife, places, times

        public var title: String {
            switch self {
            case .capers: "Capers and crime"
            case .feelGood: "Feel good"
            case .laughs: "Laughs"
            case .mindBenders: "Mind-benders"
            case .thrills: "Thrills"
            case .scares: "Scares"
            case .realLife: "Real life"
            case .places: "Places"
            case .times: "Times"
            }
        }

        public var themes: [DiscoverTheme] { DiscoverTheme.catalogue.filter { $0.family == self } }
    }

    /// The catalogue theme behind a TMDB keyword, or nil when it is not one of them.
    public static func catalogued(_ keywordID: Int) -> DiscoverTheme? {
        catalogue.first { $0.keywordID == keywordID }
    }

    private static func theme(_ id: Int, _ name: String, _ family: Family, _ related: [Int] = []) -> DiscoverTheme {
        DiscoverTheme(keywordID: id, name: name, family: family, related: related)
    }

    static let heist = theme(10051, "Heist", .capers, [9728, 10453, 15363]) // caper, con artist, bank robbery
    static let neoNoir = theme(207268, "Neo-noir", .capers, [9807]) // film noir
    static let whodunit = theme(12570, "Whodunit", .capers)
    static let spy = theme(470, "Spy", .capers)
    static let timeTravel = theme(4379, "Time travel", .mindBenders, [10854]) // time loop
    static let darkComedy = theme(10123, "Dark comedy", .laughs)
    static let roadTrip = theme(7312, "Road trip", .laughs)
    static let trueStory = theme(9672, "Based on a true story", .realLife)
    static let comingOfAge = theme(10683, "Coming of age", .realLife)
    static let survival = theme(10349, "Survival", .thrills)
    static let hauntedHouse = theme(3358, "Haunted house", .scares)
    static let christmas = theme(207317, "Christmas", .times)
    static let romCom = theme(9799, "Rom-com", .laughs)
    // Tone keywords for the "Feel good" moods only: without their genres they match almost anything.
    static let cosy = theme(325784, "Cosy", .feelGood, [325820, 324713, 319357, 194088, 326004, 326774])
    static let feelGood = theme(325782, "Feel good", .feelGood, [325832, 303310, 334465])

    public static let catalogue: [DiscoverTheme] = [
        heist, theme(9728, "Caper", .capers), theme(10453, "Con artist", .capers), theme(3149, "Gangster", .capers),
        neoNoir, theme(9807, "Film noir", .capers), whodunit, spy, theme(33519, "Courtroom", .capers),
        darkComedy, theme(8201, "Satire", .laughs), theme(167541, "Buddy comedy", .laughs), roadTrip,
        theme(9755, "Parody", .laughs), romCom,
        timeTravel, theme(10854, "Time loop", .mindBenders), theme(4565, "Dystopia", .mindBenders),
        theme(12190, "Cyberpunk", .mindBenders), theme(14544, "Robots", .mindBenders), theme(14909, "Alien invasion", .mindBenders),
        survival, theme(10617, "Disaster", .thrills), theme(4458, "Post-apocalyptic", .thrills),
        theme(779, "Martial arts", .thrills), theme(9715, "Superhero", .thrills), theme(292185, "Hostage", .thrills),
        theme(6956, "Treasure hunt", .thrills), theme(9748, "Revenge", .thrills),
        theme(12339, "Slasher", .scares), hauntedHouse, theme(163053, "Found footage", .scares),
        theme(12377, "Zombie", .scares), theme(3133, "Vampire", .scares), theme(161261, "Possession", .scares),
        theme(209568, "Folk horror", .scares), theme(12565, "Psychological thriller", .scares),
        trueStory, theme(5565, "Biography", .realLife), comingOfAge, theme(6270, "High school", .realLife),
        theme(9882, "Space", .places), theme(1415, "Small town", .places), theme(2041, "Island", .places),
        theme(155573, "Wild West", .places),
        christmas, theme(3335, "Halloween", .times), theme(1956, "World War II", .times), theme(2106, "Cold War", .times),
    ]
}
