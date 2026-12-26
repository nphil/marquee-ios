import MarqueeCore
import SwiftUI

/// Refine (DESIGN §8.5): a half sheet over the results, which change above it with every choice while its
/// subtitle counts them. Each row opens its choices in the sheet.
struct RefineSheet: View {
    @Bindable var finder: Finder
    let sections: [String]?

    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme
    @State private var detent = PresentationDetent.medium

    var body: some View {
        NavigationStack {
            RefineList(finder: finder, sections: sections)
                .navigationDestination(for: RefineRow.self) { row in
                    RefineChoices(finder: finder, row: row, sections: sections)
                }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        // Opaque: the posters behind would wash out the small print. `sheet` alone lets a little through.
        .presentationBackground { theme.canvas.overlay(theme.sheet) }
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .presentationContentInteraction(.scrolls)
        .presentationDragIndicator(.visible)
    }
}

enum RefineRow: Hashable {
    case genre, years, themes, rating, language, length, streaming

    var title: String {
        switch self {
        case .genre: "Genre"
        case .years: "Years"
        case .themes: "Themes"
        case .rating: "Rating"
        case .language: "Language"
        case .length: "Length"
        case .streaming: "Streaming"
        }
    }
}

private struct RefineList: View {
    @Bindable var finder: Finder
    let sections: [String]?

    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    private var hasSeerr: Bool { session.seerr.client != nil }

    var body: some View {
        let filter = finder.choice.refine
        List {
            if finder.place.fixedKind == nil {
                Section {
                    Picker("Type", selection: Binding(get: { filter.kind }, set: { finder.choice.setKind($0) })) {
                        Text("Movies").tag(SeerrMediaKind.movie)
                        Text("TV Shows").tag(SeerrMediaKind.tv)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("refine.kind")
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            Section {
                ForEach(rows, id: \.self) { row in
                    NavigationLink(value: row) {
                        LabeledContent(row.title) {
                            Text(value(row) ?? "Any")
                                .foregroundStyle(value(row) == nil ? theme.ink2 : theme.accentText)
                                .lineLimit(2)
                        }
                    }
                    .accessibilityIdentifier("refine.\(row.title)")
                }
            } footer: {
                if !hasSeerr {
                    Text("Themes come with Seerr, under Settings, Integrations.").foregroundStyle(theme.ink2)
                }
            }
            .listRowBackground(theme.canvas)
            Section {
                Toggle("Hide watched", isOn: $finder.choice.refine.hideWatched)
                    .accessibilityIdentifier("refine.hideWatched")
                if hasSeerr {
                    Toggle("Not out yet", isOn: $finder.choice.refine.upcoming)
                        .accessibilityIdentifier("refine.upcoming")
                    if filter.kind == .movie {
                        @Bindable var seerr = session.seerr
                        Toggle("Real films only", isOn: $seerr.realFilmsOnly)
                            .accessibilityIdentifier("seerr.realFilms")
                    }
                }
            } footer: {
                if hasSeerr, filter.kind == .movie {
                    Text("Real films only leaves out shorts, TV movies and films hardly anyone has rated.").foregroundStyle(theme.ink2)
                }
            }
            .listRowBackground(theme.canvas)
        }
        .themedList(theme, onCanvas: false)
        .refineHeader("Refine", finder: finder)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close", systemImage: "xmark", role: .close) { dismiss() }
                    .accessibilityIdentifier("refine.close")
            }
        }
    }

    private var rows: [RefineRow] {
        var rows: [RefineRow] = [.genre, .years]
        if hasSeerr { rows.append(.themes) }
        rows += [.rating, .language]
        if finder.choice.refine.kind == .movie { rows.append(.length) }
        if finder.place == .discover { rows.append(.streaming) }
        return rows
    }

    private func value(_ row: RefineRow) -> String? {
        let filter = finder.choice.refine
        switch row {
        case .genre:
            return Self.listed(filter.genres.compactMap(DiscoverGenre.title) + [finder.choice.libraryGenre].compactMap(\.self))
        case .years: return filter.years?.title()
        case .themes: return Self.listed(filter.themes.map(\.name))
        case .rating:
            return Self.listed(RatingSource.allCases.compactMap { source in filter.minimum(source).map { "\(source.title) \(source.floor($0))" } })
        case .language: return filter.language.map(DiscoverFilter.languageTitle)
        case .length: return filter.length?.title
        case .streaming: return filter.streaming?.name
        }
    }

    private static func listed(_ names: [String]) -> String? {
        names.isEmpty ? nil : names.joined(separator: ", ")
    }
}

private extension RatingSource {
    /// "6+" out of 10, "60+" out of 100.
    func floor(_ value: Double) -> String { "\(value.formatted(.number.precision(.fractionLength(0...1))))+" }
}

private extension View {
    /// Every page of Refine says how many titles are left and can clear them all.
    func refineHeader(_ title: String, finder: Finder) -> some View {
        navigationTitle(title)
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { RefineTitle(title: title, finder: finder) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Clear all") { finder.choice.clear() }
                        .disabled(!finder.choice.isActive)
                        .accessibilityIdentifier("refine.clear")
                }
            }
    }
}

/// The page's name over the live count, in the theme's inks: the system's subtitle grey falls under 4.5:1 on a light canvas.
private struct RefineTitle: View {
    let title: String
    let finder: Finder
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .textRole(.headline)
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(finder.isActive ? finder.countLine ?? "Looking…" : "Nothing picked")
                .textRole(.caption)
                .monospacedDigit()
                .foregroundStyle(theme.ink2)
        }
        .lineLimit(1)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// The choices of one row. Those that fit are chips; languages and services are lists.
private struct RefineChoices: View {
    @Bindable var finder: Finder
    let row: RefineRow
    let sections: [String]?

    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme

    var body: some View {
        Group {
            switch row {
            case .genre: ChipPage { GenreChoices(finder: finder, sections: sections) }
            case .years: ChipPage { YearChoices(finder: finder) }
            case .themes: ChipPage { ThemeChoices(finder: finder) }
            case .rating: ChipPage { RatingChoices(finder: finder) }
            case .length:
                ChipPage {
                    ChipFlow {
                        SelectChip(title: "Any", isSelected: finder.choice.refine.length == nil) { finder.choice.refine.length = nil }
                        ForEach(MovieLength.allCases, id: \.self) { length in
                            SelectChip(title: length.title, isSelected: finder.choice.refine.length == length) { finder.choice.refine.length = length }
                        }
                    }
                }
            case .language: LanguageChoices(finder: finder)
            case .streaming: StreamingChoices(finder: finder)
            }
        }
        .containerBackground(.clear, for: .navigation)
        .refineHeader(row.title, finder: finder)
    }
}

private struct ChipPage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s4) { content }
                .padding(Space.inset)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollHeader(band: false)
        .scrollDismissesKeyboard(.immediately)
    }
}

private struct ChipHeading: View {
    let title: String
    @Environment(\.theme) private var theme

    var body: some View {
        Text(title)
            .textRole(.headline)
            .foregroundStyle(theme.ink)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, Space.s2)
    }
}

private struct GenreChoices: View {
    @Bindable var finder: Finder
    let sections: [String]?

    @Environment(AppSession.self) private var session
    @Environment(\.plexLibrary) private var library
    @State private var own: [String] = []

    var body: some View {
        let kind = finder.choice.refine.kind
        VStack(alignment: .leading, spacing: Space.s4) {
            ChipFlow {
                ForEach(DiscoverGenre.all(for: kind), id: \.id) { genre in
                    let on = finder.choice.refine.genres.contains(genre.id)
                    SelectChip(title: genre.title, isSelected: on) {
                        if on { finder.choice.refine.genres.removeAll { $0 == genre.id } } else { finder.choice.refine.genres.append(genre.id) }
                    }
                }
            }
            if !own.isEmpty {
                ChipHeading(title: "Only in your library")
                ChipFlow {
                    ForEach(own, id: \.self) { genre in
                        let on = finder.choice.libraryGenre == genre
                        SelectChip(title: genre, isSelected: on) { finder.choice.libraryGenre = on ? nil : genre }
                    }
                }
            }
        }
        .task(id: kind) {
            guard finder.place != .discover, let library else { return }
            let keys = if let sections { sections } else { await Finder.sections(library, kind: kind, session: session) }
            let known = Set(DiscoverGenre.all(for: kind).map { $0.title.lowercased() })
            var names = Set<String>()
            for key in keys { names.formUnion(((try? await library.genres(in: key)) ?? []).map(\.title)) }
            guard !Task.isCancelled else { return }
            own = names.filter { !known.contains($0.lowercased()) }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }
    }
}

private struct YearChoices: View {
    @Bindable var finder: Finder
    @State private var chooses = false

    private var quick: [YearRange] {
        [.thisYear(), .lastFiveYears()] + stride(from: 2020, through: 1960, by: -10).map { YearRange.decade($0) } + [YearRange(from: nil, to: 1959)]
    }

    var body: some View {
        let years = finder.choice.refine.years
        let custom = years.map { !quick.contains($0) } ?? false
        ChipFlow {
            SelectChip(title: "Any", isSelected: years == nil && !chooses) {
                chooses = false
                finder.choice.refine.years = nil
            }
            ForEach(quick, id: \.self) { range in
                SelectChip(title: range.title(), isSelected: years == range && !chooses) {
                    chooses = false
                    finder.choice.refine.years = range
                }
            }
            SelectChip(title: "Choose years", isSelected: chooses || custom) {
                chooses = true
                if finder.choice.refine.years == nil { finder.choice.refine.years = .lastFiveYears() }
            }
        }
        if chooses || custom {
            HStack(spacing: Space.s4) {
                picker("From", years?.from ?? Self.first) { from in
                    finder.choice.refine.years = YearRange(from: from, to: max(from, years?.to ?? Self.last))
                }
                picker("To", years?.to ?? Self.last) { to in
                    finder.choice.refine.years = YearRange(from: min(to, years?.from ?? Self.first), to: to)
                }
            }
        }
    }

    private static let first = 1920
    private static var last: Int { Calendar.current.component(.year, from: Date()) + 1 }

    private func picker(_ title: String, _ year: Int, set: @escaping (Int) -> Void) -> some View {
        Picker(title, selection: Binding(get: { year }, set: set)) {
            ForEach((Self.first...Self.last).reversed(), id: \.self) { Text(verbatim: String($0)).tag($0) }
        }
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity)
        .accessibilityLabel(title)
    }
}

/// The catalogue by family, and every other theme by typing its name.
private struct ThemeChoices: View {
    @Bindable var finder: Finder
    @State private var text = ""
    @State private var found: [DiscoverTheme]?

    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme

    var body: some View {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let picked = finder.choice.refine.themes.filter { DiscoverTheme.catalogued($0.keywordID) == nil }
        HStack(spacing: Space.s2) {
            Image(systemName: "magnifyingglass").foregroundStyle(theme.ink2).accessibilityHidden(true)
            TextField("Search all themes", text: $text, prompt: Text("Search all themes").foregroundStyle(theme.ink2))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .accessibilityIdentifier("refine.themes.search")
            if !text.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(theme.ink2)
            }
        }
        .textRole(.body)
        .padding(.horizontal, Space.s3)
        .frame(minHeight: Size.target)
        .background(theme.canvas, in: Capsule())
        .overlay { Capsule().strokeBorder(theme.ink2, lineWidth: 1) }
        .task(id: words) {
            found = nil
            guard !words.isEmpty, let seerr = session.seerr.client else { return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let answer = try? await seerr.themes(matching: words), !Task.isCancelled else { return }
            found = answer
        }
        if !picked.isEmpty { chips(picked) }
        if words.isEmpty {
            ForEach(DiscoverTheme.Family.allCases, id: \.self) { family in
                if !family.themes.isEmpty {
                    ChipHeading(title: family.title)
                    chips(family.themes)
                }
            }
        } else if let found {
            if found.isEmpty {
                Text("No theme called “\(words)”.").textRole(.body).foregroundStyle(theme.ink2)
            } else {
                chips(found)
            }
        } else {
            ProgressView().frame(maxWidth: .infinity)
        }
    }

    private func chips(_ themes: [DiscoverTheme]) -> some View {
        ChipFlow {
            ForEach(themes) { item in
                let on = finder.choice.refine.themes.contains { $0.id == item.id }
                SelectChip(title: item.name, isSelected: on) {
                    if on { finder.choice.refine.themes.removeAll { $0.id == item.id } } else { finder.choice.refine.themes.append(item) }
                }
            }
        }
    }
}

private struct RatingChoices: View {
    @Bindable var finder: Finder
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme

    var body: some View {
        let kind = finder.choice.refine.kind
        ForEach(DiscoverFilter.ratingSources(for: kind, mdblist: session.mdblist.isActive), id: \.self) { source in
            let picked = finder.choice.refine.minimum(source)
            VStack(alignment: .leading, spacing: Space.s1) {
                ChipHeading(title: source.title)
                ChipFlow {
                    SelectChip(title: "Any", isSelected: picked == nil) { finder.choice.refine.setMinimum(nil, source) }
                    ForEach(source.choices, id: \.self) { value in
                        SelectChip(title: source.floor(value), isSelected: picked == value) { finder.choice.refine.setMinimum(value, source) }
                    }
                }
            }
        }
        if !session.mdblist.isActive, kind == .movie {
            Text("MDBList adds IMDb, Critics, Audience and Metacritic. Set it up under Settings, Integrations.")
                .textRole(.label)
                .foregroundStyle(theme.ink2)
        }
    }
}

private struct LanguageChoices: View {
    @Bindable var finder: Finder
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme
    @State private var all: [SeerrLanguage] = []

    /// Shown first, and all there is without Seerr.
    private static let common = ["en", "nl", "fr", "de", "es", "it", "da", "sv", "no", "ja", "ko", "zh", "hi"]

    var body: some View {
        let hasSeerr = session.seerr.client != nil
        List {
            Section {
                choice("Any", nil)
                if hasSeerr { choice("All, past Seerr's own setting", DiscoverFilter.anyLanguage) }
            }
            .listRowBackground(theme.canvas)
            Section {
                ForEach(Self.common, id: \.self) { choice(DiscoverFilter.languageTitle($0), $0) }
            }
            .listRowBackground(theme.canvas)
            let rest = all.filter { !Self.common.contains($0.code) }
            if !rest.isEmpty {
                Section {
                    ForEach(rest) { choice($0.name, $0.code) }
                }
                .listRowBackground(theme.canvas)
            }
        }
        .themedList(theme, onCanvas: false)
        .task {
            guard all.isEmpty, let seerr = session.seerr.client else { return }
            all = ((try? await seerr.languages()) ?? []).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    private func choice(_ title: String, _ code: String?) -> some View {
        CheckRow(title: title, isOn: finder.choice.refine.language == code) { finder.choice.refine.language = code }
    }
}

private struct CheckRow: View {
    let title: String
    let isOn: Bool
    let action: @MainActor () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(theme.ink)
                Spacer()
                if isOn { Image(systemName: "checkmark").foregroundStyle(theme.accentText) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct StreamingChoices: View {
    @Bindable var finder: Finder
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme
    @AppStorage("discover.region") private var region = Locale.current.region?.identifier ?? "US"
    @State private var regions: [SeerrRegion] = []
    @State private var providers: [SeerrWatchProvider]?
    @State private var failed = false
    @State private var attempt = 0

    private struct Key: Equatable {
        var kind: SeerrMediaKind
        var region: String
        var attempt: Int
    }

    var body: some View {
        let kind = finder.choice.refine.kind
        let picked = finder.choice.refine.streaming
        List {
            Section {
                Picker("Country", selection: $region) {
                    if !regions.contains(where: { $0.code == region }) {
                        Text(Locale.current.localizedString(forRegionCode: region) ?? region).tag(region)
                    }
                    ForEach(regions) { Text($0.name).tag($0.code) }
                }
            }
            .listRowBackground(theme.canvas)
            Section {
                CheckRow(title: "Any", isOn: picked == nil) { finder.choice.refine.streaming = nil }
                if let providers {
                    ForEach(providers) { provider in
                        let streaming = SeerrStreaming(provider: provider.id, region: region, name: provider.name)
                        CheckRow(title: provider.name, isOn: picked == streaming) { finder.choice.refine.streaming = streaming }
                    }
                } else if failed {
                    Retry(text: "The services didn't load.") { attempt += 1 }
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .listRowBackground(theme.canvas)
        }
        .themedList(theme, onCanvas: false)
        .task {
            guard let seerr = session.seerr.client else { return }
            regions = ((try? await seerr.watchRegions()) ?? []).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            if !regions.isEmpty, !regions.contains(where: { $0.code == region }) { region = "US" }
        }
        .task(id: Key(kind: kind, region: region, attempt: attempt)) {
            guard let seerr = session.seerr.client else { return }
            (providers, failed) = (nil, false)
            let answer = try? await seerr.watchProviders(kind, region: region)
            guard !Task.isCancelled else { return }
            (providers, failed) = (answer, answer == nil)
        }
        .onChange(of: region) {
            // The service is asked for in one country; another country keeps the service.
            if let picked { finder.choice.refine.streaming = SeerrStreaming(provider: picked.provider, region: region, name: picked.name) }
        }
    }
}
