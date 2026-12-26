import MarqueeCore
import SwiftUI

/// What the active profile has seen or does not want in Discover: its marks, kept on the iPhone, and the
/// films plex.tv knows it watched, read once a session when a list first leaves watched titles out.
@MainActor @Observable
final class DiscoverCenter {
    private(set) var feedback = DiscoverFeedback()
    private(set) var history: Set<WatchedMovie> = []
    @ObservationIgnored private let storage: SessionStorage
    @ObservationIgnored private var profile = ""
    @ObservationIgnored private var historyTask: Task<Void, Never>?

    init(storage: SessionStorage) {
        self.storage = storage
    }

    func setProfile(_ uuid: String) {
        guard uuid != profile else { return }
        profile = uuid
        historyTask?.cancel()
        historyTask = nil
        history = []
        feedback = storage.discoverFeedback.load(profile: uuid)
    }

    /// Reads the profile's plex.tv history unless this session already has. A failure is tried again next time.
    func readHistory(_ http: PlexHTTPClient?) {
        guard historyTask == nil, let http, !profile.isEmpty else { return }
        let source = PlexWatchHistory(http: http, userID: profile)
        historyTask = Task {
            let watched = try? await source.movies()
            guard !Task.isCancelled else { return }
            if let watched { history = watched } else { historyTask = nil }
        }
    }

    /// The titles a list leaves out.
    func hiding(hideWatched: Bool) -> @Sendable (SeerrTitle) -> Bool {
        let (feedback, history) = (feedback, history)
        return { feedback.hides($0, hideWatched: hideWatched, history: history) }
    }

    func mark(_ title: SeerrTitle, as reason: DiscoverMark.Reason) -> DiscoverUndo {
        let undo = feedback.mark(title, as: reason)
        save()
        return undo
    }

    func undo(_ undo: DiscoverUndo) {
        feedback.undo(undo)
        save()
    }

    private func save() {
        storage.discoverFeedback.save(feedback, profile: profile)
    }
}
