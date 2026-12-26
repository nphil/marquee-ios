#if DEBUG
import notify
import UIKit

/// The UI tests' view into the player and their hands on what the simulator cannot do. A 4-pt transparent
/// window answers to `uitest.playback` whatever is on screen (full screen, the bar, Picture in Picture, the
/// app in the background): its value reads `key=212;time=61.3;playing=1;mode=full;offer=none;quality=auto`,
/// the title playing, its position, and how it is presented. Darwin notifications
/// `marquee.uitest.bg`/`.fg` send the app's own background and foreground notifications, and
/// `marquee.uitest.pip.close`/`.restore` close or restore the stand-in Picture in Picture window
/// (`PictureInPicture.make`), because the tests cannot press the system's own controls, and
/// `marquee.uitest.play`/`.minimise` press Play and Minimise for a title whose controls are out of reach.
@MainActor
final class PlaybackProbe {
    private static var installed: PlaybackProbe?

    static func install(session: AppSession) {
        guard installed == nil, FakePlex.isActive else { return }
        installed = PlaybackProbe(session: session)
    }

    private let session: AppSession
    private var window: UIWindow?
    private let label = UIView()
    private var tokens: [Int32] = []
    private var ticker: Task<Void, Never>?
    private var inBackground = false

    private init(session: AppSession) {
        self.session = session
        label.isAccessibilityElement = true
        label.accessibilityIdentifier = "uitest.playback"
        label.accessibilityLabel = "Playback"
        label.backgroundColor = .clear
        label.frame = CGRect(x: 0, y: 0, width: 4, height: 4)
        listen("marquee.uitest.bg") { [weak self] in self?.send(background: true) }
        listen("marquee.uitest.fg") { [weak self] in self?.send(background: false) }
        listen("marquee.uitest.play") { [weak self] in self?.session.player.active?.play() }
        listen("marquee.uitest.minimise") { [weak self] in self?.session.player.minimise() }
        listen("marquee.uitest.pip.close") { [weak self] in self?.session.player.active?.pictureInPicture?.simulateClose() }
        listen("marquee.uitest.pip.restore") { [weak self] in self?.session.player.active?.pictureInPicture?.simulateRestore() }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh()
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private func listen(_ name: String, _ action: @escaping @MainActor () -> Void) {
        var token: Int32 = 0
        notify_register_dispatch(name, &token, .main) { _ in
            MainActor.assumeIsolated { action() }
        }
        tokens.append(token)
    }

    private func send(background: Bool) {
        inBackground = background
        let center = NotificationCenter.default
        let app = UIApplication.shared
        if background {
            center.post(name: UIApplication.willResignActiveNotification, object: app)
            center.post(name: UIApplication.didEnterBackgroundNotification, object: app)
        } else {
            center.post(name: UIApplication.willEnterForegroundNotification, object: app)
            center.post(name: UIApplication.didBecomeActiveNotification, object: app)
        }
    }

    private func refresh() {
        if window == nil, let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            let probe = UIWindow(windowScene: scene)
            probe.frame = CGRect(x: 0, y: 0, width: 4, height: 4)
            probe.windowLevel = .alert + 100
            probe.isUserInteractionEnabled = false
            probe.backgroundColor = .clear
            probe.rootViewController = UIViewController()
            probe.rootViewController?.view.addSubview(label)
            probe.isHidden = false
            window = probe
        }
        let player = session.player
        var fields: [String: String] = [:]
        if let model = player.active {
            fields["key"] = model.item.ratingKey
            fields["time"] = String(format: "%.1f", model.time)
            fields["playing"] = model.isPlaying ? "1" : "0"
            let pip = model.pictureInPicture?.isActive ?? false
            fields["mode"] = player.presented === model ? "full" : pip ? "pip" : player.minimised ? "mini" : "hidden"
            fields["offer"] = switch model.offer {
            case .skipIntro?: "skipIntro"
            case .skipCredits?: "skipCredits"
            case .upNext(let next)?: "upNext:\(next.ratingKey)"
            case .lowerQuality?: "lowerQuality"
            case nil: "none"
            }
        } else {
            fields["key"] = "none"
            fields["mode"] = "closed"
        }
        fields["events"] = DiagLog.recentOffers.withLock { $0 }.joined(separator: ",").replacingOccurrences(of: ";", with: ":").replacingOccurrences(of: "=", with: ":")
        fields["quality"] = "\(session.settings.quality)"
        fields["background"] = inBackground ? "1" : "0"
        let requests = FakePlexRouter.requests.withLock { $0 }
        let services = ["mray", "photos", "seerr", "radarr", "sonarr", "nzbget", "mdblist"]
        for service in services { fields[service] = String(requests[service] ?? 0) }
        let value = (["key", "time", "playing", "mode", "offer", "quality", "background"] + services + ["events"])
            .compactMap { name in fields[name].map { "\(name)=\($0)" } }.joined(separator: ";")
        if label.accessibilityValue != value { label.accessibilityValue = value }
    }
}
#endif
