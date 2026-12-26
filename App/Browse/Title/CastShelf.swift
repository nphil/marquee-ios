import MarqueeCore
import SwiftUI

/// One person of a title's cast.
struct CastEntry: Identifiable {
    let id: Int
    let subject: PersonSubject
    /// Names the person's page; nil where the server knows only a name.
    let key: String?

    static func cast(of item: PlexMetadata) -> [CastEntry] {
        item.roles.prefix(30).enumerated().map { place, role in
            CastEntry(id: place, subject: PersonSubject(role, in: item), key: role.id.map { "\($0)" })
        }
    }

    static func cast(_ members: [SeerrCastMember]) -> [CastEntry] {
        members.prefix(30).enumerated().map { place, member in
            CastEntry(id: place, subject: PersonSubject(member), key: "tmdb.\(member.tmdbID)")
        }
    }
}

/// Circular photos at 72 pt with Caption names (DESIGN §8.3 item 7); initials where the server has no photo.
struct CastShelf: View {
    let people: [CastEntry]

    @Environment(\.theme) private var theme
    private static let photo: CGFloat = 72

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            ShelfHeader(title: "Cast")
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Space.s3) {
                    ForEach(people) { person in
                        if let key = person.key {
                            NavigationLink(value: Route.person(person.subject)) {
                                card(person.subject)
                            }
                            .buttonStyle(.press)
                            .accessibilityHint("Shows who they are and their titles")
                            .accessibilityIdentifier("cast.\(key)")
                        } else {
                            card(person.subject)
                        }
                    }
                }
            }
            .contentMargins(.horizontal, Space.inset, for: .scrollContent)
            .scrollIndicators(.hidden)
        }
    }

    private func card(_ person: PersonSubject) -> some View {
        VStack(spacing: Space.s1) {
            CastPhoto(person: person, size: Self.photo)
            Text(person.name)
                .textRole(.caption)
                .foregroundStyle(theme.ink)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            if let character = person.character, !character.isEmpty {
                Text(character)
                    .textRole(.caption)
                    .foregroundStyle(theme.ink2)
                    .lineLimit(2)
            }
        }
        .frame(width: Self.photo + Space.s5)
        .accessibilityElement(children: .combine)
    }
}

/// A cast photo, or the person's initials on the placeholder fill, as Contacts and the TV app show someone
/// without one: a row of identical silhouettes says nothing.
private struct CastPhoto: View {
    let person: PersonSubject
    let size: CGFloat

    @Environment(\.theme) private var theme

    var body: some View {
        if let portrait = person.portrait, !portrait.isEmpty {
            PlexArtView(path: portrait, size: CGSize(width: size, height: size), placeholder: "person.fill")
                .clipShape(Circle())
        } else {
            Text(initials)
                .font(.custom(Manrope.semiBold.rawValue, fixedSize: size * 0.36))
                .foregroundStyle(theme.ink2)
                .frame(width: size, height: size)
                .background(theme.trackOff, in: Circle())
                .accessibilityHidden(true)
        }
    }

    /// "HR" for Halina Reijn: the first letters of the first and last names.
    private var initials: String {
        let names = person.name.split(separator: " ")
        let letters = [names.first?.first, names.count > 1 ? names.last?.first : nil].compactMap(\.self)
        return String(letters).uppercased()
    }
}

/// The server's related titles as poster shelves; quietly absent when it has none or cannot say.
struct RelatedShelves: View {
    let ratingKey: String

    @Environment(\.plexLibrary) private var library
    @State private var hubs: [PlexHub] = []

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s7) {
            ForEach(hubs) { PosterShelf(hub: $0) }
        }
        .task(id: library?.instance) {
            guard let library else { return }
            let key = ratingKey
            let related = (try? await library.related(to: key)) ?? []
            hubs = related.filter { !$0.items.isEmpty }
        }
    }
}
