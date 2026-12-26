import MarqueeCore
import SwiftUI

/// Someone's own page (DESIGN §8.11): their portrait, who they are, their biography, their titles in the
/// libraries and their other titles. The portrait opens their photos.
struct PersonView: View {
    let subject: PersonSubject
    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { proxy in
            PersonPageView(subject: subject, room: PersonRoom(proxy))
        }
        .background(theme.canvas)
        .navigationTitle(subject.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The screen as the page lays itself out on it: the part the bars leave, and the bars' and edges' insets.
struct PersonRoom: Equatable {
    var width: CGFloat
    var height: CGFloat
    var insets: EdgeInsets

    init(_ proxy: GeometryProxy) {
        width = proxy.size.width.isFinite ? max(proxy.size.width, 1) : 1
        height = proxy.size.height.isFinite ? max(proxy.size.height, 1) : 1
        insets = proxy.safeAreaInsets
    }
}

private struct PersonPageView: View {
    let subject: PersonSubject
    let room: PersonRoom

    @Environment(\.plexLibrary) private var library
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppSession.self) private var session
    @Environment(LibraryChanges.self) private var changes
    @State private var model: PersonModel
    @State private var gallery = PersonGalleryPresenter()
    @State private var portrait: UIImage?
    @State private var expanded = false
    @State private var showsBarTitle = false
    @State private var scroll = ScrollPosition()
    @State private var offset = ScrollOffset()
    /// The first measurements are in; from here the portrait springs to a new height.
    @State private var settled = false
    /// Heights the portrait leaves room for. None of them changes while the biography unfolds.
    @State private var headHeight: CGFloat = 72
    @State private var previewHeight: CGFloat = 0
    @State private var rowHeight: CGFloat = 220
    /// The words beside a sideways portrait, unfolded biography included.
    @State private var wordsHeight: CGFloat = 0

    init(subject: PersonSubject, room: PersonRoom) {
        self.subject = subject
        self.room = room
        _model = State(initialValue: PersonModel(subject))
    }

    /// The page's scroll offset, read when the biography folds; a view must not redraw for it.
    private final class ScrollOffset {
        var y: CGFloat = 0
    }

    private var state: PersonPageState { model.state }
    private var isSideways: Bool { verticalSizeClass == .compact }
    private var photos: [PersonPhoto] { model.photos.photos }

    /// Facts and a biography may still come: their space is held, so nothing moves when they do.
    private var awaitsWords: Bool {
        state.isLoading && session.seerr.client != nil && (state.tmdbID != nil || subject.plexTitle != nil)
    }

    private var hasBiography: Bool { !state.biography.isEmpty || awaitsWords }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if isSideways { sideways } else { upright }
                titles
                    .padding(.top, isSideways ? Space.s5 : Space.s6)
            }
            .padding(.bottom, Space.s7)
            .animation(Motion.spring(reduceMotion: reduceMotion), value: state)
            .animation(settled ? Motion.spring(reduceMotion: reduceMotion) : nil, value: portraitHeight)
        }
        .scrollPosition($scroll)
        .ignoresSafeArea(.container, edges: isSideways ? [.top, .horizontal] : .top)
        .refreshable { await model.reload() }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .tabBarFollowsScroll()
        .scrollTelemetry()
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            (geometry.contentOffset.y + geometry.contentInsets.top).rounded()
        } action: { _, y in
            offset.y = y
            let past = y > barTitlePoint
            if past != showsBarTitle { showsBarTitle = past }
        }
        .toolbar {
            ToolbarItem(placement: .principal) { barTitle }
        }
        .task(id: RunKey(library: library?.instance, seerr: session.seerr.client != nil)) {
            await model.run(library: library, seerr: session.seerr.client, mray: session.mray, transport: session.transport)
        }
        .task(id: ArtKey(path: state.portrait, server: library?.server.id)) { await loadPortrait() }
        .task {
            try? await Task.sleep(for: .milliseconds(100))
            settled = true
        }
        .onChange(of: changes.revision) { Task { await model.reload() } }
        .onChange(of: theme) { gallery.show(theme: theme) }
        .diagPresentation("person.photos", isPresented: gallery.isOpen)
    }

    private struct RunKey: Equatable {
        let library: ObjectIdentifier?
        let seerr: Bool
    }

    private struct ArtKey: Equatable {
        let path: String?
        let server: String?
    }

    // MARK: Layout

    private var upright: some View {
        VStack(alignment: .leading, spacing: 0) {
            portraitButton(size: CGSize(width: room.width, height: portraitHeight), fade: .bottom)
            VStack(alignment: .leading, spacing: Space.s4) {
                head
                biography
            }
            .padding(.horizontal, Space.inset)
            .padding(.top, -Space.s7)
        }
    }

    /// What the words and one row of titles leave of the screen, so all of them are on it at rest.
    private var portraitHeight: CGFloat {
        let words = headHeight + (hasBiography ? Space.s4 + previewHeight : 0) - Space.s7
        let row = Space.s6 + rowHeight + Space.s3
        let least = typeSize.isAccessibilitySize ? PersonSize.portraitMinLarge : PersonSize.portraitMin
        return min(max(room.insets.top + room.height - words - row, least), PersonSize.portraitMax).rounded()
    }

    /// The portrait at the trailing edge, melting into the canvas towards the words and the titles.
    private var sideways: some View {
        ZStack(alignment: .topTrailing) {
            portraitButton(size: CGSize(width: PersonSize.sideways.width, height: sidewaysHeight), fade: .leadingAndBottom)
                .overlay(alignment: .bottomTrailing) {
                    countPill
                        .padding(.trailing, max(room.insets.trailing, Space.inset))
                }
                // Beside a long biography the portrait stays while the words pass.
                .visualEffect { [travel = max(wordsHeight - sidewaysHeight, 0)] content, proxy in
                    content.offset(y: min(max(-proxy.frame(in: .scrollView).minY, 0), travel))
                }
            VStack(alignment: .leading, spacing: Space.s3) {
                head
                biography
            }
            .padding(.top, room.insets.top)
            .padding(.leading, leading)
            .padding(.trailing, PersonSize.sideways.width - Space.s7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { wordsHeight = $0 }
        }
        .frame(minHeight: PersonSize.sideways.height, alignment: .top)
    }

    private var sidewaysHeight: CGFloat {
        guard expanded else { return PersonSize.sideways.height }
        // Down to the tab bar's buttons, so the count at the portrait's foot stays clear of them.
        let screen = room.insets.top + room.height + room.insets.bottom - max(room.insets.bottom, Size.target + Space.s5)
        return min(max(wordsHeight, PersonSize.sideways.height), max(screen, PersonSize.sideways.height))
    }

    /// Where words and titles start: sideways the page runs under the screen's edges, so it adds their inset.
    private var leading: CGFloat {
        isSideways ? max(room.insets.leading, Space.inset) : Space.inset
    }

    private var barTitlePoint: CGFloat {
        isSideways ? Space.s7 : portraitHeight - Space.s7 + Space.s6 - room.insets.top
    }

    // MARK: Portrait

    private func portraitButton(size: CGSize, fade: PersonPicture.Fade) -> some View {
        Button(action: openPhotos) {
            PersonPicture(image: portrait, fade: fade, canvas: theme.roles.canvas.uiColor, source: gallery)
                .frame(width: size.width, height: size.height)
                .background {
                    if portrait == nil, state.portrait == nil {
                        Image(systemName: "person.fill")
                            .font(.system(size: size.height / 3))
                            .foregroundStyle(theme.trackOff)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(BareButtonStyle())
        .disabled(photos.isEmpty || portrait == nil)
        .accessibilityLabel(photos.count == 1 ? "Photo of \(state.name)" : "\(photos.count) photos of \(state.name)")
        .accessibilityHidden(photos.isEmpty)
        .accessibilityIdentifier("person.portrait")
    }

    /// Holds its place before the photos are known, so the name beside it never wraps anew.
    private var countPill: some View {
        let isShown = photos.count > 1 && portrait != nil
        return Button(action: openPhotos) {
            HStack(spacing: Space.s2) {
                Image(systemName: "square.on.square")
                Text(verbatim: isShown ? "\(photos.count)" : "00").monospacedDigit()
            }
            .textRole(.label)
            .foregroundStyle(theme.ink)
            .padding(.horizontal, Space.s3)
            .padding(.vertical, Space.s2)
            .background {
                Capsule().fill(theme.canvas)
                Capsule().fill(theme.glassRaised)
            }
            .overlay { Capsule().strokeBorder(theme.edge, lineWidth: 1) }
            .contentShape(Capsule().inset(by: -Space.s2))
        }
        .buttonStyle(.plain)
        .fixedSize()
        .opacity(isShown ? 1 : 0)
        .allowsHitTesting(isShown)
        // The portrait says the same.
        .accessibilityHidden(true)
    }

    private func openPhotos() {
        let model = model
        gallery.open(
            photos, of: state.name, theme: theme, library: library, reduceMotion: reduceMotion
        ) { open in
            Task { await model.setGalleryOpen(open) }
        }
    }

    private func loadPortrait() async {
        guard let path = state.portrait, let library else { return }
        let request = PersonArt.request(path, server: library.server.id)
        if let hit = ImagePipeline.shared.cachedImage(request) {
            portrait = hit
            return
        }
        guard let loaded = try? await ImagePipeline.shared.image(request, library: library), !Task.isCancelled else { return }
        portrait = loaded
    }

    // MARK: Words

    private var head: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(alignment: .bottom, spacing: Space.s3) {
                Text(state.name)
                    .textRole(.display)
                    .foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .allowsHitTesting(false)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("person.name")
                if !isSideways { countPill }
            }
            if !state.facts.isEmpty {
                Text(state.facts.joined(separator: " · "))
                    .textRole(.label)
                    .foregroundStyle(theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("person.facts")
            } else if awaitsWords {
                Text(verbatim: " ")
                    .textRole(.label)
                    .accessibilityHidden(true)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headHeight = $0 }
    }

    @ViewBuilder
    private var biography: some View {
        if hasBiography {
            PersonBiography(paragraphs: state.biography, expanded: expanded, toggle: toggleBiography) { previewHeight = $0 }
        }
    }

    /// Folding a text scrolled past its start comes back to that start.
    private func toggleBiography() {
        let start = (isSideways ? room.insets.top : portraitHeight - Space.s7) + headHeight + Space.s4 - room.insets.top - Space.s4
        let back = expanded && offset.y > start
        withAnimation(Motion.spring(reduceMotion: reduceMotion)) {
            expanded.toggle()
            if back { scroll.scrollTo(y: max(start, 0)) }
        }
    }

    private var barTitle: some View {
        HStack(spacing: Space.s2) {
            if let portrait {
                Image(uiImage: portrait)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: PersonSize.barPhoto, height: PersonSize.barPhoto, alignment: .top)
                    .clipShape(Circle())
                    .accessibilityHidden(true)
            }
            Text(state.name)
                .textRole(.headline)
                .foregroundStyle(theme.ink)
                .lineLimit(1)
        }
        .opacity(showsBarTitle ? 1 : 0)
        .animation(Motion.label, value: showsBarTitle)
        .accessibilityHidden(!showsBarTitle)
    }

    // MARK: Titles

    @ViewBuilder
    private var titles: some View {
        let items = changes.shown(model.items)
        VStack(alignment: .leading, spacing: Space.s7) {
            if !items.isEmpty {
                PersonShelf(title: PersonWording.libraryHeading, leading: leading) {
                    ForEach(items) { item in
                        let zoomID = "person/\(item.ratingKey)"
                        NavigationLink(value: Route.to(item, zoomID: zoomID)) {
                            PosterCell(item: item, width: posterWidth, zoomID: zoomID)
                        }
                        .buttonStyle(.press)
                        .tileMenu(item, zoomID: zoomID)
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rowHeight = $0 }
            }
            if !model.others.isEmpty {
                PersonShelf(title: PersonWording.otherHeading, leading: leading) {
                    ForEach(model.others) { DiscoverPosterLink(title: $0, width: posterWidth, shelf: "person") }
                }
            }
            if items.isEmpty, model.others.isEmpty { withoutTitles }
        }
    }

    @ViewBuilder
    private var withoutTitles: some View {
        if state.isLoading {
            PersonShelf(title: PersonWording.libraryHeading, leading: leading) {
                ForEach(0..<8, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
                        .fill(theme.trackOff)
                        .frame(width: posterWidth, height: PosterCell.artSize(width: posterWidth).height)
                }
            }
            .accessibilityHidden(true)
        } else if state.libraryFailed {
            EmptyState(title: "Couldn't load", message: "The server didn't answer. Pull down to try again.", systemImage: "wifi.exclamationmark")
        } else {
            EmptyState(
                title: "Nothing from this person is in your libraries",
                message: "Titles with \(state.name) appear here once they are added to a library.",
                systemImage: "person.crop.rectangle"
            )
        }
    }

    /// Whole posters and half of the next, so a row shows it goes on.
    private var posterWidth: CGFloat {
        let width = isSideways ? room.width + room.insets.leading + room.insets.trailing : room.width
        let space = width - leading
        let gap = Space.s3
        let least = PersonSize.poster * (typeSize.isAccessibilitySize ? 1.4 : 1)
        let whole = max(1, ((space + gap) / (least + gap) - 0.5).rounded(.down))
        return max(((space - gap * whole) / (whole + 0.5)).rounded(.down), 1)
    }
}

/// A heading over a row of titles that runs to the screen's edge.
private struct PersonShelf<Tiles: View>: View {
    let title: String
    let leading: CGFloat
    @ViewBuilder let tiles: Tiles
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Text(title)
                .textRole(.headline)
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, leading)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Space.s3) { tiles }
            }
            .contentMargins(.horizontal, leading, for: .scrollContent)
            .scrollIndicators(.hidden)
        }
    }
}

/// Three lines of the biography, and all of it on a tap. The lines wrap the same in both states, so
/// unfolding only uncovers more; the preview's "…" fades with it.
private struct PersonBiography: View {
    /// Empty while the text is on its way: the space of three lines.
    let paragraphs: [String]
    let expanded: Bool
    let toggle: () -> Void
    /// The height the block takes folded.
    let measured: (CGFloat) -> Void

    @Environment(\.theme) private var theme
    @State private var preview: CGFloat = 0
    @State private var whole: CGFloat = 0
    /// The text without a limit, laid out as the preview is.
    @State private var unlimited: CGFloat = 0

    private var text: String { paragraphs.joined(separator: "\n") }
    private var fits: Bool { paragraphs.isEmpty || unlimited <= preview + 1 }
    private var isOpen: Bool { expanded || (fits && !paragraphs.isEmpty) }

    var body: some View {
        Button(action: toggle) {
            VStack(alignment: .leading, spacing: Space.s3) {
                HStack(alignment: .bottom, spacing: 0) {
                    words
                    Image(systemName: "chevron.down")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(theme.ink2)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                        .frame(width: PersonSize.chevron, height: Space.s6)
                        .opacity(fits ? 0 : 1)
                        .accessibilityHidden(true)
                }
                if isOpen {
                    Text(PersonWording.biographySource)
                        .textRole(.footnote)
                        .foregroundStyle(theme.ink2)
                        .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(BareButtonStyle(pressed: 0.7))
        .disabled(fits)
        .accessibilityLabel(expanded || fits ? "\(text) \(PersonWording.biographySource)" : text)
        .accessibilityAddTraits(fits ? .isStaticText : .isButton)
        .accessibilityValue(fits ? "" : expanded ? "Expanded" : "Collapsed")
        .accessibilityHidden(paragraphs.isEmpty)
        .accessibilityIdentifier("person.biography")
        .onChange(of: preview, initial: true) { measured(preview) }
    }

    private var words: some View {
        ZStack(alignment: .topLeading) {
            Text(text)
                .textRole(.body)
                .lineLimit(3, reservesSpace: paragraphs.isEmpty)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { preview = $0 }
                .opacity(isOpen ? 0 : 1)
            if preview > 0, !paragraphs.isEmpty { full }
        }
        .foregroundStyle(theme.ink)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: preview == 0 ? nil : isOpen ? whole : preview, alignment: .top)
        .clipped()
    }

    @ViewBuilder
    private var full: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                Text(paragraph)
                    .textRole(.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { whole = $0 }
        .opacity(isOpen ? 1 : 0)
        Text(text)
            .textRole(.body)
            .fixedSize(horizontal: false, vertical: true)
            .hidden()
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { unlimited = $0 }
    }
}

/// A button without a face of its own: a picture stays as it is under the finger, words dim a little.
/// The plain style would also fade a button that is disabled because there is nothing to open.
private struct BareButtonStyle: ButtonStyle {
    var pressed: Double = 1

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? pressed : 1)
    }
}
