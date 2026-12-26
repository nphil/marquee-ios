import MarqueeCore
import SwiftUI

/// What Refine and Moods found: the library's own titles first, then "More to download". It takes the place of
/// the page's own rows, under the same title and buttons.
struct FinderResults: View {
    let finder: Finder

    /// The rows of owned titles that show before "Show all", so "More to download" is never far.
    private static let ownedRows = 4

    @Environment(AppSession.self) private var session
    @Environment(LibraryChanges.self) private var changes
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        WidthReader { width in
            let metrics = PosterGridMetrics(width: width - 2 * Space.inset, typeSize: typeSize)
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s3) {
                    FinderChips(finder: finder)
                    countRow
                    notes
                    content(metrics)
                }
                .padding(.horizontal, Space.inset)
                .padding(.bottom, Space.s6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollHeader(surface: "FinderResults")
            .tabBarFollowsScroll()
            .refreshable { finder.retry() }
        }
        .accessibilityIdentifier("finder.results")
    }

    private var results: DiscoverResults { finder.results }

    private var countRow: some View {
        HStack(spacing: Space.s2) {
            Text(finder.countLine ?? " ")
                .textRole(.label)
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(theme.ink2)
                .accessibilityIdentifier("finder.count")
            if results.isLoading, !results.isEmpty { ProgressView().controlSize(.small) }
            Spacer(minLength: Space.s2)
            if finder.canSort { SortMenu(finder: finder) }
        }
        .frame(minHeight: Size.target)
    }

    /// What the library could not be narrowed by, and what did not answer.
    @ViewBuilder
    private var notes: some View {
        if finder.place != .discover {
            let kind = finder.choice.refine.kind
            if let note = finder.choice.mood?.libraryNote(for: kind, seerr: session.seerr.client != nil) {
                StatusLine(symbol: "info.circle", tint: theme.ink2, text: note)
            }
            if results.libraryFailure != nil {
                Retry(text: "Your library didn't answer.", retry: finder.retry)
            }
        }
    }

    @ViewBuilder
    private func content(_ metrics: PosterGridMetrics) -> some View {
        let owned = changes.shown(results.owned)
        if owned.isEmpty, results.more.isEmpty {
            if results.isLoading || (results.ownedCount == nil && results.moreCount == nil && results.moreFailure == nil && results.libraryFailure == nil) {
                Skeleton.Grid(metrics: metrics)
            } else if results.moreFailure != nil {
                Retry(text: "Seerr can't be reached.", retry: finder.retry)
            } else if results.libraryFailure == nil {
                NothingFound(finder: finder)
            }
        } else {
            if finder.place != .discover {
                if owned.isEmpty {
                    if results.libraryFailure == nil {
                        Text("Nothing in your library matches.")
                            .textRole(.body)
                            .foregroundStyle(theme.ink2)
                    }
                } else {
                    ownedGrid(owned, metrics)
                }
            }
            moreSection(metrics)
        }
    }

    @ViewBuilder
    private func ownedGrid(_ owned: [PlexMetadata], _ metrics: PosterGridMetrics) -> some View {
        let first = Self.ownedRows * metrics.columns
        let folds = !finder.showsAllOwned && !results.more.isEmpty && (owned.count > first || results.hasMoreOwned)
        let shown = folds ? Array(owned.prefix(first)) : owned
        LazyVGrid(columns: metrics.gridItems, alignment: .leading, spacing: Space.s4) {
            ForEach(shown, id: \.ratingKey) { item in
                let zoom = "finder.\(item.ratingKey)"
                NavigationLink(value: Route.to(item, zoomID: zoom)) {
                    PosterCell(item: item, width: metrics.cellWidth, zoomID: zoom)
                }
                .buttonStyle(.press)
                .tileMenu(item, zoomID: zoom)
                .onAppear {
                    if !folds, item.ratingKey == shown.last?.ratingKey { Task { await results.loadMoreOwned() } }
                }
            }
        }
        .environment(\.posterScores, true)
        if folds {
            Button {
                finder.showsAllOwned = true
            } label: {
                Text(results.ownedCount.map { "Show all \($0.title)" } ?? "Show all")
            }
            .buttonStyle(.pill)
            .accessibilityIdentifier("finder.showAll")
        }
    }

    @ViewBuilder
    private func moreSection(_ metrics: PosterGridMetrics) -> some View {
        if finder.place != .discover, session.seerr.client != nil, !results.more.isEmpty || results.moreFailure != nil {
            HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
                Text("More to download")
                    .textRole(.title)
                    .foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                if let count = results.moreCount {
                    Text(count.title)
                        .textRole(.label)
                        .monospacedDigit()
                        .foregroundStyle(theme.ink2)
                }
            }
            .padding(.top, Space.s5)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("finder.more")
        }
        if !results.more.isEmpty {
            LazyVGrid(columns: metrics.gridItems, alignment: .leading, spacing: Space.s4) {
                ForEach(results.more) { title in
                    DiscoverPosterLink(title: title, width: metrics.cellWidth, inGrid: true)
                        .onAppear {
                            if title.id == results.more.last?.id { Task { await results.loadMoreToDownload() } }
                        }
                }
            }
        }
        if results.moreFailure != nil || results.moreFailed {
            Retry(text: results.more.isEmpty ? "Seerr can't be reached." : "The next titles didn't load.") {
                if results.more.isEmpty { finder.retry() } else { Task { await results.loadMoreToDownload() } }
            }
        }
    }
}

/// A line that says what did not answer, with "Try again" beside it.
struct Retry: View {
    let text: String
    let retry: @MainActor () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: Space.s3) {
            ProblemLine(text: text)
            Spacer(minLength: 0)
            Button("Try again", action: retry)
                .textRole(.label)
                .foregroundStyle(theme.accentText)
                .frame(minHeight: Size.target)
                .buttonStyle(.plain)
        }
    }
}

/// Nothing matches: says which one filter to let go and how many titles that brings back.
private struct NothingFound: View {
    let finder: Finder
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: Space.s4) {
            EmptyState(
                title: "No \(finder.choice.refine.kind == .movie ? "movies" : "TV shows") match these filters",
                message: finder.results.suggestions?.isEmpty == false ? "Take one away to see more." : "Take a filter away to see more.",
                systemImage: "magnifyingglass"
            )
            if let suggestions = finder.results.suggestions, !suggestions.isEmpty {
                VStack(spacing: Space.s2) {
                    ForEach(suggestions) { suggestion in
                        Button {
                            finder.choice.remove(suggestion.chip.part)
                        } label: {
                            HStack(spacing: Space.s2) {
                                Text("Without \(suggestion.chip.title)").foregroundStyle(theme.ink)
                                Text("\(suggestion.count.title) \(suggestion.count == .exact(1) ? "title" : "titles")")
                                    .monospacedDigit()
                                    .foregroundStyle(theme.ink2)
                            }
                            .textRole(.label)
                            .padding(.horizontal, Space.s4)
                            .frame(minHeight: Size.target)
                            .background(theme.canvas, in: Capsule())
                            .overlay { Capsule().strokeBorder(theme.ink2, lineWidth: 1) }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("finder.without.\(suggestion.chip.title)")
                    }
                }
            } else if finder.results.suggestions == nil {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Space.s6)
        .task(id: finder.choice) { await finder.results.readSuggestions() }
    }
}

/// A page of results of its own: "See all" on a shelf, a genre, or a theme from a title page.
struct FinderPage: View {
    @State private var finder: Finder

    init(seed: FinderSeed) {
        _finder = State(initialValue: Finder(seed: seed))
    }

    var body: some View {
        FinderResults(finder: finder)
            .navigationTitle(finder.title)
            .toolbarTitleDisplayMode(.inline)
            .toolbar { FinderTools(finder: finder) }
            .finds(with: finder)
    }
}
