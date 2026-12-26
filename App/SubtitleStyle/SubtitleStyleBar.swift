import MarqueeCore
import SwiftUI

/// The foot of a style page: Undo for the last change to a preset, else saving the look when no preset has it.
struct SubtitleStyleBar: View {
    @Binding var naming: SubtitleNaming?
    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let style = session.subtitles
        ZStack(alignment: .bottom) {
            if toasts.current != nil {
                ToastOverlay()
            } else if case .changed(let preset) = style.selection {
                SubtitleSaveBar {
                    SubtitleChangedButtons(name: preset.name, savesNew: style.offersSave) {
                        SubtitlePresetActions(session: session, toasts: toasts).update(preset)
                    } saveNew: {
                        naming = .new(style.suggestedName)
                    }
                }
            } else if style.offersSave {
                SubtitleSaveBar {
                    Button { naming = .new(style.suggestedName) } label: {
                        Text("Save as Preset").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.pill)
                    .accessibilityIdentifier("style.save")
                }
            }
        }
        .frame(maxWidth: .infinity)
        .animation(reduceMotion ? .linear(duration: 0.12) : .easeOut(duration: 0.2), value: style.offersSave)
    }
}

/// The band the buttons stand on, so the list passes under it.
private struct SubtitleSaveBar<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.theme) private var theme

    var body: some View {
        content
            .padding(.horizontal, Space.inset)
            .padding(.vertical, Space.s2)
            .frame(maxWidth: .infinity)
            .background { theme.roles.sheet.over(theme.roles.canvas).color.ignoresSafeArea(edges: [.bottom, .horizontal]) }
            .overlay(alignment: .top) { theme.edge.frame(height: 1).ignoresSafeArea(edges: .horizontal) }
            .transition(.opacity)
    }
}

/// Update and Save as New side by side, or one above the other when a long name or large text needs the width.
private struct SubtitleChangedButtons: View {
    let name: String
    let savesNew: Bool
    let update: () -> Void
    let saveNew: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.s2) { buttons(oneLine: true) }
            VStack(spacing: Space.s2) { buttons(oneLine: false) }
        }
    }

    @ViewBuilder
    private func buttons(oneLine: Bool) -> some View {
        Button(action: update) {
            Text("Update “\(name)”")
                .fixedSize(horizontal: oneLine, vertical: !oneLine)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.pill)
        .accessibilityIdentifier("style.update")
        if savesNew {
            Button(action: saveNew) {
                Text("Save as New")
                    .fixedSize(horizontal: oneLine, vertical: !oneLine)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(QuietPillStyle())
            .accessibilityIdentifier("style.saveNew")
        }
    }
}

/// The second choice beside a pill, on the raised control fill the round buttons have.
private struct QuietPillStyle: ButtonStyle {
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .textRole(.headline)
            .foregroundStyle(theme.ink)
            .padding(.horizontal, Space.s5)
            .padding(.vertical, Space.s2)
            .frame(minHeight: Size.target)
            .background(theme.glassRaised, in: Capsule())
            .overlay(Capsule().strokeBorder(theme.edge, lineWidth: 1))
            .contentShape(Capsule())
            .pressed(configuration.isPressed, in: Capsule())
    }
}
