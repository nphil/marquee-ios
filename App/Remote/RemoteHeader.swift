import LumaRemoteCore
import LumaRemoteKit
import MarqueeCore
import SwiftUI

/// The face's header band: the TV and its state, which open the TV list, then Power, Arrange and Close.
struct RemoteHeader: View {
    let width: CGFloat

    @Environment(AppSession.self) private var session
    @Environment(RemoteStage.self) private var stage
    @Environment(RemoteModel.self) private var model
    @Environment(\.theme) private var theme

    /// Below this width the TV's name leaves the header and only its state stays.
    private static let nameMinWidth: CGFloat = 300

    /// The room a header button's hit area keeps beyond its drawn circle.
    private static let hitSlack = (HeaderButton.hit - HeaderButton.disc) / 2

    var body: some View {
        HStack(spacing: 0) {
            tvButton
            HeaderButton(
                symbol: "power", label: model.connection == .connected ? "Power" : "Wake the TV",
                look: model.connection == .connected && model.state.power == .on ? .tinted : .raised
            ) {
                model.power()
            }
            .disabled(model.current == nil)
            .accessibilityIdentifier("remote.power")
            // Without a TV there is nothing to arrange.
            if model.current != nil {
                HeaderButton(symbol: "slider.horizontal.3", label: "Arrange") {
                    model.feedback.click()
                    stage.editing = true
                }
                .accessibilityIdentifier("remote.arrange")
            }
            HeaderButton(symbol: "xmark.circle.fill", label: "Close remote", look: .bare) {
                session.remote.dismiss()
            }
            .accessibilityIdentifier("remote.close")
        }
        // The drawn circles, not their hit areas, sit on the card's inset.
        .padding(.leading, RemoteMetrics.inset)
        .padding(.trailing, RemoteMetrics.inset - Self.hitSlack)
        .frame(width: width, height: RemoteMetrics.header)
    }

    private var tvButton: some View {
        Button {
            stage.path.append(.tvs)
        } label: {
            HStack(spacing: Space.s2) {
                Circle()
                    .fill(model.panelStatusColour(theme))
                    .frame(width: Space.s2, height: Space.s2)
                VStack(alignment: .leading, spacing: 0) {
                    if width >= Self.nameMinWidth, let tv = model.current {
                        Text(tv.name)
                            .font(.headline)
                            .foregroundStyle(theme.ink)
                    }
                    Text(model.panelStatus)
                        .font(.footnote)
                        .foregroundStyle(theme.ink2)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: HeaderButton.hit, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Choose a TV")
        .accessibilityIdentifier("remote.tvpicker")
    }
}

/// A small round header button: a 32 pt circle in a 44 pt hit area. `tinted` colours the glyph with the accent
/// for a state that is on, `accent` fills the circle for the one action that finishes a task, and `bare` is the
/// standard dismiss glyph without a circle of its own.
struct HeaderButton: View {
    enum Look { case raised, tinted, accent, bare }

    static let disc: CGFloat = 32
    static let hit: CGFloat = 44

    let symbol: String
    let label: String
    var look = Look.raised
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        .buttonStyle(HeaderButtonStyle(look: look))
        .accessibilityLabel(Text(label))
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: symbol) }
    }
}

private struct HeaderButtonStyle: ButtonStyle {
    let look: HeaderButton.Look

    func makeBody(configuration: Configuration) -> some View {
        HeaderButtonLabel(configuration: configuration, look: look)
    }
}

private struct HeaderButtonLabel: View {
    let configuration: ButtonStyleConfiguration
    let look: HeaderButton.Look

    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let disc = HeaderButton.disc
        configuration.label
            .font(.system(size: look == .bare ? disc - 4 : 15, weight: .semibold))
            .symbolRenderingMode(look == .bare ? .hierarchical : .monochrome)
            .foregroundStyle(ink)
            .frame(width: disc, height: disc)
            .background(fill, in: Circle())
            .frame(width: HeaderButton.hit, height: HeaderButton.hit)
            .contentShape(Circle())
            .opacity(isEnabled ? 1 : 0.5)
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.easeOut(duration: 0.09), value: configuration.isPressed)
    }

    private var ink: Color {
        switch look {
        case .raised: theme.ink
        case .tinted: theme.accentText
        case .accent: theme.accentInk
        case .bare: theme.ink3
        }
    }

    private var fill: Color {
        switch look {
        case .raised, .tinted: theme.glassRaised
        case .accent: theme.accent
        case .bare: .clear
        }
    }
}
