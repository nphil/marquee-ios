import MarqueeCore
import SwiftUI

/// The profile's own presets, newest first, and the built-in ones, each a small picture with its look on it.
struct SubtitlePresetShelves: View {
    @Binding var naming: SubtitleNaming?
    @Environment(AppSession.self) private var session

    /// The title and the id of the shelf with the profile's own.
    static let own = "Your Presets"

    var body: some View {
        let style = session.subtitles
        if !style.presets.all.isEmpty {
            shelf(Self.own, selected: savedID(style.selection)) {
                ForEach(style.presets.all) { preset in
                    SavedPresetTile(preset: preset, selection: style.selection, naming: $naming)
                        .id(preset.id)
                }
            }
        }
        shelf(style.presets.all.isEmpty ? "Presets" : "Built In", selected: builtInID(style.selection)) {
            ForEach(SubtitleLook.Preset.allCases, id: \.rawValue) { preset in
                SubtitlePresetTile(
                    name: preset.title, look: SubtitleLook(preset: preset), isSelected: style.selection == .builtIn(preset)
                ) {
                    session.subtitles.apply(preset)
                } actions: {
                } more: {
                }
                .accessibilityIdentifier("style.preset.\(preset.rawValue)")
            }
        }
    }

    private func shelf<Tiles: View>(_ title: String, selected: String?, @ViewBuilder tiles: @escaping () -> Tiles) -> some View {
        Section {
            SubtitlePresetShelf(selected: selected, tiles: tiles)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .id(title)
        } header: {
            Text(title).padding(.horizontal, Space.inset)
        }
        // The tiles run to the edge of the page, so none is cut short of it.
        .listSectionMargins(.horizontal, 0)
        .listSectionSeparator(.hidden)
    }

    private func savedID(_ selection: SubtitleStyle.Selection) -> String? {
        switch selection {
        case .saved(let preset), .changed(let preset): preset.id
        case .builtIn, .custom: nil
        }
    }

    private func builtInID(_ selection: SubtitleStyle.Selection) -> String? {
        if case .builtIn(let preset) = selection { preset.rawValue } else { nil }
    }
}

/// One row of tiles that scrolls sideways and opens with the chosen one in view.
private struct SubtitlePresetShelf<Tiles: View>: View {
    let selected: String?
    @ViewBuilder let tiles: () -> Tiles

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: Space.s2, content: tiles)
            }
            .contentMargins(.horizontal, Space.inset, for: .scrollContent)
            .scrollIndicators(.hidden)
            .onAppear { if let selected { proxy.scrollTo(selected, anchor: .center) } }
            .onChange(of: selected) { _, selected in
                if let selected { withAnimation(.smooth(duration: 0.3)) { proxy.scrollTo(selected) } }
            }
        }
    }
}

/// One of the profile's presets, with its actions on a press and hold and behind the button beside its name.
private struct SavedPresetTile: View {
    let preset: SubtitlePreset
    let selection: SubtitleStyle.Selection
    @Binding var naming: SubtitleNaming?
    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.theme) private var theme
    @ScaledMetric(relativeTo: .caption) private var nameLine: CGFloat = 16

    var body: some View {
        SubtitlePresetTile(name: preset.name, look: preset.look, isSelected: isSelected, isChanged: selection == .changed(preset)) {
            session.subtitles.apply(preset.id)
        } actions: {
            actions
        } more: {
            Menu {
                actions
            } label: {
                Image(systemName: "ellipsis")
                    .textRole(.headline)
                    .foregroundStyle(theme.ink2)
                    .frame(width: Size.target, height: Size.target)
                    .contentShape(Rectangle())
            }
            // On the line of the name, which is shorter than the button.
            .padding(.top, Space.s2 + (nameLine - Size.target) / 2)
            .accessibilityLabel("Options for \(preset.name)")
            .accessibilityIdentifier("style.saved.more")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("style.saved")
    }

    private var isSelected: Bool {
        selection == .saved(preset) || selection == .changed(preset)
    }

    @ViewBuilder
    private var actions: some View {
        Button("Rename", systemImage: "pencil") { naming = .rename(preset) }
        Button("Update with Current Look", systemImage: "arrow.triangle.2.circlepath") {
            SubtitlePresetActions(session: session, toasts: toasts).update(preset)
        }
        .disabled(selection == .saved(preset))
        Button("Delete", systemImage: "trash", role: .destructive) {
            SubtitlePresetActions(session: session, toasts: toasts).delete(preset)
        }
    }
}

/// The changes to a saved preset that can be taken back: Undo puts the presets back as they were, and leaves the
/// look on screen alone.
@MainActor
struct SubtitlePresetActions {
    let session: AppSession
    let toasts: ToastCenter

    func update(_ preset: SubtitlePreset) {
        change("Updated “\(preset.name)”") { $0.update(preset.id) }
    }

    func delete(_ preset: SubtitlePreset) {
        change("Deleted “\(preset.name)”") { $0.presets.delete(preset.id) }
    }

    func change(_ message: String, _ change: (inout SubtitleStyle) -> Void) {
        let before = session.subtitles.presets
        change(&session.subtitles)
        toasts.show(message, undo: { [session] in session.subtitles.presets = before })
    }
}

/// A preset as a picture 16 by 9 with a word in its look, and its name under it. The chosen one has the ring and
/// check a theme tile has.
struct SubtitlePresetTile<Actions: View, More: View>: View {
    let name: String
    let look: SubtitleLook
    let isSelected: Bool
    var isChanged = false
    let select: () -> Void
    @ViewBuilder let actions: Actions
    @ViewBuilder let more: More
    @Environment(\.theme) private var theme
    @ScaledMetric(relativeTo: .caption) private var badge: CGFloat = 24
    @ScaledMetric(relativeTo: .caption) private var width: CGFloat = 148

    private let ringOutset: CGFloat = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            button
                .buttonStyle(.plain)
                .accessibilityLabel(name)
                .accessibilityValue(isChanged ? "Changed" : "")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(name)
                        .foregroundStyle(isSelected ? theme.ink : theme.ink2)
                    if isChanged {
                        Text("Changed").foregroundStyle(theme.accentText)
                    }
                }
                .textRole(.caption)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, Space.s2)
                .contentShape(Rectangle())
                .onTapGesture(perform: select)
                .accessibilityHidden(true)
                more
            }
            .padding(.leading, ringOutset + Space.s1)
        }
        .frame(width: min(width, 260) + ringOutset * 2)
    }

    /// A menu that opens on a press and hold: a context menu in a list lifts the whole shelf instead of the tile.
    @ViewBuilder
    private var button: some View {
        if Actions.self == EmptyView.self {
            Button(action: select) { picture }
        } else {
            Menu { actions } label: { picture } primaryAction: { select() }
                .menuStyle(.button)
                .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: Radius.control + ringOutset, style: .continuous))
        }
    }

    private var picture: some View {
        SubtitlePresetSample(look: look)
            .padding(ringOutset)
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: Radius.control + ringOutset, style: .continuous)
                        .strokeBorder(theme.focus, lineWidth: 3)
                }
            }
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(theme.focusInk)
                        .frame(width: badge, height: badge)
                        .background(theme.focus, in: Circle())
                        .padding(2)
                        .background(theme.canvas, in: Circle())
                        .offset(x: -Space.s2, y: Space.s2)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
    }
}

/// One word in the look. Drawn as on a picture 260 pt high and cut to the tile, so a tile reads and Large Print
/// still looks larger than the rest.
private struct SubtitlePresetSample: View {
    let look: SubtitleLook

    var body: some View {
        SubtitleLine(text: "Hello", look: look, pictureHeight: 260)
            .fixedSize()
            .padding(.vertical, Space.s2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: look.anchor == .top ? .top : .bottom)
            .aspectRatio(16 / 9, contentMode: .fit)
            .background(SubtitleScene.presets)
            .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .environment(\.layoutDirection, .leftToRight)
    }
}
