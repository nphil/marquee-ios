import SwiftUI
import UIKit

/// Rests the panel under a paused picture: after two untouched minutes everything dims to a fifth. Any touch
/// brings it back, and does nothing else.
struct PauseDim: View {
    /// The player is paused in plain sight, with nothing open over it.
    let rests: Bool
    @Binding var dimmed: Bool
    @State private var touches = 0
    /// The touch that woke the screen is kept from what is under it until it lifts. The watcher hears of a touch before
    /// the views do, so `dimmed` is already false when they decide whose it is.
    @State private var shields = false
    @GestureState private var waking = false

    private struct Rest: Equatable {
        let rests: Bool
        let touches: Int
    }

    var body: some View {
        Color.black
            .opacity(dimmed ? 0.8 : 0)
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($waking) { _, waking, _ in waking = true }
                    .onEnded { _ in shields = false }
            )
            .allowsHitTesting(shields)
            .accessibilityHidden(true)
            .background { TouchWatcher { touches += 1 } }
            .onChange(of: rests) { _, rests in
                guard !rests else { return }
                shields = false
                wake()
            }
            // A cancelled touch does not end.
            .onChange(of: waking) { _, waking in
                if !waking { shields = false }
            }
            .onChange(of: touches) { wake() }
            .task(id: Rest(rests: rests, touches: touches)) {
                guard rests else { return }
                try? await Task.sleep(for: .seconds(Self.patience))
                guard !Task.isCancelled else { return }
                Diag.event(.player, "pause.dim")
                shields = true
                withAnimation(.linear(duration: 1)) { dimmed = true }
            }
    }

    private func wake() {
        guard dimmed else { return }
        withAnimation(.easeOut(duration: 0.15)) { dimmed = false }
    }

    private static var patience: Double {
        #if DEBUG
        // A UI test cannot wait two minutes.
        let override = UserDefaults.standard.double(forKey: "marquee.uitest.dimSeconds")
        if override > 0 { return override }
        #endif
        return 120
    }
}

/// Reports every touch in the window without taking part in it.
private struct TouchWatcher: UIViewRepresentable {
    let touched: @MainActor () -> Void

    func makeUIView(context: Context) -> WatchView { WatchView() }

    func updateUIView(_ view: WatchView, context: Context) { view.recognizer.touched = touched }

    final class WatchView: UIView {
        let recognizer = Recognizer()

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            recognizer.view?.removeGestureRecognizer(recognizer)
            window?.addGestureRecognizer(recognizer)
        }

        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            if newWindow == nil { recognizer.view?.removeGestureRecognizer(recognizer) }
        }
    }

    /// Fails at once, so it never delays or cancels the touch for anything else.
    final class Recognizer: UIGestureRecognizer {
        var touched: @MainActor () -> Void = {}

        init() {
            super.init(target: nil, action: nil)
            cancelsTouchesInView = false
            delaysTouchesEnded = false
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            touched()
            state = .failed
        }
    }
}
