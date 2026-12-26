import MarqueeCore
import SwiftUI

/// Text that tests a look: scripts with accents, ideographs and right-to-left writing, symbols, italics, and
/// a styled file's own colour.
enum SubtitleSample: CaseIterable {
    case accents, cjk, rtl, symbols, italics, styled

    var title: String {
        switch self {
        case .accents: "Accents"
        case .cjk: "CJK"
        case .rtl: "Arabic, Hebrew"
        case .symbols: "Symbols, Emoji"
        case .italics: "Italics"
        case .styled: "Styled File"
        }
    }

    var number: Int { (Self.allCases.firstIndex(of: self) ?? 0) + 1 }

    var next: SubtitleSample {
        let all = Self.allCases
        return all[((all.firstIndex(of: self) ?? 0) + 1) % all.count]
    }

    var text: AttributedString {
        switch self {
        case .accents:
            return AttributedString("Crème brûlée for the señor?\nNo, déjà vu: the naïve façade.")
        case .cjk:
            return AttributedString("明日は雨が降るでしょう。\n내일은 비가 올 거예요.")
        case .rtl:
            return AttributedString("مرحبًا، كيف حالك؟\nשלום, מה שלומך?")
        case .symbols:
            return AttributedString("♪ Rain on the window ♪\n[door creaks] 😮 3½ hours → 4")
        case .italics:
            var aside = AttributedString("Previously…")
            aside.inlinePresentationIntent = .emphasized
            var stress = AttributedString("never")
            stress.inlinePresentationIntent = .stronglyEmphasized
            return aside + AttributedString("\nShe said ") + stress + AttributedString(" again.")
        case .styled:
            var speaker = AttributedString("Mission control:")
            speaker[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = Color(red: 0.55, green: 0.85, blue: 1)
            speaker.inlinePresentationIntent = .emphasized
            return speaker + AttributedString("\nWe have liftoff.")
        }
    }
}

/// Pictures to judge a look against: a bright day, a dark night and white snow.
enum SubtitleScene: CaseIterable {
    case daylight, night, snow

    var title: String {
        switch self {
        case .daylight: "Daylight"
        case .night: "Night"
        case .snow: "Snow"
        }
    }

    /// Behind a preset's sample: neither bright nor dark, so light text, dark edges and boxes all show.
    static let presets = LinearGradient(
        colors: [Color(red: 0.24, green: 0.36, blue: 0.48), Color(red: 0.42, green: 0.36, blue: 0.38), Color(red: 0.2, green: 0.17, blue: 0.2)],
        startPoint: .top, endPoint: .bottom
    )

    var picture: LinearGradient {
        let stops: [Color] = switch self {
        case .daylight:
            [Color(red: 0.45, green: 0.68, blue: 0.92), Color(red: 0.86, green: 0.9, blue: 0.9), Color(red: 0.78, green: 0.7, blue: 0.5)]
        case .night:
            [Color(red: 0.02, green: 0.03, blue: 0.08), Color(red: 0.07, green: 0.09, blue: 0.2), Color(red: 0.16, green: 0.12, blue: 0.1)]
        case .snow:
            [Color(red: 0.86, green: 0.9, blue: 0.95), Color(white: 0.98), Color(red: 0.9, green: 0.92, blue: 0.95)]
        }
        return LinearGradient(colors: stops, startPoint: .top, endPoint: .bottom)
    }
}
