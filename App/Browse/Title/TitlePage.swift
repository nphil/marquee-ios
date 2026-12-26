import MarqueeCore
import SwiftUI

/// The page of one title (DESIGN §8.3, §8.4). With `item` the server has it and everything about playing and
/// keeping it is here; without, the page says how the title stands and gets it into the library.
struct TitlePage: View {
    let item: PlexMetadata?
    let facts: TitleFacts
    let discovery: TitleDiscovery
    /// Seerr calls the title available and Plex does not list it yet.
    let isWaiting: Bool
    let width: CGFloat
    /// Shows the title watched or unwatched ahead of the server.
    var showWatched: @MainActor (Bool) -> Void = { _ in }

    @Environment(\.theme) private var theme
    @Environment(\.sessionActions) private var session
    @Environment(\.openRoute) private var openRoute
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.tabSelection) private var tabs
    @Environment(\.openDestination) private var openDestination
    @Environment(\.plexLibrary) private var library
    @Environment(\.plexWatchlist) private var watchlist
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSession.self) private var appSession
    @State private var showsBarTitle = false
    /// The status and navigation bars' height over the top of the page, which the hero reaches up under.
    @State private var barInset: CGFloat = 0
    @State private var version = 0
    @State private var showsTracks = false
    @State private var showsAirings = false
    @State private var showsDownload = false
    @State private var pickedSeasons: Set<Int> = []
    /// Plex's catalogue guid of a title the server does not have, which its Watchlist needs.
    @State private var catalogueGuid: String?
    @State private var watchlisted: Bool? = nil
    @State private var extras: [PlexMetadata] = []
    /// The server has said which extras it keeps.
    @State private var knowsExtras = false
    @State private var deleting: DeleteTarget?
    /// The last show or season marked here, which the seasons and episodes below follow at once.
    @State private var wave: WatchedWave?
    private let actions = ItemActions()

    /// A phone on its side: a full-width 16:9 hero would be taller than the screen, so the art becomes a
    /// card beside the title and Play stays on the first screen.
    private var isLandscape: Bool {
        verticalSizeClass == .compact
    }

    /// The backdrop's height at its natural 16:9, uncropped (DESIGN §8.3).
    private var heroHeight: CGFloat {
        (max(width, 1) * 9 / 16).rounded()
    }

    /// The art card in landscape: half the content width, at 16:9.
    private var cardSize: CGSize {
        let cardWidth = max(((width - Space.inset * 2 - Space.s6) / 2).rounded(.down), 1)
        return CGSize(width: cardWidth, height: (cardWidth * 9 / 16).rounded())
    }

    /// How far the page scrolls before the title moves into the bar: as the large title, which overlaps the
    /// backdrop's foot by `Space.s7`, slides under it.
    private var barTitlePoint: CGFloat {
        isLandscape ? Space.s8 : heroHeight - Space.s7
    }

    private var media: PlexMedia? {
        guard let item else { return nil }
        return item.media.indices.contains(version) ? item.media[version] : item.media.first
    }

    private var tracks: MediaTracks? {
        guard let part = media?.parts.first else { return nil }
        let tracks = MediaTracks(part: part)
        return tracks.audio.isEmpty && tracks.visibleSubtitles.isEmpty ? nil : tracks
    }

    /// A movie or a show, which have extras, related titles, themes and scores of their own.
    private var isWholeTitle: Bool {
        item.map { $0.type == .movie || $0.type == .show } ?? true
    }

    /// What the hero previews: only on a movie's or show's own page.
    private var heroTrailer: TrailerPlan? {
        guard let item else { return facts.trailer }
        guard let title = TrailerTitle(item) else { return nil }
        return TrailerPlan(title: title, library: ExtrasShelf.trailer(in: extras, primaryKey: item.primaryExtraKey),
                           videos: .item(item.ratingKey), isSettled: knowsExtras)
    }

    /// What Play starts: the title itself, or for a show the episode up next.
    private var playTarget: PlexMetadata? {
        switch item?.type {
        case .movie, .episode, .clip: item
        case .show: item?.onDeck
        default: nil
        }
    }

    private var cast: [CastEntry] {
        if let item { return CastEntry.cast(of: item) }
        return CastEntry.cast(discovery.content?.page.cast ?? [])
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if isLandscape {
                    HStack(alignment: .top, spacing: Space.s6) {
                        DetailHero(backdrop: facts.backdrop, poster: facts.poster, size: cardSize, trailer: heroTrailer, bleeds: false)
                        VStack(alignment: .leading, spacing: Space.s5) {
                            titleBlock
                            actionBlock
                        }
                    }
                    .padding(.horizontal, Space.inset)
                    .padding(.top, Space.s3)
                    VStack(alignment: .leading, spacing: Space.s5) {
                        details
                    }
                    .padding(.horizontal, Space.inset)
                    .padding(.top, Space.s6)
                } else {
                    DetailHero(backdrop: facts.backdrop, poster: facts.poster, size: CGSize(width: width, height: heroHeight),
                               trailer: heroTrailer, reach: barInset)
                    VStack(alignment: .leading, spacing: Space.s5) {
                        titleBlock
                        actionBlock
                        details
                    }
                    .padding(.horizontal, Space.inset)
                    .padding(.top, -Space.s7)
                }
                shelves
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
        .navigationTitle(showsBarTitle ? facts.name : "")
        .navigationBarTitleDisplayMode(.inline)
        .diagPresentation("detail.tracks", isPresented: showsTracks)
        .sheet(isPresented: $showsTracks) {
            if let tracks {
                TracksSheet(tracks: tracks)
            }
        }
        .sheet(isPresented: $showsAirings) {
            if let library {
                ShowRecordingAirings(title: facts.name, library: library, profile: appSession.user?.uuid)
            }
        }
        .task(id: item?.guid ?? facts.guid ?? discovery.content?.details.title.id) {
            await readWatchlist()
        }
        // Movie and show pages only: the extras of seasons and episodes are not shown.
        .task(id: item?.ratingKey) {
            guard let item, isWholeTitle, let library else { return }
            extras = (try? await library.extras(of: item.ratingKey)) ?? []
            if !Task.isCancelled { knowsExtras = true }
        }
        .onChange(of: discovery.underway == nil) { showsDownload = false }
        .themeMusic(item.flatMap(ThemeMusic.key(for:)))
        .deleteConfirmation($deleting) { target in
            if case .title = target { dismiss() }
        }
        // One alert for the round button and every download item on the page.
        .downloadErrorAlert()
        .removeDownloadConfirmation()
    }

    /// Everything between the actions and the cast: the version, synopsis, tracks, missing seasons and episodes.
    @ViewBuilder
    private var details: some View {
        if let item, let media, item.media.count > 1 {
            versionMenu(item, media)
        }
        if let tagline = facts.tagline, !tagline.isEmpty {
            Text(tagline)
                .textRole(.headline)
                .foregroundStyle(theme.ink)
        }
        if !facts.overview.isEmpty {
            Synopsis(text: facts.overview)
        }
        if let tracks {
            TracksRow(tracks: tracks) { showsTracks = true }
        }
        if discovery.canDownload(is4K: false), discovery.content?.details.title.kind == .tv, item != nil || discovery.underway != nil {
            missingSeasons
        }
        if let item, item.type == .show || item.type == .season {
            SeasonsSection(parent: item, wave: $wave)
        }
    }

    private var shelves: some View {
        VStack(alignment: .leading, spacing: Space.s7) {
            if !cast.isEmpty {
                CastShelf(people: cast)
            }
            if !extras.isEmpty {
                ExtrasShelf(extras: extras)
            }
            if let item, isWholeTitle {
                RelatedShelves(ratingKey: item.ratingKey)
            }
            if isWholeTitle, let page = discovery.content?.page, !page.themes.isEmpty {
                ThemeChips(themes: page.themes, kind: page.details.title.kind)
            }
            if !facts.about.isEmpty {
                AboutSection(rows: facts.about)
            }
        }
    }

    // MARK: Title

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            if let item, item.type == .episode, let show = item.grandparentTitle, let showKey = item.grandparentRatingKey {
                Button {
                    openRoute(.item(ratingKey: showKey))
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
            Text(facts.name)
                .textRole(.display)
                .foregroundStyle(theme.ink)
                .lineLimit(3)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("detail.title")
            if let meta = facts.meta {
                Text(meta)
                    .textRole(.label)
                    .foregroundStyle(theme.ink2)
                    .monospacedDigit()
            }
            RatingsLine(scores: scores, plain: facts.plainScore, isExpected: isWholeTitle && discovery.isExpected(appSession))
            let chips = media?.formatChips ?? []
            if !chips.isEmpty {
                ChipFlow {
                    ForEach(chips, id: \.self) { Chip(title: $0) }
                }
            }
        }
    }

    /// Seerr's scores, with Plex's in the gaps.
    private var scores: TitleScores? {
        guard var scores = discovery.content?.page.ratings else { return facts.scores }
        scores.imdb = scores.imdb ?? facts.scores?.imdb
        scores.tmdb = scores.tmdb ?? facts.scores?.tmdb
        scores.rottenTomatoes = scores.rottenTomatoes ?? facts.scores?.rottenTomatoes
        scores.rottenAudience = scores.rottenAudience ?? facts.scores?.rottenAudience
        return scores
    }

    // MARK: Actions

    private var actionBlock: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            if let item {
                ownedActions(item)
            } else {
                missingActions
            }
            if let badge = discovery.content?.media?.badge(is4K: true) {
                Text("In 4K: \(badge.posterLine)")
                    .textRole(.label)
                    .foregroundStyle(theme.ink2)
            }
            if let problem = discovery.problem {
                ProblemLine(text: problem)
                    .accessibilityIdentifier("title.problem")
            }
        }
    }

    @ViewBuilder
    private func ownedActions(_ item: PlexMetadata) -> some View {
        if let target = playTarget {
            // One row while the word fits beside the round buttons, else Play on a row of its own.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.s2) {
                    playButton(target)
                    ownedButtons(item)
                }
                VStack(alignment: .leading, spacing: Space.s4) {
                    playButton(target)
                    HStack(spacing: Space.s4) { ownedButtons(item) }
                }
            }
            if let line = playLine(target) {
                Text(line)
                    .textRole(.label)
                    .foregroundStyle(theme.ink2)
                    .monospacedDigit()
                    .accessibilityHidden(true)
            }
        } else {
            HStack(spacing: Space.s4) { ownedButtons(item) }
        }
        if let status = discovery.underway, status != .available {
            DownloadStatus(status: status, discovery: discovery, isOpen: $showsDownload) { EmptyView() }
        }
    }

    @ViewBuilder
    private func ownedButtons(_ item: PlexMetadata) -> some View {
        watchlistButton
        if item.type != .clip {
            Button {
                let watched = !item.isWatched
                actions.setWatched(watched, item) { shown in
                    showWatched(shown)
                    if item.type == .show || item.type == .season {
                        wave = WatchedWave(id: (wave?.id ?? 0) + 1, ratingKey: item.ratingKey, watched: shown)
                    }
                }
            } label: {
                Image(systemName: item.isWatched ? "checkmark.circle.fill" : "checkmark.circle")
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.round)
            .accessibilityLabel(watchedLabel(item))
            .accessibilityIdentifier("detail.watched")
        }
        if item.type == .movie || item.type == .episode {
            DownloadButton(item: item, mediaIndex: version)
        }
        moreMenu(item)
    }

    /// The word of the button and its line for a title the library does not have.
    @ViewBuilder
    private var missingActions: some View {
        if let status = discovery.underway, status != .available || isWaiting {
            DownloadStatus(status: status, discovery: discovery, isWaiting: isWaiting, isOpen: $showsDownload) {
                missingButtons
            }
        } else if discovery.isInLibrary {
            if isWaiting {
                StatusLine(symbol: "clock", tint: theme.accentText, text: "Waiting for Plex to list it")
            }
            // The library's copy is being looked up; its page follows.
            pending
        } else if let content = discovery.content {
            if let label = content.details.requestLabel(user: content.user, settings: content.settings) {
                if content.media?.badge(is4K: false) == .declined {
                    StatusLine(symbol: "xmark.circle", tint: theme.ink2, text: "The last request was declined")
                }
                if discovery.choosesSeasons, !discovery.seasons.isEmpty {
                    SeasonPicker(seasons: discovery.seasons, picked: $pickedSeasons)
                }
                HStack(spacing: Space.s2) {
                    Button {
                        discovery.download(seasons: pickedSeasons, is4K: !discovery.canDownload(is4K: false), session: appSession)
                    } label: {
                        Label(label, systemImage: "arrow.down")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.pill)
                    .disabled(discovery.isSending)
                    .accessibilityIdentifier("title.download")
                    missingButtons
                }
                if watchlisted != true, content.details.watchlistAddRequests(user: content.user, pulsarr: appSession.seerr.pulsarr) {
                    Text("Adding it to the Watchlist downloads it too.")
                        .textRole(.label)
                        .foregroundStyle(theme.ink2)
                }
            } else {
                let blocked = content.media?.badge(is4K: false) == .blocklisted
                StatusLine(symbol: "nosign", tint: theme.ink2, text: blocked ? "Blocked in Seerr" : "This account may not download titles in Seerr")
                HStack { missingButtons }
            }
        } else if let error = discovery.error, !discovery.isLoading {
            ProblemLine(text: SeerrView.text(for: error))
            HStack(spacing: Space.s2) {
                Button { discovery.retry() } label: {
                    Label("Try Again", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.tonal)
                missingButtons
            }
        } else if discovery.isExpected(appSession) {
            pending
        } else {
            Label("Not on your servers", systemImage: "server.rack")
                .textRole(.body)
                .foregroundStyle(theme.ink2)
                .accessibilityIdentifier("detail.notOnServer")
            HStack { missingButtons }
        }
    }

    /// The button's place while it is not known what it will say.
    private var pending: some View {
        HStack(spacing: Space.s2) {
            Capsule()
                .fill(theme.trackOff)
                .frame(height: Size.target)
                .accessibilityLabel("Loading")
            missingButtons
        }
    }

    @ViewBuilder
    private var missingButtons: some View {
        watchlistButton
        if discovery.canDownload(is4K: true), discovery.canDownload(is4K: false) || discovery.underway != nil {
            Menu {
                fourKItem
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.button)
            .buttonStyle(.round)
            .contentShape(.contextMenuPreview, Circle())
            .accessibilityLabel("More")
            .accessibilityIdentifier("title.more")
        }
    }

    private var fourKItem: some View {
        Button("Download in 4K", systemImage: "arrow.down.circle") {
            discovery.download(seasons: [], is4K: true, session: appSession)
        }
    }

    /// The seasons the library lacks, on the page of a show it has or is getting.
    private var missingSeasons: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Text("More to download")
                .textRole(.title)
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            if discovery.choosesSeasons {
                SeasonPicker(seasons: discovery.seasons, picked: $pickedSeasons)
            }
            Button {
                discovery.download(seasons: pickedSeasons, session: appSession)
            } label: {
                Label("Download", systemImage: "arrow.down")
            }
            .buttonStyle(.tonal)
            .disabled(discovery.isSending)
            .accessibilityIdentifier("title.download")
        }
        .padding(.top, Space.s3)
    }

    private func playButton(_ target: PlexMetadata) -> some View {
        let word = target.progress != nil ? "Resume" : "Play"
        return Button {
            session.play(target, mediaIndex: mediaIndex(for: target))
        } label: {
            Label(word, systemImage: "play.fill")
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .contentTransition(.opacity)
        }
        .buttonStyle(.pill)
        .animation(Motion.label, value: word)
        .accessibilityLabel([word, playLine(target)].compactMap(\.self).joined(separator: ", "))
        .accessibilityIdentifier("detail.play")
    }

    /// "42 min left", or for a show the episode Play starts: "S2 · E5 · Homecoming · 12 min left".
    private func playLine(_ target: PlexMetadata) -> String? {
        let isShow = item?.type == .show
        let parts = [isShow ? target.episodeCode : nil, isShow ? target.title : nil, target.minutesLeft.map(ItemText.left)]
        let line = parts.compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")
        return line.isEmpty ? nil : line
    }

    // MARK: Watchlist

    private var guid: String? { item?.guid ?? facts.guid ?? catalogueGuid }

    private func readWatchlist() async {
        if item == nil, facts.guid == nil, let title = discovery.content?.details.title {
            catalogueGuid = try? await watchlist?.guid(title.kind, tmdbID: title.tmdbID)
        }
        watchlisted = await actions.isWatchlisted(guid)
    }

    /// The bookmark. While Watchlist is not a tab, a long press on it offers the watchlist itself (§7).
    @ViewBuilder
    private var watchlistButton: some View {
        // A title opened from the Watchlist is on it until Plex says otherwise.
        let on = watchlisted ?? (item == nil && facts.guid != nil)
        let guid = guid
        let toggle = {
            guard let guid else { return }
            actions.setWatchlisted(!on, guid: guid) { state in
                withAnimation(Motion.label) { watchlisted = state }
            }
        }
        let label = Image(systemName: on ? "bookmark.fill" : "bookmark")
            .contentTransition(.symbolEffect(.replace))
        if watchlist != nil, item == nil || actions.canWatchlist(guid) {
            Group {
                if tabs.isTab(.watchlist) {
                    Button(action: toggle) { label }
                } else {
                    Menu {
                        Button(Destination.watchlist.title, systemImage: Destination.watchlist.systemImage) {
                            openDestination(.watchlist)
                        }
                    } label: {
                        label
                    } primaryAction: {
                        toggle()
                    }
                    .menuStyle(.button)
                    .contentShape(.contextMenuPreview, Circle())
                    .accessibilityAction(named: "Open Watchlist") { openDestination(.watchlist) }
                }
            }
            .buttonStyle(.round)
            .disabled(guid == nil || (watchlisted == nil && facts.guid == nil))
            .accessibilityLabel(on ? "Remove from Watchlist" : "Add to Watchlist")
            .accessibilityIdentifier("detail.watchlist")
        }
    }

    // MARK: More

    /// "Mark Watched", or "Mark Show Unwatched" on a show's page: Plex marks every episode under it.
    private func watchedLabel(_ item: PlexMetadata) -> String {
        let scope = item.type == .show ? " Show" : item.type == .season ? " Season" : ""
        return "Mark\(scope) " + (item.isWatched ? "Unwatched" : "Watched")
    }

    private func moreMenu(_ item: PlexMetadata) -> some View {
        Menu {
            if item.type == .show, library != nil {
                Button("Record on Live TV…", systemImage: "record.circle") { showsAirings = true }
            }
            if let target = playTarget, target.progress != nil {
                Button("Play from Beginning", systemImage: "arrow.counterclockwise") {
                    session.play(target, mediaIndex: mediaIndex(for: target), fromStart: true)
                }
            }
            if let trailer = ExtrasShelf.trailer(in: extras, primaryKey: item.primaryExtraKey) {
                Button("Play Trailer", systemImage: "film") { session.play(trailer) }
            }
            if item.media.count > 1 {
                Picker("Version", systemImage: "rectangle.stack", selection: $version) {
                    ForEach(item.media.indices, id: \.self) { Text(item.media[$0].versionLabel).tag($0) }
                }
                .pickerStyle(.menu)
            }
            if tracks != nil {
                Button("Audio & Subtitles", systemImage: "captions.bubble") { showsTracks = true }
            }
            if item.type == .movie || item.type == .episode {
                DownloadMenuItems(item: item, mediaIndex: version)
            } else if item.type == .show || item.type == .season {
                DownloadEpisodesItem(item: item)
            }
            if discovery.canDownload(is4K: true) { fourKItem }
            if let url = shareURL {
                ShareLink(item: url, subject: Text(item.title)) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }
            if session.canDeleteMedia, item.type == .movie || item.type == .show || item.type == .season || item.type == .episode {
                Section {
                    if item.media.count > 1 {
                        Button("Delete This Version…", systemImage: "trash", role: .destructive) {
                            deleting = .version(item, mediaIndex: version)
                        }
                    }
                    Button("Delete…", systemImage: "trash", role: .destructive) {
                        deleting = .title(item)
                    }
                    .accessibilityIdentifier("detail.delete")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .menuStyle(.button)
        .buttonStyle(.round)
        .contentShape(.contextMenuPreview, Circle())
        .accessibilityLabel("More")
        .accessibilityIdentifier("detail.more")
    }

    private func versionMenu(_ item: PlexMetadata, _ media: PlexMedia) -> some View {
        Menu {
            Picker("Version", selection: $version) {
                ForEach(item.media.indices, id: \.self) { Text(item.media[$0].versionLabel).tag($0) }
            }
        } label: {
            MenuPill(title: media.versionLabel)
        }
        .capsuleMenuLabel()
        .accessibilityLabel("Version, \(media.versionLabel)")
    }

    /// The chosen version applies to this title only; an episode played from a show starts its first.
    private func mediaIndex(for target: PlexMetadata) -> Int {
        target.ratingKey == item?.ratingKey ? version : 0
    }

    /// The catalogue page on plex.tv, which anyone can open.
    private var shareURL: URL? {
        guard let key = PlexWatchlist.catalogueKey(guid: item?.guid) else { return nil }
        return URL(string: "https://app.plex.tv/desktop/#!/provider/tv.plex.provider.discover/details?key=%2Flibrary%2Fmetadata%2F\(key)")
    }
}
