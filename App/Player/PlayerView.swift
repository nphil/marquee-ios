import AVFoundation
import MarqueeCore
import SwiftUI
import UIKit
import VideoEngine

/// The full-screen player (DESIGN §8.6). The picture runs behind everything. The chrome is drawn in the
/// dark theme of the pair, so glass over video stays dark; panels opened from the player use the app's
/// own theme and scheme.
struct PlayerView: View {
    @Bindable var model: PlayerModel
    let outerTheme: Theme
    let outerScheme: ColorScheme

    @Environment(ThemeStore.self) private var store
    @Environment(AppSession.self) private var session
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @Environment(\.displayScale) private var displayScale
    @State private var frames = TrickplayFrames()
    @State private var pull: CGFloat = 0
    /// The bottom controls' frame on screen, so subtitles and offers clear them.
    @State private var bottomControls: CGRect = .zero
    @State private var tapTask: Task<Void, Never>?
    @State private var taps = SkipTaps(mode: .doubleTap)
    /// The format badge of the item that has started, and the item it was shown for: seeks, stalls and
    /// restarts of the same item never show it again.
    @State private var formatBadge: FormatBadge?
    /// The badge of a first start still waiting for the controls to fade.
    @State private var pendingBadge: FormatBadge?
    @State private var badgedItem: String?
    @State private var badgeTask: Task<Void, Never>?
    /// The whole screen, safe areas included. A landscape screen gets the episodes as a side panel.
    @State private var screen: CGSize = .zero
    @State private var safe = EdgeInsets()
    @State private var mray = MRayStage()
    /// The upright header over the picture, and the top of what stands at the foot sideways (`MRayLayer`).
    @State private var mrayHeader = Size.control
    @State private var mrayFloor: CGFloat = 0
    @State private var mraySheet: CGFloat = 320
    /// The subtitle on screen, which M-Ray's names keep off.
    @State private var captions: CGRect?
    /// Two untouched minutes of a paused picture (`PauseDim`).
    @State private var dimmed = false
    @Environment(\.scenePhase) private var scenePhase

    private var sideLayout: Bool { screen.width > screen.height }

    var body: some View {
        let theme = store.selected(for: .dark)
            .adjusted(increaseContrast: contrast == .increased, reduceTransparency: reduceTransparency)
        ZStack {
            Color.black.ignoresSafeArea()
                .onGeometryChange(for: CGSize.self) { $0.size } action: { screen = $0 }
            Color.clear
                .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { safe = $0 }
                .allowsHitTesting(false)
            GeometryReader { proxy in
                picture(in: proxy.size)
            }
            .ignoresSafeArea()
            .offset(y: pull)
            .scaleEffect(1 - min(pull, 400) / 4000)

            if model.isExternalPlayback || model.castDevice != nil {
                ExternalPlaybackView(castName: model.castDevice?.name)
                    .allowsHitTesting(false)
            }
            if let flash = model.skipFlash {
                SkipFlashView(flash: flash)
                    .allowsHitTesting(false)
            }
            // Under the chrome and the offers: the panel only reports, so the controls over it stay
            // legible and take the touches.
            if model.showsStats {
                StatsOverlay(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.top, model.chromeVisible ? 76 : Space.s3)
                    .padding(.horizontal, Space.inset)
            }
            // The screen reads what decides each overlay and hands it down (`OfferView`): a long-lived view
            // that read it itself could miss an update and keep showing it.
            if showsMRay {
                GeometryReader { proxy in
                    mrayLayer(in: proxy.size)
                }
                .ignoresSafeArea()
                .offset(y: pull)
                .transition(.asymmetric(insertion: .identity, removal: .opacity))
            } else if model.chromeVisible || model.phase != .playing {
                PlayerChrome(
                    model: model, offer: model.offer, waitsForNetwork: model.waitsForNetwork, frames: frames, close: close,
                    minimise: minimise
                ) { bottomControls = $0 }
                    .opacity(model.enhanceDragging ? 0 : 1)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: model.enhanceDragging)
                    .transition(.opacity)
            }
            if model.showsEnhance {
                EnhancePanel(model: model, screenWidth: screen.width, bottomInset: bottomControls.height + Space.s2)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.9, anchor: .bottomTrailing)))
            }
            // The slider being dragged, alone: drawn here, over the hidden page and chrome, and gone on release.
            if let drag = model.enhanceDrag {
                EnhanceDragCapsule(drag: drag)
            }
            // It waits behind M-Ray's pause screen, whose one bright button is Play.
            if !showsMRay {
                OfferView(model: model, offer: model.offer)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.trailing, Space.inset)
                    .padding(.bottom, model.chromeVisible ? bottomControls.height + Space.s2 : Space.s6)
                    .animation(.easeOut(duration: 0.18), value: model.chromeVisible)
            }
            if model.showsTiming, model.canTimeSubtitles, model.phase == .playing {
                timingCapsule
            }
            if let formatBadge {
                // The corner of the controls' own margins, inside the safe area; it shows only once the
                // controls have faded, so they never cover it.
                FormatBadgeView(badge: formatBadge, screenShortSide: min(screen.width, screen.height))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.horizontal, Space.inset)
                    .padding(.vertical, sideLayout ? Space.s4 : Space.s2)
                    .allowsHitTesting(false)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.94, anchor: .topTrailing)))
            }
            VStack(spacing: Space.s2) {
                if model.fallback != nil {
                    FallbackBanner(fallback: model.fallback, chromeVisible: model.chromeVisible)
                }
                SubtitleSearchBanner(status: model.subtitleFinder.status)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.top, model.chromeVisible ? 76 : Space.s3)
            episodePanel
            PauseDim(rests: restsDimmable, dimmed: $dimmed)
        }
        .environment(\.theme, theme)
        .environment(\.plexLibrary, model.library)
        .preferredColorScheme(.dark)
        .statusBarHidden(!model.chromeVisible)
        .persistentSystemOverlays(model.chromeVisible ? .automatic : .hidden)
        .animation(.snappy(duration: 0.3), value: model.showsEnhance)
        .diagPresentation("player.episodes", isPresented: model.showsEpisodes && !sideLayout)
        .sheet(isPresented: Binding(get: { model.showsEpisodes && !sideLayout }, set: { if !$0 { model.showsEpisodes = false } })) {
            EpisodeSheet(model: model) { model.showsEpisodes = false }
                .panel(model, theme: outerTheme, scheme: outerScheme, detents: [.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(Radius.sheet)
                // The picture above the sheet keeps playing and answers taps.
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
        .diagPresentation("player.mray", isPresented: showsPersonSheet)
        .sheet(isPresented: Binding(get: { showsPersonSheet }, set: { if !$0 { mray.person = nil } })) {
            if let person = mray.person {
                MRayPersonCard(person: person, model: model, inSheet: true, browsing: $mray.browsing, measured: { mraySheet = $0 }) {
                    mray.person = nil
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .panel(model, theme: outerTheme, scheme: outerScheme, detents: [.height(min(mraySheet, screen.height * 0.85))])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(Radius.sheet)
                // The layer dims itself, and Play above the sheet stays one tap.
                .presentationBackgroundInteraction(.enabled)
            }
        }
        .diagPresentation("player.info", isPresented: model.showsInfo)
        .sheet(isPresented: $model.showsInfo) {
            NavigationStack {
                PlaybackInfoView(model: model)
            }
            .panel(model, theme: outerTheme, scheme: outerScheme)
        }
        .onChange(of: model.phase, initial: true) {
            showFormatBadge()
            model.viewportChanged(size: screen, scale: displayScale)
        }
        .onChange(of: model.chromeVisible) {
            if model.chromeVisible { hideFormatBadge() } else { revealFormatBadge() }
        }
        .onChange(of: model.showsMRay) {
            mray = MRayStage()
            if model.showsMRay { hideFormatBadge() } else if !model.chromeVisible { revealFormatBadge() }
        }
        .onChange(of: dimmed) {
            // A sheet is above the dimming; the sideways card is under it.
            if dimmed, showsPersonSheet { mray.person = nil }
        }
        .onChange(of: screen) { model.viewportChanged(size: screen, scale: displayScale) }
        .onChange(of: displayScale) { model.viewportChanged(size: screen, scale: displayScale) }
        .onChange(of: model.aspect) { model.viewportChanged(size: screen, scale: displayScale) }
        .onChange(of: session.settings.subtitleStyle) { model.styleChanged() }
        .onChange(of: voiceOver || switchControl) { _, on in
            if on { model.showChrome() }
        }
        .task(id: ScrubSetup(item: model.item.ratingKey, indexed: model.trickplay?.count ?? 0, source: model.scrubPreviewSource)) {
            frames.reset(model.trickplay, preview: model.scrubPreviewSource) { [weak model] in
                model.map {
                    ScrubPreviewContext(
                        playhead: $0.time, duration: $0.duration, isPlaying: $0.isPlaying,
                        isStalled: $0.isStalled || $0.isBuffering, isScrubbing: $0.isScrubbing
                    )
                }
            }
            #if DEBUG
            // The test may hold the thumb before the preview source's setup task runs.
            if model.isScrubbing, let time = FakePlex.heldScrubTime(duration: model.duration) {
                frames.want(time, duration: model.duration)
            }
            #endif
        }
        .onAppear { PlayerOrientation.opened(session.settings.videoOrientation) }
        .onDisappear {
            PlayerOrientation.closed()
            frames.reset(nil)
        }
        // The actions go on the container after it is made, not on the bare stack beneath it: with the controls
        // hidden the offer is the container's only child, and the container's actions gave that child the whole
        // screen as its frame (VoiceOver, Voice Control and a centre tap aimed at the screen, not the pill).
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player")
        .accessibilityAction(.escape) { minimise() }
        .accessibilityAction(.magicTap) { model.togglePlay() }
    }

    // MARK: M-Ray and the resting screen

    private var showsMRay: Bool { model.showsMRay && model.phase == .playing }
    private var showsPersonSheet: Bool { showsMRay && !sideLayout && mray.person != nil }

    private var restsDimmable: Bool {
        model.restsPaused && scenePhase == .active && !voiceOver && !switchControl && !mray.browsing
            && !model.showsEpisodes && !model.showsInfo && !model.showsEnhance
    }

    private func mrayLayer(in size: CGSize) -> some View {
        MRayLayer(
            model: model, state: session.mray.state, frames: frames,
            geometry: MRayGeometry(screen: size, safe: safe, picture: pictureRect(in: size), captions: captions),
            dimmed: dimmed, outerTheme: outerTheme, outerScheme: outerScheme,
            stage: $mray, header: $mrayHeader, floor: $mrayFloor, minimise: minimise
        )
    }

    /// Upright, M-Ray moves the picture up under a small header and lists the scene below it.
    private func pictureRect(in size: CGSize) -> CGRect {
        guard showsMRay, !sideLayout else {
            return VideoFrame.rect(aspect: model.aspect, video: model.presentationSize, in: size, displayScale: displayScale)
        }
        return MRayGeometry.upright(video: model.presentationSize, screen: size, top: safe.top + Space.s1 + mrayHeader + Space.s1)
    }

    private func subtitleLift(in size: CGSize) -> CGFloat {
        if showsMRay { return sideLayout ? max(0, size.height - mrayFloor) : 0 }
        return model.chromeVisible ? max(0, size.height - bottomControls.minY) : 0
    }

    /// Opposite the subtitles, clear of the chrome while it shows.
    private var timingCapsule: some View {
        let atTop = session.settings.subtitleStyle.anchor == .bottom
        return TimingCapsule(model: model)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: atTop ? .top : .bottom)
            .padding(.top, atTop ? (model.chromeVisible ? 76 : Space.s3) : 0)
            .padding(.bottom, atTop ? 0 : (model.chromeVisible ? bottomControls.height + Space.s2 : Space.s6))
            .animation(.easeOut(duration: 0.18), value: model.chromeVisible)
            .transition(.opacity)
    }

    // MARK: Picture

    private func picture(in size: CGSize) -> some View {
        let rect = pictureRect(in: size)
        return ZStack(alignment: .topLeading) {
            Color.black
            // A Chromecast draws the picture and its subtitles itself.
            if model.castDevice == nil {
                Group {
                    if let still = model.stillImage {
                        Image(uiImage: still)
                            .resizable()
                    } else {
                        VideoSurface(view: model.layerView)
                    }
                }
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: model.aspect)
                SubtitleOverlay(
                    model: model, picture: rect, screen: size,
                    lift: subtitleLift(in: size),
                    look: session.settings.subtitleStyle, moved: { captions = $0 }
                )
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .contentShape(Rectangle())
        .gesture(SpatialTapGesture().onEnded { value in tapped(at: value.location, width: size.width) })
        .simultaneousGesture(pullGesture)
        .simultaneousGesture(pinchGesture)
        .accessibilityHidden(true)
    }

    // MARK: Episodes

    /// On a landscape screen the episodes are a compact panel on the trailing edge, about 40% of the
    /// width, and the picture stays visible and playing beside it; a portrait screen gets the sheet.
    private var episodePanel: some View {
        let width = min(max(screen.width * 0.4, 340), screen.width * 0.5)
        let shape = UnevenRoundedRectangle(topLeadingRadius: Radius.sheet, bottomLeadingRadius: Radius.sheet, style: .continuous)
        return Group {
            if model.showsEpisodes, sideLayout {
                GeometryReader { proxy in
                    // Both sides report the same inset, but only the one beside the Dynamic Island has
                    // anything in it: the content keeps clear of that side and runs to the edge on the
                    // other. The panel grows by the inset so the content keeps its width either way.
                    let cutout = PlayerOrientation.cutoutIsTrailing ? proxy.safeAreaInsets.trailing : 0
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        EpisodeSheet(model: model, side: true) { model.showsEpisodes = false }
                            .ignoresSafeArea(.container, edges: .horizontal)
                            .padding(.trailing, cutout)
                            .frame(width: width + cutout)
                            .simultaneousGesture(
                                DragGesture(minimumDistance: 30).onEnded { value in
                                    if value.translation.width > 80, value.translation.width > abs(value.translation.height) * 2 {
                                        model.showsEpisodes = false
                                    }
                                }
                            )
                            .background {
                                ZStack {
                                    shape.fill(outerTheme.sheet)
                                    shape.strokeBorder(outerTheme.edge, lineWidth: 1)
                                }
                                .ignoresSafeArea()
                            }
                    }
                }
                .ignoresSafeArea(.container, edges: .trailing)
                .environment(\.theme, outerTheme)
                .environment(\.colorScheme, outerScheme)
                .tint(outerTheme.accent)
                .onAppear { model.menuOpened() }
                .onDisappear { model.menuClosed() }
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape) { model.showsEpisodes = false }
                .transition(reduceMotion ? .opacity : .move(edge: .trailing))
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.12) : .smooth(duration: 0.3), value: model.showsEpisodes)
    }

    // MARK: Format badge

    /// When an item first plays, its format is made ready; it shows for 1 s once the controls have faded.
    private func showFormatBadge() {
        guard model.phase == .playing, badgedItem != model.item.ratingKey else { return }
        badgedItem = model.item.ratingKey
        let audio = model.audio.flatMap { track in model.part?.streams.first { $0.id == track.id } }
        let badge = FormatBadge.make(video: model.part?.videoStream, media: model.media, audio: audio, route: model.route)
        badgeTask?.cancel()
        formatBadge = nil
        pendingBadge = badge.isEmpty ? nil : badge
        revealFormatBadge()
    }

    /// Shows the waiting badge when no controls are up. VoiceOver and Switch Control keep the controls up
    /// for good, so for them it shows at once.
    private func revealFormatBadge() {
        guard let badge = pendingBadge, model.phase == .playing, !model.chromeVisible || voiceOver || switchControl else { return }
        pendingBadge = nil
        let fade: Animation = reduceMotion ? .easeOut(duration: 0.15) : .easeOut(duration: 0.3)
        withAnimation(fade) { formatBadge = badge }
        #if DEBUG
        // A UI test lengthens the hold so a slow runner can still see the badge.
        let override = UserDefaults.standard.double(forKey: "marquee.uitest.badgeSeconds")
        let hold = override > 0 ? override : 1
        #else
        let hold = 1.0
        #endif
        badgeTask = Task {
            try? await Task.sleep(for: .seconds(hold))
            guard !Task.isCancelled else { return }
            withAnimation(fade) { formatBadge = nil }
        }
    }

    /// The controls came back: the badge leaves rather than sit under or beside them.
    private func hideFormatBadge() {
        guard formatBadge != nil, !(voiceOver || switchControl) else { return }
        badgeTask?.cancel()
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .easeOut(duration: 0.3)) { formatBadge = nil }
    }

    // MARK: Gestures

    /// Taps are told apart by hand (`SkipTaps`): a single tap waits 0.3 s for a second one. In the
    /// chained mode more taps on the same side keep skipping at once after a skip (repeat taps within
    /// 1.5 s add up, behaviour spec §4); in the double-tap mode only a true double-tap skips.
    private func tapped(at point: CGPoint, width: CGFloat) {
        let side = TapSide(x: point.x, width: width)
        taps.mode = session.settings.skipTaps
        // Beside M-Ray's names a tap closes what is open, then brings the usual controls.
        if showsMRay {
            if mray.person != nil {
                mray.person = nil
            } else if mray.panel != nil {
                mray.panel = nil
            } else {
                model.leaveMRay()
            }
            return
        }
        // A tap on the picture beside the episodes panel closes it.
        if model.showsEpisodes, sideLayout {
            model.showsEpisodes = false
            return
        }
        // A still picture invites taps to wake it; while playback waits on data they bring the controls
        // and never skip.
        if model.isStalled {
            tapTask?.cancel()
            taps.reset()
            model.showChrome()
            return
        }
        switch taps.tap(side, at: ProcessInfo.processInfo.systemUptime) {
        case .skip(let side):
            tapTask?.cancel()
            Haptics.impact(.light)
            model.skip(by: side == .back ? -model.skipInterval : model.skipInterval)
        case .controls:
            tapTask?.cancel()
            model.tapped()
        case .single:
            tapTask?.cancel()
            tapTask = Task {
                try? await Task.sleep(for: .seconds(SkipTaps.doubleTapWindow))
                guard !Task.isCancelled else { return }
                model.tapped()
            }
        }
    }

    /// A mostly vertical drag down moves the picture with the finger and minimises the player past 140 pt or on a flick.
    /// Measured in the window: the picture carries this gesture, so in its own space the translation shrinks as the
    /// picture follows the finger, and the pull flickers between the two and can end on either.
    private var pullGesture: some Gesture {
        DragGesture(minimumDistance: 24, coordinateSpace: .global)
            .onChanged { value in
                let move = value.translation
                guard pull > 0 || (move.height > 0 && move.height > abs(move.width) * 1.2) else { return }
                pull = max(0, move.height)
            }
            .onEnded { value in
                guard pull > 0 else { return }
                if pull > 140 || value.predictedEndTranslation.height > 360 {
                    minimise()
                } else {
                    withAnimation(reduceMotion ? .linear(duration: 0.12) : .spring(response: 0.26, dampingFraction: 1)) { pull = 0 }
                }
            }
    }

    private var pinchGesture: some Gesture {
        MagnifyGesture()
            .onEnded { value in
                let wanted: VideoAspect? = value.magnification > 1.12 ? .fill : value.magnification < 0.9 ? .fit : nil
                guard let wanted, wanted != model.aspect else { return }
                Haptics.impact(.light)
                model.setAspect(wanted)
            }
    }

    private func close() {
        session.player.close(model)
    }

    private func minimise() {
        session.player.minimise()
    }
}

private extension View {
    /// A panel opened from the player: the app's own theme, and the controls stay up while it shows.
    func panel(
        _ model: PlayerModel, theme: Theme, scheme: ColorScheme,
        detents: Set<PresentationDetent> = [.medium, .large]
    ) -> some View {
        environment(\.theme, theme)
            .tint(theme.accent)
            .presentationDetents(detents)
            .presentationBackground(theme.sheet)
            .preferredColorScheme(scheme)
            .onAppear { model.menuOpened() }
            .onDisappear { model.menuClosed() }
    }
}

/// Where the picture sits on screen for an aspect. Fill and zoom crop; original shows the video's pixels
/// one to one; stretch fills the screen out of proportion.
enum VideoFrame {
    static func rect(aspect: VideoAspect, video: CGSize, in screen: CGSize, displayScale: CGFloat) -> CGRect {
        guard video.width > 0, video.height > 0, screen.width > 0, screen.height > 0 else {
            return CGRect(origin: .zero, size: screen)
        }
        let fit = min(screen.width / video.width, screen.height / video.height)
        let fill = max(screen.width / video.width, screen.height / video.height)
        let size: CGSize
        switch aspect {
        case .fit: size = CGSize(width: video.width * fit, height: video.height * fit)
        case .fill: size = CGSize(width: video.width * fill, height: video.height * fill)
        case .zoom:
            let scale = (fit + fill) / 2
            size = CGSize(width: video.width * scale, height: video.height * scale)
        case .original:
            let scale = 1 / max(1, displayScale)
            size = CGSize(width: video.width * scale, height: video.height * scale)
        case .stretch: size = screen
        }
        return CGRect(x: (screen.width - size.width) / 2, y: (screen.height - size.height) / 2, width: size.width, height: size.height)
    }
}

// MARK: - Subtitles drawn by Marquee

/// Sidecar text cues and image subtitles. They sit on the picture and rise above the bottom controls
/// while those show, so the controls never cover them. A cue the file places itself (`{\an8}`) draws in its
/// own band of the picture; the rest stand where the viewer's look puts them.
struct SubtitleOverlay: View {
    let model: PlayerModel
    let picture: CGRect
    let screen: CGSize
    let lift: CGFloat
    let look: SubtitleLook
    /// Where the text on screen is, whenever that changes.
    var moved: @MainActor @Sendable (CGRect?) -> Void = { _ in }

    var body: some View {
        let visible = picture.intersection(CGRect(origin: .zero, size: screen))
        let area = visible.isNull ? CGRect(origin: .zero, size: screen) : visible
        let margin = area.height * 0.06
        ZStack(alignment: .topLeading) {
            if !model.bitmaps.isEmpty {
                BitmapSubtitles(bitmaps: model.bitmaps, picture: picture, floor: screen.height - lift - margin)
                    // The look's colour tints the picture's white letters; their own outline stays dark.
                    .colorMultiply(PictureColours.subtitle(look))
            }
            if model.cueText != nil || !model.placedCues.isEmpty {
                let distance = CGFloat(look.edgeDistance) * area.height / 1080
                ZStack {
                    band(.top, pictureHeight: area.height)
                    band(.middle, pictureHeight: area.height)
                    band(.bottom, pictureHeight: area.height)
                }
                .padding(.horizontal, area.width * 0.06)
                .padding(.top, distance)
                .padding(.bottom, max(distance, lift - (screen.height - area.maxY) + Space.s2))
                .frame(width: area.width, height: area.height)
                .offset(x: area.minX, y: area.minY)
            }
        }
        .frame(width: screen.width, height: screen.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.18), value: lift)
        .accessibilityHidden(true)
        .onPreferenceChange(CaptionFrameKey.self) { [moved] frame in
            Task { @MainActor in moved(frame) }
        }
    }

    /// One band of the picture: the cues the file places there, and the viewer's line when the look's edge is this one.
    private func band(_ place: CueAlignment.Vertical, pictureHeight: CGFloat) -> some View {
        let looksEdge: CueAlignment.Vertical = look.anchor == .top ? .top : .bottom
        return VStack(spacing: 0) {
            ForEach(model.placedCues.filter { $0.alignment.vertical == place }, id: \.self) { cue in
                SubtitleLine(text: cue.text, look: look, pictureHeight: pictureHeight, words: [])
                    .reportsCaptionFrame()
                    .frame(maxWidth: .infinity, alignment: Self.side(cue.alignment.horizontal))
            }
            if let text = model.cueText, place == looksEdge {
                SubtitleLine(text: text, look: look, pictureHeight: pictureHeight, words: model.cueWords)
                    .reportsCaptionFrame()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Self.edge(place))
    }

    private static func edge(_ place: CueAlignment.Vertical) -> Alignment {
        switch place {
        case .top: .top
        case .middle: .center
        case .bottom: .bottom
        }
    }

    private static func side(_ place: CueAlignment.Horizontal) -> Alignment {
        switch place {
        case .left: .leading
        case .centre: .center
        case .right: .trailing
        }
    }
}

/// The box around every subtitle on screen.
private struct CaptionFrameKey: PreferenceKey {
    static let defaultValue: CGRect? = nil

    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        guard let next = nextValue() else { return }
        value = value?.union(next) ?? next
    }
}

private extension View {
    func reportsCaptionFrame() -> some View {
        background {
            GeometryReader { Color.clear.preference(key: CaptionFrameKey.self, value: $0.frame(in: .global)) }
        }
    }
}

/// Image subtitles placed where the file puts them on its canvas, scaled to the picture, and moved up
/// only as far as needed to stay above `floor`.
private struct BitmapSubtitles: View {
    let bitmaps: [SubtitleBitmap]
    let picture: CGRect
    let floor: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(bitmaps.enumerated()), id: \.offset) { _, bitmap in
                if let image = Self.image(bitmap), bitmap.canvasWidth > 0, bitmap.canvasHeight > 0 {
                    let sx = picture.width / CGFloat(bitmap.canvasWidth)
                    let sy = picture.height / CGFloat(bitmap.canvasHeight)
                    let frame = CGRect(
                        x: picture.minX + CGFloat(bitmap.x) * sx, y: picture.minY + CGFloat(bitmap.y) * sy,
                        width: CGFloat(bitmap.width) * sx, height: CGFloat(bitmap.height) * sy
                    )
                    let rise = max(0, frame.maxY - floor)
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: frame.width, height: frame.height)
                        .reportsCaptionFrame()
                        .offset(x: frame.minX, y: frame.minY - rise)
                }
            }
        }
    }

    private static func image(_ bitmap: SubtitleBitmap) -> CGImage? {
        guard bitmap.width > 0, bitmap.height > 0, bitmap.rgba.count >= bitmap.width * bitmap.height * 4,
              let provider = CGDataProvider(data: bitmap.rgba as CFData) else { return nil }
        return CGImage(
            width: bitmap.width, height: bitmap.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bitmap.width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }
}
