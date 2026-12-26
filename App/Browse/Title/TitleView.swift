import MarqueeCore
import SwiftUI

/// What a title page was opened for. Indirect: a title held by value is over a kilobyte in every view around it.
indirect enum TitleSubject: Hashable {
    /// The server's item with this rating key.
    case library(String)
    /// A title of Plex's catalogue, from the Watchlist.
    case catalogue(PlexMetadata)
    /// A title Seerr knows.
    case discover(SeerrTitle)
}

/// One page for every title, in the library or not (DESIGN §8.3): the server's copy as soon as there is one,
/// otherwise what the catalogue or Seerr says and the way to get it.
struct TitleView: View {
    let subject: TitleSubject

    @Environment(AppSession.self) private var session
    @Environment(\.plexLibrary) private var library
    @Environment(\.plexWatchlist) private var watchlist
    @Environment(\.theme) private var theme
    @Environment(LibraryChanges.self) private var changes
    @State private var owned = Remote<PlexMetadata?>()
    @State private var discovery = TitleDiscovery()
    /// The library's item for a title that was opened without one.
    @State private var foundKey: String?
    /// Seerr calls the title available and the library does not list it yet.
    @State private var isWaiting = false

    init(subject: TitleSubject) {
        self.subject = subject
    }

    /// A movie, show, season or episode on the server.
    init(ratingKey: String) {
        self.init(subject: .library(ratingKey))
    }

    var body: some View {
        WidthReader { width in
            Group {
                if case .discover(let title) = subject {
                    page(item, TitleFacts(title, discovery.content), width: width)
                } else {
                    RemoteContent(remote: owned) { _ in
                        if let facts = item.map({ TitleFacts($0) }) ?? catalogueFacts {
                            page(item, facts, width: width)
                        }
                    } skeleton: {
                        DetailSkeleton(width: width)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(theme.canvas)
        .task(id: LoadKey(library: library?.instance, attempt: owned.attempt, extra: LibraryInputs(revision: changes.revision, found: foundKey))) {
            await loadOwned()
        }
        .task(id: SeerrInputs(client: clientID, sent: session.seerr.requestsSent, attempt: discovery.attempt, title: seerrIdentity)) {
            await loadDiscovery()
        }
        .task(id: FollowInputs(client: discovery.content?.clientID, sent: session.seerr.requestsSent, asked: discovery.asked)) {
            await discovery.follow(session)
        }
        .task(id: ArrivalInputs(library: library?.instance, isAvailable: discovery.isInLibrary)) {
            await awaitArrival()
        }
    }

    private func page(_ item: PlexMetadata?, _ facts: TitleFacts, width: CGFloat) -> TitlePage {
        TitlePage(page: TitleContent(item: item, facts: facts, discovery: discovery, isWaiting: isWaiting) { watched in
            withAnimation(Motion.label) {
                owned.update { $0 = $0?.markedWatched(watched) }
            }
        }, width: width)
    }

    /// The server's copy. A page opened from the library keeps a title deleted here until it closes.
    private var item: PlexMetadata? {
        guard let value = owned.value, let item = value else { return nil }
        if case .library = subject { return item }
        return changes.deleted.contains(item) ? nil : item
    }

    private var catalogueFacts: TitleFacts? {
        guard case .catalogue(let title) = subject else { return nil }
        return TitleFacts(title)
    }

    // MARK: Loading

    private struct LibraryInputs: Hashable {
        let revision: Int
        let found: String?
    }

    private struct SeerrInputs: Hashable {
        let client: ObjectIdentifier?
        let sent: Int
        let attempt: Int
        let title: String?
    }

    private struct FollowInputs: Hashable {
        let client: ObjectIdentifier?
        let sent: Int
        let asked: Int
    }

    private struct ArrivalInputs: Hashable {
        let library: ObjectIdentifier?
        let isAvailable: Bool
    }

    private var clientID: ObjectIdentifier? {
        session.seerr.client.map(ObjectIdentifier.init)
    }

    /// Names what Seerr is asked about; nil while that is not known, and for seasons and episodes, whose show has
    /// the page.
    private var seerrIdentity: String? {
        switch subject {
        case .discover(let title): title.id
        case .catalogue(let title): title.guid
        case .library: item.flatMap { $0.type == .movie || $0.type == .show ? $0.ratingKey : nil }
        }
    }

    private func loadOwned() async {
        guard let library else { return }
        let key: String
        switch subject {
        case .library(let own): key = own
        case .discover:
            guard let foundKey else { return }
            key = foundKey
        case .catalogue(let title):
            if let foundKey {
                key = foundKey
            } else {
                let deleted = changes.deleted
                await owned.load {
                    guard let guid = title.guid, PlexWatchlist.catalogueKey(guid: guid) != nil,
                          let match = try await deleted.removing(from: library.items(matchingGuid: guid)).first else { return nil }
                    return try await library.offeringRewatch(of: library.metadata(match.ratingKey))
                }
                return
            }
        }
        await owned.load {
            // A show watched through offers the episode after the last one viewed, as Continue Watching does.
            try await library.offeringRewatch(of: library.metadata(key))
        }
    }

    private func loadDiscovery() async {
        guard session.seerr.client != nil else {
            await discovery.load(.movie, tmdbID: 0, session: session)
            return
        }
        switch subject {
        case .discover(let title):
            session.trailers.prepare(TrailerTitle(title), enabled: session.settings.playsTrailers)
            await discovery.load(title.kind, tmdbID: title.tmdbID, session: session)
        case .catalogue(let title):
            guard let kind = title.seerrKind, let guid = title.guid, let id = try? await watchlist?.tmdbID(guid: guid) else {
                discovery.giveUp()
                return
            }
            await discovery.load(kind, tmdbID: id, session: session)
        case .library:
            guard let item, let kind = item.seerrKind, let library else { return }
            guard let ids = try? await library.externalIDs(item.ratingKey), let id = DiscoverTheme.tmdbID(inExternalIDs: ids) else {
                discovery.giveUp()
                return
            }
            await discovery.load(kind, tmdbID: id, session: session)
        }
    }

    /// Looks for the title in the library for as long as the page is open: Seerr can call it available before
    /// Plex lists it.
    private func awaitArrival() async {
        if case .library = subject { return }
        guard item == nil, discovery.isInLibrary, let library, let title = discovery.content?.details.title else {
            isWaiting = false
            return
        }
        let link = title.media?.plexLink(serverID: library.server.id)
        while !Task.isCancelled {
            switch await session.seerr.finder.find(title.kind, tmdbID: title.tmdbID, link: link, in: library) {
            case .found(let item):
                foundKey = item.ratingKey
                isWaiting = false
                return
            case .waiting(let delay):
                isWaiting = true
                guard (try? await Task.sleep(for: delay)) != nil else { return }
            }
        }
    }
}

private extension PlexMetadata {
    var seerrKind: SeerrMediaKind? {
        switch type {
        case .movie: .movie
        case .show: .tv
        default: nil
        }
    }
}

/// What the page says about a title whoever knows it.
struct TitleFacts {
    var name: String
    /// Plex's own name for it, of a title that came from Plex.
    var guid: String?
    var backdrop: String?
    var poster: String?
    var meta: String?
    var tagline: String?
    var overview: String
    var scores: TitleScores?
    /// Plex's own score where it does not name the source.
    var plainScore: Double?
    /// The trailer's title and Seerr's videos, for a title the server has no item for.
    var trailer: TrailerPlan?
    /// "Director", "Released", "Genres": a row for each that is known.
    var about: [(name: String, value: String)] = []

    init(_ item: PlexMetadata) {
        name = item.title
        guid = item.guid
        // An episode shows its own still before the show's backdrop.
        backdrop = item.type == .episode ? (item.thumb ?? item.backdropPath) : item.backdropPath
        poster = item.posterPath
        let hasGenres = item.type == .movie || item.type == .show
        meta = Self.line([item.metaLine, hasGenres ? Self.genres(item.genres) : nil])
        overview = item.summary
        let named = item.scores
        if named == TitleScores() { plainScore = item.audienceRating ?? item.rating } else { scores = named }
        trailer = TrailerTitle(item).map { TrailerPlan(title: $0) }
        guard hasGenres else { return }
        about = Self.about(
            people: item.directors, isSeries: item.type == .show, released: item.originallyAvailableAt, studio: item.studio, genres: item.genres)
    }

    init(_ title: SeerrTitle, _ content: TitleDiscovery.Content?) {
        let details = content?.details
        let title = details?.title ?? title
        name = title.name
        backdrop = TMDBImage.url(title.backdropPath, pixels: Self.backdropPixels)?.absoluteString
        poster = TMDBImage.url(title.posterPath, pixels: Self.posterPixels)?.absoluteString
        let seasons = details.map { $0.seasons.count { $0.number > 0 } } ?? 0
        meta = Self.line([
            title.year.map(String.init), details?.runtime.flatMap { ItemText.runtime($0 * 60_000) },
            seasons == 0 ? nil : seasons == 1 ? "1 season" : "\(seasons) seasons", details.flatMap { Self.genres($0.genres) },
        ])
        tagline = details?.tagline
        overview = title.overview
        scores = content?.page.ratings
        trailer = TrailerPlan(title: TrailerTitle(title), videos: .known(details?.trailers ?? []), isSettled: details != nil)
        about = Self.about(
            people: content?.page.directors ?? [], isSeries: title.kind == .tv, released: title.releaseDate, studio: nil,
            genres: details?.genres ?? [])
    }

    private static let backdropPixels = 1280.0
    private static let posterPixels = 500.0

    private static func about(people: [String], isSeries: Bool, released: String?, studio: String?, genres: [String]) -> [(name: String, value: String)] {
        let role = (isSeries ? "Creator" : "Director") + (people.count > 1 ? "s" : "")
        let rows: [(String, String?)] = [
            (role, people.joined(separator: ", ")), ("Released", ItemText.airDate(released)), ("Studio", studio),
            ("Genres", genres.joined(separator: ", ")),
        ]
        return rows.compactMap { name, value in
            guard let value, !value.isEmpty else { return nil }
            return (name, value)
        }
    }

    private static func genres(_ genres: [String]) -> String? {
        genres.isEmpty ? nil : genres.prefix(2).joined(separator: ", ")
    }

    private static func line(_ parts: [String?]) -> String? {
        let line = parts.compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")
        return line.isEmpty ? nil : line
    }
}
