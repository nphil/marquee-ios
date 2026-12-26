import Foundation

/// What Refine and Moods hold on one screen: the parts shown as chips, and the filter they add up to.
public struct DiscoverChoice: Sendable, Hashable {
    /// Refine's own rows, without what the mood adds.
    public var refine: DiscoverFilter
    public var mood: DiscoverMood?
    /// A genre only the library has, by its Plex title; it narrows owned titles only.
    public var libraryGenre: String?
    /// Discover leaves watched titles out from the start, so there it is no choice of its own.
    public let hidesWatchedFromStart: Bool

    public init(kind: SeerrMediaKind = .movie, hidesWatched: Bool, realFilmsOnly: Bool = true) {
        refine = DiscoverFilter(kind: kind, hideWatched: hidesWatched, realFilmsOnly: realFilmsOnly)
        hidesWatchedFromStart = hidesWatched
    }

    /// One removable part of the choice.
    public enum Part: Sendable, Hashable {
        case mood, genre(Int), libraryGenre, years, theme(Int), rating(RatingSource), language, length, streaming, upcoming, hideWatched
    }

    public struct Chip: Sendable, Hashable, Identifiable {
        public var part: Part
        public var title: String

        public var id: Part { part }
    }

    /// The search all parts add up to. Genres picked in Refine take the place of the mood's own; themes add up.
    public var filter: DiscoverFilter {
        var filter = refine
        if let mood {
            let preset = mood.filter(for: refine.kind)
            if filter.genres.isEmpty { filter.genres = preset.genres }
            filter.excludedGenres = preset.excludedGenres
            filter.themes = preset.themes + refine.themes.filter { !preset.themes.contains($0) }
        }
        return filter
    }

    /// The parts in force, the mood first.
    public var chips: [Chip] {
        var chips: [Chip] = []
        func add(_ part: Part, _ title: String?) {
            if let title { chips.append(Chip(part: part, title: title)) }
        }
        add(.mood, mood?.name)
        for genre in refine.genres { add(.genre(genre), DiscoverGenre.title(genre)) }
        add(.libraryGenre, libraryGenre)
        add(.years, refine.years?.title())
        for theme in refine.themes { add(.theme(theme.keywordID), theme.name) }
        for floor in refine.ratings { add(.rating(floor.source), "\(floor.source.title) \(floor.title)") }
        add(.language, refine.language.map(DiscoverFilter.languageTitle))
        add(.length, refine.kind == .movie ? refine.length?.title : nil)
        add(.streaming, refine.streaming?.name)
        add(.upcoming, refine.upcoming ? "Upcoming" : nil)
        add(.hideWatched, refine.hideWatched && !hidesWatchedFromStart ? "Unwatched" : nil)
        return chips
    }

    /// Whether anything narrows the list.
    public var isActive: Bool { mood != nil || refineIsActive }
    /// Whether Refine itself holds a choice.
    public var refineIsActive: Bool { chips.contains { $0.part != .mood } }

    public mutating func remove(_ part: Part) {
        switch part {
        case .mood: mood = nil
        case .genre(let id): refine.genres.removeAll { $0 == id }
        case .libraryGenre: libraryGenre = nil
        case .years: refine.years = nil
        case .theme(let id): refine.themes.removeAll { $0.keywordID == id }
        case .rating(let source): refine.setMinimum(nil, source)
        case .language: refine.language = nil
        case .length: refine.length = nil
        case .streaming: refine.streaming = nil
        case .upcoming: refine.upcoming = false
        case .hideWatched: refine.hideWatched = false
        }
    }

    public func without(_ part: Part) -> DiscoverChoice {
        var choice = self
        choice.remove(part)
        return choice
    }

    /// Drops the mood and every row; the kind and "Real films only" stay.
    public mutating func clear() {
        self = DiscoverChoice(kind: refine.kind, hidesWatched: hidesWatchedFromStart, realFilmsOnly: refine.realFilmsOnly)
    }

    /// Drops Refine's rows and keeps the mood.
    public mutating func clearRefine() {
        let mood = mood
        clear()
        self.mood = mood
    }

    /// Changes between films and series, keeping what the other kind also has.
    public mutating func setKind(_ kind: SeerrMediaKind) {
        guard kind != refine.kind else { return }
        refine.kind = kind
        var genres: [Int] = []
        for genre in refine.genres.compactMap({ DiscoverGenre.id($0, for: kind) }) where !genres.contains(genre) { genres.append(genre) }
        refine.genres = genres
        let sources = DiscoverFilter.ratingSources(for: kind, mdblist: true)
        for floor in refine.ratings where !sources.contains(floor.source) { refine.setMinimum(nil, floor.source) }
        if kind == .tv { refine.length = nil }
        libraryGenre = nil
    }
}

extension DiscoverFilter {
    /// The English name of a language choice.
    public static func languageTitle(_ code: String) -> String {
        guard code != anyLanguage else { return "All languages" }
        return Locale(identifier: "en").localizedString(forLanguageCode: code) ?? code.uppercased()
    }
}

extension YearRange {
    /// `This year`, `Last 5 years`, `1990s`, `1994`, `1994–1998`, `Since 1994`, or `Up to 1959`.
    public func title(today: Date = Date()) -> String {
        if self == .thisYear(today: today) { return "This year" }
        if self == .lastFiveYears(today: today) { return "Last 5 years" }
        return switch (from, to) {
        case (let from?, let to?) where from == to: "\(from)"
        case (let from?, let to?) where from % 10 == 0 && to == from + 9: "\(from)s"
        case (let from?, let to?): "\(from)–\(to)"
        case (let from?, nil): "Since \(from)"
        case (nil, let to?): "Up to \(to)"
        case (nil, nil): "Any year"
        }
    }
}
