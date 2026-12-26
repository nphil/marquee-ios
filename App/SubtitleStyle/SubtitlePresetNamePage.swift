import MarqueeCore
import SwiftUI

/// What the name page is open for: a new preset, with a suggested name, or another name for one.
enum SubtitleNaming: Hashable, Identifiable {
    case new(String)
    case rename(id: String, name: String)

    static func rename(_ preset: SubtitlePreset) -> SubtitleNaming { .rename(id: preset.id, name: preset.name) }

    var id: Self { self }

    var name: String {
        switch self {
        case .new(let name), .rename(_, let name): name
        }
    }

    var renames: String? {
        if case .rename(let id, _) = self { id } else { nil }
    }
}

/// Names a preset. A name that is taken offers to replace that preset, and with every place taken the page lists
/// them to choose the one to replace.
struct SubtitlePresetNamePage: View {
    let naming: SubtitleNaming
    let editor: SubtitleStyleEditor
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    /// The preset picked to give up its place.
    @State private var replaced: String?
    @FocusState private var isTyping: Bool

    init(naming: SubtitleNaming, editor: SubtitleStyleEditor) {
        self.naming = naming
        self.editor = editor
        _name = State(initialValue: naming.name)
    }

    var body: some View {
        let presets = session.subtitles.presets
        let problem = presets.problem(with: name, for: naming.renames ?? replaced)
        SubtitleStyleFrame(editor: editor) {
            List {
                Section {
                    TextField("Name", text: $name)
                        .focused($isTyping)
                        .submitLabel(.done)
                        .onSubmit { finish(problem) }
                        .accessibilityIdentifier("style.name")
                } footer: {
                    Text(problem?.message ?? " ")
                        .foregroundStyle(theme.ink2)
                        .accessibilityIdentifier("style.name.message")
                }
                .listRowBackground(theme.sheet)
                if naming.renames == nil, presets.isFull {
                    SubtitleReplaceChoices(presets: presets.all, chosen: $replaced)
                }
            }
            .themedList(theme, onCanvas: false)
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle(naming.renames == nil ? "Save Preset" : "Rename Preset")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(action(problem) ?? "Save") { finish(problem) }
                    .disabled(action(problem) == nil)
                    .accessibilityIdentifier("style.name.save")
            }
        }
        .onAppear { isTyping = !(naming.renames == nil && presets.isFull) }
    }

    /// The button's word, or nil while the name cannot be used.
    private func action(_ problem: SubtitlePresets.Problem?) -> String? {
        switch problem {
        case nil: replaced == nil ? "Save" : "Replace"
        case .taken?: naming.renames == nil ? "Replace" : nil
        default: nil
        }
    }

    private func finish(_ problem: SubtitlePresets.Problem?) {
        guard action(problem) != nil else { return }
        if let id = naming.renames {
            try? session.subtitles.presets.rename(id, to: name)
        } else {
            var target = replaced
            if case .taken(let id, _)? = problem { target = id }
            if let target, let old = session.subtitles.presets[target] {
                SubtitlePresetActions(session: session, toasts: editor.toasts).change("Replaced “\(old.name)”") { style in
                    try? style.save(as: name, replacing: target)
                }
            } else {
                try? session.subtitles.save(as: name)
            }
            editor.saves += 1
        }
        dismiss()
    }
}

/// Every place is taken: the presets, one of which gives up its place.
private struct SubtitleReplaceChoices: View {
    let presets: [SubtitlePreset]
    @Binding var chosen: String?
    @Environment(\.theme) private var theme

    var body: some View {
        Section("Replace") {
            ForEach(presets) { preset in
                Button { chosen = preset.id } label: {
                    HStack {
                        Text(preset.name).foregroundStyle(theme.ink)
                        Spacer()
                        if chosen == preset.id {
                            Image(systemName: "checkmark").foregroundStyle(theme.accent)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityAddTraits(chosen == preset.id ? .isSelected : [])
                .accessibilityIdentifier("style.replace")
            }
        }
        .listRowBackground(theme.sheet)
    }
}
