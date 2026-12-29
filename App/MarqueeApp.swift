import MarqueeCore
import SwiftUI

@main
struct MarqueeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var themeStore = ThemeStore()
    @State private var session: AppSession
    @State private var recordingAlerts: RecordingAlerts

    init() {
        // First, so the session's own start is in the log.
        Diag.start()
        // Before the first request, which would open the cache.
        StorageCare.keepAnswersOffDisk()
        StorageCare.sweep()
        #if DEBUG
        StackWatch.install()
        #endif
        let session = AppSession()
        let alerts = RecordingAlerts(defaults: .standard)
        alerts.watch = { [weak session] in
            guard let session, let library = session.library else { return nil }
            return .init(live: PlexLiveTV(library: library), key: .init(server: library.server.id, profile: session.user?.uuid ?? "owner"))
        }
        RecordingRefresh.register(alerts)
        _session = State(initialValue: session)
        _recordingAlerts = State(initialValue: alerts)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(themeStore)
                .environment(session)
                .environment(recordingAlerts)
        }
    }
}
