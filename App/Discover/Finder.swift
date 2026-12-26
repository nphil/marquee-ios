import MarqueeCore
import SwiftUI

/// A results page opened with a filter already chosen: a Discover shelf's "See all", a genre card, or a theme
/// on a title page.
struct FinderSeed: Hashable, Sendable {
    /// The page's title until the filter is changed.
    var title: String
    var place: Finder.Place
    var choice: DiscoverChoice
    var trending = false

    static func shelf(_ shelf: SeerrShelf) -> FinderSeed {
        var choice = DiscoverChoice(hidesWatched: true)
        if let filter = shelf.filter {
            choice.setKind(filter.kind)
            choice.refine.upcoming = filter.upcoming
        }
        return FinderSeed(title: shelf.title, place: .discover, choice: choice, trending: shelf.filter == nil)
    }

    static func genre(_ genre: SeerrGenre, kind: SeerrMediaKind) -> FinderSeed {
        var choice = DiscoverChoice(kind: kind, hidesWatched: true)
        choice.refine.genres = [genre.id]
        return FinderSeed(title: genre.name, place: .discover, choice: choice)
    }

    /// Titles with this theme, the library's own first.
    static func theme(_ theme: DiscoverTheme, kind: SeerrMediaKind) -> FinderSeed {
        var choice = DiscoverChoice(kind: kind, hidesWatched: false)
        choice.refine.themes = [theme]
        return FinderSeed(title: theme.name, place: .everything, choice: choice)
    }
}

/// One page's Refine and Moods: what is picked and what it finds. Movies, TV Shows and a theme's list look in the
/// library first and add what Seerr can download; Discover looks only at what is not in the library.
@MainActor @Observable
final class Finder {
    enum Place: String, Hashable, Sendable {
        case movies, shows, discover
        /// A list of both kinds with the library's titles first, such as a theme's.
        case everything

        /// Movies and TV Shows hold one kind; the others switch between both.
        var fixedKind: SeerrMediaKind? {
            switch self {
            case .everything, .discover: nil
            case .movies: .movie
            case .shows: .tv
            }
        }
    }

    let place: Place
    let seed: FinderSeed?
    var choice: DiscoverChoice
    var sort = DiscoverSort.popular
    var order = DiscoverResults.LibraryOrder()
    var refining = false
    /// Every owned title shows, not only the first rows above "More to download".
    var showsAllOwned = false
    /// Bumped by "Try again" and by pull to refresh.
    private(set) var attempt = 0
    let results = DiscoverResults()
    @ObservationIgnored private var loaded: Key?

    init(_ place: Place) {
        self.place = place
        seed = nil
        choice = DiscoverChoice(kind: place.fixedKind ?? .movie, hidesWatched: place == .discover)
    }

    init(seed: FinderSeed) {
        place = seed.place
        self.seed = seed
        choice = seed.choice
    }

    /// The page shows what was found instead of its own rows. A results page always does.
    var isActive: Bool { seed != nil || choice.isActive }

    private var isTrending: Bool { seed?.trending == true && !choice.isActive && choice.refine.kind == seed?.choice.refine.kind }

    /// A results page keeps the name it was opened with only while its filter is the one it was opened with.
    var title: String {
        guard let seed else { return "" }
        if seed.choice.chips == choice.chips, seed.choice.refine.kind == choice.refine.kind { return seed.title }
        return choice.refine.kind == .movie ? "Movies" : "TV Shows"
    }

    /// The library sorts its own titles; Seerr's sort applies in Discover and when themes had to be matched by hand.
    var sortsLikeDiscover: Bool { place == .discover || results.isScan }

    /// Trending comes in Seerr's order.
    var canSort: Bool { !isTrending }

    /// "16 titles" in Discover, "3 in your library" elsewhere; nil until known.
    var countLine: String? {
        if place == .discover {
            return results.moreCount.map { "\($0.title) \($0 == .exact(1) ? "title" : "titles")" }
        }
        return results.ownedCount.map { "\($0.title) in your library" }
    }

    func retry() {
        attempt += 1
    }

    /// Everything a page's results depend on.
    struct Key: Equatable {
        var choice: DiscoverChoice
        var sort: DiscoverSort
        var order: DiscoverResults.LibraryOrder
        /// What the results came from: when it changes they are read afresh.
        var source: Source

        struct Source: Equatable {
            var library: ObjectIdentifier?
            var sections: [String]?
            var seerr: ObjectIdentifier?
            var mdblist: Bool
            var realFilmsOnly: Bool
            var revision: Int
            var attempt: Int
        }
    }

    func key(_ session: AppSession, library: PlexLibrary?, sections: [String]?, revision: Int) -> Key? {
        guard isActive else { return nil }
        return Key(
            choice: choice, sort: sort, order: order,
            source: .init(
                library: library?.instance, sections: sections, seerr: session.seerr.client.map(ObjectIdentifier.init),
                mdblist: session.mdblist.isActive, realFilmsOnly: session.seerr.realFilmsOnly, revision: revision, attempt: attempt
            )
        )
    }

    /// Finds what `key` asks for. Coming back to the page finds it as it was left.
    func load(_ key: Key?, session: AppSession, library: PlexLibrary?, sections: [String]?) async {
        guard let key else {
            loaded = nil
            results.forget()
            return
        }
        guard key != loaded else { return }
        if let loaded {
            // Several switches flipped in a row ask once.
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            if loaded.source != key.source { results.forget() }
        }
        if choice.refine.hideWatched { session.discover.readHistory(session.plexTV?.http) }
        hide(session)
        if loaded?.choice != key.choice { showsAllOwned = false }

        var keys = sections ?? []
        if place != .discover, sections == nil, let library { keys = await Self.sections(library, kind: choice.refine.kind, session: session) }
        guard !Task.isCancelled else { return }
        var asked = key.choice
        asked.refine.realFilmsOnly = session.seerr.realFilmsOnly
        await results.show(
            asked, sort: sort, order: order, trending: isTrending,
            sources: .init(library: place == .discover ? nil : library, sections: keys, seerr: session.seerr.client, scores: session.mdblist.client)
        )
        if !Task.isCancelled { loaded = key }
    }

    /// Leaves out what the profile marked or has watched, at once and without asking again.
    func hide(_ session: AppSession) {
        results.hiding = session.discover.hiding(hideWatched: choice.refine.hideWatched)
    }

    /// The libraries of a kind that are not hidden in Settings.
    static func sections(_ library: PlexLibrary, kind: SeerrMediaKind, session: AppSession) async -> [String] {
        let all = (try? await library.sections()) ?? []
        let hidden = session.settings.hiddenLibraries
        return all.filter { $0.type == (kind == .movie ? .movie : .show) && !hidden.contains(HomeLayout.libraryID($0)) }.map(\.key)
    }
}

extension View {
    /// Keeps `finder`'s results current while this page shows them. `sections` are the libraries to look in;
    /// nil looks in all of the picked kind.
    func finds(with finder: Finder, in sections: [String]? = nil) -> some View {
        modifier(Finding(finder: finder, sections: sections))
    }
}

private struct Finding: ViewModifier {
    @Bindable var finder: Finder
    let sections: [String]?
    @Environment(AppSession.self) private var session
    @Environment(LibraryChanges.self) private var changes
    @Environment(ThemeStore.self) private var store
    @Environment(\.theme) private var theme
    @Environment(\.plexLibrary) private var library

    func body(content: Content) -> some View {
        let key = finder.key(session, library: library, sections: sections, revision: finder.place == .discover ? 0 : changes.revision)
        content
            .task(id: key) { await finder.load(key, session: session, library: library, sections: sections) }
            .onChange(of: session.discover.feedback) { finder.hide(session) }
            .onChange(of: session.discover.history) { finder.hide(session) }
            .sheet(isPresented: $finder.refining) {
                RefineSheet(finder: finder, sections: sections)
                    .preferredColorScheme(store.presentationScheme(for: theme))
            }
            .diagPresentation("refine", isPresented: finder.refining)
    }
}
