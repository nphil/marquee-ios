import Foundation

/// How text subtitles look over the video, saved per profile. Lengths are pixels of a 1080-line picture
/// and scale with the picture's height; percentages are whole numbers.
public struct SubtitleLook: Sendable, Equatable, Codable {
    /// The built-in preset the look was last set to. Changing any field it defines makes the look Custom.
    public var preset = Preset.blend
    /// The profile's own preset (`SubtitlePreset.id`) the look was last set to; nil after a built-in one.
    public var savedPreset: String?
    public var font = Font.standard
    public var isBold = true
    /// Text size against the standard line, 5.5 % of the picture's height.
    public var size = 100
    public var colour = TextColour.white
    public var opacity = 90
    public var edge = Edge.softShadow
    public var edgeWidth = 2
    public var background = Background.none
    public var backgroundColour = BoxColour.black
    public var backgroundOpacity = 75
    /// Zero is square corners.
    public var cornerRadius = 0
    public var padding = 6
    public var anchor = Anchor.bottom
    /// From the picture's top or bottom edge to the nearest line.
    public var edgeDistance = 100
    public var lineSpacing = 100
    /// A softened white that never reads as the brightest thing on screen.
    public var blendsWithVideo = true
    public var reveal = Reveal.off
    /// Draws a styled file's own colours and fonts; false draws it in this look too.
    public var keepsFileStyling = false

    public init() {}

    public enum Preset: String, Sendable, Codable, CaseIterable {
        case blend, appleTV, classic, netflix, outline, largePrint, highContrast, marquee
    }

    public enum Font: String, Sendable, Codable, CaseIterable {
        case standard, serif, mono, legible, rounded, avenirNext
    }

    public enum TextColour: String, Sendable, Codable, CaseIterable {
        case white, softWhite, yellow, cyan, green, pink
    }

    public enum Edge: String, Sendable, Codable, CaseIterable {
        case none, outline, dropShadow, raised, depressed, softShadow
    }

    public enum Background: String, Sendable, Codable, CaseIterable {
        /// No box.
        case none
        /// A box behind each line.
        case lineBox
        /// One box behind the whole cue.
        case window
    }

    public enum BoxColour: String, Sendable, Codable, CaseIterable {
        case black, plum, slate, brown
    }

    public enum Anchor: String, Sendable, Codable, CaseIterable {
        case bottom, top
    }

    public enum Reveal: String, Sendable, Codable, CaseIterable {
        case off, word, line
    }

    public static let sizes = [75, 85, 100, 115, 130, 150, 175, 200]
    public static let opacities = [25, 50, 75, 90, 100]
    public static let edgeWidths = [1, 2, 3, 4, 5, 6]
    public static let cornerRadii = [0, 4, 8, 12, 16, 24]
    public static let paddings = [0, 4, 6, 10, 16, 24]
    public static let edgeDistances = [40, 60, 80, 100, 130, 160, 200]
    public static let lineSpacings = [80, 90, 100, 115, 130, 150]

    public init(preset: Preset) {
        self.init()
        apply(preset)
    }

    /// Every field the preset defines; reveal and file styling stay, since they are about the text rather than
    /// the look.
    public mutating func apply(_ preset: Preset) {
        let (reveal, keepsFileStyling) = (reveal, keepsFileStyling)
        self = SubtitleLook()
        self.reveal = reveal
        self.keepsFileStyling = keepsFileStyling
        self.preset = preset
        blendsWithVideo = preset == .blend
        switch preset {
        case .blend:
            break
        case .appleTV:
            opacity = 100
        case .classic:
            font = .mono
            isBold = false
            opacity = 100
            edge = .none
            background = .lineBox
            backgroundOpacity = 100
        case .netflix:
            opacity = 100
            edge = .dropShadow
            edgeWidth = 3
        case .outline:
            opacity = 100
            edge = .outline
            edgeWidth = 4
        case .largePrint:
            font = .legible
            size = 150
            opacity = 100
            edge = .outline
            edgeWidth = 3
        case .highContrast:
            font = .legible
            colour = .yellow
            opacity = 100
            edge = .outline
            edgeWidth = 2
            background = .lineBox
            backgroundOpacity = 90
            cornerRadius = 8
        case .marquee:
            opacity = 100
            edge = .outline
            edgeWidth = 1
        }
    }

    /// Same appearance; reveal and file styling are not compared.
    func matches(_ other: SubtitleLook) -> Bool {
        var other = other
        (other.reveal, other.keepsFileStyling) = (reveal, keepsFileStyling)
        return isSame(as: other)
    }

    /// The same settings throughout, whichever preset either was made from.
    func isSame(as other: SubtitleLook) -> Bool {
        var other = other
        (other.preset, other.savedPreset) = (preset, savedPreset)
        return self == other
    }

    /// A field this version does not know, or a value it cannot draw, falls back on its own; the rest stays.
    public init(from decoder: any Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if (try? decoder.container(keyedBy: EarlierAndroid.CodingKeys.self))?.contains(.box) == true {
            self = try EarlierAndroid(from: decoder).look
            return
        }
        func value<T: Decodable>(_ key: CodingKeys) -> T? { try? c.decodeIfPresent(T.self, forKey: key) }
        func step(_ key: CodingKeys, _ steps: [Int]) -> Int? { value(key).map { Self.nearest($0, in: steps) } }
        // A look saved before presets existed has no preset key; it starts over from the default look.
        guard c.contains(.preset) else { return }
        preset = value(.preset) ?? preset
        savedPreset = value(.savedPreset)
        font = value(.font) ?? font
        isBold = value(.isBold) ?? isBold
        size = step(.size, Self.sizes) ?? size
        colour = value(.colour) ?? colour
        opacity = step(.opacity, Self.opacities) ?? opacity
        edge = value(.edge) ?? edge
        edgeWidth = step(.edgeWidth, Self.edgeWidths) ?? edgeWidth
        background = value(.background) ?? background
        backgroundColour = value(.backgroundColour) ?? backgroundColour
        backgroundOpacity = step(.backgroundOpacity, Self.opacities) ?? backgroundOpacity
        cornerRadius = step(.cornerRadius, Self.cornerRadii) ?? cornerRadius
        padding = step(.padding, Self.paddings) ?? padding
        anchor = value(.anchor) ?? anchor
        edgeDistance = step(.edgeDistance, Self.edgeDistances) ?? edgeDistance
        lineSpacing = step(.lineSpacing, Self.lineSpacings) ?? lineSpacing
        blendsWithVideo = value(.blendsWithVideo) ?? blendsWithVideo
        reveal = value(.reveal) ?? reveal
        keepsFileStyling = value(.keepsFileStyling) ?? keepsFileStyling
    }

    private static func nearest(_ value: Int, in steps: [Int]) -> Int {
        steps.min { abs(Double($0) - Double(value)) < abs(Double($1) - Double(value)) } ?? value
    }

    /// What Marquee for Android stored until 0.20: fewer settings, and its own names for them. The settings it
    /// lacked come from the preset it names, so an unchanged preset is still that preset.
    private struct EarlierAndroid: Decodable {
        enum CodingKeys: String, CodingKey {
            case preset, font, bold, size, colour, opacity, edge, box, boxOpacity, softens, reveal, keepsFileStyling
        }

        let look: SubtitleLook

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func value<T: Decodable>(_ key: CodingKeys) -> T? { try? c.decodeIfPresent(T.self, forKey: key) }
            /// `AppleTV` there is `appleTV` here.
            func named<T: RawRepresentable<String>>(_ key: CodingKeys) -> T? {
                value(key).flatMap { (name: String) in T(rawValue: name.prefix(1).lowercased() + name.dropFirst()) }
            }
            var look = SubtitleLook(preset: named(.preset) ?? .blend)
            look.font = named(.font) ?? look.font
            look.isBold = value(.bold) ?? look.isBold
            look.size = value(.size).map { SubtitleLook.nearest($0, in: SubtitleLook.sizes) } ?? look.size
            look.colour = named(.colour) ?? look.colour
            look.opacity = value(.opacity).map { SubtitleLook.nearest($0, in: SubtitleLook.opacities) } ?? look.opacity
            look.edge = named(.edge) ?? look.edge
            if let box: Bool = value(.box) { look.background = box ? .lineBox : .none }
            look.backgroundOpacity = value(.boxOpacity).map { SubtitleLook.nearest($0, in: SubtitleLook.opacities) } ?? look.backgroundOpacity
            look.blendsWithVideo = value(.softens) ?? look.blendsWithVideo
            look.reveal = named(.reveal) ?? look.reveal
            look.keepsFileStyling = value(.keepsFileStyling) ?? look.keepsFileStyling
            self.look = look
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(preset, forKey: .preset)
        try c.encodeIfPresent(savedPreset, forKey: .savedPreset)
        try c.encode(font, forKey: .font)
        try c.encode(isBold, forKey: .isBold)
        try c.encode(size, forKey: .size)
        try c.encode(colour, forKey: .colour)
        try c.encode(opacity, forKey: .opacity)
        try c.encode(edge, forKey: .edge)
        try c.encode(edgeWidth, forKey: .edgeWidth)
        try c.encode(background, forKey: .background)
        try c.encode(backgroundColour, forKey: .backgroundColour)
        try c.encode(backgroundOpacity, forKey: .backgroundOpacity)
        try c.encode(cornerRadius, forKey: .cornerRadius)
        try c.encode(padding, forKey: .padding)
        try c.encode(anchor, forKey: .anchor)
        try c.encode(edgeDistance, forKey: .edgeDistance)
        try c.encode(lineSpacing, forKey: .lineSpacing)
        try c.encode(blendsWithVideo, forKey: .blendsWithVideo)
        try c.encode(reveal, forKey: .reveal)
        try c.encode(keepsFileStyling, forKey: .keepsFileStyling)
    }

    private enum CodingKeys: String, CodingKey {
        case preset, savedPreset, font, isBold, size, colour, opacity, edge, edgeWidth, background, backgroundColour, backgroundOpacity
        case cornerRadius, padding, anchor, edgeDistance, lineSpacing, blendsWithVideo, reveal
        // `keepsFileStyling` was written while keeping was the default, so what it holds is no one's choice.
        case keepsFileStyling = "fileStyling"
    }
}

// MARK: - Words

extension SubtitleLook.Preset {
    public var title: String {
        switch self {
        case .blend: "Blend with Video"
        case .appleTV: "Apple TV"
        case .classic: "Classic"
        case .netflix: "Netflix"
        case .outline: "Outline"
        case .largePrint: "Large Print"
        case .highContrast: "High Contrast"
        case .marquee: "Marquee"
        }
    }
}

extension SubtitleLook.Font {
    public var title: String {
        switch self {
        case .standard: "System"
        case .serif: "Serif"
        case .mono: "Monospaced"
        case .legible: "Atkinson Hyperlegible"
        case .rounded: "Rounded"
        case .avenirNext: "Avenir Next"
        }
    }
}

extension SubtitleLook.TextColour {
    public var title: String {
        switch self {
        case .white: "White"
        case .softWhite: "Soft White"
        case .yellow: "Yellow"
        case .cyan: "Cyan"
        case .green: "Green"
        case .pink: "Pink"
        }
    }
}

extension SubtitleLook.Edge {
    public var title: String {
        switch self {
        case .none: "None"
        case .outline: "Outline"
        case .dropShadow: "Drop Shadow"
        case .raised: "Raised"
        case .depressed: "Depressed"
        case .softShadow: "Soft Shadow"
        }
    }
}

extension SubtitleLook.Background {
    public var title: String {
        switch self {
        case .none: "None"
        case .lineBox: "Line Box"
        case .window: "Window"
        }
    }
}

extension SubtitleLook.BoxColour {
    public var title: String {
        switch self {
        case .black: "Black"
        case .plum: "Plum"
        case .slate: "Slate"
        case .brown: "Brown"
        }
    }
}

extension SubtitleLook.Anchor {
    public var title: String { self == .bottom ? "Bottom" : "Top" }
}

extension SubtitleLook.Reveal {
    public var title: String {
        switch self {
        case .off: "Off"
        case .word: "Word by Word"
        case .line: "Line by Line"
        }
    }
}
