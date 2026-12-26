import MarqueeCore
import SwiftUI

/// Search, Refine and Moods, one group at the top right of Home, Movies, TV Shows and Discover. A dot on
/// Refine or Moods says something is picked there.
struct FinderTools: ToolbarContent {
    @Bindable var finder: Finder
    /// Off in Discover until Seerr is connected: there is nothing to narrow.
    var canFind = true

    @Environment(\.openRoute) private var openRoute
    @Environment(AppSession.self) private var session

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                openRoute(.search(finder.place))
            } label: {
                ToolGlyph(title: "Search", systemImage: "magnifyingglass")
            }
            .accessibilityIdentifier("finder.search")
            if canFind {
                Button {
                    finder.refining = true
                } label: {
                    ToolGlyph(title: "Refine", systemImage: "slider.horizontal.3", isOn: finder.choice.refineIsActive)
                }
                .accessibilityIdentifier("finder.refine")
                Menu {
                    MoodChoices(finder: finder, seerr: session.seerr.client != nil)
                } label: {
                    ToolGlyph(title: "Moods", systemImage: "sparkles", isOn: finder.choice.mood != nil)
                }
                .accessibilityIdentifier("finder.moods")
            }
        }
    }
}

private struct ToolGlyph: View {
    let title: String
    let systemImage: String
    var isOn = false
    @Environment(\.theme) private var theme

    var body: some View {
        Image(systemName: systemImage)
            .foregroundStyle(isOn ? theme.accentText : theme.ink)
            .overlay(alignment: .topTrailing) {
                Circle()
                    .fill(theme.accentText)
                    .frame(width: Size.dot, height: Size.dot)
                    .offset(x: Size.dot / 2, y: -Size.dot / 2)
                    .opacity(isOn ? 1 : 0)
            }
            .animation(Motion.label, value: isOn)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(isOn ? "On" : "")
    }
}

/// The moods by family. One is picked at a time; picking it again lets it go. A mood the page cannot narrow by
/// is left out: without Seerr the library knows no themes.
private struct MoodChoices: View {
    let finder: Finder
    let seerr: Bool

    var body: some View {
        ForEach(DiscoverMood.families, id: \.family) { family, moods in
            let some = moods.filter { finder.place == .discover || seerr || $0.narrowsLibrary(for: finder.choice.refine.kind, seerr: false) }
            if !some.isEmpty {
                Section(family.title) {
                    ForEach(some, id: \.name) { mood in
                        Toggle(mood.name, isOn: Binding { finder.choice.mood == mood } set: { finder.choice.mood = $0 ? mood : nil })
                    }
                }
            }
        }
    }
}

/// What is picked, each with an x, and "Clear all". Absent while nothing is.
struct FinderChips: View {
    let finder: Finder
    @Environment(\.theme) private var theme

    var body: some View {
        let chips = finder.choice.chips
        if !chips.isEmpty {
            ChipFlow {
                ForEach(chips) { chip in
                    FilterChip(title: chip.title) { finder.choice.remove(chip.part) }
                        .accessibilityIdentifier("finder.chip.\(chip.title)")
                }
                Button {
                    finder.choice.clear()
                } label: {
                    Text("Clear all")
                        .textRole(.label)
                        .foregroundStyle(theme.accentText)
                        .padding(.horizontal, Space.s2)
                        .frame(minHeight: Size.target)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("finder.clear")
            }
        }
    }
}

/// The order of what was found, at the right of the count.
struct SortMenu: View {
    @Bindable var finder: Finder

    var body: some View {
        Menu {
            if finder.sortsLikeDiscover {
                Picker("Sort", selection: $finder.sort) {
                    ForEach(DiscoverSort.allCases, id: \.self) { Text($0.title) }
                }
            } else {
                LibrarySortChoices(sort: $finder.order.sort, reversed: $finder.order.reversed)
            }
        } label: {
            SortLabel(title: finder.sortsLikeDiscover ? finder.sort.title : finder.order.sort.title)
        }
        .accessibilityIdentifier("finder.sort")
    }
}

/// The library's eight sorts and the direction of the chosen one.
struct LibrarySortChoices: View {
    @Binding var sort: SectionQuery.Sort
    @Binding var reversed: Bool

    var body: some View {
        Section {
            ForEach(SectionQuery.Sort.allCases, id: \.self) { choice in
                MenuChoice(title: choice.title, systemImage: choice.systemImage, value: choice, selection: $sort)
            }
        }
        if let orders = sort.orders {
            Section {
                MenuChoice(title: orders.first, systemImage: "arrow.down", value: false, selection: $reversed)
                MenuChoice(title: orders.reversed, systemImage: "arrow.up", value: true, selection: $reversed)
            }
        }
    }
}

struct SortLabel: View {
    let title: String
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: Space.s1) {
            Text(title)
            Image(systemName: "chevron.down")
                .font(.caption.weight(.semibold))
                .accessibilityHidden(true)
        }
        .textRole(.label)
        .foregroundStyle(theme.ink)
        .frame(minHeight: Size.target)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Sort: \(title)")
    }
}
