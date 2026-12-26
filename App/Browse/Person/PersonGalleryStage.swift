import MarqueeCore
import SwiftUI

struct PersonGalleryStageView: UIViewRepresentable {
    let model: PersonGalleryModel
    let layout: PersonGalleryLayout
    let theme: Theme

    func makeUIView(context: Context) -> PersonGalleryStage { PersonGalleryStage(model: model) }

    func updateUIView(_ stage: PersonGalleryStage, context: Context) {
        stage.show(layout, canvas: theme.roles.canvas.uiColor, empty: theme.roles.trackOff.uiColor)
    }
}

/// The large photos. The same views stand in a row at their own shapes or each fill the screen, so a photo
/// grows between the two in place. Only the photos near the screen exist.
final class PersonGalleryStage: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    private let model: PersonGalleryModel
    private let scroller = UIScrollView()
    private var layout: PersonGalleryLayout?
    private var canvas = UIColor.clear
    private var empty = UIColor.clear
    private var isFull: Bool
    /// Width over height of each photo.
    private var shapes: [CGFloat]
    /// Where each photo lies in the scroll view, and the offset that puts it in its place.
    private var frames: [CGRect] = []
    private var stops: [CGFloat] = []
    private var pages: [Int: PersonPhotoPage] = [:]
    private var spare: [PersonPhotoPage] = []
    /// Which photo is in place, with the way to the next as its fraction.
    private(set) var position: CGFloat = 0
    /// The photo a drag started on.
    private var dragStart = 0
    /// The layout is being set, so offsets that change are not a scroll.
    private var isPlacing = false
    private let stepBack = UIPanGestureRecognizer()
    private let doubleTap = UITapGestureRecognizer()

    init(model: PersonGalleryModel) {
        self.model = model
        isFull = model.isFull
        shapes = model.photos.map { photo in
            guard let width = photo.width, let height = photo.height, width > 0, height > 0 else { return 2 / 3 }
            return CGFloat(width / height)
        }
        if let first = model.first, first.size.height > 0 { shapes[0] = first.size.width / first.size.height }
        super.init(frame: .zero)
        model.stage = self
        clipsToBounds = true
        scroller.delegate = self
        scroller.showsHorizontalScrollIndicator = false
        scroller.showsVerticalScrollIndicator = false
        scroller.contentInsetAdjustmentBehavior = .never
        scroller.decelerationRate = .fast
        scroller.alwaysBounceHorizontal = model.photos.count > 1
        scroller.isScrollEnabled = model.photos.count > 1
        scroller.scrollsToTop = false
        addSubview(scroller)

        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        doubleTap.addTarget(self, action: #selector(doubleTapped))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.isEnabled = isFull
        tap.require(toFail: doubleTap)
        stepBack.addTarget(self, action: #selector(steppingBack))
        stepBack.delegate = self
        stepBack.maximumNumberOfTouches = 1
        scroller.panGestureRecognizer.require(toFail: stepBack)
        for gesture in [tap, doubleTap, stepBack] { addGestureRecognizer(gesture) }

        isAccessibilityElement = true
        accessibilityIdentifier = "person.photos.stage"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private var index: Int { min(max(Int(position.rounded()), 0), shapes.count - 1) }

    // MARK: Layout

    func show(_ layout: PersonGalleryLayout, canvas: UIColor, empty: UIColor) {
        guard layout != self.layout || canvas != self.canvas || empty != self.empty else { return }
        self.layout = layout
        self.canvas = canvas
        self.empty = empty
        backgroundColor = isFull ? .black : canvas
        place(at: index)
    }

    /// Puts every photo where the layout wants it, with photo `index` in place.
    private func place(at index: Int) {
        guard let layout else { return }
        measure(layout)
        isPlacing = true
        scroller.frame = CGRect(origin: .zero, size: layout.size)
        // The first photo of the row stands left of where its content starts, by this much.
        let lead = -min(stops[0], 0)
        scroller.contentInset = UIEdgeInsets(top: 0, left: lead, bottom: 0, right: 0)
        scroller.contentSize = CGSize(width: stops[stops.count - 1] + layout.size.width, height: layout.size.height)
        position = CGFloat(index)
        scroller.contentOffset = CGPoint(x: stops[index], y: 0)
        for (index, page) in pages { fit(page, at: index) }
        isPlacing = false
        tile()
        changed()
    }

    private func measure(_ layout: PersonGalleryLayout) {
        let size = layout.size
        if isFull {
            let step = size.width + Space.s5
            frames = shapes.indices.map { CGRect(x: CGFloat($0) * step, y: 0, width: size.width, height: size.height) }
            stops = shapes.indices.map { CGFloat($0) * step }
            return
        }
        var x: CGFloat = 0
        frames = shapes.map { shape in
            let margin = shape > 1 ? Space.s6 : Space.s8
            var width = layout.region.height * shape
            if !layout.isSideways || width > size.width { width = min(width, size.width - margin * 2) }
            let height = (width / shape).rounded()
            width = width.rounded()
            defer { x += width + Space.s3 }
            return CGRect(x: x, y: (layout.region.midY - height / 2).rounded(), width: width, height: height)
        }
        guard layout.isSideways, frames.count > 1 else {
            stops = frames.map { $0.midX - size.width / 2 }
            return
        }
        // Sideways several photos show at once: the first starts at the words' edge, the last ends at the
        // screen's inset, and between them the place moves over evenly.
        let left = layout.words.minX
        let room = size.width - left * 2
        let last = CGFloat(frames.count - 1)
        guard frames[frames.count - 1].maxX > room else {
            stops = frames.map { _ in -left }
            return
        }
        var previous = -CGFloat.greatestFiniteMagnitude
        stops = frames.enumerated().map { index, frame in
            let share = CGFloat(index) / last
            previous = max(previous, frame.minX + share * frame.width - (left + share * room))
            return previous
        }
    }

    private func fit(_ page: PersonPhotoPage, at index: Int) {
        page.fit(frames[index], shape: shapes[index], isFull: isFull)
    }

    /// Makes the photos near the screen, and hands on the ones that left it.
    private func tile() {
        guard !frames.isEmpty, let layout else { return }
        let offset = scroller.contentOffset.x
        let near = CGRect(x: offset - layout.size.width, y: 0, width: layout.size.width * 3, height: layout.size.height)
        var wanted = frames.indices.filter { frames[$0].maxX > near.minX && frames[$0].minX < near.maxX }
        // Growing to the whole screen and back needs the same neighbours in both.
        let around = max(index - 1, 0)...min(index + 1, frames.count - 1)
        wanted = Array(Set(wanted).union(around))
        for (index, page) in pages where !wanted.contains(index) {
            page.clear()
            page.removeFromSuperview()
            spare.append(page)
            pages[index] = nil
        }
        for index in wanted where pages[index] == nil {
            let page = spare.popLast() ?? PersonPhotoPage()
            pages[index] = page
            UIView.performWithoutAnimation {
                scroller.addSubview(page)
                fit(page, at: index)
            }
            page.show(
                model.photos[index], placeholder: index == 0 ? model.first : nil, library: model.library, empty: empty,
                scale: traitCollection.displayScale
            ) { [weak self] shape in self?.learned(shape, of: index) }
        }
    }

    /// A photo whose size the service did not give arrived.
    private func learned(_ shape: CGFloat, of index: Int) {
        guard shapes.indices.contains(index), abs(shapes[index] - shape) > 0.01 else { return }
        shapes[index] = shape
        guard !scroller.isTracking, !scroller.isDecelerating else { return }
        place(at: self.index)
    }

    /// The photo in place changed, or the way between two did.
    private func changed() {
        model.strip?.follow(position)
        let index = index
        if model.index != index { model.index = index }
        let photo = model.photos[index]
        let words = [photo.event, photo.date, photo.credit].compactMap(\.self).joined(separator: ", ")
        accessibilityLabel = "Photo \(index + 1) of \(model.photos.count)" + (words.isEmpty ? "" : ", \(words)")
        accessibilityTraits = model.isSingle ? .image : [.image, .adjustable]
    }

    // MARK: Moving between photos

    /// The strip is dragged: the photos go with it.
    func scrub(to position: CGFloat) {
        guard !isFull else { return }
        let position = min(max(position, 0), CGFloat(stops.count - 1))
        let lower = Int(position), upper = min(lower + 1, stops.count - 1)
        self.position = position
        isPlacing = true
        scroller.contentOffset.x = stops[lower] + (stops[upper] - stops[lower]) * (position - CGFloat(lower))
        isPlacing = false
        tile()
        changed()
    }

    func select(_ index: Int) {
        guard stops.indices.contains(index), index != self.index else { return }
        // Far away the photos between would only rush past.
        if model.reduceMotion || abs(CGFloat(index) - position) > 3 {
            UIView.transition(with: scroller, duration: 0.12, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                self.place(at: index)
            }
        } else {
            scroller.setContentOffset(CGPoint(x: stops[index], y: 0), animated: true)
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !isPlacing, !stops.isEmpty else { return }
        let offset = scroller.contentOffset.x
        // Of photos that share a stop the drag's own keeps the place.
        var lower = stops.lastIndex { $0 <= offset } ?? 0
        while lower > dragStart, lower > 0, stops[lower - 1] == stops[lower] { lower -= 1 }
        let upper = min(lower + 1, stops.count - 1)
        let span = stops[upper] - stops[lower]
        position = CGFloat(lower) + (span > 0 ? min(max((offset - stops[lower]) / span, 0), 1) : 0)
        tile()
        changed()
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        dragStart = index
        pages[index]?.resetZoom()
    }

    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        guard let layout, !stops.isEmpty else { return }
        var target = nearest(to: targetContentOffset.pointee.x)
        if !layout.isSideways || isFull {
            // One photo a swipe, however fast.
            if target == dragStart, abs(velocity.x) > 0.2 { target += velocity.x > 0 ? 1 : -1 }
            target = min(max(target, dragStart - 1), dragStart + 1)
        }
        target = min(max(target, 0), stops.count - 1)
        targetContentOffset.pointee.x = stops[target]
    }

    private func nearest(to offset: CGFloat) -> Int {
        stops.indices.min { abs(stops[$0] - offset) < abs(stops[$1] - offset) } ?? 0
    }

    // MARK: Full screen

    func setFull(_ full: Bool) {
        guard full != isFull else { return }
        let index = index
        pages[index]?.resetZoom()
        scroller.setContentOffset(scroller.contentOffset, animated: false)
        position = CGFloat(index)
        isFull = full
        doubleTap.isEnabled = full
        let change = {
            for page in self.pages.values { page.pull(.zero) }
            self.backgroundColor = full ? .black : self.canvas
            self.place(at: index)
        }
        if model.reduceMotion {
            UIView.transition(with: self, duration: 0.12, options: .transitionCrossDissolve, animations: change)
            return
        }
        let surface = PersonGalleryController.surface
        ScrollMonitor.shared.moving(true, surface: surface, phase: full ? "full" : "row")
        UIView.animate(
            springDuration: 0.26, bounce: 0, options: [.allowUserInteraction, .beginFromCurrentState], animations: change
        ) { _ in
            ScrollMonitor.shared.moving(false, surface: surface, phase: "")
        }
    }

    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        if isFull {
            model.toggleWords()
            return
        }
        let point = tap.location(in: scroller)
        guard let hit = frames.firstIndex(where: { $0.contains(point) }) else { return }
        if hit != index { place(at: hit) }
        model.setFull(true)
    }

    @objc private func doubleTapped(_ tap: UITapGestureRecognizer) {
        pages[index]?.toggleZoom(at: tap.location(in: pages[index]))
    }

    // MARK: Down to where it came from

    /// The system may drag the photos back into the portrait: not from a photo that fills the screen over the
    /// others, which goes back among them first, nor from one that is zoomed in.
    var allowsDismissal: Bool {
        !(isFull && !model.isSingle) && pages[index]?.isZoomed != true && !scroller.isDragging
    }

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard gesture === stepBack else { return super.gestureRecognizerShouldBegin(gesture) }
        guard (isFull && !model.isSingle) || model.reduceMotion, pages[index]?.isZoomed != true else { return false }
        let speed = stepBack.velocity(in: self)
        return speed.y > abs(speed.x)
    }

    @objc private func steppingBack(_ pan: UIPanGestureRecognizer) {
        let way = pan.translation(in: self)
        let share = min(max(way.y / (bounds.height / 2), 0), 1)
        switch pan.state {
        case .changed where !model.reduceMotion:
            pages[index]?.pull(CGPoint(x: way.x, y: max(way.y, 0)), scale: 1 - share * 0.2)
            backgroundColor = UIColor.black.mixed(with: canvas, by: share)
        case .ended where way.y > Space.s8 * 2 || pan.velocity(in: self).y > 700:
            model.back()
        case .ended, .cancelled, .failed:
            UIView.animate(springDuration: 0.26, bounce: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.pages[self.index]?.pull(.zero)
                self.backgroundColor = self.isFull ? .black : self.canvas
            }
        default: break
        }
    }

    /// The part of the photo in place that the page's portrait shows, in `view`: laid over the portrait, the
    /// two are one picture. Another photo gives the part of the portrait's shape around its middle.
    func alignmentRect(for source: PersonPictureView, in view: UIView) -> CGRect? {
        guard let page = pages[index], source.bounds.width > 0, source.bounds.height > 0 else { return nil }
        let photo = page.photoFrame(in: view)
        return part(of: photo.size, for: source).offsetBy(dx: photo.minX, dy: photo.minY)
    }

    /// The part of the photo in place that lies on the portrait, for a photo of this size.
    private func part(of photo: CGSize, for source: PersonPictureView) -> CGRect {
        if index == 0, source.image != nil {
            let part = source.visibleRect
            return CGRect(x: part.minX * photo.width, y: part.minY * photo.height, width: part.width * photo.width, height: part.height * photo.height)
        }
        let placed = PersonArt.fill(photo, in: source.bounds.size, face: model.photos[index].face)
        guard placed.width > 0 else { return CGRect(origin: .zero, size: photo) }
        let scale = photo.width / placed.width
        return CGRect(x: -placed.minX * scale, y: -placed.minY * scale, width: source.bounds.width * scale, height: source.bounds.height * scale)
    }

    func fade(like source: PersonPictureView?, shown: Bool) {
        guard let page = pages[index] else { return }
        guard shown, let source, source.bounds.width > 0, source.bounds.height > 0 else { return page.unfade() }
        page.fade(source.fade, over: part(of: page.photoSize, for: source), canvas: canvas)
    }

    // MARK: VoiceOver

    /// The photo in place, not the whole area: Voice Control touches the middle, and with large text the photo stands
    /// above that.
    override var accessibilityFrame: CGRect {
        get {
            guard frames.indices.contains(index) else { return super.accessibilityFrame }
            return UIAccessibility.convertToScreenCoordinates(frames[index], in: scroller)
        }
        set { super.accessibilityFrame = newValue }
    }

    override func accessibilityIncrement() { step(1) }
    override func accessibilityDecrement() { step(-1) }

    private func step(_ by: Int) {
        let next = index + by
        guard stops.indices.contains(next) else { return }
        place(at: next)
    }

    override func accessibilityActivate() -> Bool {
        guard !model.isSingle else { return false }
        model.setFull(!isFull)
        return true
    }
}

private extension UIColor {
    func mixed(with other: UIColor, by share: CGFloat) -> UIColor {
        var (r1, g1, b1, a1, r2, g2, b2, a2) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * share, green: g1 + (g2 - g1) * share, blue: b1 + (b2 - b1) * share, alpha: 1)
    }
}

/// One photo, which zooms while it fills the screen.
final class PersonPhotoPage: UIScrollView, UIScrollViewDelegate {
    private let picture = UIImageView()
    private let fade = PersonFadeView()
    private var loading: Task<Void, Never>?
    private var isFull = false
    private var shape: CGFloat = 1

    var isZoomed: Bool { zoomScale > 1.01 }

    init() {
        super.init(frame: .zero)
        delegate = self
        contentInsetAdjustmentBehavior = .never
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        scrollsToTop = false
        bouncesVertically = true
        picture.clipsToBounds = true
        picture.layer.cornerCurve = .continuous
        picture.contentMode = .scaleAspectFill
        fade.alpha = 0
        picture.addSubview(fade)
        addSubview(picture)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Lies in `frame`: as large as that among the others, or fitted into it on the whole screen.
    func fit(_ frame: CGRect, shape: CGFloat, isFull: Bool) {
        self.isFull = isFull
        self.shape = shape
        minimumZoomScale = 1
        maximumZoomScale = isFull ? 4 : 1
        zoomScale = 1
        isScrollEnabled = false
        pinchGestureRecognizer?.isEnabled = isFull
        bounds.size = frame.size
        center = CGPoint(x: frame.midX, y: frame.midY)
        var size = frame.size
        if isFull, frame.height > 0 {
            size = frame.width / frame.height > shape
                ? CGSize(width: frame.height * shape, height: frame.height)
                : CGSize(width: frame.width, height: frame.width / shape)
        }
        picture.frame = CGRect(origin: .zero, size: size)
        picture.layer.cornerRadius = isFull ? 0 : Radius.tile
        contentSize = size
        centre()
        contentOffset = CGPoint(x: -contentInset.left, y: -contentInset.top)
    }

    /// Moved and shrunk under a finger; the view's own place stays.
    func pull(_ way: CGPoint, scale: CGFloat = 1) {
        transform = way == .zero && scale == 1 ? .identity : CGAffineTransform(translationX: way.x, y: way.y).scaledBy(x: scale, y: scale)
    }

    func photoFrame(in view: UIView) -> CGRect { convert(picture.frame, to: view) }
    var photoSize: CGSize { picture.bounds.size }

    /// Fades as the portrait does over `part`, with nothing of the photo left below it.
    func fade(_ kind: PersonPicture.Fade, over part: CGRect, canvas: UIColor) {
        UIView.performWithoutAnimation {
            fade.show(kind, canvas: canvas)
            fade.frame = part
            fade.layoutIfNeeded()
        }
        fade.alpha = 1
    }

    func unfade() { fade.alpha = 0 }

    // MARK: Zoom

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centre()
        isScrollEnabled = isZoomed
    }

    private func centre() {
        contentInset = UIEdgeInsets(
            top: max((bounds.height - contentSize.height) / 2, 0), left: max((bounds.width - contentSize.width) / 2, 0), bottom: 0, right: 0
        )
    }

    func resetZoom() {
        guard zoomScale != 1 else { return }
        setZoomScale(1, animated: true)
    }

    func toggleZoom(at point: CGPoint) {
        guard isFull else { return }
        if isZoomed { return setZoomScale(1, animated: true) }
        let scale: CGFloat = 2.5
        let spot = convert(point, to: picture)
        let size = CGSize(width: bounds.width / scale, height: bounds.height / scale)
        zoom(to: CGRect(x: spot.x - size.width / 2, y: spot.y - size.height / 2, width: size.width, height: size.height), animated: true)
    }

    // MARK: Picture

    /// The strip's small picture stands in until the large one is there.
    func show(
        _ photo: PersonPhoto, placeholder: UIImage?, library: PlexLibrary?, empty: UIColor, scale: CGFloat,
        learned: @escaping (CGFloat) -> Void
    ) {
        loading?.cancel()
        picture.backgroundColor = empty
        let pipeline = ImagePipeline.shared
        let request = PersonArt.request(photo.large, server: library?.server.id)
        if let ready = pipeline.cachedImage(request) ?? placeholder {
            picture.image = ready
            return
        }
        let thumb = PersonArt.thumb(photo.thumb, scale: scale, server: library?.server.id)
        picture.image = pipeline.cachedImage(thumb)
        loading = Task { [weak self] in
            // A photo that only rushes past asks for nothing.
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled, let image = try? await pipeline.image(request, library: library), !Task.isCancelled, let self else { return }
            UIView.transition(with: picture, duration: 0.12, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                self.picture.image = image
            }
            if photo.width == nil || photo.height == nil, image.size.height > 0 { learned(image.size.width / image.size.height) }
        }
    }

    func clear() {
        loading?.cancel()
        loading = nil
        picture.image = nil
        transform = .identity
    }
}
