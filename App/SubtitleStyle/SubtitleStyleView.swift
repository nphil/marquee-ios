import MarqueeCore
import SwiftUI

/// Subtitle Style (DESIGN §8.7): the profile's presets and the built-in ones as live samples, then every
/// setting of the look. The same page in Settings, where a sample picture stands above it, and in the player,
/// where the playing picture is the sample.
struct SubtitleStyleView: View {
    @State private var editor: SubtitleStyleEditor
    @Environment(\.theme) private var theme

    init(place: SubtitleStyleEditor.Place) {
        _editor = State(initialValue: SubtitleStyleEditor(place: place))
    }

    var body: some View {
        SubtitleStylePage(title: "Subtitle Style", editor: editor) { naming in
            ScrollViewReader { proxy in
                List {
                    SubtitlePresetShelves(naming: naming)
                    SubtitleTextRows(editor: editor)
                    SubtitleMoreRows(editor: editor)
                }
                .themedList(theme, onCanvas: false)
                .accessibilityIdentifier("style.list")
                .onChange(of: editor.saves) { withAnimation { proxy.scrollTo(SubtitlePresetShelves.own, anchor: .bottom) } }
            }
        }
    }
}

/// What the pages of one open Subtitle Style share.
@MainActor @Observable
final class SubtitleStyleEditor {
    enum Place { case settings, player }

    let place: Place
    /// What the sample picture in Settings shows.
    var sample = SubtitleSample.accents
    var scene = SubtitleScene.daylight
    /// Counts the presets saved, to show each new one among the others.
    var saves = 0
    /// Undo stands at the foot of these pages, over the sheet they are on.
    let toasts = ToastCenter()

    init(place: Place) { self.place = place }
}

/// A page of settings, with what can be saved at its foot. The foot is a bar's place, so nothing in the list
/// moves when it comes.
struct SubtitleStylePage<Content: View>: View {
    let title: String
    let editor: SubtitleStyleEditor
    @ViewBuilder let content: (Binding<SubtitleNaming?>) -> Content
    @State private var naming: SubtitleNaming?

    var body: some View {
        SubtitleStyleFrame(editor: editor) {
            content($naming)
                .safeAreaInset(edge: .bottom, spacing: 0) { SubtitleStyleBar(naming: $naming) }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $naming) { SubtitlePresetNamePage(naming: $0, editor: editor) }
        .environment(editor.toasts)
    }
}

/// In Settings the sample picture stays in view, above the page or beside it on a phone on its side.
struct SubtitleStyleFrame<Content: View>: View {
    let editor: SubtitleStyleEditor
    @ViewBuilder let content: Content
    @Environment(\.theme) private var theme
    @Environment(\.verticalSizeClass) private var height

    var body: some View {
        let isSideways = height == .compact
        let layout = isSideways ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        layout {
            if editor.place == .settings {
                SubtitlePreview(editor: editor)
                    .padding(.horizontal, Space.inset)
                    .padding(.vertical, Space.s2)
                    .containerRelativeFrame(.horizontal) { width, _ in isSideways ? width * 0.45 : width }
            }
            content
        }
        .background { (editor.place == .settings ? theme.canvas : theme.sheet).ignoresSafeArea() }
    }
}

/// A 16:9 picture; subtitle dimensions scale against its actual height, as in the player. A tap shows the next
/// sample.
private struct SubtitlePreview: View {
    let editor: SubtitleStyleEditor
    @Environment(AppSession.self) private var session

    var body: some View {
        let look = session.settings.subtitleStyle
        let sample = editor.sample
        GeometryReader { proxy in
            let pictureHeight = proxy.size.height
            VStack(spacing: 0) {
                if look.anchor == .bottom { Spacer(minLength: 0) }
                SubtitleLine(text: sample.text, look: look, pictureHeight: pictureHeight)
                if look.anchor == .top { Spacer(minLength: 0) }
            }
            .padding(.horizontal, proxy.size.width * 0.06)
            .padding(.vertical, CGFloat(look.edgeDistance) * pictureHeight / 1080)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Text("Sample \(sample.number) of \(SubtitleSample.allCases.count) · \(sample.title)")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, Space.s2)
                .padding(.vertical, Space.s1)
                .background(.black.opacity(0.5), in: Capsule())
                .padding(Space.s2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: look.anchor == .top ? .bottomLeading : .topLeading)
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .background(editor.scene.picture)
        .clipShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { editor.sample = sample.next }
        .accessibilityHidden(true)
    }
}
