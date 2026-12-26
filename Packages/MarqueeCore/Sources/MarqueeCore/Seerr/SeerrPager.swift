import Foundation
import Observation

/// How many titles a list holds: exact once every page has been read, else the number read so far.
public enum DiscoverCount: Sendable, Hashable {
    case exact(Int)
    case atLeast(Int)

    /// `12`, or `12+` while there is more to read.
    public var title: String {
        switch self {
        case .exact(let count): "\(count)"
        case .atLeast(let count): "\(count)+"
        }
    }
}

/// Pages through one Seerr Discover list by page number, for a grid.
///
/// - Every `reload` starts a new generation; a page that arrives for an older one is dropped, so quick
///   filter changes cannot mix two lists.
/// - The next page starts when one of the last titles scrolls into view.
/// - Titles already shown are skipped on append: TMDB's order shifts while paging, so pages overlap.
@Observable
@MainActor
public final class SeerrPager {
    public typealias Fetch = @Sendable (_ page: Int) async throws -> SeerrTitlePage

    public private(set) var items: [SeerrTitle] = []
    /// True while the first page of a reload is on its way; later pages load without showing anything.
    public private(set) var isLoading = false
    /// The first page's failure; with nothing to show, the screen offers a retry.
    public private(set) var failure: (any Error)?
    /// A later page failed: the titles so far stay, and `loadMore()` tries again.
    public private(set) var moreFailed = false
    /// The first page arrived, even when it held nothing.
    public private(set) var hasLoaded = false
    public private(set) var hasMore = false
    /// How many pages Seerr said the list has.
    public private(set) var totalPages = 0

    /// Nil until the first page has arrived.
    public var count: DiscoverCount? {
        guard hasLoaded else { return nil }
        return hasMore ? .atLeast(items.count) : .exact(items.count)
    }

    @ObservationIgnored private var fetch: Fetch?
    @ObservationIgnored private var nextPage = 1
    @ObservationIgnored private var isLoadingMore = false
    @ObservationIgnored private var generation = 0

    public init() {}

    /// Starts over with a new list and loads its first page. The old titles go at once, so the screen shows
    /// its skeleton rather than titles that no longer match; `keepingItems` leaves them until the first page
    /// arrives, for a list that changes behind an open sheet.
    public func reload(keepingItems: Bool = false, using fetch: @escaping Fetch) async {
        self.fetch = fetch
        hasLoaded = false
        hasMore = false
        if !keepingItems { items = [] }
        await load(pages: 1)
    }

    /// Loads the first page of the same list again. Titles already shown stay until it arrives, and
    /// after a failure.
    public func refresh() async {
        await load(pages: 1)
    }

    /// Loads every page shown so far again, so what a title's badge says is current while the list keeps
    /// its length and the screen its place. Titles already shown stay until all of them arrive, and after
    /// a failure.
    public func refreshLoaded() async {
        await load(pages: max(1, nextPage - 1))
    }

    private func load(pages: Int) async {
        guard let fetch else { return }
        generation += 1
        let current = generation
        isLoading = true
        isLoadingMore = false
        failure = nil
        moreFailed = false
        do {
            var titles: [SeerrTitle] = []
            var last: SeerrTitlePage?
            var number = 0
            repeat {
                number += 1
                let page = try await fetch(number)
                guard current == generation else { return }
                titles += page.titles
                last = page
                // With nothing yet to show, no tile can appear and ask for the next page.
            } while last?.hasMore == true && (number < pages || titles.isEmpty && number < Self.emptyPages)
            if let last {
                items = Self.unique(titles)
                nextPage = last.page + 1
                hasMore = last.hasMore
                totalPages = last.totalPages
                hasLoaded = true
            }
        } catch {
            guard current == generation else { return }
            // A load cancelled because its screen went away is not a failure; the screen loads again
            // when it returns.
            if !Task.isCancelled {
                failure = error
                // Titles kept from the list before do not match this one.
                if !hasLoaded { items = [] }
            }
        }
        isLoading = false
    }

    /// Call when the title with `id` appears; loads the next page once it is near the end.
    public func loadMoreIfNeeded(after id: SeerrTitle.ID) async {
        guard !moreFailed, items.suffix(Self.lead).contains(where: { $0.id == id }) else { return }
        await loadMore()
    }

    /// Loads the next page, or tries again after a failure.
    public func loadMore() async {
        guard let fetch, hasMore, !isLoading, !isLoadingMore else { return }
        isLoadingMore = true
        moreFailed = false
        let current = generation
        // A page can hold only titles already shown; the list ends only at Seerr's last page.
        while hasMore, current == generation {
            do {
                let page = try await fetch(nextPage)
                guard current == generation else { return }
                var seen = Set(items.map(\.id))
                let fresh = page.titles.filter { seen.insert($0.id).inserted }
                items.append(contentsOf: fresh)
                nextPage = page.page + 1
                hasMore = page.hasMore
                if !fresh.isEmpty { break }
            } catch {
                guard current == generation else { return }
                if !Task.isCancelled { moreFailed = true }
                break
            }
        }
        if current == generation { isLoadingMore = false }
    }

    /// How many pages a list reads while Discover's filters leave nothing to show.
    static let emptyPages = 10

    /// How many titles from the end the next page starts: three rows of the widest grid.
    static let lead = 9

    private static func unique(_ titles: [SeerrTitle]) -> [SeerrTitle] {
        var seen = Set<SeerrTitle.ID>()
        return titles.filter { seen.insert($0.id).inserted }
    }
}
