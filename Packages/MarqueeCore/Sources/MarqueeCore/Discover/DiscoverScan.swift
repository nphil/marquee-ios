import Foundation
import Observation

/// What one read of a run of Seerr's discover pages found, both halves.
public struct DiscoverScanPages: Sendable {
    /// Owned titles, in the choice's order.
    public var library: [PlexMetadata]
    /// The TMDB id behind each of `library`, at the same index.
    public var libraryTMDBIDs: [Int]
    /// Titles Plex has no part of, marked ones included.
    public var more: [SeerrTitle]
    /// The choice's last page, as Seerr counts it.
    public var totalPages: Int
}

/// Both halves of a Refine choice Plex cannot apply itself (themes, MDBList scores): the owned titles
/// and More to download, from one scan of Seerr's discover pages. Seerr says which titles Plex has and
/// under which key, so the library is asked for them a batch at a time and Seerr never title by title.
///
/// One per app, profile and server. Results are kept for the session, per choice, sort and library.
@Observable
@MainActor
public final class DiscoverScan {
    /// Seerr pages read at once.
    public nonisolated static let pagesAtOnce = 3
    /// The most pages one choice is read through: 1,000 titles. Counts stay "N+" past it.
    public nonisolated static let pageCap = 50

    private struct Key: Hashable {
        var filter: DiscoverFilter
        var sort: DiscoverSort
        var sectionKey: String?
    }

    private struct Results {
        var library: [PlexMetadata] = []
        var more: [SeerrTitle] = []
        var seen: Set<Int> = []
        var nextPage = 1
        /// Nil until Seerr has answered once.
        var totalPages: Int?

        var ended: Bool { totalPages.map { nextPage > $0 } ?? false }
    }

    /// Titles of More to download the profile marked; set it again after a mark or Undo.
    public var hiding: @Sendable (SeerrTitle) -> Bool
    public private(set) var isLoading = false
    /// The last read's failure; the titles so far stay, and `loadMore()` tries again.
    public private(set) var failure: (any Error)?
    private var results = Results()

    @ObservationIgnored private let seerr: SeerrClient
    @ObservationIgnored private let plex: PlexLibrary
    @ObservationIgnored private let scores: (any ScoreProvider)?
    @ObservationIgnored private var key: Key?
    @ObservationIgnored private var kept: [Key: Results] = [:]
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Counts the choices shown, so a read for an earlier one is dropped.
    @ObservationIgnored private var choice = 0

    public init(
        seerr: SeerrClient, library: PlexLibrary, scores: (any ScoreProvider)? = nil,
        hiding: @escaping @Sendable (SeerrTitle) -> Bool = { _ in false }
    ) {
        self.seerr = seerr
        self.plex = library
        self.scores = scores
        self.hiding = hiding
    }

    /// Owned titles, in the choice's order.
    public var library: [PlexMetadata] { results.library }
    /// Titles Plex has no part of.
    public var more: [SeerrTitle] { results.more.filter { !hiding($0) } }
    /// The scan stopped at `pageCap` with pages left.
    public var reachedCap: Bool { !results.ended && results.nextPage > Self.pageCap }
    public var hasMore: Bool { !results.ended && !reachedCap }
    /// Nil until Seerr has answered; exact only once every page has been read.
    public var libraryCount: DiscoverCount? { count(results.library.count) }
    public var moreCount: DiscoverCount? { count(more.count) }

    private func count(_ found: Int) -> DiscoverCount? {
        guard results.totalPages != nil else { return nil }
        return results.ended ? .exact(found) : .atLeast(found)
    }

    /// Switches to a choice, cancelling the read for the one before. One already read this session comes
    /// back as it was left. `sectionKey` keeps the owned titles of one library; nil takes the server's.
    public func show(_ filter: DiscoverFilter, sort: DiscoverSort = .popular, sectionKey: String? = nil) async {
        let next = Key(filter: filter, sort: sort, sectionKey: sectionKey)
        if next != key {
            stop()
            key = next
            results = kept[next] ?? Results()
        }
        if results.totalPages == nil { await loadMore() }
    }

    /// Reads on until a few more pages have added titles, or the list ends. Call as the end scrolls into view.
    public func loadMore() async {
        // A read whose caller went away may still be winding down.
        if task?.isCancelled == true { stop() }
        guard let key, hasMore, task == nil else { return }
        isLoading = true
        failure = nil
        let choice = choice
        let task = Task { await self.read(key, choice: choice) }
        self.task = task
        await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    /// Drops every kept result, after something that changes them: another library, a title watched.
    public func forget() {
        stop()
        key = nil
        kept = [:]
        results = Results()
    }

    private func stop() {
        choice += 1
        task?.cancel()
        task = nil
        isLoading = false
        failure = nil
    }

    private func read(_ key: Key, choice: Int) async {
        defer {
            if choice == self.choice {
                task = nil
                isLoading = false
            }
        }
        var pagesRead = 0
        var added = false
        while choice == self.choice, hasMore, !(added && pagesRead >= Self.pagesAtOnce) {
            do {
                // The first page alone: it says how many there are, and shows something soonest.
                let first = results.nextPage
                let last = results.totalPages.map { min(first + Self.pagesAtOnce - 1, $0, Self.pageCap) } ?? first
                let next = try await reading(first...last, key, into: results)
                guard choice == self.choice, !Task.isCancelled else { return }
                pagesRead += last - first + 1
                added = added || next.library.count > results.library.count || next.more.count > results.more.count
                results = next
                kept[key] = next
            } catch {
                if choice == self.choice, !Task.isCancelled { failure = error }
                return
            }
        }
    }

    private func reading(_ pages: ClosedRange<Int>, _ key: Key, into results: Results) async throws -> Results {
        let found = try await Self.pages(
            pages, of: key.filter, sort: key.sort, sectionKey: key.sectionKey, seerr: seerr, library: plex, scores: scores)
        var next = results
        // Seerr's pages move as it is read, so a title can come twice.
        let seen = next.seen
        next.more += found.more.filter { !seen.contains($0.tmdbID) }
        next.library += zip(found.library, found.libraryTMDBIDs).filter { !seen.contains($0.1) }.map(\.0)
        next.seen.formUnion(found.more.map(\.tmdbID))
        next.seen.formUnion(found.libraryTMDBIDs)
        next.nextPage = pages.upperBound + 1
        next.totalPages = found.totalPages
        return next
    }
}

extension DiscoverScan {
    /// Reads `pages` of a choice's discover list at once and splits them. It keeps nothing and runs off the
    /// main actor: the caller bounds the pages (`pagesAtOnce`, `pageCap`), drops titles an earlier read
    /// returned (`libraryTMDBIDs`, `SeerrTitle.tmdbID`) and hides marked ones.
    public nonisolated static func pages(
        _ pages: ClosedRange<Int>, of filter: DiscoverFilter, sort: DiscoverSort, sectionKey: String?,
        seerr: SeerrClient, library: PlexLibrary, scores: (any ScoreProvider)?, today: Date = Date()
    ) async throws -> DiscoverScanPages {
        try filter.requireScores(scores)
        let found = try await withThrowingTaskGroup(of: (Int, SeerrTitlePage).self) { group in
            for page in pages {
                group.addTask { (page, try await seerr.unfilteredPage(filter, sort: sort, page: page, today: today)) }
            }
            var found: [Int: SeerrTitlePage] = [:]
            for try await (number, page) in group { found[number] = page }
            return pages.compactMap { found[$0] }
        }
        var seen: Set<Int> = []
        let fresh = found.flatMap(\.titles).filter { seen.insert($0.tmdbID).inserted && filter.allowsGenres(of: $0) }
        let titles = try await filter.aboveFloor(fresh, scores: scores)
        let owned = try await owned(titles.filter(\.isPartlyInPlex), filter: filter, sectionKey: sectionKey, in: library)
        return DiscoverScanPages(
            library: owned.map(\.item), libraryTMDBIDs: owned.map(\.tmdbID),
            more: titles.filter {
                !$0.isPartlyInPlex && $0.showsInDiscover(realFilmsOnly: filter.realFilmsOnly, today: today)
            },
            totalPages: found.last?.totalPages ?? pages.upperBound)
    }

    /// The library items behind titles Seerr links on the signed-in server, with what Plex alone knows of
    /// the choice applied: watched, and a film's audio language.
    private nonisolated static func owned(
        _ titles: [SeerrTitle], filter: DiscoverFilter, sectionKey: String?, in library: PlexLibrary
    ) async throws -> [(item: PlexMetadata, tmdbID: Int)] {
        let links = titles.compactMap { title -> (key: String, tmdbID: Int, confirmed: Bool)? in
            switch title.media?.plexLink(serverID: library.server.clientIdentifier) {
            case .item(let key): (key, title.tmdbID, true)
            case .unconfirmed(let key): (key, title.tmdbID, false)
            case nil: nil
            }
        }
        guard !links.isEmpty else { return [] }
        let items = try await library.identified(ratingKeys: links.map(\.key))
        let byKey = Dictionary(items.map { ($0.item.ratingKey, $0) }, uniquingKeysWith: { first, _ in first })
        return links.compactMap { link in
            // A link naming no server counts only when the item's own TMDB id agrees.
            guard let found = byKey[link.key],
                  link.confirmed || found.externalIDs.contains("tmdb://\(link.tmdbID)") else { return nil }
            let item = found.item
            if let sectionKey, let section = item.librarySectionID, String(section) != sectionKey { return nil }
            if filter.hideWatched, item.isWatched { return nil }
            return filter.hasAudio(for: item) ? (item, link.tmdbID) : nil
        }
    }
}
