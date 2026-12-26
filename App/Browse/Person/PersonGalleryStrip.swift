import MarqueeCore
import SwiftUI

struct PersonGalleryStripView: UIViewRepresentable {
    let model: PersonGalleryModel
    let layout: PersonGalleryLayout
    let theme: Theme
    @Environment(\.dynamicTypeSize) private var typeSize

    func makeUIView(context: Context) -> PersonGalleryStrip { PersonGalleryStrip(model: model) }

    func updateUIView(_ strip: PersonGalleryStrip, context: Context) {
        strip.show(sideways: layout.isSideways, inset: layout.isSideways ? 0 : layout.words.minX, theme: theme, typeSize: typeSize)
    }
}

/// Every photo as a thumbnail, the one in place larger and at its own shape, with the years they were taken
/// under them. It moves with the photos as they are swiped, and they with it when it is dragged.
final class PersonGalleryStrip: UIView, UIScrollViewDelegate {
    private let model: PersonGalleryModel
    /// Takes the drag: one thumbnail's width moves on by one photo. The thumbnails are laid out by hand.
    private let scroller = UIScrollView()
    private var tiles: [Int: PersonThumb] = [:]
    private var spare: [PersonThumb] = []
    private var years: [Int: UILabel] = [:]
    /// The first photo of the run of one year each photo belongs to; nil for a photo without a year.
    private let runs: [Int?]
    private var position: CGFloat = 0
    private var isFollowing = false
    private var sideways = false
    private var inset: CGFloat = 0
    private var theme: Theme?
    private var yearFont = UIFont.systemFont(ofSize: 11)

    private static let gap = Space.s1

    private var small: CGSize { sideways ? PersonSize.thumbSideways : PersonSize.thumb }
    private var tall: CGFloat { sideways ? PersonSize.thumbCurrentSideways : PersonSize.thumbCurrent }
    private var step: CGFloat { small.width + Self.gap }

    init(model: PersonGalleryModel) {
        self.model = model
        runs = Self.runs(model.photos)
        super.init(frame: .zero)
        model.strip = self
        clipsToBounds = true
        scroller.delegate = self
        scroller.showsHorizontalScrollIndicator = false
        scroller.contentInsetAdjustmentBehavior = .never
        scroller.decelerationRate = .fast
        scroller.alwaysBounceHorizontal = true
        scroller.scrollsToTop = false
        addSubview(scroller)
        scroller.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        position = CGFloat(model.index)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private static func runs(_ photos: [PersonPhoto]) -> [Int?] {
        var run: Int?
        return photos.enumerated().map { index, photo in
            if photo.year != nil { run = index }
            // A day TMDB got a picture says nothing about when it was taken, so it ends the run.
            if photo.date == nil || photo.date?.hasPrefix("Added ") == true { run = nil }
            return run
        }
    }

    private static func font(_ typeSize: DynamicTypeSize) -> UIFont {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(min(typeSize, .accessibility1)))
        return UIFont.systemFont(ofSize: UIFont.preferredFont(forTextStyle: .caption1, compatibleWith: traits).pointSize, weight: .semibold)
    }

    static func height(_ photos: [PersonPhoto], sideways: Bool, typeSize: DynamicTypeSize) -> CGFloat {
        let tall = sideways ? PersonSize.thumbCurrentSideways : PersonSize.thumbCurrent
        return photos.contains { $0.year != nil } ? tall + Space.s1 + font(typeSize).lineHeight.rounded(.up) : tall
    }

    func show(sideways: Bool, inset: CGFloat, theme: Theme, typeSize: DynamicTypeSize) {
        self.sideways = sideways
        self.inset = inset
        self.theme = theme
        yearFont = Self.font(typeSize)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        isFollowing = true
        scroller.frame = bounds
        scroller.contentSize = CGSize(width: bounds.width + step * CGFloat(model.photos.count - 1), height: bounds.height)
        scroller.contentOffset.x = position * step
        isFollowing = false
        arrange()
    }

    /// The photos moved.
    func follow(_ position: CGFloat) {
        guard !scroller.isDragging, !scroller.isDecelerating else { return }
        self.position = position
        isFollowing = true
        scroller.contentOffset.x = position * step
        isFollowing = false
        arrange()
    }

    // MARK: Dragging

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        Haptics.selection()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !isFollowing else { return }
        let before = position.rounded()
        position = min(max(scroller.contentOffset.x / step, 0), CGFloat(model.photos.count - 1))
        if position.rounded() != before { Haptics.selection() }
        arrange()
        model.stage?.scrub(to: position)
    }

    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        targetContentOffset.pointee.x = (targetContentOffset.pointee.x / step).rounded() * step
    }

    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        let x = tap.location(in: self).x
        guard let hit = tiles.min(by: { abs($0.value.frame.midX - x) < abs($1.value.frame.midX - x) })?.key else { return }
        model.stage?.select(hit)
    }

    // MARK: Layout

    private func arrange() {
        guard bounds.width > 0, let theme else { return }
        let photos = model.photos
        let base = small, tall = tall
        // Every thumbnail's place from the start of the strip; the nearer to its turn, the larger.
        var x: CGFloat = 0
        var centre: CGFloat = 0
        let frames = photos.indices.map { index -> CGRect in
            let near = max(0, 1 - abs(CGFloat(index) - position))
            let photo = photos[index]
            var shape: CGFloat = 2 / 3
            if let width = photo.width, let height = photo.height, width > 0, height > 0 { shape = CGFloat(width / height) }
            let grown = min(max(tall * shape, base.width), tall * 1.6)
            let width = base.width + (grown - base.width) * near
            let height = base.height + (tall - base.height) * near
            let side = Space.s1 * near
            if index > 0 { x += Self.gap + (runs[index] == index ? Space.s1 : 0) }
            x += side
            let frame = CGRect(x: x, y: (tall - height) / 2, width: width, height: height)
            x = frame.maxX + side
            centre += frame.midX * near
            return frame
        }
        let trail = max(inset, Space.inset)
        let furthest = max(x + trail - bounds.width, -inset)
        let start = min(max(centre - bounds.width / 2, -inset), furthest)

        var kept: Set<Int> = []
        for (index, frame) in frames.enumerated() {
            let place = frame.offsetBy(dx: -start, dy: 0)
            guard place.maxX > 0, place.minX < bounds.width else { continue }
            kept.insert(index)
            let tile = tiles[index] ?? makeTile(index)
            tile.frame = place
            tile.layoutIfNeeded()
        }
        for (index, tile) in tiles where !kept.contains(index) {
            tile.clear()
            tile.removeFromSuperview()
            spare.append(tile)
            tiles[index] = nil
        }
        arrangeYears(frames, start: start, theme: theme)
    }

    private func makeTile(_ index: Int) -> PersonThumb {
        let tile = spare.popLast() ?? PersonThumb()
        tiles[index] = tile
        insertSubview(tile, belowSubview: scroller)
        tile.show(model.photos[index], library: model.library, empty: theme?.roles.trackOff.uiColor, scale: traitCollection.displayScale)
        return tile
    }

    /// Each year under the first photo of its run, held at the edge while the run passes it. A year without
    /// room is left out; the one of the photo in place always shows.
    private func arrangeYears(_ frames: [CGRect], start: CGFloat, theme: Theme) {
        let current = runs[min(max(Int(position.rounded()), 0), runs.count - 1)]
        var places: [(run: Int, frame: CGRect)] = []
        for run in Set(runs.compactMap(\.self)).sorted() {
            guard let last = runs.lastIndex(of: run) else { continue }
            let label = year(run)
            let size = label.intrinsicContentSize
            let edge = max(inset, 0)
            var x = frames[run].minX - start
            x = min(max(x, edge), max(frames[last].maxX - start - size.width, frames[run].minX - start))
            places.append((run, CGRect(x: x, y: tall + Space.s1, width: size.width, height: size.height)))
        }
        let own = places.first { $0.run == current }?.frame
        var end = -CGFloat.greatestFiniteMagnitude
        for (run, frame) in places {
            let label = year(run)
            let isCurrent = run == current
            let clear = isCurrent || (frame.minX > end + Space.s1 && own.map { !$0.insetBy(dx: -Space.s1, dy: 0).intersects(frame) } != false)
            let shows = clear && frame.maxX > 0 && frame.maxX <= bounds.width
            label.isHidden = !shows
            guard shows else { continue }
            label.frame = frame
            label.textColor = isCurrent ? UIColor(theme.accentText) : theme.roles.ink2.uiColor
            end = frame.maxX
        }
    }

    private func year(_ run: Int) -> UILabel {
        let label = years[run] ?? {
            let label = UILabel()
            label.text = model.photos[run].year
            insertSubview(label, belowSubview: scroller)
            years[run] = label
            return label
        }()
        if label.font != yearFont { label.font = yearFont }
        return label
    }
}

/// One thumbnail, cropped around the face.
private final class PersonThumb: UIView {
    private let picture = UIImageView()
    private var face: MRayRect?
    private var loading: Task<Void, Never>?

    init() {
        super.init(frame: .zero)
        clipsToBounds = true
        isUserInteractionEnabled = false
        layer.cornerRadius = Radius.inner(Radius.control, inset: Space.s2)
        layer.cornerCurve = .continuous
        addSubview(picture)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let image = picture.image else { return }
        picture.frame = PersonArt.fill(image.size, in: bounds.size, face: face)
    }

    func show(_ photo: PersonPhoto, library: PlexLibrary?, empty: UIColor?, scale: CGFloat) {
        face = photo.face
        backgroundColor = empty
        let request = PersonArt.thumb(photo.thumb, scale: scale, server: library?.server.id)
        if let ready = ImagePipeline.shared.cachedImage(request) {
            picture.image = ready
            setNeedsLayout()
            return
        }
        loading = Task { [weak self] in
            guard let image = try? await ImagePipeline.shared.image(request, library: library), !Task.isCancelled, let self else { return }
            picture.image = image
            setNeedsLayout()
        }
    }

    func clear() {
        loading?.cancel()
        loading = nil
        picture.image = nil
    }
}
