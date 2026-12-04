import MarqueeCore
import SwiftUI
import UIKit

extension Theme {
    /// The remote's own fill: the opaque sheet colour over the canvas (DESIGN §6, L4). The Home button and the
    /// panel that grows out of it share it, so the one becomes the other without a change of colour.
    var remotePanel: Color { roles.sheet.over(roles.canvas).color }
}

/// The LumaTV remote's panel, floating over the tabs: it grows out of the Home button, or from above the tab
/// bar when the Mini Bar opened it. The player's cover and the sheets stay above it.
struct FloatingRemote: View {
    @Environment(AppSession.self) private var session

    var body: some View {
        if session.remote.isEnabled { RemoteHost() }
    }
}

/// Owns the transient state and the keyboard's place, and gives the layer the window's size.
private struct RemoteHost: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage = RemoteStage()
    @State private var keyboardTop: CGFloat?

    var body: some View {
        GeometryReader { proxy in
            RemoteLayer(size: proxy.size, keyboardTop: keyboardTop)
        }
        .ignoresSafeArea()
        .environment(stage)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            withAnimation(Motion.spring(reduceMotion: reduceMotion)) { keyboardTop = frame.minY }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            withAnimation(Motion.spring(reduceMotion: reduceMotion)) { keyboardTop = nil }
        }
    }
}

/// Places the panel and grows it from the Home button, or from a point above the tab bar when the Mini Bar or a
/// pairing link opened it.
private struct RemoteLayer: View {
    let size: CGSize
    let keyboardTop: CGFloat?

    @Environment(AppSession.self) private var session
    @Environment(RemoteStage.self) private var stage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let remote = session.remote
        // The window's own insets: a SwiftUI proxy's bottom one grows with the keyboard.
        let insets = GlassesCenter.phoneScene()?.keyWindow?.safeAreaInsets ?? .zero
        let space = RemoteSpace(
            size: size, top: insets.top, leading: insets.left, bottom: insets.bottom, trailing: insets.right,
            keyboardTop: keyboardTop
        )
        let button = remote.origin.flatMap { $0.isEmpty ? nil : $0 }
        let panel = stage.live == nil ? RemoteStage.openingPanel(remote, in: space) : stage.panel(in: space)
        ZStack(alignment: .topLeading) {
            // Drawn from the remote's own flag, and grown by a transition. A flag of this view's, set when the
            // remote's changed, left the first open after a launch on an iPhone18,1 (iOS 27.0.1) with nothing
            // drawn, as view state and as the stage's, and with no way to close it.
            if remote.isPresented {
                RemotePanel(size: panel.size)
                    .onAppear { opened(space, panel) }
                    .onDisappear { closed() }
                    .transition(RemoteGrow())
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .environment(\.remoteGrowth, RemoteGrowth(
            from: button ?? Self.point(in: space), to: panel, fromButton: button != nil, reduceMotion: reduceMotion
        ))
        .animation(Motion.spring(reduceMotion: reduceMotion), value: remote.isPresented)
        .onChange(of: space, initial: true) { _, space in stage.space = space }
        .onChange(of: stage.path.isEmpty) { _, atFace in
            if !atFace { stage.editing = false }
        }
    }

    /// Where a panel with no button to grow from starts: bottom centre of the safe area.
    private static func point(in space: RemoteSpace) -> CGRect {
        CGRect(
            x: space.safe.midX - Size.target / 2,
            y: space.safe.maxY - RemoteMetrics.margin - Size.target,
            width: Size.target, height: Size.target
        )
    }

    /// The panel came into the tree: it can be moved and resized from where it opened.
    private func opened(_ space: RemoteSpace, _ panel: CGRect) {
        stage.editing = false
        if stage.live == nil { stage.live = panel }
        Diag.event(.link, "remote.panel", [
            "window": "\(space.window.size)", "panel": "\(panel)", "origin": session.remote.origin.map { "\($0)" },
            "saved": session.remote.panel?.encoded,
        ])
    }

    /// The panel left the tree. One asked for again while it shrank keeps what it has.
    private func closed() {
        guard !session.remote.isPresented else { return }
        stage.editing = false
        stage.live = nil
        stage.path = []
    }
}

// MARK: - The button that becomes the panel

/// What the growth runs between. The layer hands it down the environment, so the transition follows a panel
/// that is moved, resized or refitted for the keyboard while it is open.
private struct RemoteGrowth: Equatable, Sendable {
    var from = CGRect.zero
    var to = CGRect.zero
    var fromButton = false
    var reduceMotion = false
}

private extension EnvironmentValues {
    @Entry var remoteGrowth: RemoteGrowth = RemoteGrowth()
}

/// The button before the panel is in and after it is out, the panel between.
private struct RemoteGrow: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content.modifier(RemoteGrown(grown: phase.isIdentity))
    }
}

private struct RemoteGrown: ViewModifier {
    let grown: Bool

    @Environment(\.remoteGrowth) private var growth

    func body(content: Content) -> some View {
        content
            .modifier(RemoteContainer(
                progress: grown || growth.reduceMotion ? 1 : 0, from: growth.from, to: growth.to, fromButton: growth.fromButton
            ))
            // Under Reduce Motion the panel fades in and out where it is, instead of growing.
            .opacity(grown || !growth.reduceMotion ? 1 : 0)
    }
}

/// One surface that is the button at 0 and the panel at 1, and everything between. Its rectangle and corners
/// move from the button's to the panel's; the glyph fades out as the panel's face fades in, laid out at its
/// full size under the surface's clip. Every value is an ordinary modifier parameter, so the animation that
/// changes `progress` also carries a panel that refits for the keyboard. A custom `Animatable` conformance
/// would cross into the main actor, which Swift 6 rejects.
private struct RemoteContainer: ViewModifier {
    let progress: CGFloat
    let from: CGRect
    let to: CGRect
    /// False when no button opened the panel: the surface then fades in as it grows.
    let fromButton: Bool

    @Environment(\.theme) private var theme

    /// Where in the growth the glyph is gone and the face begins to appear.
    private static let handover: CGFloat = 0.35

    func body(content: Content) -> some View {
        let t = min(max(progress, 0), 1)
        let rect = CGRect(
            x: from.minX + (to.minX - from.minX) * t, y: from.minY + (to.minY - from.minY) * t,
            width: from.width + (to.width - from.width) * t, height: from.height + (to.height - from.height) * t
        )
        let disc = min(from.width, from.height)
        let closed = disc / 2
        let open = min(Radius.sheet, min(to.width, to.height) / 2)
        let shape = RoundedRectangle(cornerRadius: closed + (open - closed) * t, style: .continuous)
        let reveal = min(max((t - Self.handover) / (1 - Self.handover), 0), 1)
        ZStack(alignment: .topLeading) {
            theme.remotePanel
            Image(systemName: "appletvremote.gen4.fill")
                // 40% of the disc, the player controls' glyph proportion.
                .font(.system(size: disc * Size.controlGlyph / Size.control, weight: .semibold))
                .foregroundStyle(theme.accentText)
                .frame(width: disc, height: disc)
                .opacity(fromButton ? 1 - min(t / Self.handover, 1) : 0)
            content
                .frame(width: to.width, height: to.height, alignment: .topLeading)
                .opacity(reveal)
                .offset(y: (1 - reveal) * Space.s2)
                .allowsHitTesting(reveal >= 1)
        }
        .frame(width: rect.width, height: rect.height, alignment: .topLeading)
        .clipShape(shape)
        .overlay {
            ZStack {
                shape.strokeBorder(theme.edgeRaised, lineWidth: 1).opacity(1 - t)
                shape.strokeBorder(theme.edge, lineWidth: 1).opacity(t)
            }
        }
        // Light themes' soft rest shadow (DESIGN §6). Dark themes separate by their edge alone.
        .shadow(color: theme.mode == .light ? theme.ink.opacity(0.08) : .clear, radius: 2, y: 2)
        .opacity(fromButton ? 1 : min(t / Self.handover, 1))
        .position(x: rect.midX, y: rect.midY)
    }
}
