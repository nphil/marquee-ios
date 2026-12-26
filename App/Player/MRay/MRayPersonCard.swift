import MarqueeCore
import SwiftUI

/// Who a tapped face is and what else they are in: a floating card beside the picture on a sideways screen, a sheet
/// under it upright. The app's own pages open from it over the paused player, so closing them comes back to the
/// same spot.
struct MRayPersonCard: View {
    let person: MRayPerson
    let model: PlayerModel
    let inSheet: Bool
    /// One of the app's pages is open over the player.
    @Binding var browsing: Bool
    /// The height the content wants, for the sheet's detent.
    var measured: (CGFloat) -> Void = { _ in }
    let close: () -> Void

    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var titles: [PlexMetadata]?
    @State private var failed = false
    /// The person's id in this library, which M-Ray's own people come without.
    @State private var plexID: String?
    @State private var page: MRayPage?
    @State private var width = PauseSize.card

    private var inset: CGFloat { Space.s5 }

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // A sheet paints its own ground, and the colour is a little see-through: twice shows as a second tone.
        .background(inSheet ? .clear : theme.sheet, in: shape)
        .clipShape(shape)
        .overlay { if !inSheet { shape.strokeBorder(theme.edge, lineWidth: 1) } }
        .task(id: person.id) { await load() }
        .onChange(of: page != nil) { _, open in browsing = open }
        .onDisappear { browsing = false }
        .sheet(item: $page) { page in
            MRayBrowser(page: page, theme: theme, scheme: scheme)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, close)
        .accessibilityIdentifier("mray.card")
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: inSheet ? 0 : Radius.sheet, style: .continuous)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            header
                .padding(.horizontal, inset)
            shelf
            if inSheet, hasPage {
                Button(action: seeAll) {
                    Text("See all titles")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.pill)
                .padding(.horizontal, inset)
                .accessibilityIdentifier("mray.card.seeAll")
            }
        }
        .padding(.top, inSheet ? Space.s6 : Space.s4)
        .padding(.bottom, inset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured($0) }
    }

    @ViewBuilder
    private var header: some View {
        // Large text takes the card's whole width, or a surname breaks inside.
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Space.s2) {
                HStack(alignment: .top) {
                    photo
                    Spacer(minLength: 0)
                    closeButton
                }
                name
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
            }
        } else {
            HStack(alignment: .top, spacing: Space.s3) {
                HStack(spacing: Space.s3) {
                    photo
                    name
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                closeButton
            }
        }
    }

    private var photo: some View {
        MRayPhoto(person: person, size: inSheet ? PauseSize.sheetPhoto : PauseSize.cardPhoto)
    }

    private var name: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Text(person.name)
                .textRole(.title)
                .foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text([person.character, model.title].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                .textRole(.footnote)
                .foregroundStyle(theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var closeButton: some View {
        Button(action: close) { Image(systemName: "xmark") }
            .buttonStyle(.round)
            .accessibilityLabel("Close")
            .accessibilityIdentifier("mray.card.close")
    }

    // MARK: Titles

    @ViewBuilder
    private var shelf: some View {
        if let titles, titles.isEmpty {
            note("Nothing else in your libraries.")
        } else if failed {
            note("Couldn't load their titles.")
        } else {
            VStack(alignment: .leading, spacing: Space.s2) {
                HStack(alignment: .firstTextBaseline) {
                    MRayHeading(text: "Also in your libraries")
                    Spacer(minLength: Space.s2)
                    seeAllLink
                }
                .padding(.horizontal, inset)
                posters(width: posterWidth(in: width))
            }
        }
    }

    /// The person's page has something to show: their titles here, or what TMDB knows of them.
    private var hasPage: Bool { plexID != nil || person.tmdbID != nil }

    @ViewBuilder
    private var seeAllLink: some View {
        if !inSheet, hasPage {
            Button("See all", action: seeAll)
                .textRole(.footnoteStrong)
                .foregroundStyle(theme.accentText)
                .buttonStyle(.plain)
                .contentShape(Rectangle().inset(by: -Space.s4))
                .accessibilityIdentifier("mray.card.seeAll")
        }
    }

    private func note(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text)
                .textRole(.footnote)
                .foregroundStyle(theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.s2)
            seeAllLink
        }
        .padding(.horizontal, inset)
    }

    /// Whole posters and half of the next, so the row shows it goes on.
    private func posterWidth(in width: CGFloat) -> CGFloat {
        let room = width - inset
        let gap = Space.s3
        let least = PauseSize.poster * (typeSize.isAccessibilitySize ? 1.4 : 1)
        let whole = max(1, ((room + gap) / (least + gap) - 0.5).rounded(.down))
        return ((room - gap * whole) / (whole + 0.5)).rounded(.down)
    }

    private func posters(width: CGFloat) -> some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: Space.s3) {
                if let titles {
                    ForEach(titles) { item in
                        Button { page = .title(item) } label: { poster(item, width: width) }
                            .buttonStyle(PressButtonStyle(cornerRadius: Radius.control))
                            .accessibilityElement(children: .ignore)
                            .accessibilityAddTraits(.isButton)
                            .accessibilityLabel(item.spokenSummary)
                            .accessibilityIdentifier("mray.title.\(item.ratingKey)")
                    }
                } else {
                    ForEach(0..<4, id: \.self) { _ in poster(nil, width: width) }
                }
            }
            .padding(.horizontal, inset)
        }
        .scrollIndicators(.hidden)
        .scrollDisabled(titles == nil)
    }

    /// Without an item, the space one takes while the titles load.
    private func poster(_ item: PlexMetadata?, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Group {
                if let item {
                    PlexArtView(path: item.posterPath, size: PosterCell.artSize(width: width))
                } else {
                    theme.trackOff.frame(width: width, height: PosterCell.artSize(width: width).height)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            Text(item?.posterTitle ?? " ")
                .textRole(.caption)
                .foregroundStyle(theme.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
        .frame(width: width, alignment: .leading)
    }

    private func seeAll() {
        var subject = PersonSubject(person, playing: model.item)
        subject.plexPersonID = subject.plexPersonID ?? plexID
        page = .person(subject)
    }

    private func load() async {
        let library = model.library
        do {
            var id = person.plexPersonID
            if id == nil {
                id = try await library.search(person.name).flatMap(\.directories)
                    .first { ($0.tag ?? $0.title).localizedCaseInsensitiveCompare(person.name) == .orderedSame && $0.id != nil }?.id
            }
            guard let id else {
                titles = []
                return
            }
            plexID = id
            let playing = [model.item.ratingKey, model.item.grandparentRatingKey].compactMap { $0 }
            let found = try await library.titles(ofPerson: id)
                .filter { !playing.contains($0.ratingKey) }
                .sorted { ($0.originallyAvailableAt ?? "\($0.year ?? 0)") > ($1.originallyAvailableAt ?? "\($1.year ?? 0)") }
            guard !Task.isCancelled else { return }
            titles = found
        } catch {
            guard !Task.isCancelled else { return }
            Diag.event(.player, "mray.person.failed", ["error": error], .notice)
            failed = true
        }
    }
}

/// A page of the app opened from the person card.
enum MRayPage: Identifiable {
    case person(PersonSubject)
    case title(PlexMetadata)

    var id: String {
        switch self {
        case .person(let subject): subject.diagName
        case .title(let item): "title/\(item.ratingKey)"
        }
    }
}

/// The app's own browsing over the paused player. Done, or a pull down, comes back to the picture.
private struct MRayBrowser: View {
    let page: MRayPage
    let theme: Theme
    let scheme: ColorScheme

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var toasts = ToastCenter()
    @State private var followUp = DeletionFollowUp()

    var body: some View {
        BrowseStack(tab: "player") {
            Group {
                switch page {
                case .person(let subject): PersonView(subject: subject)
                case .title(let item): DetailView(ratingKey: item.ratingKey)
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("mray.browse.done")
                }
            }
        }
        .browsePages(session, tabs: TabSelection(tabs: []), toasts: toasts, followUp: followUp)
        .environment(\.theme, theme)
        .tint(theme.accent)
        .presentationBackground(theme.canvas)
        .preferredColorScheme(scheme)
    }
}
