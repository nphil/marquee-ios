import MarqueeCore
import SwiftUI

/// How a title that is on its way stands (DESIGN §8.3): one button that says so in a word and fills to the real
/// percentage, a line under it, and the details, which open in the page in place of that line.
struct DownloadStatus<Accessory: View>: View {
    let status: RequestStatus
    let discovery: TitleDiscovery
    /// Seerr calls the title available and Plex does not list it yet.
    var isWaiting = false
    @Binding var isOpen: Bool
    /// The round buttons beside it.
    @ViewBuilder let accessory: Accessory

    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            ActionRow {
                Button {
                    let motion: Animation = reduceMotion ? .linear(duration: 0.12) : .easeInOut(duration: isOpen ? 0.18 : 0.22)
                    withAnimation(motion) { isOpen.toggle() }
                } label: {
                    HStack(spacing: 0) {
                        Label(status.buttonTitle, systemImage: status.buttonSymbol)
                            .contentTransition(.opacity)
                            .frame(maxWidth: .infinity)
                        theme.edge
                            .frame(width: 1, height: Space.s5)
                        Image(systemName: "chevron.down")
                            .font(.body.weight(.semibold))
                            .rotationEffect(.degrees(isOpen ? 180 : 0))
                            .frame(width: Size.target)
                    }
                }
                .buttonStyle(FillButtonStyle(fraction: status.fraction))
                .animation(Motion.label, value: status.buttonTitle)
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(status.buttonTitle)
                .accessibilityValue(line)
                .accessibilityHint(isOpen ? "Hides the details" : "Shows the details")
                .accessibilityIdentifier("title.status")
            } buttons: {
                accessory
            }
            if isOpen {
                DownloadDetails(status: status, line: line, discovery: discovery)
                    .transition(.opacity)
            } else {
                Text(line)
                    .textRole(.label)
                    .foregroundStyle(theme.ink2)
                    .monospacedDigit()
                    .accessibilityHidden(true)
                    .transition(.opacity)
            }
        }
    }

    /// What the word on the button leaves out.
    private var line: String {
        let app = discovery.report?.subject.app
        if let away = discovery.report?.unreachable { return "\(away.appName) can't be reached" }
        switch status {
        case .notRequested, .declined: return ""
        case .awaitingApproval: return "Waiting for approval in Seerr"
        case .requested, .searching:
            guard let app, session.arr.config(app) != nil else { return "Seerr has the request" }
            return "Looking for a copy"
        case .waitingForRelease: return "Waiting for a release"
        case .downloading(let progress):
            let percent = progress.percent.map { "\($0)%" }
            switch progress.phase {
            case .queued: return "Waiting its turn"
            case .paused: return ["Paused", percent].compactMap(\.self).joined(separator: " at ")
            case .finishing: return "Repairing and unpacking"
            case .importing: return "Adding to the library"
            case .downloading:
                let left = progress.timeLeftText.map { $0.prefix(1).lowercased() + $0.dropFirst() }
                return [percent, left].compactMap(\.self).joined(separator: " · ")
            }
        case .needsAttention: return discovery.report?.problem?.isImport == true ? "The files could not be added" : "The download stopped"
        case .partlyAvailable(let have?, let total?): return "\(have) of \(total) episodes in the library"
        case .partlyAvailable: return "Partly in the library"
        case .available: return isWaiting ? "Waiting for Plex to list it" : "In the library"
        }
    }
}

extension RequestStatus {
    /// The word on the title page's button.
    fileprivate var buttonTitle: String {
        switch self {
        case .downloading(let progress):
            switch progress.phase {
            case .finishing, .importing: "Finishing"
            default: "Downloading"
            }
        case .available: "Finishing"
        case .needsAttention: "Problem"
        default: "Requested"
        }
    }

    fileprivate var buttonSymbol: String {
        switch self {
        case .downloading, .available: "arrow.down"
        case .needsAttention: "exclamationmark.triangle"
        default: "clock"
        }
    }
}

/// A quiet capsule that fills from the leading edge while a percentage is known.
private struct FillButtonStyle: ButtonStyle {
    let fraction: Double?

    func makeBody(configuration: Configuration) -> some View {
        FillLabel(configuration: configuration, fraction: fraction)
    }
}

private struct FillLabel: View {
    let configuration: ButtonStyleConfiguration
    let fraction: Double?
    @Environment(\.theme) private var theme

    var body: some View {
        configuration.label
            .textRole(.headline)
            .foregroundStyle(theme.ink)
            .padding(.leading, Space.s5)
            .padding(.vertical, Space.s2)
            .frame(minHeight: Size.target)
            .background {
                Rectangle()
                    .fill(theme.glassRaised)
                    .overlay {
                        // The words stay ink over both halves, so the fill is the accent thinned.
                        Rectangle()
                            .fill(theme.accent.opacity(0.35))
                            .scaleEffect(x: min(max(fraction ?? 0, 0), 1), anchor: .leading)
                            .animation(.easeOut(duration: 0.3), value: fraction)
                    }
                    .clipShape(Capsule())
            }
            .overlay { Capsule().strokeBorder(theme.edge, lineWidth: 1) }
            .contentShape(Capsule())
            .pressed(configuration.isPressed, in: Capsule())
    }
}

/// The steps to the library, what the download is doing, and what can be done when it stopped.
private struct DownloadDetails: View {
    let status: RequestStatus
    let line: String
    let discovery: TitleDiscovery
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            headline
            VStack(alignment: .leading, spacing: 0) {
                ForEach(status.steps(isImport: problem?.isImport == true)) { step($0) }
            }
            if !figures.isEmpty {
                theme.edge
                    .frame(height: 1)
                let columns = typeSize.isAccessibilitySize ? 1 : 2
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: columns), alignment: .leading, spacing: Space.s3) {
                    ForEach(figures, id: \.name) { figure in
                        VStack(alignment: .leading, spacing: 0) {
                            Text(figure.value)
                                .textRole(.headline)
                                .foregroundStyle(theme.ink)
                            Text(figure.name)
                                .textRole(.caption)
                                .foregroundStyle(theme.ink2)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                if let source {
                    Text("Live from \(source)")
                        .textRole(.caption)
                        .foregroundStyle(theme.ink2)
                }
            }
        }
        .monospacedDigit()
        .padding(Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.sheet, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("title.details")
    }

    private var problem: DownloadProblem? { discovery.report?.problem }

    /// What happened, for the states the steps alone do not explain.
    @ViewBuilder
    private var headline: some View {
        switch status {
        case .needsAttention(let app, let reason):
            VStack(alignment: .leading, spacing: Space.s2) {
                Text(line)
                    .textRole(.headline)
                    .foregroundStyle(theme.ink)
                Text("\(app.appName) says: \(reason)")
                    .textRole(.label)
                    .foregroundStyle(theme.ink2)
                if problem != nil {
                    Button("Look for another copy") { discovery.lookForAnotherCopy(session) }
                        .buttonStyle(.tonal)
                        .disabled(discovery.isSending)
                        .padding(.top, Space.s2)
                        .accessibilityIdentifier("title.anotherCopy")
                }
            }
        case .waitingForRelease:
            VStack(alignment: .leading, spacing: Space.s1) {
                Text(line)
                    .textRole(.headline)
                    .foregroundStyle(theme.ink)
                Text("No copy exists yet. It downloads by itself when one does.")
                    .textRole(.label)
                    .foregroundStyle(theme.ink2)
            }
        default:
            EmptyView()
        }
    }

    // MARK: Steps

    private func step(_ step: RequestStep) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s3) {
            Image(systemName: symbol(step.state))
                .font(.body)
                .foregroundStyle(tint(step.state))
                .accessibilityHidden(true)
            // Side by side while both fit, else the detail under its step.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Space.s3) {
                    name(step)
                    Spacer(minLength: 0)
                    detail(step)
                }
                VStack(alignment: .leading, spacing: 0) {
                    name(step)
                    detail(step)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.vertical, Space.s1)
        .accessibilityElement(children: .combine)
        .accessibilityValue(spoken(step.state))
    }

    private func name(_ step: RequestStep) -> some View {
        Text(words(step))
            .textRole(.label)
            .foregroundStyle(step.state == .ahead ? theme.ink2 : theme.ink)
    }

    @ViewBuilder
    private func detail(_ step: RequestStep) -> some View {
        if let text = facts(step) {
            Text(text)
                .textRole(.label)
                .foregroundStyle(theme.ink2)
        }
    }

    private func words(_ step: RequestStep) -> String {
        switch step.kind {
        case .requested:
            // Named only where someone else asked for it.
            guard let content = discovery.content, let name = content.media?.openRequest(is4K: false)?.requesterName,
                  !name.isEmpty, name != content.user.name else { return "Requested" }
            return "Requested by \(name)"
        case .approved: return step.state == .now ? "Waiting for approval" : "Approved"
        case .released: return "Release"
        case .found: return step.state == .now ? "Looking for a copy" : "Found"
        case .downloaded: return step.state == .done ? "Downloaded" : "Downloading"
        case .unpacked: return "Repair and unpack"
        case .inLibrary: return step.state == .failed ? "Adding to the library" : "In the library"
        }
    }

    private func facts(_ step: RequestStep) -> String? {
        switch step.kind {
        case .requested:
            return discovery.content?.media?.openRequest(is4K: false)?.createdAt.map(Self.moment)
        case .released:
            guard case .waitingForRelease(let date?) = status else { return nil }
            return date.formatted(date: .abbreviated, time: .omitted)
        case .found:
            guard step.state == .done else { return nil }
            let parts = [progress?.quality ?? problem?.quality, (progress?.bytesTotal ?? problem?.bytesTotal).map(Self.size)]
            let text = parts.compactMap(\.self).joined(separator: " · ")
            return text.isEmpty ? nil : text
        case .downloaded:
            guard step.state == .now, let percent = progress?.percent else { return nil }
            return "\(percent)%"
        case .inLibrary:
            guard case .partlyAvailable(let have?, let total?) = status else { return nil }
            return "\(have) of \(total) episodes"
        default:
            return nil
        }
    }

    private func symbol(_ state: RequestStep.State) -> String {
        switch state {
        case .done: "checkmark.circle.fill"
        case .now: "smallcircle.filled.circle"
        case .ahead: "circle"
        case .failed: "exclamationmark.triangle.fill"
        }
    }

    private func tint(_ state: RequestStep.State) -> Color {
        switch state {
        case .done: theme.positive
        case .now: theme.accentText
        case .ahead: theme.ink3
        case .failed: theme.danger
        }
    }

    private func spoken(_ state: RequestStep.State) -> String {
        switch state {
        case .done: "Done"
        case .now: "Now"
        case .ahead: "Still to come"
        case .failed: "Stopped here"
        }
    }

    // MARK: Figures

    private var progress: DownloadProgress? {
        if case .downloading(let progress) = status { return progress }
        return nil
    }

    /// Only what a service has said; nothing is estimated here.
    private var figures: [(name: String, value: String)] {
        if case .searching(let last) = status { return [("Last search", Self.moment(last))] }
        guard let progress, progress.phase == .downloading || progress.phase == .paused else { return [] }
        var figures: [(name: String, value: String)] = []
        if progress.phase == .downloading, let seconds = progress.secondsLeft, seconds > 0 {
            figures.append(("Time left", ItemText.duration(minutes: Int((seconds / 60).rounded(.up)))))
        }
        if let left = progress.bytesLeft { figures.append(("Left", Self.size(left))) }
        if let speed = progress.bytesPerSecond { figures.append(("Speed", Self.size(speed) + "/s")) }
        if let health = progress.health { figures.append(("Health", "\(health)%")) }
        return figures
    }

    private var source: String? {
        guard progress != nil else { return nil }
        return progress?.bytesPerSecond != nil ? "NZBGet" : discovery.report?.subject.app.appName
    }

    private static func size(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file))
    }

    /// "Today 13:31" or "Jan 11, 13:31": short enough for its half of the card. Searches are days old at most.
    private static func moment(_ date: Date) -> String {
        Calendar.current.isDateInToday(date)
            ? "Today \(date.formatted(date: .omitted, time: .shortened))"
            : date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
    }
}

/// Which seasons to ask for: "All" or any of those that are missing. Seasons already there or on their way show
/// their state and cannot be picked.
struct SeasonPicker: View {
    let seasons: [SeerrSeasonChoice]
    /// Empty for all of them.
    @Binding var picked: Set<Int>
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            ScrollView(.horizontal) {
                HStack(spacing: Space.s2) {
                    chip("All", isOn: picked.isEmpty) { picked = [] }
                        .accessibilityIdentifier("title.season.all")
                    ForEach(seasons) { choice in
                        chip(choice.season.number == 0 ? "Specials" : "\(choice.season.number)", state: choice.badge, isOn: picked.contains(choice.id)) {
                            if picked.remove(choice.id) == nil { picked.insert(choice.id) }
                            // Every one picked is what All says.
                            if picked.count == open.count { picked = [] }
                        }
                        .disabled(!choice.isRequestable)
                        .accessibilityLabel(choice.season.number == 0 ? "Specials" : "Season \(choice.season.number)")
                        .accessibilityValue(choice.badge?.posterLine ?? "")
                        .accessibilityIdentifier("title.season.\(choice.season.number)")
                    }
                }
            }
            .contentMargins(.horizontal, Space.inset, for: .scrollContent)
            .padding(.horizontal, -Space.inset)
            .scrollIndicators(.hidden)
            Text(caption)
                .textRole(.label)
                .foregroundStyle(theme.ink2)
                .monospacedDigit()
        }
        .animation(Motion.label, value: picked)
    }

    private var open: [SeerrSeasonChoice] { seasons.filter(\.isRequestable) }

    /// "Season 1 · 6 episodes".
    private var caption: String {
        let chosen = picked.isEmpty ? open : open.filter { picked.contains($0.id) }
        let episodes = chosen.reduce(0) { $0 + $1.season.episodeCount }
        let numbers = chosen.map(\.season.number)
        let what: String
        if picked.isEmpty {
            what = numbers.count == seasons.count ? "All seasons" : numbers.count == 1 ? "The missing season" : "All \(numbers.count) missing seasons"
        } else if numbers == [0] {
            what = "Specials"
        } else {
            what = (numbers.count == 1 ? "Season " : "Seasons ") + numbers.map { $0 == 0 ? "Specials" : "\($0)" }.joined(separator: ", ")
        }
        return episodes == 0 ? what : "\(what) · " + (episodes == 1 ? "1 episode" : "\(episodes) episodes")
    }

    private func chip(_ title: String, state: SeerrBadge? = nil, isOn: Bool, action: @escaping @MainActor () -> Void) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            HStack(spacing: Space.s1) {
                Text(title)
                if let state {
                    Image(systemName: state.symbol)
                        .imageScale(.small)
                }
            }
            .textRole(.label)
            .monospacedDigit()
            .foregroundStyle(isOn ? theme.canvas : state == nil ? theme.ink : theme.ink2)
            .padding(.horizontal, Space.s3)
            .frame(minWidth: Size.target, minHeight: Size.barButton)
            .background(isOn ? theme.ink : theme.canvas, in: Capsule())
            .overlay {
                if !isOn { Capsule().strokeBorder(state == nil ? theme.ink2 : theme.edge, lineWidth: 1) }
            }
            .frame(minHeight: Size.target)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The page's main button with its round ones beside it, or under it at the accessibility text sizes, where its
/// word needs the whole row.
struct ActionRow<Main: View, Buttons: View>: View {
    @ViewBuilder let main: Main
    @ViewBuilder let buttons: Buttons
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Space.s4) {
                main
                HStack(spacing: Space.s4) { buttons }
            }
        } else {
            HStack(spacing: Space.s2) {
                main
                buttons
            }
        }
    }
}
