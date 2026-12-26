import MarqueeCore
import SwiftUI

/// What the page and the photos ask the image pipeline for. The large picture has one size everywhere, so
/// the portrait on the page and the first photo are one decoded image.
enum PersonArt {
    /// A picture from TMDB or Wikimedia Commons comes at a size made for screens and is decoded whole, up to
    /// this many pixels a side; the Plex server is asked for a tall portrait.
    private static let side: CGFloat = 2048
    private static let plex = CGSize(width: 780, height: 1170)

    static func request(_ source: String, server: String?) -> ArtRequest {
        let remote = source.hasPrefix("https://")
        return ArtRequest(source: source, pointSize: remote ? CGSize(width: side, height: side) : plex, scale: 1, server: server)
    }

    static func thumb(_ source: String, scale: CGFloat, server: String?) -> ArtRequest {
        ArtRequest(
            source: source, pointSize: CGSize(width: PersonSize.thumbCurrent, height: PersonSize.thumbCurrent),
            scale: scale, server: server
        )
    }

    /// Where a picture of `image` size lies so that it fills `bounds`: across the middle and from the top, or
    /// with `face` as near the middle as the picture allows.
    static func fill(_ image: CGSize, in bounds: CGSize, face: MRayRect? = nil) -> CGRect {
        guard image.width > 0, image.height > 0, bounds.width > 0, bounds.height > 0 else { return CGRect(origin: .zero, size: bounds) }
        let scale = max(bounds.width / image.width, bounds.height / image.height)
        let size = CGSize(width: image.width * scale, height: image.height * scale)
        var x = (bounds.width - size.width) / 2
        var y: CGFloat = 0
        if let face {
            x = min(max(bounds.width / 2 - (face.x + face.width / 2) * size.width, bounds.width - size.width), 0)
            y = min(max(bounds.height / 2 - (face.y + face.height / 2) * size.height, bounds.height - size.height), 0)
        }
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }
}

/// The page's portrait. A UIKit view, because the photos zoom out of it and back into it and the system takes
/// the view itself; the fade towards the canvas is part of it, so it dissolves with the picture.
struct PersonPicture: UIViewRepresentable {
    enum Fade {
        case bottom, leadingAndBottom
    }

    let image: UIImage?
    let fade: Fade
    let canvas: UIColor
    let source: PersonGalleryPresenter

    func makeUIView(context: Context) -> PersonPictureView {
        let view = PersonPictureView()
        source.source = view
        return view
    }

    func updateUIView(_ view: PersonPictureView, context: Context) {
        view.show(fade, canvas: canvas)
        view.show(image)
    }
}

final class PersonPictureView: UIView {
    private let picture = UIImageView()
    private let fadeView = PersonFadeView()

    var fade: PersonPicture.Fade { fadeView.fade }
    var image: UIImage? { picture.image }

    /// The part of the picture on screen, in fractions of the picture.
    var visibleRect: CGRect {
        let frame = picture.frame
        guard frame.width > 0, frame.height > 0 else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        return CGRect(
            x: -frame.minX / frame.width, y: -frame.minY / frame.height,
            width: bounds.width / frame.width, height: bounds.height / frame.height
        )
    }

    init() {
        super.init(frame: .zero)
        clipsToBounds = true
        isUserInteractionEnabled = false
        addSubview(picture)
        addSubview(fadeView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ image: UIImage?) {
        guard image !== picture.image else { return }
        // The TMDB portrait takes the Plex one's place, and either one the empty page's, without a cut.
        UIView.transition(with: self, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            self.picture.image = image
            self.layoutPicture()
        }
    }

    func show(_ fade: PersonPicture.Fade, canvas: UIColor) { fadeView.show(fade, canvas: canvas) }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutPicture()
        fadeView.frame = bounds
    }

    private func layoutPicture() {
        guard let image = picture.image else { return }
        picture.frame = PersonArt.fill(image.size, in: bounds.size)
    }
}

/// The portrait's way into the canvas, and plain canvas under it.
final class PersonFadeView: UIView {
    private let bottomFade = CAGradientLayer()
    private let leadingFade = CAGradientLayer()
    private let foot = CALayer()
    private(set) var fade = PersonPicture.Fade.bottom
    private var canvas = UIColor.clear

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.addSublayer(bottomFade)
        layer.addSublayer(leadingFade)
        layer.addSublayer(foot)
        leadingFade.startPoint = CGPoint(x: 0, y: 0.5)
        leadingFade.endPoint = CGPoint(x: 1, y: 0.5)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ fade: PersonPicture.Fade, canvas: UIColor) {
        guard fade != self.fade || canvas != self.canvas else { return }
        self.fade = fade
        self.canvas = canvas
        setNeedsLayout()
    }

    /// Eased as a title page's hero is (DESIGN §5.3): 85% canvas where the name starts.
    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.height > 0, bounds.width > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let name = 1 - Space.s7 / bounds.height
        foot.backgroundColor = canvas.cgColor
        foot.frame = CGRect(x: 0, y: bounds.height, width: bounds.width, height: bounds.height * 2)
        bottomFade.frame = bounds
        bottomFade.colors = [0, 0.2, 0.55, 0.85, 1].map { canvas.withAlphaComponent($0).cgColor }
        bottomFade.locations = [name - 0.36, name - 0.24, name - 0.12, name, 1].map { NSNumber(value: Double($0)) }
        leadingFade.isHidden = fade == .bottom
        leadingFade.frame = bounds
        leadingFade.colors = [1, 0.85, 0.4, 0].map { canvas.withAlphaComponent($0).cgColor }
        leadingFade.locations = [0, 0.1, 0.25, 0.45]
        CATransaction.commit()
    }
}
