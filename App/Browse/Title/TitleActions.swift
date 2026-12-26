import MarqueeCore
import SwiftUI

/// What can be done with the title: play and keep it, or get it (DESIGN §8.3).
struct TitleActions: View {
    let page: TitleContent
    let state: TitlePageState
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            if page.item != nil {
                OwnedActions(page: page, state: state)
            } else {
                MissingActions(page: page, state: state)
            }
            if let badge = page.discovery.content?.media?.badge(is4K: true) {
                Text("In 4K: \(badge.posterLine)")
                    .textRole(.label)
                    .foregroundStyle(theme.ink2)
            }
            if let problem = page.discovery.problem {
                ProblemLine(text: problem)
                    .accessibilityIdentifier("title.problem")
            }
        }
    }
}

// MARK: In the library

private struct OwnedActions: View {
    let page: TitleContent
    @Bindable var state: TitlePageState
    @Environment(\.theme) private var theme

    var body: some View {
        if let target = page.playTarget {
            // One row while the word fits beside the round buttons, else Play on a row of its own.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.s2) {
                    PlayButton(page: page, state: state)
                    OwnedButtons(page: page, state: state)
                }
                VStack(alignment: .leading, spacing: Space.s4) {
                    PlayButton(page: page, state: state)
                    HStack(spacing: Space.s4) { OwnedButtons(page: page, state: state) }
                }
            }
            if let line = page.playLine(target) {
                Text(line)
                    .textRole(.label)
                    .foregroundStyle(theme.ink2)
                    .monospacedDigit()
                    .accessibilityHidden(true)
            }
        } else {
            HStack(spacing: Space.s4) { OwnedButtons(page: page, state: state) }
        }
        if let status = page.discovery.underway, status != .available {
            DownloadStatus(status: status, discovery: page.discovery, isOpen: $state.showsDownload) { EmptyView() }
        }
    }
}

private struct PlayButton: View {
    let page: TitleContent
    let state: TitlePageState
    @Environment(\.sessionActions) private var session

    var body: some View {
        let word = page.playTarget?.progress != nil ? "Resume" : "Play"
        Button {
            guard let target = page.playTarget else { return }
            session.play(target, mediaIndex: page.mediaIndex(for: target, version: state.version))
        } label: {
            Label(word, systemImage: "play.fill")
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .contentTransition(.opacity)
        }
        .buttonStyle(.pill)
        .animation(Motion.label, value: word)
        .accessibilityLabel([word, page.playTarget.flatMap(page.playLine)].compactMap(\.self).joined(separator: ", "))
        .accessibilityIdentifier("detail.play")
    }
}

private struct OwnedButtons: View {
    let page: TitleContent
    let state: TitlePageState

    var body: some View {
        WatchlistButton(page: page, state: state)
        if page.item?.type != .clip {
            WatchedButton(page: page, state: state)
        }
        if let item = page.item, item.type == .movie || item.type == .episode {
            DownloadButton(item: item, mediaIndex: state.version)
        }
        TitleMoreMenu(page: page, state: state)
    }
}

private struct WatchedButton: View {
    let page: TitleContent
    let state: TitlePageState
    private let actions = ItemActions()

    var body: some View {
        let isWatched = page.item?.isWatched == true
        Button {
            guard let item = page.item else { return }
            actions.setWatched(!item.isWatched, item) { shown in
                page.showWatched(shown)
                if page.isShowOrSeason {
                    state.wave = WatchedWave(id: (state.wave?.id ?? 0) + 1, ratingKey: item.ratingKey, watched: shown)
                }
            }
        } label: {
            Image(systemName: isWatched ? "checkmark.circle.fill" : "checkmark.circle")
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.round)
        .accessibilityLabel(label(isWatched))
        .accessibilityIdentifier("detail.watched")
    }

    /// "Mark Watched", or "Mark Show Unwatched" on a show's page: Plex marks every episode under it.
    private func label(_ isWatched: Bool) -> String {
        let scope = page.item?.type == .show ? " Show" : page.item?.type == .season ? " Season" : ""
        return "Mark\(scope) " + (isWatched ? "Unwatched" : "Watched")
    }
}

private struct TitleMoreMenu: View {
    let page: TitleContent
    let state: TitlePageState

    var body: some View {
        Menu {
            MorePlayItems(page: page, state: state)
            MoreKeepItems(page: page, state: state)
        } label: {
            Image(systemName: "ellipsis")
        }
        .menuStyle(.button)
        .buttonStyle(.round)
        .contentShape(.contextMenuPreview, Circle())
        .accessibilityLabel("More")
        .accessibilityIdentifier("detail.more")
    }
}

private struct MorePlayItems: View {
    let page: TitleContent
    @Bindable var state: TitlePageState
    @Environment(\.plexLibrary) private var library
    @Environment(\.sessionActions) private var session

    var body: some View {
        if page.item?.type == .show, library != nil {
            Button("Record on Live TV…", systemImage: "record.circle") { state.showsAirings = true }
        }
        if page.playTarget?.progress != nil {
            Button("Play from Beginning", systemImage: "arrow.counterclockwise") {
                guard let target = page.playTarget else { return }
                session.play(target, mediaIndex: page.mediaIndex(for: target, version: state.version), fromStart: true)
            }
        }
        if ExtrasShelf.trailer(in: state.extras, primaryKey: page.item?.primaryExtraKey) != nil {
            Button("Play Trailer", systemImage: "film") {
                if let trailer = ExtrasShelf.trailer(in: state.extras, primaryKey: page.item?.primaryExtraKey) { session.play(trailer) }
            }
        }
        if let media = page.item?.media, media.count > 1 {
            Picker("Version", systemImage: "rectangle.stack", selection: $state.version) {
                ForEach(media.indices, id: \.self) { Text(media[$0].versionLabel).tag($0) }
            }
            .pickerStyle(.menu)
        }
        if page.tracks(version: state.version) != nil {
            Button("Audio & Subtitles", systemImage: "captions.bubble") { state.showsTracks = true }
        }
    }
}

private struct MoreKeepItems: View {
    let page: TitleContent
    let state: TitlePageState
    @Environment(\.sessionActions) private var session

    var body: some View {
        if let item = page.item {
            if item.type == .movie || item.type == .episode {
                DownloadMenuItems(item: item, mediaIndex: state.version)
            } else if page.isShowOrSeason {
                DownloadEpisodesItem(item: item)
            }
        }
        if page.discovery.canDownload(is4K: true) { FourKItem(discovery: page.discovery) }
        if let url = shareURL {
            ShareLink(item: url, subject: Text(page.facts.name)) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
        }
        if session.canDeleteMedia, page.isWholeTitle || page.item?.type == .season || page.item?.type == .episode {
            Section {
                if (page.item?.media.count ?? 0) > 1 {
                    Button("Delete This Version…", systemImage: "trash", role: .destructive) {
                        if let item = page.item { state.deleting = .version(item, mediaIndex: state.version) }
                    }
                }
                Button("Delete…", systemImage: "trash", role: .destructive) {
                    if let item = page.item { state.deleting = .title(item) }
                }
            }
        }
    }

    /// The catalogue page on plex.tv, which anyone can open.
    private var shareURL: URL? {
        guard let key = PlexWatchlist.catalogueKey(guid: page.item?.guid) else { return nil }
        return URL(string: "https://app.plex.tv/desktop/#!/provider/tv.plex.provider.discover/details?key=%2Flibrary%2Fmetadata%2F\(key)")
    }
}

private struct FourKItem: View {
    let discovery: TitleDiscovery
    @Environment(AppSession.self) private var session

    var body: some View {
        Button("Download in 4K", systemImage: "arrow.down.circle") {
            discovery.download(seasons: [], is4K: true, session: session)
        }
    }
}

// MARK: Not in the library

/// The word of the button and its line for a title the library does not have.
private struct MissingActions: View {
    let page: TitleContent
    @Bindable var state: TitlePageState
    @Environment(\.theme) private var theme
    @Environment(AppSession.self) private var session

    var body: some View {
        let discovery = page.discovery
        if let status = discovery.underway, status != .available || page.isWaiting {
            DownloadStatus(status: status, discovery: discovery, isWaiting: page.isWaiting, isOpen: $state.showsDownload) {
                MissingButtons(page: page, state: state)
            }
        } else if discovery.isInLibrary {
            if page.isWaiting {
                StatusLine(symbol: "clock", tint: theme.accentText, text: "Waiting for Plex to list it")
            }
            // The library's copy is being looked up; its page follows.
            PendingAction(page: page, state: state)
        } else if discovery.content != nil {
            RequestAction(page: page, state: state)
        } else if let error = discovery.error, !discovery.isLoading {
            ProblemLine(text: SeerrView.text(for: error))
            ActionRow {
                Button { discovery.retry() } label: {
                    Label("Try Again", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.tonal)
            } buttons: {
                MissingButtons(page: page, state: state)
            }
        } else if discovery.isExpected(session) {
            PendingAction(page: page, state: state)
        } else {
            Label("Not on your servers", systemImage: "server.rack")
                .textRole(.body)
                .foregroundStyle(theme.ink2)
                .accessibilityIdentifier("detail.notOnServer")
            HStack { MissingButtons(page: page, state: state) }
        }
    }
}

/// Asks for the title, or says why this account cannot.
private struct RequestAction: View {
    let page: TitleContent
    @Bindable var state: TitlePageState
    @Environment(\.theme) private var theme
    @Environment(AppSession.self) private var session

    var body: some View {
        let discovery = page.discovery
        let content = discovery.content
        let badge = content?.media?.badge(is4K: false)
        if let content, let label = content.details.requestLabel(user: content.user, settings: content.settings) {
            if badge == .declined {
                StatusLine(symbol: "xmark.circle", tint: theme.ink2, text: "The last request was declined")
            }
            if discovery.choosesSeasons, !discovery.seasons.isEmpty {
                SeasonPicker(seasons: discovery.seasons, picked: $state.pickedSeasons)
            }
            ActionRow {
                Button {
                    discovery.download(seasons: state.pickedSeasons, is4K: !discovery.canDownload(is4K: false), session: session)
                } label: {
                    Label(label, systemImage: "arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.pill)
                .disabled(discovery.isSending)
                .accessibilityIdentifier("title.download")
            } buttons: {
                MissingButtons(page: page, state: state)
            }
            if state.watchlisted != true, content.details.watchlistAddRequests(user: content.user, pulsarr: session.seerr.pulsarr) {
                Text("Adding it to the Watchlist downloads it too.")
                    .textRole(.label)
                    .foregroundStyle(theme.ink2)
            }
        } else {
            StatusLine(symbol: "nosign", tint: theme.ink2,
                       text: badge == .blocklisted ? "Blocked in Seerr" : "This account may not download titles in Seerr")
            HStack { MissingButtons(page: page, state: state) }
        }
    }
}

/// The button's place while it is not known what it will say.
private struct PendingAction: View {
    let page: TitleContent
    let state: TitlePageState
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: Space.s2) {
            Capsule()
                .fill(theme.trackOff)
                .frame(height: Size.target)
                .accessibilityLabel("Loading")
            MissingButtons(page: page, state: state)
        }
    }
}

private struct MissingButtons: View {
    let page: TitleContent
    let state: TitlePageState

    var body: some View {
        let discovery = page.discovery
        WatchlistButton(page: page, state: state)
        if discovery.canDownload(is4K: true), discovery.canDownload(is4K: false) || discovery.underway != nil {
            Menu {
                FourKItem(discovery: discovery)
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
}

// MARK: Watchlist

/// The bookmark. While Watchlist is not a tab, a long press on it offers the watchlist itself (§7).
private struct WatchlistButton: View {
    let page: TitleContent
    let state: TitlePageState
    @Environment(\.plexWatchlist) private var watchlist
    @Environment(\.tabSelection) private var tabs
    @Environment(\.openDestination) private var openDestination
    private let actions = ItemActions()

    private var guid: String? { page.item?.guid ?? page.facts.guid ?? state.catalogueGuid }

    /// A title opened from the Watchlist is on it until Plex says otherwise.
    private var isOn: Bool { state.watchlisted ?? (page.item == nil && page.facts.guid != nil) }

    var body: some View {
        if watchlist != nil, page.item == nil || actions.canWatchlist(guid) {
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
            .disabled(guid == nil || (state.watchlisted == nil && page.facts.guid == nil))
            .accessibilityLabel(isOn ? "Remove from Watchlist" : "Add to Watchlist")
            .accessibilityIdentifier("detail.watchlist")
        }
    }

    private var label: some View {
        Image(systemName: isOn ? "bookmark.fill" : "bookmark")
            .contentTransition(.symbolEffect(.replace))
    }

    private func toggle() {
        guard let guid else { return }
        actions.setWatchlisted(!isOn, guid: guid) { shown in
            withAnimation(Motion.label) { state.watchlisted = shown }
        }
    }
}
