import MarqueeCore
import SwiftUI

/// A show or season marked watched or unwatched on its page. The seasons and episodes under it follow
/// at once; `id` tells two changes of the same state apart.
struct WatchedWave: Equatable {
    let id: Int
    let ratingKey: String
    let watched: Bool
}

/// A show's seasons under a season menu, or a season's own episodes (DESIGN §8.4).
struct SeasonsSection: View {
    let parent: PlexMetadata
    @Binding var wave: WatchedWave?

    @Environment(\.plexLibrary) private var library
    @Environment(\.theme) private var theme
    @Environment(LibraryChanges.self) private var changes
    @State private var seasons = Remote<[PlexMetadata]>()
    @State private var chosen: String? = nil
    private let actions = ItemActions()

    var body: some View {
        RemoteContent(remote: seasons) { loaded in
            let seasons = changes.shown(loaded)
            if let season = current(in: seasons) {
                VStack(alignment: .leading, spacing: Space.s3) {
                    HStack(spacing: Space.s2) {
                        if seasons.count > 1 {
                            Menu {
                                Picker("Season", selection: Binding(get: { season.ratingKey }, set: { chosen = $0 })) {
                                    ForEach(seasons) { Text(Self.menuTitle($0)).tag($0.ratingKey) }
                                }
                            } label: {
                                MenuPill(title: season.title)
                            }
                            .capsuleMenuLabel()
                            .accessibilityLabel("Season, \(season.title)")
                            .accessibilityIdentifier("detail.seasonMenu")
                        } else if parent.type == .show {
                            Text(season.title)
                                .textRole(.title)
                                .foregroundStyle(theme.ink)
                                .accessibilityAddTraits(.isHeader)
                        }
                        if parent.type == .show {
                            Spacer(minLength: 0)
                            seasonMenu(season)
                        }
                    }
                    EpisodeList(season: season, wave: waveAffecting(season))
                        .id(season.ratingKey)
                }
            }
        } skeleton: {
            Skeleton.Rows(artSize: CGSize(width: 128, height: 72))
                .padding(.horizontal, -Space.inset)
        }
        .onChange(of: wave) { _, wave in
            guard let wave else { return }
            withAnimation(Motion.label) {
                seasons.update { list in
                    for index in list.indices where wave.ratingKey == parent.ratingKey || wave.ratingKey == list[index].ratingKey {
                        list[index] = list[index].markedWatched(wave.watched)
                    }
                }
            }
        }
        .task(id: LoadKey(library: library?.instance, attempt: seasons.attempt, extra: changes.revision)) {
            guard let library else { return }
            let parent = parent
            if parent.type == .season {
                await seasons.load { [parent] }
            } else {
                await seasons.load { try await library.children(of: parent.ratingKey) }
            }
        }
    }

    /// Mark Season Watched or Unwatched, beside the season's name.
    private func seasonMenu(_ season: PlexMetadata) -> some View {
        Menu {
            Button(
                season.isWatched ? "Mark Season Unwatched" : "Mark Season Watched",
                systemImage: season.isWatched ? "circle" : "checkmark.circle"
            ) {
                actions.setWatched(!season.isWatched, season) { shown in
                    wave = WatchedWave(id: (wave?.id ?? 0) + 1, ratingKey: season.ratingKey, watched: shown)
                }
            }
            .accessibilityIdentifier("detail.seasonWatched")
            DownloadEpisodesItem(item: season)
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(theme.ink2)
                .frame(width: Size.target, height: Size.target)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("More for \(season.title)")
        .accessibilityIdentifier("detail.seasonMore")
    }

    /// The change a season's episodes follow: its own, or its show's.
    private func waveAffecting(_ season: PlexMetadata) -> WatchedWave? {
        wave.flatMap { $0.ratingKey == parent.ratingKey || $0.ratingKey == season.ratingKey ? $0 : nil }
    }

    /// The chosen season; at first the one holding the episode up next, else the first with episodes left,
    /// passing over Specials.
    private func current(in seasons: [PlexMetadata]) -> PlexMetadata? {
        if let chosen, let season = seasons.first(where: { $0.ratingKey == chosen }) { return season }
        if let next = parent.onDeck?.parentRatingKey, let season = seasons.first(where: { $0.ratingKey == next }) { return season }
        let regular = seasons.filter { $0.index != 0 }
        return regular.first { ($0.unwatchedLeafCount ?? 0) > 0 } ?? regular.first ?? seasons.first
    }

    /// "Season 2 · 3 unwatched" in the season menu (DESIGN §8.4 item 5).
    private static func menuTitle(_ season: PlexMetadata) -> String {
        guard let left = season.unwatchedLeafCount, left > 0 else { return season.title }
        return "\(season.title) · \(left) unwatched"
    }
}

private struct EpisodeList: View {
    let season: PlexMetadata
    let wave: WatchedWave?

    @Environment(\.plexLibrary) private var library
    @Environment(LibraryChanges.self) private var changes
    @State private var episodes = Remote<[PlexMetadata]>()
    private let actions = ItemActions()

    var body: some View {
        RemoteContent(remote: episodes) { episodes in
            LazyVStack(alignment: .leading, spacing: Space.s3) {
                ForEach(changes.shown(episodes)) { episode in
                    EpisodeRow(episode: episode) { watched in
                        actions.setWatched(watched, episode) { shown in
                            withAnimation(Motion.label) {
                                self.episodes.update { list in
                                    guard let row = list.firstIndex(where: { $0.ratingKey == episode.ratingKey }) else { return }
                                    list[row] = list[row].markedWatched(shown)
                                }
                            }
                        }
                    }
                }
            }
        } skeleton: {
            Skeleton.Rows(artSize: CGSize(width: 128, height: 72))
                .padding(.horizontal, -Space.inset)
        }
        .onChange(of: wave) { _, wave in
            guard let wave else { return }
            withAnimation(Motion.label) {
                episodes.update { list in list = list.map { $0.markedWatched(wave.watched) } }
            }
        }
        .task(id: LoadKey(library: library?.instance, attempt: episodes.attempt, extra: changes.revision)) {
            guard let library else { return }
            let key = season.ratingKey
            await episodes.load { try await library.children(of: key) }
        }
    }
}

/// One episode (DESIGN §8.4): the still with its progress, "5 · Name", runtime and air date, two lines of
/// synopsis, then a watched check and a More menu. A tap plays; a swipe marks it watched or unwatched.
private struct EpisodeRow: View {
    let episode: PlexMetadata
    let setWatched: @MainActor (Bool) -> Void

    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.sessionActions) private var session
    @Environment(\.openRoute) private var openRoute

    private static let still = CGSize(width: 128, height: 72)

    var body: some View {
        HStack(alignment: .top, spacing: Space.s1) {
            Button {
                session.play(episode)
            } label: {
                content
            }
            .buttonStyle(PressButtonStyle(cornerRadius: Radius.row))
            .accessibilityHint("Plays the episode")
            VStack(spacing: 0) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(theme.ink2)
                    .frame(width: Size.target, height: Size.target)
                    .opacity(episode.isWatched ? 1 : 0)
                    .accessibilityHidden(true)
                Menu {
                    menuItems
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(theme.ink2)
                        .frame(width: Size.target, height: Size.target)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("More for \(episode.title)")
            }
        }
        .swipeActions(edge: .leading) {
            Button(episode.isWatched ? "Unwatched" : "Watched", systemImage: episode.isWatched ? "circle" : "checkmark.circle") {
                setWatched(!episode.isWatched)
            }
            .tint(theme.accent)
        }
        .accessibilityActions {
            Button(episode.isWatched ? "Mark Unwatched" : "Mark Watched") { setWatched(!episode.isWatched) }
        }
    }

    private var content: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s2))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Space.s3))
        return layout {
            VStack(spacing: Space.s1) {
                PlexArtView(path: episode.thumb, size: Self.still)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                ProgressBar(value: episode.progress ?? 0)
                    .opacity(episode.progress == nil ? 0 : 1)
            }
            .frame(width: Self.still.width)
            VStack(alignment: .leading, spacing: Space.s1) {
                Text(title)
                    .textRole(.headline)
                    .foregroundStyle(theme.ink)
                if let line {
                    Text(line)
                        .textRole(.label)
                        .foregroundStyle(theme.ink2)
                        .monospacedDigit()
                }
                if !episode.summary.isEmpty {
                    Text(episode.summary)
                        .textRole(.caption)
                        .foregroundStyle(theme.ink2)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .multilineTextAlignment(.leading)
        }
        .frame(minHeight: Size.rowMin, alignment: .top)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
        .accessibilityIdentifier("episode.\(episode.ratingKey)")
    }

    @ViewBuilder
    private var menuItems: some View {
        Button(episode.isWatched ? "Mark Unwatched" : "Mark Watched", systemImage: episode.isWatched ? "circle" : "checkmark.circle") {
            setWatched(!episode.isWatched)
        }
        Button("Play from Beginning", systemImage: "arrow.counterclockwise") {
            session.play(episode, fromStart: true)
        }
        DownloadMenuItems(item: episode, mediaIndex: 0)
        Button("Details", systemImage: "info.circle") {
            openRoute(.item(ratingKey: episode.ratingKey))
        }
    }

    /// "5 · Name".
    private var title: String {
        episode.index.map { "\($0) · \(episode.title)" } ?? episode.title
    }

    /// "42 min · 7 Mar 2024", or the time left once started.
    private var line: String? {
        let time = episode.minutesLeft.map(ItemText.left) ?? ItemText.runtime(episode.duration)
        let parts = [time, ItemText.airDate(episode.originallyAvailableAt)].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var spokenLabel: String {
        var parts = [episode.index.map { "Episode \($0)" }, episode.title]
        if let left = episode.minutesLeft {
            parts.append(ItemText.spokenLeft(left))
        } else if episode.isWatched {
            parts.append("watched")
        }
        return parts.compactMap(\.self).joined(separator: ", ")
    }
}

extension PlexMetadata {
    /// The title as it looks once marked watched or unwatched, before the server's copy arrives.
    func markedWatched(_ watched: Bool) -> PlexMetadata {
        var copy = self
        if let leafCount, leafCount > 0 {
            copy.viewedLeafCount = watched ? leafCount : 0
        } else {
            copy.viewCount = watched ? max(viewCount, 1) : 0
        }
        copy.viewOffset = 0
        return copy
    }
}
