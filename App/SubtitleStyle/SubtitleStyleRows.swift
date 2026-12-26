import MarqueeCore
import SwiftUI

/// The letters: font, size, colour and weight.
struct SubtitleTextRows: View {
    let editor: SubtitleStyleEditor
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme

    var body: some View {
        @Bindable var session = session
        Section("Text") {
            NavigationLink {
                SubtitleFontPage(editor: editor)
            } label: {
                LabeledContent("Font", value: session.settings.subtitleStyle.font.title)
            }
            .accessibilityIdentifier("style.font")
            StylePicker("Size", "size", $session.settings.subtitleStyle.size, SubtitleLook.sizes, StyleValue.percent)
            StylePicker("Colour", "colour", $session.settings.subtitleStyle.colour, SubtitleLook.TextColour.allCases, \.title)
            Toggle("Bold", isOn: $session.settings.subtitleStyle.isBold)
                .tint(theme.accent)
                .accessibilityIdentifier("style.bold")
        }
        .listRowBackground(theme.sheet)
    }
}

/// The pages with the rest of the look, and the way back to the preset it started from.
struct SubtitleMoreRows: View {
    let editor: SubtitleStyleEditor
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme

    var body: some View {
        Section {
            NavigationLink("Background & Outline") { SubtitleBackgroundPage(editor: editor) }
                .accessibilityIdentifier("style.backgroundOptions")
            NavigationLink("Position") { SubtitlePositionPage(editor: editor) }
                .accessibilityIdentifier("style.positionOptions")
            NavigationLink("More Options") { SubtitleMorePage(editor: editor) }
                .accessibilityIdentifier("style.moreOptions")
            if editor.place == .settings {
                NavigationLink("Preview Options") { SubtitlePreviewPage(editor: editor) }
                    .accessibilityIdentifier("style.previewOptions")
            }
            if let title = session.subtitles.resetTitle {
                Button("Reset to \(title)") { session.subtitles.reset() }
                    .foregroundStyle(theme.accentText)
                    .accessibilityIdentifier("style.reset")
            }
        }
        .listRowBackground(theme.sheet)
    }
}

private struct SubtitleFontPage: View {
    let editor: SubtitleStyleEditor
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme

    var body: some View {
        SubtitleStylePage(title: "Font", editor: editor) { _ in
            List(SubtitleLook.Font.allCases, id: \.self) { font in
                Button {
                    session.settings.subtitleStyle.font = font
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: Space.s1) {
                            Text(font.title).foregroundStyle(theme.ink)
                            Text("The quick brown fox 123")
                                .font(Font(SubtitleFont.uiFont(font, size: 17, bold: false)))
                                .foregroundStyle(theme.ink2)
                        }
                        Spacer()
                        if session.settings.subtitleStyle.font == font {
                            Image(systemName: "checkmark").foregroundStyle(theme.accent)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityAddTraits(session.settings.subtitleStyle.font == font ? .isSelected : [])
                .listRowBackground(theme.sheet)
            }
            .themedList(theme, onCanvas: false)
        }
    }
}

private struct SubtitleBackgroundPage: View {
    let editor: SubtitleStyleEditor
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme

    var body: some View {
        @Bindable var session = session
        let look = session.settings.subtitleStyle
        SubtitleStylePage(title: "Background & Outline", editor: editor) { _ in
            List {
                Section("Outline") {
                    StylePicker("Edge Style", "edge", $session.settings.subtitleStyle.edge, SubtitleLook.Edge.allCases, \.title)
                    if look.edge != .none {
                        StylePicker("Edge Width", "edgeWidth", $session.settings.subtitleStyle.edgeWidth, SubtitleLook.edgeWidths, StyleValue.pixels)
                    }
                }
                .listRowBackground(theme.sheet)
                Section("Background") {
                    StylePicker("Background", "background", $session.settings.subtitleStyle.background, SubtitleLook.Background.allCases, \.title)
                    if look.background != .none {
                        StylePicker("Colour", "backgroundColour", $session.settings.subtitleStyle.backgroundColour, SubtitleLook.BoxColour.allCases, \.title)
                        StylePicker("Opacity", "backgroundOpacity", $session.settings.subtitleStyle.backgroundOpacity, SubtitleLook.opacities, StyleValue.percent)
                        StylePicker("Rounded Corners", "corners", $session.settings.subtitleStyle.cornerRadius, SubtitleLook.cornerRadii) {
                            $0 == 0 ? "Square" : StyleValue.pixels($0)
                        }
                        StylePicker("Padding", "padding", $session.settings.subtitleStyle.padding, SubtitleLook.paddings, StyleValue.pixels)
                    }
                }
                .listRowBackground(theme.sheet)
            }
            .themedList(theme, onCanvas: false)
        }
    }
}

private struct SubtitlePositionPage: View {
    let editor: SubtitleStyleEditor
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme

    var body: some View {
        @Bindable var session = session
        SubtitleStylePage(title: "Position", editor: editor) { _ in
            List {
                Section {
                    StylePicker("Position", "position", $session.settings.subtitleStyle.anchor, SubtitleLook.Anchor.allCases, \.title)
                    StylePicker("Edge Distance", "distance", $session.settings.subtitleStyle.edgeDistance, SubtitleLook.edgeDistances, StyleValue.pixels)
                    StylePicker("Line Spacing", "lineSpacing", $session.settings.subtitleStyle.lineSpacing, SubtitleLook.lineSpacings, StyleValue.percent)
                } footer: {
                    Text("Distances are pixels of a 1080-line picture and scale with the video’s height.")
                        .foregroundStyle(theme.ink2)
                }
                .listRowBackground(theme.sheet)
            }
            .themedList(theme, onCanvas: false)
        }
    }
}

private struct SubtitleMorePage: View {
    let editor: SubtitleStyleEditor
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme

    var body: some View {
        @Bindable var session = session
        SubtitleStylePage(title: "More Options", editor: editor) { _ in
            List {
                Section {
                    StylePicker("Opacity", "opacity", $session.settings.subtitleStyle.opacity, SubtitleLook.opacities, StyleValue.percent)
                    Toggle(isOn: $session.settings.subtitleStyle.blendsWithVideo) {
                        Text("Soften Brightness")
                        Text("Keeps the text just under full brightness")
                    }
                    .tint(theme.accent)
                    .accessibilityIdentifier("style.blend")
                    StylePicker("Reveal as Spoken", "reveal", $session.settings.subtitleStyle.reveal, SubtitleLook.Reveal.allCases, \.title)
                    StylePicker("File Styling", "fileStyling", $session.settings.subtitleStyle.keepsFileStyling, [true, false]) { $0 ? "Keep" : "My Look" }
                } footer: {
                    Text("Keep uses a styled file’s own colours. My Look uses the colours selected here; meaningful italics and bold remain.")
                        .foregroundStyle(theme.ink2)
                }
                .listRowBackground(theme.sheet)
            }
            .themedList(theme, onCanvas: false)
        }
    }
}

private struct SubtitlePreviewPage: View {
    @Bindable var editor: SubtitleStyleEditor
    @Environment(\.theme) private var theme

    var body: some View {
        SubtitleStylePage(title: "Preview Options", editor: editor) { _ in
            List {
                Section {
                    StylePicker("Sample Text", "sample", $editor.sample, SubtitleSample.allCases, \.title)
                    StylePicker("Sample Scene", "scene", $editor.scene, SubtitleScene.allCases, \.title)
                }
                .listRowBackground(theme.sheet)
            }
            .themedList(theme, onCanvas: false)
        }
    }
}

/// One setting of the look and its values.
private struct StylePicker<Value: Hashable>: View {
    let title: String
    let id: String
    @Binding var selection: Value
    let values: [Value]
    let label: (Value) -> String

    init(_ title: String, _ id: String, _ selection: Binding<Value>, _ values: [Value], _ label: @escaping (Value) -> String) {
        self.title = title
        self.id = id
        _selection = selection
        self.values = values
        self.label = label
    }

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(values, id: \.self) { value in Text(label(value)).tag(value) }
        }
        .accessibilityIdentifier("style.\(id)")
    }
}

private enum StyleValue {
    static func percent(_ value: Int) -> String { "\(value)%" }
    static func pixels(_ value: Int) -> String { "\(value) px" }
}
