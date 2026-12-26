import AVFoundation
import AVKit
import MarqueeCore
import SwiftUI

/// The trailer playing in a title's hero (the TV's "Play trailers automatically"), on the server's title pages and
/// Discover's alike. It starts after `TrailerAutoplay.dwell` while `TrailerAutoplay.decide` allows, plays once with the
/// phone's sound rules, and stops the moment the page leaves the screen. A source without a picture within
/// `TrailerFinder.patience` makes way for the next. A tap plays it full screen and back at the same spot. It is a
/// preview: no watch state is written and the player's route, remux and transcode machinery stay out of it.
/// `veil` is drawn over the picture and under the controls.
struct TrailerPreview<Veil: View>: View {
    let plan: TrailerPlan
    @ViewBuilder let veil: Veil

    @Environment(AppSession.self) private var app
    @Environment(\.plexLibrary) private var library
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model = TrailerPreviewModel()
    @State private var onScreen = true
    @State private var heroVisible = true

    private struct Run: Hashable {
        let plays: Bool
        let title: TrailerTitle
        let isSettled: Bool
    }

    private var verdict: TrailerAutoplay.Verdict {
        TrailerAutoplay.decide(.init(
            enabled: app.settings.playsTrailers,
            lowPowerMode: model.lowPowerMode,
            reduceMotion: reduceMotion,
            metered: model.metered,
            appActive: scenePhase == .active,
            heroVisible: onScreen && heroVisible,
            playerOpen: app.player.isOpen,
            otherAudioPlaying: model.otherAudioPlaying || app.themeMusic.isHeard
        ), muteChoice: app.trailers.muteChoice)
    }

    var body: some View {
        let verdict = verdict
        // Full screen covers the page, which is still where the trailer belongs.
        let plays = verdict != .hold || model.isFullScreen
        let muted = verdict == .play(muted: true)
        ZStack {
            Color.clear
            if model.player != nil || model.still != nil {
                surface
                    .opacity(model.isPlaying ? 1 : 0)
                    .contentShape(Rectangle())
                    .onTapGesture { model.enterFullScreen() }
                    .allowsHitTesting(model.isPlaying)
                    .accessibilityElement()
                    .accessibilityLabel("Trailer playing")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Plays it full screen")
                    .accessibilityIdentifier("detail.trailerPreview")
                    .accessibilityHidden(!model.isPlaying)
            }
            veil
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topTrailing) {
            if model.isPlaying {
                muteButton
            }
        }
        .animation(.easeOut(duration: 0.4), value: model.isPlaying)
        .onAppear {
            onScreen = true
            model.watchSystem()
        }
        .onDisappear {
            guard !model.isFullScreen else { return }
            onScreen = false
            model.stop()
            model.unwatchSystem()
            app.themeMusic.trailerSounding = false
        }
        // A show's theme tune waits while the trailer is heard.
        .onChange(of: model.isSounding) { _, sounding in app.themeMusic.trailerSounding = sounding }
        .onScrollVisibilityChange(threshold: 0.5) { heroVisible = $0 }
        .onChange(of: muted) { _, muted in
            if !model.isFullScreen { model.isMuted = muted }
        }
        .task(id: Run(plays: plays, title: plan.title, isSettled: plan.isSettled)) {
            await run(plays: plays, muted: muted)
        }
    }

    private var muteButton: some View {
        Button {
            app.trailers.muteChoice = !model.isMuted
            model.isMuted.toggle()
        } label: {
            Image(systemName: model.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.round)
        .padding(Space.s3)
        .transition(.opacity)
        .accessibilityLabel(model.isMuted ? "Unmute trailer" : "Mute trailer")
        .accessibilityIdentifier("detail.trailerMute")
    }

    @ViewBuilder
    private var surface: some View {
        if let still = model.still {
            // The image alone would claim its own size and spill over the page.
            Color.clear.overlay { Image(uiImage: still).resizable().scaledToFill() }.clipped()
        } else {
            TrailerSurface(model: model)
        }
    }

    private func run(plays: Bool, muted: Bool) async {
        guard plays else {
            model.stop()
            return
        }
        // Back from full screen the page appears again with the trailer still running.
        guard !model.finished, !model.isRunning else { return }
        app.trailers.prepare(plan.title, enabled: true)
        // The page is in view from here, whatever it still has to load.
        try? await Task.sleep(until: model.dwellEnd)
        guard plan.isSettled, !Task.isCancelled else { return }
        #if DEBUG
        if let root = FakePlex.root {
            if await app.trailers.next(for: plan, library: library, seerr: app.seerr.client) != nil, !Task.isCancelled {
                model.startStill(root: root, muted: muted)
            }
            return
        }
        #endif
        await play()
    }

    /// Plays the first source that shows a picture.
    private func play() async {
        let device = await app.player.capabilities.current()
        var plan = plan
        // A file only the transcoder could play is no preview, so the title counts as having none.
        let part = plan.library.flatMap { TrailerAutoplay.directPart(of: $0.media, capabilities: device) }
        if part == nil { plan.library = nil }
        while !Task.isCancelled {
            guard let pick = await app.trailers.next(for: plan, library: library, seerr: app.seerr.client), !Task.isCancelled else { return }
            var item: AVPlayerItem?
            switch pick {
            case .library:
                if let part, let url = await address(of: part) { item = AVPlayerItem(url: url) }
            case .online(let stream):
                item = await TrailerItem.make(stream)
            }
            guard !Task.isCancelled else { return }
            // What the viewer or another app changed meanwhile counts.
            if let item, await model.start(item, muted: verdict == .play(muted: true)) {
                Diag.event(.player, "trailer.play", ["source": pick.source.rawValue])
                return
            }
            guard !Task.isCancelled else { return }
            model.stop()
            await app.trailers.finder.drop(pick.source, for: plan.title)
        }
    }

    /// A server may list an online trailer with a complete address, which is not a path on the server.
    private func address(of part: PlexPart) async -> URL? {
        if let elsewhere = TrailerAddress.absolute(part.key) { return elsewhere }
        return try? await library?.playbackURL(path: part.key)
    }
}

@MainActor
@Observable
final class TrailerPreviewModel {
    /// The first picture is on screen; the art beneath it shows again when the trailer ends or stops.
    private(set) var isPlaying = false
    /// The trailer played to its end or failed; the page does not start it again.
    private(set) var finished = false
    private(set) var isFullScreen = false
    private(set) var player: AVPlayer?
    private(set) var still: UIImage?
    /// The preview's sound; full screen is always heard.
    var isMuted = false {
        didSet { player?.isMuted = isMuted && !isFullScreen }
    }

    var isRunning: Bool { player != nil || still != nil }
    var isSounding: Bool { isFullScreen || (isPlaying && !isMuted) }

    /// What the system says now; `watchSystem` keeps them current while the page is on screen.
    private(set) var lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    private(set) var otherAudioPlaying = AVAudioSession.sharedInstance().isOtherAudioPlaying
    private(set) var metered = false

    @ObservationIgnored private var systemTokens: [any NSObjectProtocol] = []
    @ObservationIgnored private var meteredWatch: Task<Void, Never>?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private var endToken: (any NSObjectProtocol)?
    @ObservationIgnored private var hasPicture = false
    @ObservationIgnored private var waiting: CheckedContinuation<Bool, Never>?
    @ObservationIgnored private var patience: Task<Void, Never>?
    @ObservationIgnored private var dwellStart: ContinuousClock.Instant?
    @ObservationIgnored private var fullScreen: TrailerFullScreen?

    /// When the page has been in view for `TrailerAutoplay.dwell`.
    var dwellEnd: ContinuousClock.Instant {
        let start = dwellStart ?? .now
        dwellStart = start
        return start.advanced(by: TrailerAutoplay.dwell)
    }

    func watchSystem() {
        guard systemTokens.isEmpty else { return }
        refreshSystem()
        let center = NotificationCenter.default
        for name in [Notification.Name.NSProcessInfoPowerStateDidChange, AVAudioSession.silenceSecondaryAudioHintNotification] {
            systemTokens.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshSystem() }
            })
        }
        meteredWatch = Task { [weak self] in
            for await metered in NetworkPath.meteredUpdates() { self?.metered = metered }
        }
    }

    func unwatchSystem() {
        for token in systemTokens { NotificationCenter.default.removeObserver(token) }
        systemTokens = []
        meteredWatch?.cancel()
        meteredWatch = nil
    }

    private func refreshSystem() {
        lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        otherAudioPlaying = AVAudioSession.sharedInstance().isOtherAudioPlaying
    }

    /// Starts `item` and answers whether it showed a picture in time. Sound mixes with other apps' audio and follows
    /// the silent switch, like a muted-by-default preview would; the full-screen player takes the playback category
    /// when it opens.
    func start(_ item: AVPlayerItem, muted: Bool) async -> Bool {
        halt()
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        let player = AVPlayer(playerItem: item)
        isMuted = muted
        player.isMuted = muted
        player.allowsExternalPlayback = false
        observations = [
            player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.refreshPicture() }
            },
            item.observe(\.status, options: [.new]) { [weak self] item, _ in
                guard item.status == .failed else { return }
                Task { @MainActor in self?.failed() }
            },
        ]
        endToken = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.end() }
        }
        self.player = player
        player.play()
        patience = Task { [weak self] in
            try? await Task.sleep(for: TrailerFinder.patience)
            if !Task.isCancelled { self?.answer(false) }
        }
        return await withCheckedContinuation { waiting = $0 }
    }

    /// The layer has the first frame.
    func pictureArrived() {
        hasPicture = true
        refreshPicture()
    }

    private func refreshPicture() {
        isPlaying = hasPicture && player?.timeControlStatus == .playing
        if isPlaying { answer(true) }
    }

    private func answer(_ shown: Bool) {
        patience?.cancel()
        patience = nil
        waiting?.resume(returning: shown)
        waiting = nil
    }

    #if DEBUG
    /// The UI tests' stand-in, since the simulator decodes no video.
    func startStill(root: URL, muted: Bool) {
        let frame = UserDefaults.standard.string(forKey: "marquee.uitest.frame") ?? ""
        still = frame.isEmpty ? nil : UIImage(contentsOfFile: root.appending(path: frame).path(percentEncoded: false))
        isMuted = muted
        isPlaying = still != nil
    }
    #endif

    /// Frees the player; the page in view again starts over.
    func stop() {
        halt()
        dwellStart = nil
    }

    private func halt() {
        observations = []
        if let endToken { NotificationCenter.default.removeObserver(endToken) }
        endToken = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        still = nil
        hasPicture = false
        isPlaying = false
        answer(false)
    }

    private func failed() {
        // Before the first picture the next source has its turn.
        if hasPicture { end() } else { answer(false) }
    }

    private func end() {
        finished = true
        if let fullScreen { fullScreen.close() } else { stop() }
    }

    // MARK: Full screen

    /// The same player in the system's full-screen player, so it carries on from the same spot, there and back.
    func enterFullScreen() {
        guard isPlaying, fullScreen == nil else { return }
        let screen = TrailerFullScreen { [weak self] in self?.leftFullScreen() }
        guard screen.open(player ?? AVPlayer()) else { return }
        fullScreen = screen
        isFullScreen = true
        player?.isMuted = false
    }

    private func leftFullScreen() {
        fullScreen = nil
        isFullScreen = false
        guard !finished else {
            stop()
            return
        }
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        player?.isMuted = isMuted
        player?.play()
    }
}

/// The system's player over the whole screen, letterboxed, with its own controls and swipe to close.
@MainActor
private final class TrailerFullScreen: NSObject, AVPlayerViewControllerDelegate {
    private let closed: @MainActor () -> Void
    private weak var screen: AVPlayerViewController?

    init(closed: @escaping @MainActor () -> Void) {
        self.closed = closed
    }

    func open(_ player: AVPlayer) -> Bool {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let window = scenes.first(where: { $0.activationState == .foregroundActive })?.keyWindow,
              var top = window.rootViewController else { return false }
        while let next = top.presentedViewController { top = next }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        let screen = AVPlayerViewController()
        screen.player = player
        // A trailer is not what is being watched: it stays off the Lock Screen and out of Picture in Picture.
        screen.updatesNowPlayingInfoCenter = false
        screen.allowsPictureInPicturePlayback = false
        screen.delegate = self
        self.screen = screen
        top.present(screen, animated: true)
        return true
    }

    func close() {
        guard let screen else { return closed() }
        screen.dismiss(animated: true) { self.closed() }
    }

    nonisolated func playerViewController(
        _ playerViewController: AVPlayerViewController,
        willEndFullScreenPresentationWithAnimationCoordinator coordinator: any UIViewControllerTransitionCoordinator
    ) {
        MainActor.assumeIsolated {
            coordinator.animate(alongsideTransition: nil) { context in
                // A swipe let go halfway leaves it open.
                if !context.isCancelled { self.closed() }
            }
        }
    }
}

/// What `AVPlayer` plays for an online trailer.
@MainActor
enum TrailerItem {
    /// Nil when the files cannot be put together.
    static func make(_ stream: TrailerStream) async -> AVPlayerItem? {
        guard let audio = stream.audio else { return AVPlayerItem(url: stream.video) }
        // Yattee's relayed addresses have no file extension to tell the type by.
        let pictures = AVURLAsset(url: stream.video, options: [AVURLAssetOverrideMIMETypeKey: "video/mp4"])
        let sound = AVURLAsset(url: audio, options: [AVURLAssetOverrideMIMETypeKey: "audio/mp4"])
        // Together: each reads its file's header from the relay.
        async let pictureLength = pictures.load(.duration)
        async let soundLength = sound.load(.duration)
        guard let length = try? await pictureLength, (try? await soundLength) != nil,
              let video = try? await pictures.loadTracks(withMediaType: .video).first,
              let audio = try? await sound.loadTracks(withMediaType: .audio).first else { return nil }
        let both = AVMutableComposition()
        let range = CMTimeRange(start: .zero, duration: length)
        do {
            try both.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)?
                .insertTimeRange(range, of: video, at: .zero)
            try both.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)?
                .insertTimeRange(range, of: audio, at: .zero)
        } catch {
            return nil
        }
        return AVPlayerItem(asset: both)
    }
}

private struct TrailerSurface: UIViewRepresentable {
    let model: TrailerPreviewModel

    final class Coordinator {
        var ready: NSKeyValueObservation?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.playerLayer.videoGravity = .resizeAspectFill
        let model = model
        context.coordinator.ready = view.playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { layer, _ in
            guard layer.isReadyForDisplay else { return }
            Task { @MainActor in model.pictureArrived() }
        }
        return view
    }

    func updateUIView(_ view: PlayerLayerView, context: Context) {
        // One surface shows a player at a time.
        let player = model.isFullScreen ? nil : model.player
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }
}
