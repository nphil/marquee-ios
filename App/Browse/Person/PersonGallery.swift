import MarqueeCore
import SwiftUI

/// Opens someone's photos over their page and remembers the portrait they grow out of.
@MainActor @Observable
final class PersonGalleryPresenter {
    private(set) var isOpen = false
    /// The portrait on the page.
    @ObservationIgnored weak var source: PersonPictureView?
    @ObservationIgnored private weak var controller: PersonGalleryController?

    /// `changed` hears that the photos opened, and that they are closed again.
    func open(
        _ photos: [PersonPhoto], of name: String, theme: Theme, library: PlexLibrary?, reduceMotion: Bool,
        changed: @escaping (Bool) -> Void
    ) {
        guard !isOpen, !photos.isEmpty, let source, let host = source.nearestController else { return }
        let model = PersonGalleryModel(name: name, photos: photos, first: source.image, library: library, reduceMotion: reduceMotion)
        let controller = PersonGalleryController(model: model, theme: theme, portrait: { [weak self] in self?.source }) { [weak self] in
            self?.isOpen = false
            changed(false)
        }
        self.controller = controller
        isOpen = true
        changed(true)
        Diag.event(.ui, "person.photos.open", ["photos": photos.count, "ready": source.image != nil])
        controller.open(from: host)
    }

    /// The theme changed under the open photos.
    func show(theme: Theme) {
        controller?.show(theme: theme)
    }
}

private extension UIView {
    var nearestController: UIViewController? {
        sequence(first: self as UIResponder) { $0.next }.lazy.compactMap { $0 as? UIViewController }.first
    }
}

/// Where the photos stand: which one, and whether it fills the screen.
@MainActor @Observable
final class PersonGalleryModel {
    let name: String
    let photos: [PersonPhoto]
    /// The portrait as the page shows it, so the first photo is there from the first frame.
    let first: UIImage?
    let library: PlexLibrary?
    let reduceMotion: Bool

    var index = 0
    /// One photo to the edge of the screen on black. A single photo has no other state.
    private(set) var isFull: Bool
    /// Close and the words over a photo that fills the screen.
    var showsWords = true
    /// Bumped by every touch, to start the wait before the words fade again.
    private(set) var touches = 0

    @ObservationIgnored weak var stage: PersonGalleryStage?
    @ObservationIgnored weak var strip: PersonGalleryStrip?
    @ObservationIgnored var close: () -> Void = {}
    @ObservationIgnored var changedFace: () -> Void = {}

    init(name: String, photos: [PersonPhoto], first: UIImage?, library: PlexLibrary?, reduceMotion: Bool) {
        self.name = name
        self.photos = photos
        self.first = first
        self.library = library
        self.reduceMotion = reduceMotion
        isFull = photos.count == 1
    }

    var isSingle: Bool { photos.count == 1 }
    var current: PersonPhoto { photos[index] }

    func setFull(_ full: Bool) {
        guard full != isFull, !isSingle else { return }
        withAnimation(Motion.label) {
            isFull = full
            showsWords = true
            touches += 1
        }
        stage?.setFull(full)
        changedFace()
    }

    func toggleWords() {
        withAnimation(Motion.label) {
            showsWords.toggle()
            touches += 1
        }
        changedFace()
    }

    func hideWords() {
        withAnimation(Motion.label) { showsWords = false }
        changedFace()
    }

    /// Close, Escape: a photo that fills the screen goes back among the others, those back to the page.
    func back() {
        if isFull, !isSingle { setFull(false) } else { close() }
    }
}

/// The photos' own screen. UIKit presents it, because only its zoom can be told which part of the photo is
/// the portrait on the page, so the picture grows and shrinks in one piece and a drag can catch it.
final class PersonGalleryController: UIHostingController<PersonGalleryRoot> {
    private let model: PersonGalleryModel
    /// The portrait on the page; another one after the phone was turned.
    private let portrait: () -> PersonPictureView?
    private let closed: () -> Void
    private var isClosing = false
    private var isShown = false

    init(model: PersonGalleryModel, theme: Theme, portrait: @escaping () -> PersonPictureView?, closed: @escaping () -> Void) {
        self.model = model
        self.portrait = portrait
        self.closed = closed
        super.init(rootView: PersonGalleryRoot(model: model, theme: theme))
        // The page stays in place underneath, scrolled as it was; M-Ray's paused player notices nothing.
        modalPresentationStyle = .overFullScreen
        modalPresentationCapturesStatusBarAppearance = true
        overrideUserInterfaceStyle = theme.mode == .dark ? .dark : .light
        view.backgroundColor = .clear
        model.close = { [weak self] in self?.close() }
        model.changedFace = { [weak self] in
            UIView.animate(withDuration: 0.2) { self?.setNeedsStatusBarAppearanceUpdate() }
            self?.setNeedsUpdateOfHomeIndicatorAutoHidden()
        }
        guard !model.reduceMotion else { return }
        let options = UIViewController.Transition.ZoomOptions()
        options.dimmingColor = theme.roles.canvas.uiColor
        options.interactiveDismissShouldBegin = { [weak model] context in
            context.willBegin && model?.stage?.allowsDismissal == true
        }
        options.alignmentRectProvider = { [weak self] _ in
            guard let self, let source = portrait() else { return nil }
            view.layoutIfNeeded()
            return self.model.stage?.alignmentRect(for: source, in: view)
        }
        preferredTransition = .zoom(options: options) { _ in portrait() }
    }

    @available(*, unavailable)
    required dynamic init?(coder: NSCoder) { fatalError() }

    func show(theme: Theme) {
        overrideUserInterfaceStyle = theme.mode == .dark ? .dark : .light
        rootView = PersonGalleryRoot(model: model, theme: theme)
    }

    func open(from host: UIViewController) {
        guard model.reduceMotion else { return host.present(self, animated: true) }
        view.alpha = 0
        host.present(self, animated: false) {
            UIView.animate(withDuration: 0.12) { self.view.alpha = 1 }
        }
    }

    private func close() {
        guard !isClosing else { return }
        guard model.reduceMotion else {
            dismiss(animated: true)
            return
        }
        isClosing = true
        UIView.animate(withDuration: 0.12) { self.view.alpha = 0 } completion: { _ in self.dismiss(animated: false) }
    }

    // MARK: Appearance

    override var preferredStatusBarStyle: UIStatusBarStyle {
        if model.isFull { return .lightContent }
        return overrideUserInterfaceStyle == .dark ? .lightContent : .darkContent
    }

    override var prefersStatusBarHidden: Bool { model.isFull && !model.showsWords }
    override var prefersHomeIndicatorAutoHidden: Bool { model.isFull && !model.showsWords }
    override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation { .fade }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { PlayerOrientation.allowed }

    override func accessibilityPerformEscape() -> Bool {
        model.back()
        return true
    }

    // MARK: Measuring

    // How evenly the frames came while the photos grew out of the portrait or shrank back into it, in the
    // detailed diagnostic log. A drag that lets go again ends with the photos appearing once more.
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        ScrollMonitor.shared.moving(true, surface: Self.surface, phase: "open")
        // Closing was caught and let go again.
        if isShown { fade(false) }
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        guard !isShown else { return }
        isShown = true
        guard !model.reduceMotion else { return }
        view.layoutIfNeeded()
        UIView.performWithoutAnimation { model.stage?.fade(like: portrait(), shown: true) }
        fade(false)
    }

    /// The photo wears the portrait's fade where the two meet, so neither shows an edge under the other.
    private func fade(_ shown: Bool) {
        guard !model.reduceMotion else { return }
        UIView.animate(withDuration: 0.16, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
            self.model.stage?.fade(like: self.portrait(), shown: shown)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        ScrollMonitor.shared.moving(false, surface: Self.surface, phase: "open")
        UIAccessibility.post(notification: .screenChanged, argument: model.stage)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        ScrollMonitor.shared.moving(true, surface: Self.surface, phase: "close")
        guard let transition = transitionCoordinator, transition.isInteractive else { return fade(true) }
        // Under the finger the photo stays whole.
        transition.notifyWhenInteractionChanges { [weak self] context in
            guard !context.isCancelled else { return }
            self?.fade(true)
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        ScrollMonitor.shared.moving(false, surface: Self.surface, phase: "close")
        guard presentingViewController == nil else { return }
        closed()
    }

    static let surface = "PersonGallery"
}

struct PersonGalleryRoot: View {
    let model: PersonGalleryModel
    let theme: Theme

    var body: some View {
        PersonGalleryView(model: model)
            .environment(\.theme, theme)
            .tint(theme.accent)
    }
}

/// Where everything stands for one screen size: the photos fill what the bar, the words and the strip leave.
struct PersonGalleryLayout: Equatable {
    var size: CGSize
    var isSideways: Bool
    /// Where a photo among the others stands.
    var region: CGRect
    var words: CGRect
    /// Zero for fewer than three photos.
    var strip: CGRect
    var bar: CGRect

    init(size: CGSize, insets: EdgeInsets, wordsHeight: (CGFloat) -> CGFloat, stripHeight: CGFloat, count: Int) {
        self.size = size
        isSideways = size.width > size.height
        let left = max(insets.leading, Space.inset)
        let right = max(insets.trailing, Space.inset)
        if isSideways {
            let foot = size.height - max(insets.bottom, Space.s4)
            let half = ((size.width - left - right) * 0.4).rounded()
            let wordsWidth = count > 2 ? half : size.width - left - right
            let photo = min(max(foot - Space.s3 * 2 - wordsHeight(wordsWidth), size.height * 0.45), size.height * 0.68).rounded()
            region = CGRect(x: 0, y: Space.s3, width: size.width, height: photo)
            let top = region.maxY + Space.s3
            words = CGRect(x: left, y: top, width: wordsWidth, height: max(foot - top, 1))
            let stripLeft = words.maxX + Space.s7
            strip = count > 2
                ? CGRect(x: stripLeft, y: top + (max(foot - top - stripHeight, 0) / 2).rounded(), width: size.width - stripLeft, height: stripHeight)
                : .zero
            bar = CGRect(x: left, y: Space.s3, width: size.width - left - right, height: Size.target)
        } else {
            bar = CGRect(x: left, y: insets.top, width: size.width - left - right, height: Size.target)
            let foot = size.height - insets.bottom - (count > 2 ? Space.s2 : Space.s5)
            strip = count > 2 ? CGRect(x: 0, y: foot - stripHeight, width: size.width, height: stripHeight) : .zero
            let wordsFoot = count > 2 ? strip.minY - Space.s4 : foot
            let top = bar.maxY + Space.s5
            let height = min(wordsHeight(bar.width), max(wordsFoot - top - Space.s6 - PersonSize.photoMin, Space.s8))
            words = CGRect(x: left, y: wordsFoot - height, width: bar.width, height: height)
            region = CGRect(x: 0, y: top, width: size.width, height: max(words.minY - Space.s6 - top, 1))
        }
    }
}

/// The photos in a row with one line of thumbnails under them, or one of them on black over the whole screen.
struct PersonGalleryView: View {
    let model: PersonGalleryModel

    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    /// Large words run on below their place; the last line fades to say so.
    @State private var wordsGoOn = false

    var body: some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            let size = CGSize(
                width: max(proxy.size.width + insets.leading + insets.trailing, 1),
                height: max(proxy.size.height + insets.top + insets.bottom, 1)
            )
            let layout = PersonGalleryLayout(
                size: size, insets: insets,
                wordsHeight: { PhotoWords.height(of: model.photos, width: $0, typeSize: typeSize, counted: size.width > size.height) },
                stripHeight: PersonGalleryStrip.height(model.photos, sideways: size.width > size.height, typeSize: typeSize),
                count: model.photos.count
            )
            ZStack(alignment: .topLeading) {
                PersonGalleryStageView(model: model, layout: layout, theme: theme)
                if !model.isSingle {
                    among(layout)
                        .opacity(model.isFull ? 0 : 1)
                        .allowsHitTesting(!model.isFull)
                        .accessibilityHidden(model.isFull)
                }
                if model.isFull {
                    overPhoto(layout, insets: insets)
                        .opacity(model.showsWords ? 1 : 0)
                        .allowsHitTesting(model.showsWords)
                        .transition(.opacity)
                }
                closeButton
                    .place(CGRect(x: layout.bar.maxX - Size.target, y: layout.bar.minY, width: Size.target, height: Size.target))
                    .opacity(!model.isFull || model.showsWords ? 1 : 0)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .ignoresSafeArea()
        }
        .task(id: Rest(full: model.isFull, words: model.showsWords, index: model.index, touches: model.touches, voiceOver: voiceOver)) {
            guard model.isFull, model.showsWords, !voiceOver else { return }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            model.hideWords()
        }
    }

    private struct Rest: Equatable {
        let full: Bool
        let words: Bool
        let index: Int
        let touches: Int
        let voiceOver: Bool
    }

    /// The bar, words and thumbnails around a photo among the others.
    @ViewBuilder
    private func among(_ layout: PersonGalleryLayout) -> some View {
        ZStack(alignment: .topLeading) {
            if !layout.isSideways {
                Text("\(model.index + 1) of \(model.photos.count)")
                    .textRole(.label)
                    .monospacedDigit()
                    .foregroundStyle(theme.ink2)
                    .place(layout.bar)
                    .accessibilityIdentifier("person.photos.count")
            }
            ScrollView {
                PhotoWords(photo: model.current, count: layout.isSideways ? "\(model.index + 1) of \(model.photos.count)" : nil)
                    .id(model.current.id)
                    .transition(.opacity)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: Bool.self) { $0.contentSize.height - $0.visibleRect.maxY > 1 } action: { wordsGoOn = $1 }
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .black.opacity(wordsGoOn ? 0 : 1)], startPoint: .top, endPoint: .bottom)
                        .frame(height: Space.s7)
                }
            }
            .animation(Motion.label, value: model.index)
            .place(layout.words)
            if layout.strip != .zero {
                PersonGalleryStripView(model: model, layout: layout, theme: theme)
                    .place(layout.strip)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
    }

    private func overPhoto(_ layout: PersonGalleryLayout, insets: EdgeInsets) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            PhotoWords(photo: model.current, overPicture: true)
                .id(model.current.id)
                .transition(.opacity)
                // Larger words would hide the photo; among the others they keep every size.
                .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, layout.bar.minX)
                .padding(.trailing, layout.size.width - layout.bar.maxX)
                .padding(.top, Space.s8)
                .padding(.bottom, max(insets.bottom, Space.s4) + Space.s2)
                .background {
                    LinearGradient(
                        stops: [
                            .init(color: PictureColours.black.opacity(0), location: 0),
                            .init(color: PictureColours.black.opacity(0.6), location: 0.4),
                            .init(color: PictureColours.black.opacity(0.75), location: 1),
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                    .opacity(model.current.hasWords ? 1 : 0)
                    .allowsHitTesting(false)
                }
                .animation(Motion.label, value: model.index)
        }
        .frame(width: layout.size.width, height: layout.size.height)
    }

    private var closeButton: some View {
        Button { model.back() } label: { Image(systemName: "xmark") }
            .buttonStyle(PersonCloseStyle(overPicture: model.isFull))
            .accessibilityLabel(model.isFull && !model.isSingle ? "Back to all photos" : "Close")
            .accessibilityIdentifier("person.photos.close")
    }
}

private extension View {
    func place(_ frame: CGRect) -> some View {
        self.frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY)
    }
}

/// The app's round button, and its white glyph on dark over a photo on black.
private struct PersonCloseStyle: ButtonStyle {
    let overPicture: Bool
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3)
            // The glyph stays inside its circle.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .foregroundStyle(overPicture ? .white : theme.ink)
            .frame(width: Size.target, height: Size.target)
            .background {
                // Solid among the others: sideways the photos pass under it.
                Circle().fill(overPicture ? PictureColours.black.opacity(0.6) : theme.canvas)
                if !overPicture { Circle().fill(theme.glassRaised) }
                Circle().strokeBorder(overPicture ? .white.opacity(0.25) : theme.edge, lineWidth: 1)
            }
            .contentShape(Circle())
            .pressed(configuration.isPressed, in: Circle())
    }
}

extension PersonPhoto {
    var hasWords: Bool { event != nil || date != nil || credit != nil }
}

/// What the photo is of, when it was taken and who took it; only what is known. The credit opens the photo's page.
struct PhotoWords: View {
    let photo: PersonPhoto
    /// "5 of 23", in the line of the date.
    var count: String?
    var overPicture = false

    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL

    private static let gap = Space.s1 / 2

    var body: some View {
        VStack(alignment: .leading, spacing: Self.gap) {
            if let event = photo.event {
                Text(event)
                    .font(.headline)
                    .foregroundStyle(overPicture ? .white : theme.ink)
            }
            if let line = Self.dateLine(photo, count: count) {
                Text(line)
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(second)
            }
            if let credit = Self.credit(photo) {
                if let page = photo.page.flatMap(URL.init(string:)) {
                    Button { openURL(page) } label: { line(credit) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens the photo's page")
                        .accessibilityIdentifier("person.photos.credit")
                } else {
                    line(credit)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .multilineTextAlignment(.leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("person.photos.words")
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(second)
            .multilineTextAlignment(.leading)
            .contentShape(Rectangle().inset(by: -Space.s2))
    }

    private var second: Color { overPicture ? .white.opacity(0.8) : theme.ink2 }

    private static func dateLine(_ photo: PersonPhoto, count: String?) -> String? {
        let parts = [photo.date, count].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Lines break between the maker, the site and the licence, never inside "CC BY 4.0".
    private static func credit(_ photo: PersonPhoto) -> String? {
        guard let credit = photo.credit else { return nil }
        guard let last = credit.range(of: " · ", options: .backwards) else { return credit }
        return credit[..<last.upperBound] + credit[last.upperBound...].replacingOccurrences(of: " ", with: "\u{A0}")
    }

    /// The height of the longest words of all the photos, so the row above never moves as they change.
    static func height(of photos: [PersonPhoto], width: CGFloat, typeSize: DynamicTypeSize, counted: Bool) -> CGFloat {
        let key = Key(photos: photos.map(\.id), width: width, typeSize: typeSize, counted: counted)
        if let measured, measured.key == key { return measured.height }
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize))
        let headline = UIFont.preferredFont(forTextStyle: .headline, compatibleWith: traits)
        let subheadline = UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traits)
        func height(_ text: String?, _ font: UIFont) -> CGFloat? {
            text.map { text in
                let box = (text as NSString).boundingRect(
                    with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: [.font: font], context: nil
                )
                return box.height.rounded(.up) + 1
            }
        }
        let count = counted ? "\(photos.count) of \(photos.count)" : nil
        let tallest = photos.map { photo in
            let lines = [height(photo.event, headline), height(dateLine(photo, count: count), subheadline), height(credit(photo), subheadline)]
                .compactMap(\.self)
            return lines.reduce(0, +) + CGFloat(max(lines.count - 1, 0)) * gap
        }.max() ?? 0
        measured = (key, tallest)
        return tallest
    }

    private struct Key: Equatable {
        let photos: [String]
        let width: CGFloat
        let typeSize: DynamicTypeSize
        let counted: Bool
    }

    /// The last answer: the view asks on every change of the photo, with nothing about the words changed.
    @MainActor private static var measured: (key: Key, height: CGFloat)?
}
