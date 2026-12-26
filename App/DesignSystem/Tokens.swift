import CoreGraphics

/// Space, size and radius tokens from DESIGN §4.1 and §4.2.
enum Space {
    static let s1: CGFloat = 4
    static let s2: CGFloat = 8
    static let s3: CGFloat = 12
    static let s4: CGFloat = 16
    static let s5: CGFloat = 20
    static let s6: CGFloat = 24
    static let s7: CGFloat = 32
    static let s8: CGFloat = 40

    /// Screen inset, added to the safe area, never instead of it.
    static let inset: CGFloat = 16
}

enum Size {
    static let target: CGFloat = 48
    /// A round button standing in the navigation bar without its glass capsule (Home's profile, glasses and
    /// phone-control buttons). Measured on iOS 27 (0.1.37), the bar gives such an item 36 pt of height and cuts
    /// anything taller, both at rest and in a sheet's zoom back into it, so the ring is exactly that.
    static let barButton: CGFloat = 36
    static let rowMin: CGFloat = 56
    /// Minimum poster and theme-tile width in an adaptive grid: 3 columns at 390 pt, 2 at 320 pt.
    static let gridMin: CGFloat = 104
    /// The dot on Refine and Moods while something is picked there.
    static let dot: CGFloat = 6
    /// The player's round controls (DESIGN §8.6).
    static let control: CGFloat = 56
    /// A player control's glyph at the default text size: 40% of the circle.
    static let controlGlyph: CGFloat = 22
    /// The most Dynamic Type grows a player glyph: half the circle.
    static let controlGlyphMax: CGFloat = 28
    /// The icon column of a menu row at the default text size; it scales with Dynamic Type.
    static let menuGlyph: CGFloat = 28
    /// The link code Linked Phones shows (DESIGN §8.10): big enough for a phone held at arm's length.
    static let linkCode: CGFloat = 240
    /// The screenshot preview in Report a Problem: tall enough to recognise the screen.
    static let reportShot: CGFloat = 240
    /// The mini player bar (DESIGN §8.6.1): its 16:9 picture sits this far in from the top and bottom, and
    /// a thin progress line runs along the foot; its buttons are `target` squares.
    static let miniMargin: CGFloat = 6
    static let miniProgress: CGFloat = 2
}

/// M-Ray's pause screen (DESIGN §8.6.2).
enum PauseSize {
    static let track: CGFloat = 4
    static let thumb: CGFloat = 14
    /// The least track the times leave to drag on.
    static let trackMin: CGFloat = 72
    /// A name tag: its photo, and the most its text takes before it wraps, at the default text size.
    static let tagPhoto: CGFloat = 32
    static let tagText: CGFloat = 150
    static let chip: CGFloat = 22
    /// Photos in the cast row over the picture, in the upright list, and on the person card and sheet.
    static let castPhoto: CGFloat = 40
    static let listPhoto: CGFloat = 44
    static let cardPhoto: CGFloat = 64
    static let sheetPhoto: CGFloat = 80
    static let card: CGFloat = 360
    /// The least a poster on the person card takes.
    static let poster: CGFloat = 92
    /// The circled source of a piece of trivia, and the dots that count them.
    static let mark: CGFloat = 22
    static let dot: CGFloat = 5
    /// The dark band behind the time bar.
    static let shade: CGFloat = 130
    /// Trivia over the picture.
    static let trivia: CGFloat = 420
}

/// A person's page and their photos (DESIGN §8.11).
enum PersonSize {
    static let portraitMin: CGFloat = 300
    /// At accessibility text sizes the portrait gives its height to the words. Its middle, where VoiceOver
    /// and Switch Control touch, stays below the navigation bar.
    static let portraitMinLarge: CGFloat = 280
    static let portraitMax: CGFloat = 460
    static let sideways = CGSize(width: 330, height: 262)
    /// The least a poster takes.
    static let poster: CGFloat = 96
    static let barPhoto: CGFloat = 28
    /// The column the biography's chevron stands in, kept clear of the text in both states.
    static let chevron: CGFloat = 40
    /// The strip under the photos: a thumbnail, and the height of the current one at its own shape.
    static let thumb = CGSize(width: 32, height: 48)
    static let thumbCurrent: CGFloat = 60
    static let thumbSideways = CGSize(width: 22, height: 33)
    static let thumbCurrentSideways: CGFloat = 44
    /// The least the photo keeps when large words want the screen.
    static let photoMin: CGFloat = 200
}

enum Radius {
    static let sheet: CGFloat = 28
    static let card: CGFloat = 24
    /// Art whose short side is 96 pt or more.
    static let tile: CGFloat = 20
    static let row: CGFloat = 18
    /// Art whose short side is under 96 pt, and text fields.
    static let control: CGFloat = 14

    /// Inner radius for a shape inset inside another (DESIGN §4.2).
    static func inner(_ outer: CGFloat, inset: CGFloat) -> CGFloat {
        max(outer - inset, 6)
    }
}

/// The big screen (DESIGN §8.9): a canvas 1080 high at scale 1, scaled to the display's pixels. Its size
/// and margins come from the display's `BigScreenLayout`, in the environment as `\.bigScreen`; the tokens
/// here are the same on glasses and a TV so the layout stays proportional, and everything is sized to be
/// read at a glance.
enum GlassesCanvas {
    /// Between rows; between a row's title and its tiles; between tiles; between a tile and its caption.
    static let rowGap: CGFloat = 48
    static let titleGap: CGFloat = 16
    static let tileGap: CGFloat = 32
    static let captionGap: CGFloat = 16
    /// Line boxes: the page title, a row title, a caption and the line under it, the focused title's two lines.
    static let header: CGFloat = 72
    static let rowTitle: CGFloat = 56
    static let caption: CGFloat = 40
    static let subcaption: CGFloat = 32
    static let focusLine: CGFloat = 104
    static let poster = CGSize(width: 220, height: 330)
    static let landscape = CGSize(width: 400, height: 225)
    /// A library, tab or option: text on a raised surface.
    static let card = CGSize(width: 400, height: 120)
    static let key = CGSize(width: 96, height: 96)
    static let logo: CGFloat = 120
    /// Large status glyphs: play and pause, a notice's symbol.
    static let glyph: CGFloat = 120
    /// The focused tile grows by this much, and its ring is this wide. The rows keep `focusRoom` above
    /// the focused tile so the growth is not cut off.
    static let focusScale: CGFloat = 1.08
    static let focusRing: CGFloat = 6
    static let focusRoom: CGFloat = 24
    static let radius: CGFloat = 24
    static let pill: CGFloat = 60
    /// The opened title: its text block, the width its overview wraps at, and the backdrop behind it.
    static let heroHeight: CGFloat = 330
    static let overviewWidth: CGFloat = 1100
    static let backdrop = CGSize(width: 1200, height: 675)
    /// The player's track panel and the options panel, and one line in them.
    static let panelWidth: CGFloat = 760
    static let option: CGFloat = 88
    static let barHeight: CGFloat = 10
    static let volumeWidth: CGFloat = 380
}
