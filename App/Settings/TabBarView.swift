import MarqueeCore
import SwiftUI

/// Tab Bar (DESIGN §7, §8.7): which places are tabs, dragged into the bar's order, and what the bar does
/// while a page scrolls. Each place names its way in for when it is not a tab.
struct TabBarView: View {
    @Environment(ThemeStore.self) private var store
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let layout = store.tabLayout
        List {
            Section {
                ForEach(Array(layout.order.enumerated()), id: \.element) { index, destination in
                    TabToggle(
                        destination: destination,
                        isOn: Binding(
                            get: { layout.shown.contains(destination) },
                            set: { on in edit { $0.setTab(destination, on) } }
                        )
                    )
                    .disabled(!layout.canSwitch(destination))
                    .accessibilityActions {
                        if index > 0 {
                            Button("Move Up") { move(from: index, to: index - 1) }
                        }
                        if index < layout.order.count - 1 {
                            Button("Move Down") { move(from: index, to: index + 2) }
                        }
                    }
                }
                .onMove { source, offset in
                    var order = layout.order
                    order.move(fromOffsets: source, toOffset: offset)
                    // The list has already drawn the drop; animating again would replay it.
                    var edited = store.tabLayout
                    edited.reorder(order)
                    store.setTabLayout(edited)
                }
            } header: {
                Text("Tabs")
            } footer: {
                Text("Up to five, in this order. Home stays a tab. The others open from the profile picture on Home.")
                    .foregroundStyle(theme.ink2)
            }
            .listRowBackground(theme.sheet)

            Section {
                Picker("Tab Bar While Scrolling", selection: Binding(
                    get: { store.tabBar },
                    set: { store.setTabBar($0) }
                )) {
                    ForEach(TabBarBehavior.allCases) { behavior in
                        Text(behavior.name).tag(behavior)
                            .accessibilityIdentifier("appearance.tabBar.\(behavior.rawValue)")
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("Tab Bar While Scrolling")
            } footer: {
                Text("Scrolling down, Minimise shrinks the bar to the current tab and Hide slides it away. Scrolling up brings it back.")
                    .foregroundStyle(theme.ink2)
            }
            .listRowBackground(theme.sheet)
        }
        .themedList(theme)
        // Always editing, so every row shows its drag handle.
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Tab Bar")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func edit(_ change: (inout TabLayout) -> Void) {
        withAnimation(Motion.spring(reduceMotion: reduceMotion)) {
            var edited = store.tabLayout
            change(&edited)
            store.setTabLayout(edited)
        }
    }

    private func move(from index: Int, to offset: Int) {
        edit { layout in
            var order = layout.order
            order.move(fromOffsets: [index], toOffset: offset)
            layout.reorder(order)
        }
    }
}

/// One place on the Tab Bar page: its tab icon, its name, what it holds, and its switch.
private struct TabToggle: View {
    let destination: Destination
    @Binding var isOn: Bool

    @Environment(\.theme) private var theme

    private var note: String {
        switch destination {
        case .home: "Always a tab."
        case .movies: "The server's movie libraries."
        case .shows: "The server's TV libraries."
        case .discover: "What is not in the library yet, from Seerr."
        case .liveTV: "The guide and recordings."
        case .watchlist: "Otherwise also a row on Home."
        case .requests: "Otherwise also at the top of Discover."
        case .saved: "What is kept on this iPhone."
        }
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            Label {
                VStack(alignment: .leading, spacing: Space.s1 / 2) {
                    Text(destination.title)
                        .textRole(.body)
                        .foregroundStyle(theme.ink)
                    Text(note)
                        .textRole(.caption)
                        .foregroundStyle(theme.ink2)
                }
                .padding(.vertical, Space.s1)
            } icon: {
                Image(systemName: destination.systemImage)
                    .foregroundStyle(theme.accentText)
            }
        }
        .tint(theme.accent)
        .accessibilityIdentifier("tabBar.\(destination.rawValue)")
    }
}
