import MarqueeCore
import SwiftUI

/// A panel on the trailing edge of a landscape screen, about 40% of the width; the picture stays visible and
/// playing beside it. A swipe to the right closes it.
struct PlayerSidePanel<Content: View>: View {
    let model: PlayerModel
    let screenWidth: CGFloat
    let theme: Theme
    let scheme: ColorScheme
    @Binding var isPresented: Bool
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if isPresented {
                GeometryReader { proxy in
                    // Both sides report the same inset, but only the one beside the Dynamic Island has
                    // anything in it: the content keeps clear of that side and runs to the edge on the
                    // other. The panel grows by the inset so the content keeps its width either way.
                    let cutout = PlayerOrientation.cutoutIsTrailing ? proxy.safeAreaInsets.trailing : 0
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        content()
                            .ignoresSafeArea(.container, edges: .horizontal)
                            .padding(.trailing, cutout)
                            .frame(width: Self.width(screenWidth) + cutout)
                            .simultaneousGesture(
                                DragGesture(minimumDistance: 30).onEnded { value in
                                    if value.translation.width > 80, value.translation.width > abs(value.translation.height) * 2 {
                                        isPresented = false
                                    }
                                }
                            )
                            .background { sheet }
                    }
                }
                .ignoresSafeArea(.container, edges: .trailing)
                .environment(\.theme, theme)
                .environment(\.colorScheme, scheme)
                .tint(theme.accent)
                .onAppear { model.menuOpened() }
                .onDisappear { model.menuClosed() }
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape) { isPresented = false }
                .transition(reduceMotion ? .opacity : .move(edge: .trailing))
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.12) : .smooth(duration: 0.3), value: isPresented)
    }

    private var sheet: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: Radius.sheet, bottomLeadingRadius: Radius.sheet, style: .continuous)
        return ZStack {
            shape.fill(theme.sheet)
            shape.strokeBorder(theme.edge, lineWidth: 1)
        }
        .ignoresSafeArea()
    }

    static func width(_ screen: CGFloat) -> CGFloat { min(max(screen * 0.4, 340), screen * 0.5) }
}

/// The style page beside a landscape picture, or in a sheet at half height under an upright one.
struct SubtitleStylePanel: View {
    let model: PlayerModel
    let screenWidth: CGFloat
    let sideLayout: Bool
    let theme: Theme
    let scheme: ColorScheme

    var body: some View {
        PlayerSidePanel(model: model, screenWidth: screenWidth, theme: theme, scheme: scheme, isPresented: isShown(sideways: true)) {
            SubtitleStyleStack { model.showsStyle = false }
        }
        .diagPresentation("player.style", isPresented: model.showsStyle && !sideLayout)
        .sheet(isPresented: isShown(sideways: false)) {
            SubtitleStyleStack { model.showsStyle = false }
                .panel(model, theme: theme, scheme: scheme, detents: [.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(Radius.sheet)
                // A scroll moves the list, not the sheet over the picture it is judged on.
                .presentationContentInteraction(.scrolls)
                // The picture above the sheet keeps playing and answers taps.
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
    }

    private func isShown(sideways: Bool) -> Binding<Bool> {
        Binding { model.showsStyle && sideLayout == sideways } set: { if !$0 { model.showsStyle = false } }
    }
}

private struct SubtitleStyleStack: View {
    let close: () -> Void

    var body: some View {
        NavigationStack {
            SubtitleStyleView(place: .player)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark", action: close)
                            .accessibilityIdentifier("player.style.close")
                    }
                }
        }
    }
}
