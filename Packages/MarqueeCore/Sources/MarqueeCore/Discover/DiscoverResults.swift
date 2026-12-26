import Foundation
import Observation

/// The titles behind one Refine or Moods choice, for one screen: the owned ones, then the ones to download.
///
/// - Plex narrows the owned titles where it can; a choice it cannot apply (themes, MDBList scores) reads
///   both halves from one `DiscoverScan` instead.
/// - Every `show` starts a new generation, so an answer for the choice before is dropped.
@Observable
@MainActor
public final class DiscoverResults {
    /// Where the titles come from. Nothing is asked of a source that is nil.
    public struct Sources: Sendable {
        /// The library, and the sections of the choice's kind to search, in order. Discover passes none.
        public var library: PlexLibrary?
        public var sections: [String]
        public var seerr: SeerrClient?
        public var scores: (any ScoreProvider)?

        public init(library: PlexLibrary?, sections: [String], seerr: SeerrClient?, scores: (any ScoreProvider)? = nil) {
            self.library = library
            self.sections = sections
            self.seerr = seerr
            self.scores = scores
        }

        /// Only titles Plex does not have: no library is searched.
        var isDiscover: Bool { library == nil }
    }

    /// The order of the owned titles while Plex narrows them; titles to download follow it as near as TMDB can.
    public struct LibraryOrder: Sendable, Hashable {
        public var sort: SectionQuery.Sort
        public var reversed: Bool

        public init(sort: SectionQuery.Sort = .title, reversed: Bool = false) {
            self.sort = sort
            self.reversed = reversed
        }

        var discoverSort: DiscoverSort {
            switch sort {
            case .rating, .audienceRating: .topRated
            case .releaseDate, .recentlyAdded: .newest
            case .title, .recentlyWatched, .plays, .random: .popular
            }
        }
    }

    /// How many titles there would be without one part of the choice.
    public struct Suggestion: Sendable, Hashable, Identifiable {
        public var chip: DiscoverChoice.Chip
        public var count: DiscoverCount

        public var id: DiscoverChoice.Part { chip.part }
    }

    private struct SectionList {
        var key: String
        var query: SectionQuery
        var items: [PlexMetadata] = []
        var total = 0

        var ended: Bool { items.count >= total }
    }

    /// Titles of the "to download" half the profile marked; set it again after a mark or Undo.
    public var hiding: @Sendable (SeerrTitle) -> Bool = { _ in false } {
        didSet { scan?.hiding = hiding }
    }
    /// The first titles of a choice are on their way.
    public private(set) var isLoading = false
    /// Why the owned titles could not be read.
    public private(set) var libraryFailure: (any Error)?
    /// Whether both halves come from a scan, which orders them by `DiscoverSort`.
    public private(set) var isScan = false
    /// Parts of the choice the library was not narrowed by, because that needs Seerr.
    public private(set) var libraryUnapplied: [DiscoverFilter.Field] = []
    /// Set once nothing was found and the counts have been read.
    public private(set) var suggestions: [Suggestion]?

    private var listed: [PlexMetadata] = []
    private var lists: [SectionList] = []
    private var hasListed = false
    private var scan: DiscoverScan?
    private let pager = SeerrPager()
    /// The list `pager` holds is part of the choice shown.
    private var usesPager = false
    /// The titles of the scan before, while another choice is read.
    private var held: [SeerrTitle] = []

    @ObservationIgnored private var sources: Sources?
    @ObservationIgnored private var choice: DiscoverChoice?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var isListing = false

    public init() {}

    // MARK: What the screen shows

    public var owned: [PlexMetadata] {
        guard isScan, let scan else { return listed }
        return keptGenre(scan.library)
    }

    /// Nil until it is known, or while no library is searched.
    public var ownedCount: DiscoverCount? {
        guard let sources, !sources.isDiscover else { return nil }
        if isScan, let scan {
            guard let count = scan.libraryCount else { return nil }
            return if case .exact = count { .exact(owned.count) } else { .atLeast(owned.count) }
        }
        return hasListed ? .exact(lists.reduce(0) { $0 + $1.total }) : nil
    }

    public var more: [SeerrTitle] {
        if isScan { return scan?.more ?? [] }
        return usesPager ? pager.items.filter { !hiding($0) } : held
    }

    /// Nil until Seerr has answered, and without Seerr.
    public var moreCount: DiscoverCount? {
        if isScan { return scan?.moreCount }
        guard usesPager, let count = pager.count else { return nil }
        return if case .exact = count { .exact(more.count) } else { .atLeast(more.count) }
    }

    public var hasMoreOwned: Bool { isScan ? scan?.hasMore == true : lists.contains { !$0.ended } }
    public var hasMoreToDownload: Bool { isScan ? scan?.hasMore == true : usesPager && pager.hasMore }

    /// Why the titles to download could not be read; the ones already shown stay.
    public var moreFailure: (any Error)? {
        if isScan { return scan?.failure }
        return usesPager ? pager.failure : nil
    }

    /// A later page failed; `loadMore` tries again.
    public var moreFailed: Bool { isScan ? scan?.failure != nil : usesPager && pager.moreFailed }

    /// Everything was read and nothing matches.
    public var isEmpty: Bool {
        !isLoading && owned.isEmpty && more.isEmpty && !hasMoreOwned && !hasMoreToDownload && libraryFailure == nil && moreFailure == nil
    }

    // MARK: Reading

    /// Shows a choice. The titles before it stay until the first new ones arrive, so the list behind Refine
    /// changes in place. `trending` reads Trending while the choice holds nothing.
    public func show(
        _ choice: DiscoverChoice, sort: DiscoverSort, order: LibraryOrder = LibraryOrder(), trending: Bool = false, sources: Sources
    ) async {
        generation += 1
        let current = generation
        self.sources = sources
        self.choice = choice
        isLoading = true
        libraryFailure = nil
        suggestions = nil
        if isScan {
            (listed, held, hasListed, isScan, usesPager) = (owned, more, false, false, false)
        }
        let filter = choice.filter
        let scans = !sources.isDiscover && sources.seerr != nil && filter.libraryNeedsScan
        if scans, let seerr = sources.seerr, let library = sources.library {
            let scan = scan ?? DiscoverScan(seerr: seerr, library: library, scores: sources.scores, hiding: hiding)
            self.scan = scan
            await scan.show(filter, sort: sort, sectionKey: sources.sections.count == 1 ? sources.sections[0] : nil)
            guard current == generation else { return }
            (isScan, usesPager, listed, lists, held, libraryUnapplied) = (true, false, [], [], [], [])
        } else {
            let reading = Task { try await firstPages(filter, order: order, sources: sources) }
            let downloads = sources.seerr != nil && choice.libraryGenre == nil
            if downloads, let seerr = sources.seerr {
                await showMore(filter, sort: sources.isDiscover ? sort : order.discoverSort, trending: trending && !choice.isActive, seerr: seerr, sources)
            }
            let found = await withTaskCancellationHandler { await reading.result } onCancel: { reading.cancel() }
            guard current == generation else { return }
            (isScan, usesPager, held) = (false, downloads, [])
            libraryUnapplied = sources.isDiscover ? [] : filter.libraryUnapplied
            switch found {
            case .success(let lists): setLists(lists)
            case .failure(let error):
                setLists([])
                hasListed = false
                if !Task.isCancelled { libraryFailure = error }
            }
        }
        if current == generation { isLoading = false }
    }

    /// Asks again for the choice shown, after a failure or a change in the library.
    public func reload(sort: DiscoverSort, order: LibraryOrder = LibraryOrder(), trending: Bool = false) async {
        guard let choice, let sources else { return }
        forget()
        await show(choice, sort: sort, order: order, trending: trending, sources: sources)
    }

    /// Drops what earlier scans read, after something that changes them: a title watched, MDBList set up.
    public func forget() {
        if isScan { (listed, held, isScan) = (owned, more, false) }
        scan = nil
    }

    public func loadMoreOwned() async {
        if isScan { return await scan?.loadMore() ?? () }
        guard !isListing, let index = lists.firstIndex(where: { !$0.ended }), let library = sources?.library else { return }
        isListing = true
        defer { isListing = false }
        let (current, list) = (generation, lists[index])
        guard let page = try? await library.items(in: list.key, query: list.query, start: list.items.count),
              current == generation else { return }
        var next = lists
        next[index].items += page.items
        // A list that came back short has changed on the server; it ends here instead of asking for ever.
        next[index].total = page.items.isEmpty ? next[index].items.count : page.totalSize
        setLists(next)
    }

    public func loadMoreToDownload() async {
        if isScan { await scan?.loadMore() } else if usesPager { await pager.loadMore() }
    }

    /// Reads how many titles each part of the choice keeps away, for the screen that found nothing.
    public func readSuggestions() async {
        guard isEmpty, suggestions == nil, let choice, let sources else { return }
        let current = generation
        let chips = choice.chips
        let counts = await withTaskGroup(of: (Int, DiscoverCount?).self) { group in
            for (index, chip) in chips.enumerated() {
                let choice = choice.without(chip.part)
                group.addTask { (index, try? await Self.count(choice, sources: sources)) }
            }
            var counts: [Int: DiscoverCount] = [:]
            for await (index, count) in group { counts[index] = count }
            return counts
        }
        guard current == generation, !Task.isCancelled else { return }
        suggestions = chips.enumerated().compactMap { index, chip in
            guard let count = counts[index], count != .exact(0) else { return nil }
            return Suggestion(chip: chip, count: count)
        }
    }

    private func showMore(_ filter: DiscoverFilter, sort: DiscoverSort, trending: Bool, seerr: SeerrClient, _ sources: Sources) async {
        let scores = sources.scores
        let isDiscover = sources.isDiscover
        await pager.reload(keepingItems: true) { page in
            if trending { return try await seerr.trending(page: page, realFilmsOnly: filter.realFilmsOnly) }
            return isDiscover
                ? try await seerr.discover(filter, sort: sort, page: page, scores: scores)
                : try await seerr.moreToDownload(filter, sort: sort, page: page, scores: scores)
        }
        // A short list is read to its end at once, so its count is the real one.
        while pager.hasMore, !pager.moreFailed, pager.totalPages <= Self.exactPages, !Task.isCancelled { await pager.loadMore() }
    }

    private func firstPages(_ filter: DiscoverFilter, order: LibraryOrder, sources: Sources) async throws -> [SectionList] {
        guard let library = sources.library else { return [] }
        let genre = choice?.libraryGenre
        return try await withThrowingTaskGroup(of: (Int, SectionList?).self) { group in
            for (index, key) in sources.sections.enumerated() {
                group.addTask {
                    guard let query = try await Self.query(filter, genre: genre, order: order, in: key, library: library) else { return (index, nil) }
                    let page = try await library.items(in: key, query: query, start: 0)
                    return (index, SectionList(key: key, query: query, items: page.items, total: page.totalSize))
                }
            }
            var lists: [Int: SectionList] = [:]
            for try await (index, list) in group { lists[index] = list }
            return lists.sorted { $0.key < $1.key }.map(\.value)
        }
    }

    /// The section's list for a choice; nil when nothing in it can match.
    private nonisolated static func query(
        _ filter: DiscoverFilter, genre: String?, order: LibraryOrder, in section: String, library: PlexLibrary
    ) async throws -> SectionQuery? {
        var base = SectionQuery(type: filter.kind == .movie ? .movie : .show, sort: order.sort, reversed: order.reversed)
        if let genre {
            guard let own = try await library.genres(in: section).first(where: { $0.title == genre }) else { return nil }
            base.genre = own
        }
        let narrowing = try await library.narrowing(in: section, base: base, by: filter)
        return narrowing.matchesNothing ? nil : narrowing.query
    }

    /// One library after the other: the next one's titles show once the one before has ended.
    private func setLists(_ lists: [SectionList]) {
        self.lists = lists
        hasListed = true
        var shown: [PlexMetadata] = []
        for list in lists {
            shown += list.items
            if !list.ended { break }
        }
        listed = shown
    }

    private func keptGenre(_ items: [PlexMetadata]) -> [PlexMetadata] {
        let sections = Set(sources?.sections ?? [])
        let genre = choice?.libraryGenre
        return items.filter { item in
            if let section = item.librarySectionID, !sections.contains(String(section)) { return false }
            return genre.map { wanted in item.genres.contains(wanted) } ?? true
        }
    }

    private nonisolated static func count(_ choice: DiscoverChoice, sources: Sources) async throws -> DiscoverCount {
        let filter = choice.filter
        var total = 0
        var ended = true
        if let library = sources.library, sources.seerr == nil || !filter.libraryNeedsScan {
            for section in sources.sections {
                guard let query = try await query(filter, genre: choice.libraryGenre, order: LibraryOrder(), in: section, library: library) else { continue }
                total += try await library.items(in: section, query: query, start: 0, size: 1).totalSize
            }
        }
        if let seerr = sources.seerr, choice.libraryGenre == nil {
            // Owned titles count here only when Plex could not say how many there are.
            let countsOwned = sources.library != nil && filter.libraryNeedsScan
            let excludesParts = sources.library != nil
            var page = 1
            var last: SeerrTitlePage
            repeat {
                last = try await seerr.matching(filter, sort: .popular, page: page, scores: sources.scores, today: Date()) {
                    countsOwned || !(excludesParts ? $0.isPartlyInPlex : $0.isInPlex)
                }
                total += last.titles.count
                page += 1
            } while last.hasMore && page <= exactPages
            ended = !last.hasMore
        }
        return ended ? .exact(total) : .atLeast(total)
    }

    /// Lists of up to this many Seerr pages are read whole for an exact count.
    private nonisolated static let exactPages = 3
}
