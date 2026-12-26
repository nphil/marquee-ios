import MarqueeCore
import SwiftUI

/// What a title page may play over its art: which title, the server's own trailer, and where the videos TMDB lists for
/// it come from.
struct TrailerPlan: Equatable {
    enum Videos: Equatable {
        case known([TrailerVideo])
        /// Asked of Seerr, and only when YouTube's turn comes, for the server's item with this key.
        case item(String)
    }

    let title: TrailerTitle
    var library: PlexMetadata?
    var videos = Videos.known([])
    /// False while the page does not know yet whether the server keeps a trailer.
    var isSettled = true
}

/// Trailers for the whole app: the finder and what it remembers, the mute choice, and the YouTube trailers plugin
/// (DESIGN §8.7), which sends nothing while it is off.
@MainActor @Observable
final class TrailerCenter {
    enum Check: Equatable {
        case untested
        case checking
        case connected
        case failed(YatteeError)
    }

    private(set) var settings: YatteeSettings
    private(set) var check = Check.untested
    /// What the viewer last chose with a trailer's mute button, for every trailer until the app is closed.
    var muteChoice: Bool?

    @ObservationIgnored let finder: TrailerFinder
    @ObservationIgnored private let storage: SessionStorage
    @ObservationIgnored private let transport: any PlexTransport
    @ObservationIgnored private var checkTask: Task<Void, Never>?
    /// The finder hears of changes one after another.
    @ObservationIgnored private var telling: Task<Void, Never>?

    init(storage: SessionStorage, transport: any PlexTransport) {
        self.storage = storage
        self.transport = transport
        let saved = storage.yattee
        settings = saved
        finder = TrailerFinder(transport: transport)
        tell { await $0.setYouTube(saved.activeConfig) }
    }

    var isOn: Bool { settings.isOn }

    /// The signed-in account's client for plex.tv, whose token the public catalogue wants; nil once signed out.
    func setAccount(_ http: PlexHTTPClient?) {
        tell { await $0.setPlex(http) }
    }

    /// Asks Plex for a title's trailer ahead of the page's own details, when trailers may play at all.
    func prepare(_ title: TrailerTitle, enabled: Bool) {
        guard enabled, !ProcessInfo.processInfo.isLowPowerModeEnabled, !UIAccessibility.isReduceMotionEnabled else { return }
        tell { finder in
            for await metered in NetworkPath.meteredUpdates() {
                if !metered { await finder.prepare(title) }
                return
            }
        }
    }

    /// What to play next, once the finder knows the account and server.
    func next(for plan: TrailerPlan, library: PlexLibrary?, seerr: SeerrClient?) async -> TrailerPick? {
        await telling?.value
        return await finder.next(for: plan.title, library: plan.library != nil) {
            switch plan.videos {
            case .known(let videos): return videos
            case .item(let key):
                guard let library, let seerr else { return [] }
                return await TrailerVideo.listed(for: key, kind: plan.title.kind, in: library, seerr: seerr)
            }
        }
    }

    func setOn(_ on: Bool) {
        guard on != settings.isOn else { return }
        Diag.event(.integration, "yattee.switch", ["on": on])
        change { $0.isOn = on }
        if on { connect() }
    }

    /// Saves the address and login without asking the server anything.
    func save(_ config: YatteeConfig?) {
        guard config != settings.config else { return }
        change { $0.config = config }
    }

    /// Asks whether the address is a Yattee server that takes the login.
    func connect() {
        guard let config = settings.activeConfig else { return }
        checkTask?.cancel()
        check = .checking
        let client = YatteeClient(config: config, transport: transport)
        checkTask = Task {
            let result: Check
            do {
                try await client.check()
                result = .connected
            } catch {
                result = .failed(error as? YatteeError ?? .unreachable)
                if !Task.isCancelled { Diag.event(.integration, "yattee.check.failed", ["error": error], .warning) }
            }
            if !Task.isCancelled { check = result }
        }
    }

    private func change(_ edit: (inout YatteeSettings) -> Void) {
        checkTask?.cancel()
        check = .untested
        edit(&settings)
        storage.yattee = settings
        let config = settings.activeConfig
        tell { await $0.setYouTube(config) }
    }

    private func tell(_ change: @escaping @Sendable (TrailerFinder) async -> Void) {
        let before = telling
        let finder = finder
        telling = Task {
            await before?.value
            await change(finder)
        }
    }
}
