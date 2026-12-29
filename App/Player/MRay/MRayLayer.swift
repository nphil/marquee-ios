import MarqueeCore
import SwiftUI

/// What the viewer opened on M-Ray's pause screen.
struct MRayStage: Equatable {
    enum Panel { case cast, trivia }

    var person: MRayPerson?
    /// Sideways only: upright, the cast and the trivia are in the list under the picture.
    var panel: Panel?
    /// The trivia opened by itself; closed, it stays closed for this pause.
    var offeredTrivia = false
    /// A page of the app opened from the person card covers the player.
    var browsing = false
}

/// Where things are, in screen points, safe areas included.
struct MRayGeometry: Equatable {
    var screen: CGSize
    var safe: EdgeInsets
    /// The film picture as drawn; it may reach past the screen when zoomed.
    var picture: CGRect
    /// The subtitle on screen.
    var captions: CGRect?

    var sideways: Bool { screen.width > screen.height }

    var visible: CGRect {
        let area = picture.intersection(CGRect(origin: .zero, size: screen))
        return area.isNull ? CGRect(origin: .zero, size: screen) : area
    }

    /// The person card on a sideways screen.
    var card: CGRect {
        let right = screen.width - max(safe.trailing, Space.s3)
        let top = max(safe.top, Space.s3)
        return CGRect(x: right - PauseSize.card, y: top, width: PauseSize.card, height: screen.height - top - max(safe.bottom, Space.s3))
    }

    /// The upright picture: full width under the header, and at most this share of the height.
    static func upright(video: CGSize, screen: CGSize, top: CGFloat) -> CGRect {
        let aspect = video.width > 0 && video.height > 0 ? video.width / video.height : 16 / 9
        let height = min(screen.width / aspect, screen.height * 0.45)
        return CGRect(x: (screen.width - height * aspect) / 2, y: top, width: height * aspect, height: height)
    }
}

/// M-Ray's pause screen (DESIGN §8.6.2): only Play over the picture, a name beside each face, and one quiet row of
/// time, cast, trivia and ⋯. Upright, the picture moves up and the rest is a list under it. It stands in for the
/// player's controls, so everything here is in the player's dark theme except the person card.
struct MRayLayer: View {
    let model: PlayerModel
    let state: MRayState
    let frames: TrickplayFrames
    let geometry: MRayGeometry
    /// The screen dimmed after two untouched minutes: the names rest too.
    let dimmed: Bool
    let outerTheme: Theme
    let outerScheme: ColorScheme
    @Binding var stage: MRayStage
    @Binding var header: CGFloat
    /// The top of what stands at the foot of a sideways screen, for the subtitles to clear.
    @Binding var floor: CGFloat
    let minimise: () -> Void

    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Each tag's size as drawn, with the role and with the first name alone.
    @State private var sizes: [TagKey: CGSize] = [:]
    @State private var plateHeight: CGFloat = 0
    /// Play starts where the controls had it, in the middle of the screen.
    @State private var settled = false
    /// Where a tall plate moved Play to: it stays there until playback resumes or the phone turns.
    @State private var shiftedPlay: CGFloat?

    private struct TagKey: Hashable {
        let id: String
        let short: Bool
        let chip: Bool
        let type: DynamicTypeSize
    }

    private var spring: Animation { Motion.spring(reduceMotion: reduceMotion) }
    private var sideways: Bool { geometry.sideways }
    private var large: Bool { typeSize.isAccessibilitySize }
    private var showsNames: Bool { state.phase == .ready && stage.person == nil && !dimmed }

    var body: some View {
        let placed = placement
        let plate = plate(placed)
        ZStack(alignment: .topLeading) {
            measuring
            if let person = stage.person, sideways, let face = state.faces.first(where: { $0.id == person.id }) {
                spotlight(rect(of: face))
            }
            if sideways {
                foot(plate)
            } else {
                upright
            }
            if showsNames { names(placed) }
            if stage.person != nil, !sideways { scrim }
            play(at: playCentre(plate))
            if let person = stage.person, sideways { card(person) }
        }
        .frame(width: geometry.screen.width, height: geometry.screen.height, alignment: .topLeading)
        .overlayPreferenceValue(SeekPreviewKey.self) { SeekPreviewLayer(state: $0) }
        .animation(spring, value: state)
        .animation(spring, value: stage)
        .onChange(of: footTop(plate), initial: true) { _, top in floor = top }
        .onChange(of: playShift(plate)) { _, shift in
            if let shift { shiftedPlay = min(shift, shiftedPlay ?? shift) }
        }
        .onChange(of: geometry.screen) { shiftedPlay = nil }
        .onChange(of: sideways && !state.trivia.isEmpty, initial: true) { offerTrivia() }
        .onAppear { withAnimation(spring) { settled = true } }
        // One group for VoiceOver, Play first.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mray")
    }

    // MARK: Names on faces

    private var style: MRayLayoutRequest.Style { sideways ? (large ? .firstNames : .tags) : .chips }

    private func key(_ face: MRayFace, short: Bool) -> TagKey {
        TagKey(id: face.id, short: short, chip: !sideways, type: typeSize)
    }

    private func isMeasured(_ face: MRayFace) -> Bool {
        sizes[key(face, short: true)] != nil && (style != .tags || sizes[key(face, short: false)] != nil)
    }

    /// Both forms of every tag, laid out unseen: the placement needs their real sizes.
    private var measuring: some View {
        ZStack {
            ForEach(state.faces) { face in
                ForEach(style == .tags ? [true, false] : [true], id: \.self) { short in
                    let key = key(face, short: short)
                    MRayTag(person: face.person, short: short, chip: !sideways)
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { sizes[key] = $0 }
                }
            }
        }
        .fixedSize()
        .hidden()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var placement: MRayLayoutResult? {
        guard showsNames, !state.faces.isEmpty, state.faces.allSatisfy(isMeasured) else { return nil }
        let screen = geometry.screen
        var keepOut: [CGRect] = []
        if let captions = geometry.captions { keepOut.append(captions) }
        var row: CGRect?
        if sideways {
            keepOut.append(CGRect(x: 0, y: bar.minY - Space.s2, width: screen.width, height: screen.height))
            if stage.panel == nil {
                row = panelRect(width: bar.width, height: max(plateHeight, PauseSize.castPhoto + Space.s7))
            } else {
                keepOut.append(panelRect(width: stage.panel == .trivia ? triviaWidth : bar.width, height: plateHeight))
            }
        }
        let play = CGRect(x: geometry.visible.midX - Size.control / 2, y: geometry.visible.midY - Size.control / 2, width: Size.control, height: Size.control)
        func size(_ face: MRayFace, short: Bool) -> MRaySize {
            let size = sizes[key(face, short: short)] ?? .zero
            return MRaySize(width: size.width, height: size.height)
        }
        return MRayTagLayout.place(MRayLayoutRequest(
            faces: state.faces.map { .init(id: $0.id, box: $0.box, fullSize: size($0, short: style != .tags), firstNameSize: size($0, short: true)) },
            picture: MRayRect(geometry.picture), screen: MRaySize(width: screen.width, height: screen.height),
            safeArea: MRayInsets(top: geometry.safe.top, left: geometry.safe.leading, bottom: 0, right: geometry.safe.trailing),
            play: MRayRect(play), keepOut: keepOut.map(MRayRect.init), castRow: row.map(MRayRect.init), style: style
        ))
    }

    private func rect(of face: MRayFace) -> CGRect {
        let picture = geometry.picture
        return CGRect(
            x: picture.minX + face.box.x * picture.width, y: picture.minY + face.box.y * picture.height,
            width: face.box.width * picture.width, height: face.box.height * picture.height
        )
    }

    @ViewBuilder
    private func names(_ placed: MRayLayoutResult?) -> some View {
        // The face answers a tap as its tag does. VoiceOver has the tag, or the cast row's entry.
        ForEach(state.faces) { face in
            let rect = rect(of: face)
            Button { open(face.person) } label: { Color.clear.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
                .accessibilityHidden(true)
        }
        if let placed {
            ForEach(Array(placed.tags.enumerated()), id: \.element.id) { index, tag in
                if let face = state.faces.first(where: { $0.id == tag.id }) {
                    Button { open(face.person) } label: {
                        MRayTag(person: face.person, short: placed.usesFirstNames, chip: !sideways)
                    }
                    .buttonStyle(PressButtonStyle(cornerRadius: Radius.sheet))
                    // A chip is small; the ground around it answers too.
                    .contentShape(Rectangle().inset(by: sideways ? 0 : -Space.s3))
                    .mrayPerson(face.person)
                    .accessibilityIdentifier("mray.tag.\(face.id)")
                    .modifier(MRayRise(index: index))
                    .frame(width: tag.rect.width, height: tag.rect.height)
                    .position(x: tag.rect.x + tag.rect.width / 2, y: tag.rect.y + tag.rect.height / 2)
                    .transition(.opacity)
                }
            }
        }
    }

    /// The face whose card is open stays bright; the rest of the picture steps back a little.
    private func spotlight(_ face: CGRect) -> some View {
        Rectangle()
            .fill(Color.black.opacity(0.3))
            .overlay {
                Ellipse()
                    .frame(width: face.width * 2, height: face.height * 1.8)
                    .blur(radius: Space.s6)
                    .position(x: face.midX, y: face.midY)
                    .blendMode(.destinationOut)
            }
            .compositingGroup()
            .allowsHitTesting(false)
            .transition(.opacity)
    }

    /// Behind the upright person sheet, under Play: the system's own dimming differs between light and dark.
    private var scrim: some View {
        Color.black.opacity(0.5)
            .contentShape(Rectangle())
            .onTapGesture { stage.person = nil }
            .accessibilityHidden(true)
            .transition(.opacity)
    }

    private func open(_ person: MRayPerson) {
        Haptics.selection()
        stage.person = person
    }

    // MARK: Play

    private func playCentre(_ plate: Plate?) -> CGPoint {
        guard settled || sideways else { return CGPoint(x: geometry.screen.width / 2, y: geometry.screen.height / 2) }
        let picture = geometry.visible
        var centre = CGPoint(x: picture.midX, y: picture.midY)
        if sideways, stage.person != nil, centre.x + playClear > geometry.card.minX {
            centre.x = (max(picture.minX, geometry.safe.leading) + geometry.card.minX) / 2
        }
        if sideways, let shift = [shiftedPlay, playShift(plate)].compactMap({ $0 }).min() { centre.y = shift }
        return centre
    }

    /// Half of Play and the room it keeps around itself.
    private var playClear: CGFloat { Size.control / 2 + Space.s4 }

    /// The most a plate can be tall before Play has to move out of its way.
    private var plateRoom: CGFloat { bar.minY - Space.s1 - geometry.visible.midY - playClear }

    /// Where Play goes when the plate leaves it no room, which only the accessibility text sizes do.
    private func playShift(_ plate: Plate?) -> CGFloat? {
        guard sideways, large, plate != nil, plateHeight > plateRoom else { return nil }
        let top = bar.minY - Space.s1 - plateHeight
        return max(geometry.safe.top + playClear, (max(geometry.visible.minY, geometry.safe.top) + top) / 2)
    }

    private func play(at centre: CGPoint) -> some View {
        Button {
            Haptics.impact(.medium)
            model.togglePlay()
        } label: {
            Image(systemName: "play.fill")
        }
        .buttonStyle(PlayerButtonStyle(prominent: true))
        .shadow(color: .black.opacity(0.35), radius: Space.s3, y: Space.s1)
        .overlay {
            if model.isWaiting {
                LoadingArc(diameter: 68, fraction: model.loadFraction)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityLabel("Play")
        .accessibilityIdentifier("player.playPause")
        .accessibilitySortPriority(1)
        .position(centre)
    }

    // MARK: Sideways

    /// The one quiet row: time, cast, trivia and ⋯.
    private var bar: CGRect {
        let left = max(geometry.safe.leading, Space.inset)
        let right = stage.person == nil ? geometry.screen.width - max(geometry.safe.trailing, Space.inset) : geometry.card.minX - Space.s4
        return CGRect(
            x: left, y: geometry.screen.height - max(geometry.safe.bottom, Space.s2) - Space.s1 - Size.target,
            width: right - left, height: Size.target
        )
    }

    /// Beside Play, so however tall the fact is Play stays; large text needs the width more.
    private var triviaWidth: CGFloat {
        min(PauseSize.trivia, large ? bar.width : bar.maxX - geometry.visible.midX - playClear)
    }

    private func panelRect(width: CGFloat, height: CGFloat) -> CGRect {
        CGRect(x: bar.maxX - width, y: bar.minY - Space.s1 - height, width: width, height: height)
    }

    /// What stands above the row on a sideways screen.
    private enum Plate: Equatable {
        case cast(String, [MRayPerson], finding: Bool)
        case trivia
    }

    /// The panel the viewer opened; else the cast when there are no faces to name, and faces without room for a
    /// name among those that have one.
    private func plate(_ placed: MRayLayoutResult?) -> Plate? {
        guard sideways, stage.person == nil, !dimmed, state.phase != .hidden else { return nil }
        if stage.panel == .trivia, !state.trivia.isEmpty { return .trivia }
        let everyone = state.castRow(unplaced: placed?.fallback ?? [])
        if stage.panel == .cast || state.phase != .ready {
            guard !everyone.isEmpty || state.phase == .finding else { return nil }
            return .cast(castHeading, everyone, finding: state.phase == .finding)
        }
        guard let placed, !placed.fallback.isEmpty else { return nil }
        let unnamed = state.faces.filter { placed.fallback.contains($0.id) }.map(\.person)
        return .cast("In this scene", unnamed, finding: false)
    }

    private var castHeading: String { state.isVoiceCast ? "Voice cast" : "Cast" }

    private func footTop(_ plate: Plate?) -> CGFloat {
        guard sideways else { return geometry.screen.height }
        return plate == nil ? bar.minY : bar.minY - Space.s1 - plateHeight
    }

    @ViewBuilder
    private func foot(_ plate: Plate?) -> some View {
        LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
            .frame(width: geometry.screen.width, height: PauseSize.shade)
            .position(x: geometry.screen.width / 2, y: geometry.screen.height - PauseSize.shade / 2)
            .allowsHitTesting(false)
        if plate == .trivia, state.phase == .finding, !large {
            // The open trivia takes the cast's place, which carries this note otherwise.
            let width = bar.width - triviaWidth - Space.s4
            castPlate(castHeading, [], finding: true)
                .frame(width: width, height: bar.minY - Space.s1, alignment: .bottomLeading)
                .position(x: bar.minX + width / 2, y: (bar.minY - Space.s1) / 2)
                .transition(.opacity)
        }
        if let plate {
            let width = plate == .trivia ? triviaWidth : bar.width
            Group {
                switch plate {
                case .trivia:
                    MRayTriviaCard(facts: state.trivia, surface: theme.sheet)
                case .cast(let heading, let people, let finding):
                    castPlate(heading, people, finding: finding)
                }
            }
            .frame(width: width, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { plateHeight = $0 }
            .frame(maxHeight: plate == .trivia || large ? nil : plateRoom, alignment: .bottomLeading)
            .frame(width: width, height: bar.minY - Space.s1, alignment: .bottomLeading)
            .position(x: bar.maxX - width / 2, y: (bar.minY - Space.s1) / 2)
            .transition(.opacity)
        }
        HStack(spacing: Space.s2) {
            Scrubber(model: model, frames: frames, slim: true)
            if stage.person == nil, state.phase == .ready || stage.panel == .trivia, !state.cast.isEmpty { castPill }
            if stage.person == nil, !state.trivia.isEmpty {
                Button { toggle(.trivia) } label: { Image(systemName: stage.panel == .trivia ? "lightbulb.fill" : "lightbulb") }
                    .buttonStyle(PlayerButtonStyle(size: Size.target))
                    .accessibilityLabel("Trivia")
                    .accessibilityAddTraits(stage.panel == .trivia ? .isSelected : [])
                    .accessibilityIdentifier("mray.triviaButton")
            }
            moreButton
        }
        .frame(width: bar.width, height: bar.height)
        .position(x: bar.midX, y: bar.midY)
    }

    private func toggle(_ panel: MRayStage.Panel) {
        Haptics.selection()
        // Without faces the cast is what shows when nothing is open.
        stage.panel = stage.panel == panel || (panel == .cast && state.phase != .ready) ? nil : panel
    }

    /// The first fact opens by itself, once per pause. The accessibility text sizes leave it to the button: there it
    /// takes the whole width.
    private func offerTrivia() {
        guard sideways, !large, !state.trivia.isEmpty, !stage.offeredTrivia else { return }
        stage.offeredTrivia = true
        if stage.panel == nil { stage.panel = .trivia }
    }

    private var castPill: some View {
        let shown = state.castRow(unplaced: []).prefix(3)
        let more = state.cast.count - shown.count
        return Button { toggle(.cast) } label: {
            HStack(spacing: Space.s2) {
                HStack(spacing: -Space.s3) {
                    ForEach(shown) { person in
                        MRayPhoto(person: person, size: PauseSize.tagPhoto)
                    }
                }
                if more > 0 {
                    Text("+\(more)")
                        .monospacedDigit()
                        .textRole(.footnoteStrong)
                        .foregroundStyle(theme.ink)
                }
            }
            .padding(.leading, Space.s2)
            .padding(.trailing, more > 0 ? Space.s4 : Space.s2)
            .frame(minHeight: Size.target)
            .background(theme.glass, in: Capsule())
            .overlay(Capsule().strokeBorder(theme.edge, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(PressButtonStyle(cornerRadius: Radius.card))
        .fixedSize()
        .accessibilityLabel("\(castHeading), \(state.cast.count) \(state.cast.count == 1 ? "person" : "people")")
        .accessibilityAddTraits(stage.panel == .cast ? .isSelected : [])
        .accessibilityIdentifier("mray.castPill")
    }

    /// ⋯ brings the usual controls, with everything they hold and a way back.
    private var moreButton: some View {
        Button { model.leaveMRay() } label: { Image(systemName: "ellipsis") }
            .buttonStyle(PlayerButtonStyle(size: Size.target))
            .accessibilityLabel("Show controls")
            .accessibilityIdentifier("mray.more")
    }

    private func castPlate(_ heading: String, _ people: [MRayPerson], finding: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        return Group {
            if people.isEmpty {
                findingNote
                    .padding(.horizontal, Space.s4)
                    .padding(.vertical, Space.s3)
            } else if large {
                // Large text leaves no room for a heading over the picture; the note stays while M-Ray looks.
                VStack(alignment: .leading, spacing: Space.s2) {
                    if finding { findingNote.padding(.horizontal, Space.s4) }
                    castRow(people, photo: PauseSize.castPhoto, short: true, inset: Space.s4)
                }
                .padding(.vertical, Space.s3)
            } else {
                // The heading over the row, or in it on a low screen or with larger text: Play keeps its place.
                ViewThatFits(in: .vertical) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: Space.s3) {
                            MRayHeading(text: heading)
                            Spacer(minLength: 0)
                            if finding { findingNote }
                        }
                        .padding(.horizontal, Space.s4)
                        castRow(people, photo: PauseSize.castPhoto, short: false, inset: Space.s4)
                    }
                    HStack(spacing: Space.s4) {
                        MRayHeading(text: heading).fixedSize()
                        castRow(people, photo: PauseSize.castPhoto, short: false, inset: 0)
                        if finding { findingNote.fixedSize() }
                    }
                    .padding(.horizontal, Space.s4)
                }
                .padding(.vertical, Space.s1)
            }
        }
        .frame(maxWidth: people.isEmpty ? nil : .infinity, alignment: .leading)
        .background(theme.sheet, in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(theme.edge, lineWidth: 1))
    }

    private var findingNote: some View {
        HStack(spacing: Space.s2) {
            ProgressView().controlSize(.small)
            Text(MRayWording.finding)
                .textRole(.footnote)
                .foregroundStyle(theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("mray.finding")
    }

    /// Runs to the edge of what holds it, inset only at the start.
    private func castRow(_ people: [MRayPerson], photo: CGFloat, short: Bool, inset: CGFloat) -> some View {
        ScrollView(.horizontal) {
            HStack(alignment: .center, spacing: Space.s4) {
                ForEach(people) { person in
                    personButton(person, photo: photo, short: short)
                }
            }
            .padding(.horizontal, inset)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }

    private func personButton(_ person: MRayPerson, photo: CGFloat, short: Bool = false) -> some View {
        Button { open(person) } label: {
            HStack(spacing: Space.s2) {
                MRayPhoto(person: person, size: photo)
                MRayName(person: person, short: short)
            }
            .frame(minHeight: Size.target)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressButtonStyle(cornerRadius: Radius.control))
        .mrayPerson(person)
        .accessibilityIdentifier("mray.cast.\(person.id)")
    }

    private func card(_ person: MRayPerson) -> some View {
        let frame = geometry.card
        return MRayPersonCard(person: person, model: model, inSheet: false, browsing: $stage.browsing) { stage.person = nil }
            .frame(width: frame.width, height: frame.height, alignment: .top)
            .environment(\.theme, outerTheme)
            .environment(\.colorScheme, outerScheme)
            .tint(outerTheme.accent)
            .offset(x: frame.minX, y: frame.minY)
            .id(person.id)
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .trailing)))
    }

    // MARK: Upright

    @ViewBuilder
    private var upright: some View {
        let picture = geometry.picture
        let width = geometry.screen.width - 2 * Space.s3
        HStack(spacing: Space.s3) {
            Button(action: minimise) { Image(systemName: "chevron.down") }
                .buttonStyle(PlayerButtonStyle(size: Size.target))
                .accessibilityLabel("Minimise")
                .accessibilityIdentifier("player.minimise")
            VStack(alignment: .leading, spacing: 0) {
                MRayHeading(text: model.title)
                if let line = model.subtitleLine {
                    Text(line)
                        .textRole(.caption)
                        .foregroundStyle(theme.ink2)
                }
            }
            .lineLimit(2)
        }
        .frame(width: width, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { header = $0 }
        .offset(x: Space.s3, y: geometry.safe.top + Space.s1)
        .transition(.opacity)

        HStack(spacing: Space.s2) {
            Scrubber(model: model, frames: frames, slim: true)
            moreButton
        }
        .frame(width: width)
        .offset(x: Space.s3, y: picture.maxY + Space.s2)
        .transition(.opacity)

        let top = picture.maxY + Space.s2 + Size.target + Space.s1
        ScrollView {
            list
                .padding(.top, Space.s3)
                .padding(.bottom, max(geometry.safe.bottom, Space.s4))
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: geometry.screen.width, height: max(0, geometry.screen.height - top))
        .offset(y: top)
        .opacity(dimmed ? 0 : 1)
        .transition(.opacity)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            if state.phase == .finding {
                findingNote.padding(.horizontal, Space.inset)
            }
            if state.phase == .ready {
                VStack(alignment: .leading, spacing: Space.s2) {
                    MRayHeading(text: "In this scene")
                    let column = GridItem(.flexible(), spacing: Space.s4, alignment: .topLeading)
                    LazyVGrid(columns: Array(repeating: column, count: large ? 1 : 2), alignment: .leading, spacing: Space.s2) {
                        ForEach(Array(state.faces.enumerated()), id: \.element.id) { index, face in
                            personButton(face.person, photo: PauseSize.listPhoto)
                                .modifier(MRayRise(index: index))
                        }
                    }
                }
                .padding(.horizontal, Space.inset)
            }
            if !state.trivia.isEmpty {
                MRayTriviaCard(facts: state.trivia, surface: theme.glassRaised, scrolls: true, covered: stage.person != nil)
                    .modifier(MRayRise(index: state.faces.count))
                    .padding(.horizontal, Space.inset)
            }
            if !state.cast.isEmpty {
                VStack(alignment: .leading, spacing: Space.s2) {
                    MRayHeading(text: castHeading)
                        .padding(.horizontal, Space.inset)
                    castRow(state.castRow(unplaced: []), photo: PauseSize.listPhoto, short: false, inset: Space.inset)
                }
                .modifier(MRayRise(index: state.faces.count + 1))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension MRayRect {
    init(_ rect: CGRect) {
        self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
    }
}
