import MarqueeCore
import SwiftUI

/// A browse tab's navigation stack (DESIGN §7): its own path, the namespace its artwork zooms in, every
/// page a browse screen can push, the toast overlay above the tab bar and, with Hide chosen, whether
/// the tab bar is away.
struct BrowseStack<Root: View>: View {
    private let root: Root
    /// The tab's name in the diagnostic log.
    private let tab: String

    @State private var path: [Route] = []
    @State private var tabBar = TabBarScroll()
    @Namespace private var zoom
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(tab: String = "", @ViewBuilder root: () -> Root) {
        self.tab = tab
        self.root = root()
    }

    var body: some View {
        // The tab holds the stack itself, like Settings; the overlay and environment go on each page.
        // Wrapping the stack in an overlay let the tab lay its first page out at an infinite width, which
        // crashed on its scroll view (CALayerInvalidGeometry, iOS 27.0 simulator).
        NavigationStack(path: $path) {
            root
                .zoomReturnGate(depth: path.count, enabled: !reduceMotion)
                .modifier(StackChrome(zoom: zoom, open: open, tabBar: tabBar))
                .navigationDestination(for: Route.self) { route in
                    RouteDestination(route: route)
                        .modifier(StackChrome(zoom: zoom, open: open, tabBar: tabBar))
                        .modifier(RouteTransition(zoomID: reduceMotion ? nil : route.zoomID, namespace: zoom))
                }
                // The page arriving after a push or a pop shows the tab bar, as a page at its top does.
                .onChange(of: path.count) { tabBar.show(reduceMotion: reduceMotion) }
        }
        #if DEBUG
        .task { openForUITest() }
        #endif
        .onChange(of: path) { old, new in
            let names = new.map(\.diagName)
            DiagScreen.stacks[tab] = names
            if new.count > old.count {
                Diag.event(.nav, "push", ["tab": tab, "route": names.last, "depth": new.count])
            } else {
                Diag.event(.nav, "pop", ["tab": tab, "to": names.last ?? "root", "depth": new.count])
            }
        }
    }

    #if DEBUG
    /// UI tests open Home straight on a season or episode, which no poster there leads to:
    /// `-marquee.uitest.open 2101`.
    private func openForUITest() {
        guard tab == Destination.home.rawValue, FakePlex.isActive,
              let key = UserDefaults.standard.string(forKey: "marquee.uitest.open") else { return }
        path = [.item(ratingKey: key)]
    }
    #endif

    private var open: OpenRouteAction {
        OpenRouteAction { path.append($0) }
    }
}

/// What every page of a browse stack carries: the zoom namespace, the push actions, toasts above the tab
/// bar and the stack's Hide state.
private struct StackChrome: ViewModifier {
    let zoom: Namespace.ID
    let open: OpenRouteAction
    let tabBar: TabBarScroll

    @Environment(\.tabSelection) private var tabSelection

    func body(content: Content) -> some View {
        let tabs = tabSelection
        let open = open
        content
            .overlay(alignment: .bottom) { ToastOverlay() }
            .environment(\.zoomNamespace, zoom)
            .environment(\.openRoute, open)
            .environment(\.openDestination, OpenDestinationAction { destination in
                if tabs.isTab(destination) {
                    tabs.select(destination)
                } else {
                    open(.destination(destination))
                }
            })
            .environment(tabBar)
            .toolbarVisibility(tabBar.hidden ? .hidden : .automatic, for: .tabBar)
    }
}

/// Zooms from the tapped artwork. Without a source, or under Reduce Motion, the push is the system's own,
/// which follows Prefer Cross-Fade Transitions (DESIGN §9).
private struct RouteTransition: ViewModifier {
    let zoomID: String?
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        if let zoomID {
            content.navigationTransition(.zoom(sourceID: zoomID, in: namespace))
        } else {
            content
        }
    }
}

private struct RouteDestination: View {
    let route: Route

    var body: some View {
        switch route {
        case .item(let ratingKey, _):
            TitleView(ratingKey: ratingKey)
        case .hub(let key, let title):
            HubGridView(key: key, title: title)
        case .watchlist(let item, _):
            TitleView(subject: .catalogue(item))
        case .person(let subject):
            PersonView(subject: subject)
        case .destination(let destination):
            destination.page
        case .seerrTitle(let title, _):
            TitleView(subject: .discover(title))
        case .results(let seed):
            FinderPage(seed: seed)
        case .search(let place):
            SearchView(from: place)
        }
    }
}

extension View {
    /// After a zoom pops back, iOS holds the source artwork out of the scroll layout while the transition
    /// settles, and a scroll started in that window freezes it for about a second (FB21961572, seen on
    /// iOS 26). Scrolling pauses for 600 ms after each pop so the window is never entered.
    func zoomReturnGate(depth: Int, enabled: Bool) -> some View {
        modifier(ZoomReturnGate(depth: depth, enabled: enabled))
    }
}

private struct ZoomReturnGate: ViewModifier {
    let depth: Int
    let enabled: Bool
    @State private var settling = false
    @State private var release: Task<Void, Never>? = nil

    func body(content: Content) -> some View {
        content
            .scrollDisabled(settling)
            .onChange(of: depth) { old, new in
                guard enabled, new < old else { return }
                settling = true
                // A quick pop, push and pop must not let the first release end the second hold.
                release?.cancel()
                release = Task {
                    try? await Task.sleep(for: .milliseconds(600))
                    guard !Task.isCancelled else { return }
                    settling = false
                }
            }
    }
}
