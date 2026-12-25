import MarqueeCore
import SwiftUI

struct MRayPhoto: View {
    let person: MRayPerson
    let size: CGFloat

    var body: some View {
        PlexArtView(path: person.photo, size: CGSize(width: size, height: size), placeholder: "person.fill")
            .clipShape(Circle())
    }
}

struct MRayHeading: View {
    let text: String
    @Environment(\.theme) private var theme

    var body: some View {
        Text(text)
            .textRole(.section)
            .foregroundStyle(theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A name over a role, wrapped rather than cut past the width a tag allows.
struct MRayName: View {
    let person: MRayPerson
    /// The first name alone.
    var short = false
    @Environment(\.theme) private var theme
    @ScaledMetric(relativeTo: .footnote) private var width = PauseSize.tagText

    var body: some View {
        MRayFit(width: min(width, PauseSize.tagText * 1.6)) {
            VStack(alignment: .leading, spacing: 0) {
                Text(short ? person.firstName : person.name)
                    .textRole(.footnoteStrong)
                    .foregroundStyle(theme.ink)
                if !short, let character = person.character, !character.isEmpty {
                    Text(character)
                        .textRole(.caption)
                        .foregroundStyle(theme.ink2)
                }
            }
            .multilineTextAlignment(.leading)
        }
    }
}

/// As wide as its content wants, up to a limit; a flexible frame would always take the limit or overflow it.
private struct MRayFit: Layout {
    let width: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let view = subviews.first else { return .zero }
        let wanted = view.sizeThatFits(.unspecified).width.rounded(.up)
        return view.sizeThatFits(ProposedViewSize(width: min(wanted, width, proposal.width ?? .infinity), height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width.rounded(.up), height: nil))
    }
}

/// The name beside a face: photo, name and role, or on an upright phone a small chip with the first name.
struct MRayTag: View {
    let person: MRayPerson
    let short: Bool
    let chip: Bool
    @Environment(\.theme) private var theme

    var body: some View {
        if chip {
            Text(person.firstName)
                .textRole(.captionStrong)
                .foregroundStyle(theme.ink)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, Space.s2)
                .frame(minHeight: PauseSize.chip)
                .background(theme.sheet, in: Capsule())
                .overlay(Capsule().strokeBorder(theme.edge, lineWidth: 1))
        } else {
            let shape = RoundedRectangle(cornerRadius: PauseSize.tagPhoto / 2 + Space.s1, style: .continuous)
            HStack(spacing: Space.s2) {
                MRayPhoto(person: person, size: PauseSize.tagPhoto)
                MRayName(person: person, short: short)
            }
            .padding(.leading, Space.s1)
            .padding(.trailing, Space.s3)
            .padding(.vertical, Space.s1)
            .background(theme.sheet, in: shape)
            .overlay(shape.strokeBorder(theme.edge, lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: Space.s2, y: Space.s1)
        }
    }
}

/// The trivia, one fact at a time; a tap shows the next.
struct MRayTriviaCard: View {
    let facts: [MRayTrivia]
    let surface: Color
    @Environment(\.theme) private var theme
    @State private var index = 0

    var body: some View {
        let shown = min(index, facts.count - 1)
        let shape = RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
        if facts.indices.contains(shown) {
            let fact = facts[shown]
            Button {
                guard facts.count > 1 else { return }
                withAnimation(Motion.label) { index = (shown + 1) % facts.count }
            } label: {
                HStack(alignment: .top, spacing: Space.s3) {
                    Text(fact.text)
                        .textRole(.footnote)
                        .foregroundStyle(theme.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id(shown)
                        .transition(.opacity)
                    VStack(spacing: Space.s2) {
                        MRaySourceMark(letter: fact.badge)
                        if facts.count > 1 {
                            HStack(spacing: Space.s1) {
                                ForEach(facts.indices, id: \.self) { i in
                                    Circle()
                                        .fill(i == shown ? theme.ink : theme.trackOff)
                                        .frame(width: PauseSize.dot, height: PauseSize.dot)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, Space.s4)
                .padding(.vertical, Space.s3)
                .frame(minHeight: Size.target)
                .background(surface, in: shape)
                .overlay(shape.strokeBorder(theme.edge, lineWidth: 1))
                .contentShape(shape)
            }
            .buttonStyle(PressButtonStyle(cornerRadius: Radius.row))
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(facts.count > 1 ? .isButton : .isStaticText)
            .accessibilityLabel("Trivia. \(fact.text)")
            .accessibilityValue("From \(fact.badge == "F" ? "Fandom" : "Wikipedia")" + (facts.count > 1 ? ", \(shown + 1) of \(facts.count)" : ""))
            .accessibilityHint(facts.count > 1 ? "Shows the next one" : "")
            .accessibilityIdentifier("mray.trivia")
        }
    }
}

/// Where a fact is from: a circled W (Wikipedia) or F (Fandom).
private struct MRaySourceMark: View {
    let letter: String
    @Environment(\.theme) private var theme
    @ScaledMetric(relativeTo: .caption) private var size = PauseSize.mark

    var body: some View {
        Text(letter)
            .textRole(.captionStrong)
            .foregroundStyle(theme.ink2)
            .frame(width: size, height: size)
            .overlay(Circle().strokeBorder(theme.ink2, lineWidth: 1.5))
    }
}

/// Things arrive one after the other, the first six 30 ms apart: a fade and a short rise.
struct MRayRise: ViewModifier {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : Space.s4)
            .onAppear {
                withAnimation(Motion.spring(reduceMotion: reduceMotion).delay(reduceMotion ? 0 : Double(min(index, 5)) * 0.03)) { shown = true }
            }
    }
}

extension View {
    /// How VoiceOver reads a person's button: name, character, what a tap does.
    func mrayPerson(_ person: MRayPerson) -> some View {
        accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel([person.name, person.character].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
            .accessibilityHint("Shows more with \(person.firstName)")
    }
}
