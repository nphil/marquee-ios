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
        // The layer is made for each opening and goes when the panel has shrunk away. One made at launch and
        // kept drew nothing on its first open on an iPhone18,1 (iOS 27.0.1), whether the panel came in by the
        // stage's flag, by view state or by the remote's own flag, and left the remote open with no way to
        // close it; a layer made after launch (the remote switched off and on in Settings) always drew.
        if session.remote.isEnabled, session.remote.isMounted { RemoteHost() }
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
    /// 0 is the button, 1 the open panel. Under Reduce Motion the panel fades in and out where it is instead.
    @State private var progress: CGFloat = 0

    var body: some View {
        let remote = session.remote
        // The window's own insets: a SwiftUI proxy's bottom one grows with the keyboard.
        let insets = GlassesCenter.phoneScene()?.keyWindow?.safeAreaInsets ?? .zero
        let space = RemoteSpace(
            size: size, top: insets.top, leading: insets.left, bottom: insets.bottom, trailing: insets.right,
            keyboardTop: keyboardTop
        )
        let panel = stage.live == nil ? RemoteStage.openingPanel(remote, in: space) : stage.panel(in: space)
        RemotePanel(size: panel.size)
            .modifier(RemoteContainer(
                progress: reduceMotion ? 1 : progress, from: remote.origin ?? Self.point(in: space), to: panel,
                fromButton: remote.origin != nil
            ))
            .opacity(reduceMotion ? progress : 1)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .onChange(of: space, initial: true) { _, space in stage.space = space }
            // The first frame is the button; the growth starts from it.
            .onAppear {
                if stage.live == nil { stage.live = panel }
                Diag.event(.link, "remote.panel", [
                    "window": "\(space.window.size)", "panel": "\(panel)", "origin": remote.origin.map { "\($0)" },
                    "saved": remote.panel?.encoded,
                ])
                remote.panelAppeared()
                // On the next turn of the main loop, so the face's first layout is not inside the growth's frames.
                Task { @MainActor in animate(to: remote.isPresented ? 1 : 0) }
            }
            .onChange(of: remote.isPresented) { _, presented in
                stage.editing = false
                animate(to: presented ? 1 : 0)
            }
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

    /// Grows or shrinks the panel. One that has shrunk away takes the layer with it, unless it was asked for
    /// again meanwhile.
    private func animate(to target: CGFloat) {
        let name = target == 1 ? "remote.open" : "remote.close"
        MotionMonitor.shared.begin(name)
        withAnimation(Motion.spring(reduceMotion: reduceMotion), completionCriteria: .logicallyComplete) {
            progress = target
        } completion: {
            MotionMonitor.shared.end(name)
            if target == 0 { session.remote.panelGone() } else { stage.settled = true }
        }
    }
}

// MARK: - The button that becomes the panel

/// One surface that is the button at 0 and the panel at 1, and everything between. At 0 it is the Home button
/// exactly (its ring, its fill inside the ring's gap and its glyph), so the button can give way to it and take
/// its place back with nothing to see. It is drawn for every frame of the growth, so it stays a circle, then a
/// capsule, until it is wide enough for the panel's corners; the glyph is gone before the panel's face, scaled
/// to the surface's width, begins to appear. Left to interpolate each modifier by itself, the corners ran
/// straight from the button's radius to the panel's and the face showed in a surface barely larger than the
/// button, which then snapped to the circle.
private struct RemoteContainer: ViewModifier, Animatable {
    var progress: CGFloat
    let from: CGRect
    let to: CGRect
    /// False when no button opened the panel: the surface then fades in as it grows.
    let fromButton: Bool

    @Environment(\.theme) private var theme

    /// Where in the growth the glyph is gone and the face begins to appear.
    private static let handover: CGFloat = 0.35

    // Nonisolated as `Animatable` asks; `progress` is a Sendable stored property of a value type.
    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let _ = MotionMonitor.shared.rebuilt()
        let t = min(max(progress, 0), 1)
        let rect = CGRect(
            x: from.minX + (to.minX - from.minX) * t, y: from.minY + (to.minY - from.minY) * t,
            width: from.width + (to.width - from.width) * t, height: from.height + (to.height - from.height) * t
        )
        let disc = min(from.width, from.height)
        let shape = RoundedRectangle(
            cornerRadius: min(min(rect.width, rect.height) / 2, Radius.sheet), style: .continuous
        )
        let asButton = fromButton ? 1 - min(t / Self.handover, 1) : 0
        let reveal = min(max((t - Self.handover) / (1 - Self.handover), 0), 1)
        ZStack(alignment: .topLeading) {
            content
                .frame(width: to.width, height: to.height, alignment: .topLeading)
                .scaleEffect(to.width > 0 ? rect.width / to.width : 1, anchor: .topLeading)
                // Out of the picture while the surface is still the button, whose ring has a gap inside it.
                .opacity(reveal > 0 ? 1 : 0)
                .allowsHitTesting(t >= 1)
            // The face appears from under the fill rather than by its own opacity, which would draw the whole
            // face off screen on every frame of the growth.
            theme.remotePanel
                .opacity(reveal > 0 ? 1 - reveal : 0)
                .allowsHitTesting(false)
            Image(systemName: "appletvremote.gen4.fill")
                // The Home button's glyph: 40% of its fill, the player controls' glyph proportion.
                .font(.system(size: (disc - 2 * Space.s1) * Size.controlGlyph / Size.control, weight: .semibold))
                .foregroundStyle(theme.accentText)
                .frame(width: rect.width, height: rect.height)
                .opacity(asButton)
        }
        .frame(width: rect.width, height: rect.height, alignment: .topLeading)
        .clipShape(shape)
        .background {
            // The Home button's fill stops short of its ring (TVRemoteButton). The shadow is the fill's alone,
            // so the face is not drawn off screen for it on every frame: light themes' soft rest shadow
            // (DESIGN §6), none on the button. Dark themes separate by their edge alone.
            shape.inset(by: Space.s1 * asButton)
                .fill(theme.remotePanel)
                .shadow(color: theme.mode == .light ? theme.ink.opacity(0.08 * t) : .clear, radius: 2, y: 2)
        }
        .overlay {
            ZStack {
                shape.strokeBorder(theme.accent, lineWidth: 2).opacity(asButton)
                shape.strokeBorder(theme.edge, lineWidth: 1).opacity(1 - asButton)
            }
        }
        .opacity(fromButton ? 1 : min(t / Self.handover, 1))
        .position(x: rect.midX, y: rect.midY)
    }
}
