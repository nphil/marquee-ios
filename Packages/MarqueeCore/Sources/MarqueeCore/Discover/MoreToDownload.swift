import Foundation

/// "More to download", under a narrowed library or a library search: Seerr titles with a poster that
/// Plex holds no part of, so nothing shows twice. Pages run like `SeerrClient.discover`'s.
extension SeerrClient {
    /// The titles for the choice that narrows the library. Themes and score sources Plex cannot apply
    /// still apply here.
    public func moreToDownload(
        _ filter: DiscoverFilter, sort: DiscoverSort = .popular, page: Int = 1, scores: (any ScoreProvider)? = nil,
        hiding: @Sendable (SeerrTitle) -> Bool = { _ in false }, today: Date = Date()
    ) async throws -> SeerrTitlePage {
        try await matching(filter, sort: sort, page: page, scores: scores, today: today) {
            !$0.isPartlyInPlex && !hiding($0)
        }
    }

    /// The titles of one kind matching a library search. Like any typed search it is not filtered as
    /// real films or not, and marked titles stay (show their mark).
    public func moreToDownload(search text: String, kind: SeerrMediaKind, page: Int = 1) async throws -> SeerrTitlePage {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return SeerrTitlePage(titles: [], page: page, totalPages: page) }
        let query = [URLQueryItem(name: "query", value: text), URLQueryItem(name: "page", value: String(page))]
        var result = try await titlePage("/api/v1/search", query, requested: page)
        result.titles = result.titles.filter {
            $0.kind == kind && $0.showsInDiscover(realFilmsOnly: false) && !$0.isPartlyInPlex
        }
        return result
    }
}

extension SeerrTitle {
    /// Plex has the title, or some of its seasons.
    var isPartlyInPlex: Bool { media?.isAvailable == true }
}
