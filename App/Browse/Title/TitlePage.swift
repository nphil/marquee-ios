import MarqueeCore
import SwiftUI

/// What the parts of a title page show. A class, because the parts nest deep and a title with its facts is well
/// over a kilobyte: held by value, SwiftUI copies it onto the stack at every level, and an iPhone's main thread
/// has only 1 MB (AGENTS.md).
@MainActor
final class TitleContent {
    let item: PlexMetadata?
    let facts: TitleFacts
    let discovery: TitleDiscovery
    /// Seerr calls the title available and Plex does not list it yet.
    let isWaiting: Bool
    /// Shows the title watched or unwatched ahead of the server.
    let showWatched: @MainActor (Bool) -> Void

    init(item: PlexMetadata?, facts: TitleFacts, discovery: TitleDiscovery, isWaiting: Bool, showWatched: @escaping @MainActor (Bool) -> Void) {
        self.item = item
        self.facts = facts
        self.discovery = discovery
        self.isWaiting = isWaiting
        self.showWatched = showWatched
    }

    /// A movie or a show, which have extras, related titles, themes and scores of their own.
    var isWholeTitle: Bool {
        item.map { $0.type == .movie || $0.type == .show } ?? true
    }

    /// A show or a season, which mark and download every episode under them.
    var isShowOrSeason: Bool { item?.type == .show || item?.type == .season }

    /// What Play starts: the title itself, or for a show the episode up next.
    var playTarget: PlexMetadata? {
        switch item?.type {
        case .movie, .episode, .clip: item
        case .show: item?.onDeck
        default: nil
        }
    }

    var cast: [CastEntry] {
        if let item { return CastEntry.cast(of: item) }
        return CastEntry.cast(discovery.content?.page.cast ?? [])
    }

    /// Seerr's scores, with Plex's in the gaps.
    var scores: TitleScores? {
        guard var scores = discovery.content?.page.ratings else { return facts.scores }
        scores.imdb = scores.imdb ?? facts.scores?.imdb
        scores.tmdb = scores.tmdb ?? facts.scores?.tmdb
        scores.rottenTomatoes = scores.rottenTomatoes ?? facts.scores?.rottenTomatoes
        scores.rottenAudience = scores.rottenAudience ?? facts.scores?.rottenAudience
        return scores
    }

    func media(version: Int) -> PlexMedia? {
        guard let item else { return nil }
        return item.media.indices.contains(version) ? item.media[version] : item.media.first
    }

    func tracks(version: Int) -> MediaTracks? {
        guard let part = media(version: version)?.parts.first else { return nil }
        let tracks = MediaTracks(part: part)
        return tracks.audio.isEmpty && tracks.visibleSubtitles.isEmpty ? nil : tracks
    }

    /// The chosen version applies to this title only; an episode played from a show starts its first.
    func mediaIndex(for target: PlexMetadata, version: Int) -> Int {
        target.ratingKey == item?.ratingKey ? version : 0
    }

    /// "42 min left", or for a show the episode Play starts: "S2 · E5 · Homecoming · 12 min left".
    func playLine(_ target: PlexMetadata) -> String? {
        let isShow = item?.type == .show
        let parts = [isShow ? target.episodeCode : nil, isShow ? target.title : nil, target.minutesLeft.map(ItemText.left)]
        let line = parts.compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")
        return line.isEmpty ? nil : line
    }
}

/// What is chosen, open or read on a title page.
@MainActor @Observable
final class TitlePageState {
    var version = 0
    var showsTracks = false
    var showsAirings = false
    var showsDownload = false
    var pickedSeasons: Set<Int> = []
    var watchlisted: Bool?
    /// Plex's catalogue guid of a title the server does not have, which its Watchlist needs.
    var catalogueGuid: String?
    var extras: [PlexMetadata] = []
    /// The server has said which extras it keeps.
    var knowsExtras = false
    var deleting: DeleteTarget?
    /// The last show or season marked here, which the seasons and episodes below follow at once.
    var wave: WatchedWave?
}

/// The page of one title (DESIGN §8.3, §8.4). With an `item` the server has it and everything about playing and
/// keeping it is here; without, the page says how the title stands and gets it into the library. Each part is a
/// view with a body of its own: one body for the whole page overran the phone's stack.
struct TitlePage: View {
    let page: TitleContent
    let width: CGFloat

    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var state = TitlePageState()
    /// The status and navigation bars' height over the top of the page, which the hero reaches up under.
    @State private var barInset: CGFloat = 0

    var body: some View {
        // A phone on its side: a full-width 16:9 hero would be taller than the screen, so the art becomes a card
        // beside the title and Play stays on the first screen.
        let isLandscape = verticalSizeClass == .compact
        // The backdrop at its natural 16:9, uncropped (DESIGN §8.3).
        let heroHeight = (max(width, 1) * 9 / 16).rounded()
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if isLandscape {
                    TitleTopLandscape(page: page, state: state, width: width)
                } else {
                    TitleTop(page: page, state: state, size: CGSize(width: width, height: heroHeight), reach: barInset)
                }
                TitleShelves(page: page, state: state)
                    .padding(.top, Space.s7)
            }
            .padding(.bottom, Space.s7)
        }
        .ignoresSafeArea(.container, edges: isLandscape ? [] : .top)
        // Read outside the edge the page ignores: inside it, the top inset is zero.
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.safeAreaInsets.top
        } action: { top in
            barInset = top.isFinite ? max(top, 0) : 0
        }
        // The title moves into the bar as the large title, which overlaps the backdrop's foot by `Space.s7`,
        // slides under it.
        .modifier(TitlePageScroll(title: page.facts.name, barTitlePoint: isLandscape ? Space.s8 : heroHeight - Space.s7))
        .modifier(TitlePageSheets(page: page, state: state))
        .modifier(TitlePageLoads(page: page, state: state))
    }
}

// MARK: Around the page

private struct TitlePageScroll: ViewModifier {
    let title: String
    let barTitlePoint: CGFloat
    @State private var showsBarTitle = false

    func body(content: Content) -> some View {
        content
            // The hero runs under the bar, so the page keeps the soft edge whatever the header style: a hard
            // edge or Blur's band would cover the artwork at rest.
            .scrollEdgeEffectStyle(.soft, for: .top)
            .tabBarFollowsScroll()
            .scrollTelemetry()
            .swipeActionsContainer()
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top > barTitlePoint
            } action: { _, past in
                showsBarTitle = past
            }
            .navigationTitle(showsBarTitle ? title : "")
            .navigationBarTitleDisplayMode(.inline)
    }
}

private struct TitlePageSheets: ViewModifier {
    let page: TitleContent
    @Bindable var state: TitlePageState
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .diagPresentation("detail.tracks", isPresented: state.showsTracks)
            .sheet(isPresented: $state.showsTracks) {
                if let tracks = page.tracks(version: state.version) {
                    TracksSheet(tracks: tracks)
                }
            }
            .sheet(isPresented: $state.showsAirings) { TitleAirings(title: page.facts.name) }
            .deleteConfirmation($state.deleting) { target in
                if case .title = target { dismiss() }
            }
            // One alert for the round button and every download item on the page.
            .downloadErrorAlert()
            .removeDownloadConfirmation()
    }
}

private struct TitleAirings: View {
    let title: String
    @Environment(\.plexLibrary) private var library
    @Environment(AppSession.self) private var session

    var body: some View {
        if let library {
            ShowRecordingAirings(title: title, library: library, profile: session.user?.uuid)
        }
    }
}

private struct TitlePageLoads: ViewModifier {
    let page: TitleContent
    let state: TitlePageState
    @Environment(\.plexLibrary) private var library
    @Environment(\.plexWatchlist) private var watchlist
    private let actions = ItemActions()

    func body(content: Content) -> some View {
        content
            .task(id: page.item?.guid ?? page.facts.guid ?? page.discovery.content?.details.title.id) {
                await readWatchlist()
            }
            // Movie and show pages only: the extras of seasons and episodes are not shown.
            .task(id: page.item?.ratingKey) {
                guard let item = page.item, page.isWholeTitle, let library else { return }
                state.extras = (try? await library.extras(of: item.ratingKey)) ?? []
                if !Task.isCancelled { state.knowsExtras = true }
            }
            .onChange(of: page.discovery.underway == nil) { state.showsDownload = false }
            .themeMusic(page.item.flatMap(ThemeMusic.key(for:)))
    }

    private func readWatchlist() async {
        if page.item == nil, page.facts.guid == nil, let title = page.discovery.content?.details.title {
            state.catalogueGuid = try? await watchlist?.guid(title.kind, tmdbID: title.tmdbID)
        }
        state.watchlisted = await actions.isWatchlisted(page.item?.guid ?? page.facts.guid ?? state.catalogueGuid)
    }
}

// MARK: Parts

/// Art, title, actions and details, one under the other.
private struct TitleTop: View {
    let page: TitleContent
    let state: TitlePageState
    let size: CGSize
    let reach: CGFloat

    var body: some View {
        TitleArt(page: page, state: state, size: size, reach: reach)
        VStack(alignment: .leading, spacing: Space.s5) {
            TitleBlock(page: page, state: state)
            TitleActions(page: page, state: state)
            TitleDetails(page: page, state: state)
        }
        .padding(.horizontal, Space.inset)
        .padding(.top, -Space.s7)
    }
}

/// The art as a card of half the content width beside the title and actions, the details under both.
private struct TitleTopLandscape: View {
    let page: TitleContent
    let state: TitlePageState
    let width: CGFloat

    var body: some View {
        let cardWidth = max(((width - Space.inset * 2 - Space.s6) / 2).rounded(.down), 1)
        HStack(alignment: .top, spacing: Space.s6) {
            TitleArt(page: page, state: state, size: CGSize(width: cardWidth, height: (cardWidth * 9 / 16).rounded()), bleeds: false)
            VStack(alignment: .leading, spacing: Space.s5) {
                TitleBlock(page: page, state: state)
                TitleActions(page: page, state: state)
            }
        }
        .padding(.horizontal, Space.inset)
        .padding(.top, Space.s3)
        VStack(alignment: .leading, spacing: Space.s5) {
            TitleDetails(page: page, state: state)
        }
        .padding(.horizontal, Space.inset)
        .padding(.top, Space.s6)
    }
}

private struct TitleArt: View {
    let page: TitleContent
    let state: TitlePageState
    let size: CGSize
    var reach: CGFloat = 0
    var bleeds = true

    var body: some View {
        DetailHero(backdrop: page.facts.backdrop, poster: page.facts.poster, size: size, trailer: trailer, reach: reach, bleeds: bleeds)
    }

    /// What the hero previews: only on a movie's or show's own page.
    private var trailer: TrailerPlan? {
        guard let item = page.item else { return page.facts.trailer }
        guard let title = TrailerTitle(item) else { return nil }
        return TrailerPlan(title: title, library: ExtrasShelf.trailer(in: state.extras, primaryKey: item.primaryExtraKey),
                           videos: .item(item.ratingKey), isSettled: state.knowsExtras)
    }
}

/// The show an episode belongs to, the name, the facts in a line, the scores and the formats.
private struct TitleBlock: View {
    let page: TitleContent
    let state: TitlePageState
    @Environment(\.theme) private var theme
    @Environment(AppSession.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            if let item = page.item, item.type == .episode, let show = item.grandparentTitle, let key = item.grandparentRatingKey {
                ShowLink(show: show, ratingKey: key)
            }
            Text(page.facts.name)
                .textRole(.display)
                .foregroundStyle(theme.ink)
                .lineLimit(3)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("detail.title")
            if let meta = page.facts.meta {
                Text(meta)
                    .textRole(.label)
                    .foregroundStyle(theme.ink2)
                    .monospacedDigit()
            }
            RatingsLine(scores: page.scores, plain: page.facts.plainScore, isExpected: page.isWholeTitle && page.discovery.isExpected(session))
            let chips = page.media(version: state.version)?.formatChips ?? []
            if !chips.isEmpty {
                ChipFlow {
                    ForEach(chips, id: \.self) { Chip(title: $0) }
                }
            }
        }
    }
}

private struct ShowLink: View {
    let show: String
    let ratingKey: String
    @Environment(\.theme) private var theme
    @Environment(\.openRoute) private var openRoute

    var body: some View {
        Button {
            openRoute(.item(ratingKey: ratingKey))
        } label: {
            // The show's name in the accent with a chevron reads as the link it is; the plain grey
            // line above the title did not.
            HStack(alignment: .firstTextBaseline, spacing: Space.s1) {
                Text(show)
                    .textRole(.title)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.bold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(theme.accentText)
            .frame(minHeight: Size.target, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the show")
        .accessibilityIdentifier("detail.show")
    }
}

/// Everything between the actions and the cast: the version, synopsis, tracks, missing seasons and episodes.
private struct TitleDetails: View {
    let page: TitleContent
    @Bindable var state: TitlePageState
    @Environment(\.theme) private var theme

    var body: some View {
        let discovery = page.discovery
        if let item = page.item, item.media.count > 1 {
            VersionMenu(page: page, state: state)
        }
        if let tagline = page.facts.tagline, !tagline.isEmpty {
            Text(tagline)
                .textRole(.headline)
                .foregroundStyle(theme.ink)
        }
        if !page.facts.overview.isEmpty {
            Synopsis(text: page.facts.overview)
        }
        if let tracks = page.tracks(version: state.version) {
            TracksRow(tracks: tracks) { state.showsTracks = true }
        }
        if discovery.canDownload(is4K: false), discovery.content?.details.title.kind == .tv, page.item != nil || discovery.underway != nil {
            MissingSeasons(discovery: discovery, state: state)
        }
        if page.isShowOrSeason, let item = page.item {
            SeasonsSection(parent: item, wave: $state.wave)
        }
    }
}

private struct VersionMenu: View {
    let page: TitleContent
    @Bindable var state: TitlePageState

    var body: some View {
        let label = page.media(version: state.version)?.versionLabel ?? ""
        Menu {
            Picker("Version", selection: $state.version) {
                ForEach(page.item?.media.indices ?? 0..<0, id: \.self) { Text(page.item?.media[$0].versionLabel ?? "").tag($0) }
            }
        } label: {
            MenuPill(title: label)
        }
        .capsuleMenuLabel()
        .accessibilityLabel("Version, \(label)")
    }
}

/// The seasons the library lacks, on the page of a show it has or is getting.
private struct MissingSeasons: View {
    let discovery: TitleDiscovery
    @Bindable var state: TitlePageState
    @Environment(\.theme) private var theme
    @Environment(AppSession.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Text("More to download")
                .textRole(.title)
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            if discovery.choosesSeasons {
                SeasonPicker(seasons: discovery.seasons, picked: $state.pickedSeasons)
            }
            Button {
                discovery.download(seasons: state.pickedSeasons, session: session)
            } label: {
                Label("Download", systemImage: "arrow.down")
            }
            .buttonStyle(.tonal)
            .disabled(discovery.isSending)
            .accessibilityIdentifier("title.download")
        }
        .padding(.top, Space.s3)
    }
}

private struct TitleShelves: View {
    let page: TitleContent
    let state: TitlePageState

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s7) {
            let cast = page.cast
            if !cast.isEmpty {
                CastShelf(people: cast)
            }
            if !state.extras.isEmpty {
                ExtrasShelf(extras: state.extras)
            }
            if let key = page.item?.ratingKey, page.isWholeTitle {
                RelatedShelves(ratingKey: key)
            }
            if page.isWholeTitle, let found = page.discovery.content?.page, !found.themes.isEmpty {
                ThemeChips(themes: found.themes, kind: found.details.title.kind)
            }
            if !page.facts.about.isEmpty {
                AboutSection(rows: page.facts.about)
            }
        }
    }
}
