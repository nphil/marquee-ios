import MarqueeCore
import SwiftUI

/// The scores under Discover's posters. A poster asks when it appears and stops asking when it leaves; its line
/// has its place from the start, so scores arriving move nothing. MDBList answers many titles at once when it is
/// on, else Seerr answers a few at a time. Kept for a week in Caches.
@MainActor
final class ScoreBook {
    @Observable
    final class Entry {
        fileprivate(set) var scores: TitleScores?
    }

    private struct Kept: Codable {
        var scores: TitleScores
        var expires: Date
    }

    private static let keep: TimeInterval = 7 * 86400
    /// A title without scores yet is asked again the next day.
    private static let keepNone: TimeInterval = 86400
    private static let keptTitles = 3000
    private static let atOnce = 4

    private var entries: [String: Entry] = [:]
    private var kept: [String: Kept]?
    private var wanted: [SeerrTitle] = []
    private var worker: Task<Void, Never>?
    private let file: URL?

    init(inMemory: Bool) {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        file = inMemory ? nil : caches.appending(path: "discover-scores.json")
    }

    func entry(for title: SeerrTitle) -> Entry {
        if let entry = entries[title.id] { return entry }
        let entry = Entry()
        entries[title.id] = entry
        return entry
    }

    func want(_ title: SeerrTitle, seerr: SeerrClient?, mdblist: MDBListClient?) {
        let entry = entry(for: title)
        guard entry.scores == nil else { return }
        if let found = saved()[title.id], found.expires > Date() {
            entry.scores = found.scores
            return
        }
        wanted.append(title)
        guard worker == nil else { return }
        worker = Task {
            // A screenful appears at once: it goes out as one question.
            try? await Task.sleep(for: .milliseconds(150))
            while !wanted.isEmpty, !Task.isCancelled {
                await ScrollMonitor.shared.untilSettled()
                await answer(seerr: seerr, mdblist: mdblist)
            }
            save()
            worker = nil
        }
    }

    func unwant(_ title: SeerrTitle) {
        wanted.removeAll { $0.id == title.id }
    }

    /// MDBList went on or off, or everything local is deleted: scores are read afresh.
    func reset() {
        worker?.cancel()
        worker = nil
        wanted = []
        entries.values.forEach { $0.scores = nil }
        entries = [:]
        kept = [:]
        if let file { try? FileManager.default.removeItem(at: file) }
    }

    private func answer(seerr: SeerrClient?, mdblist: MDBListClient?) async {
        if let mdblist {
            let titles = wanted
            wanted = []
            for kind in [SeerrMediaKind.movie, .tv] {
                let some = titles.filter { $0.kind == kind }
                guard !some.isEmpty else { continue }
                if let found = try? await mdblist.scores(kind, tmdbIDs: some.map(\.tmdbID)) {
                    for title in some { keep(found[title.tmdbID] ?? TitleScores(), for: title) }
                } else {
                    await ask(seerr, some)
                }
            }
        } else {
            let some = Array(wanted.prefix(Self.atOnce))
            wanted.removeFirst(some.count)
            await ask(seerr, some)
        }
    }

    private func ask(_ seerr: SeerrClient?, _ titles: [SeerrTitle]) async {
        guard let seerr else { return }
        await withTaskGroup(of: (SeerrTitle, TitleScores?).self) { group in
            for title in titles {
                group.addTask { (title, try? await seerr.scores(title.kind, tmdbID: title.tmdbID)) }
            }
            for await (title, scores) in group {
                if let scores { keep(scores, for: title) }
            }
        }
    }

    private func keep(_ scores: TitleScores, for title: SeerrTitle) {
        entry(for: title).scores = scores
        _ = saved()
        kept?[title.id] = Kept(scores: scores, expires: Date(timeIntervalSinceNow: scores == TitleScores() ? Self.keepNone : Self.keep))
    }

    private func saved() -> [String: Kept] {
        if let kept { return kept }
        let read = file.flatMap { try? JSONDecoder().decode([String: Kept].self, from: Data(contentsOf: $0)) } ?? [:]
        kept = read
        return read
    }

    private func save() {
        guard let file, var kept else { return }
        let now = Date()
        kept = kept.filter { $0.value.expires > now }
        if kept.count > Self.keptTitles {
            let newest = kept.sorted { $0.value.expires > $1.value.expires }.prefix(Self.keptTitles)
            kept = Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
        }
        self.kept = kept
        let snapshot = kept
        Task.detached(priority: .utility) { try? JSONEncoder().encode(snapshot).write(to: file, options: .atomic) }
    }
}

/// IMDb out of 10, then Critics and Audience out of 100, in one line that keeps its height while it is empty.
/// TMDB's score stands in where there is no IMDb one.
struct ScoreLine: View {
    /// Out of 10.
    var star: Double?
    /// Out of 100.
    var critics: Int?
    var audience: Int?

    @Environment(\.theme) private var theme

    private let hasIMDb: Bool

    init(_ scores: TitleScores?) {
        hasIMDb = scores?.imdb != nil
        star = scores?.imdb ?? scores?.tmdb
        critics = scores?.rottenTomatoes
        audience = scores?.rottenAudience
    }

    var body: some View {
        // All three on a wide poster, closer together on a narrow one; whole scores go, the
        // last first, before a number is cut.
        ViewThatFits(in: .horizontal) {
            marks(spacing: Space.s2)
            marks(spacing: Space.s1)
            marks(spacing: Space.s2, count: 2)
            marks(spacing: Space.s1, count: 2)
            marks(spacing: 0, count: 1)
        }
        .textRole(.caption)
        .monospacedDigit()
        .foregroundStyle(theme.ink2)
        .lineLimit(1)
        .accessibilityHidden(true)
    }

    private func marks(spacing: CGFloat, count: Int = 3) -> some View {
        HStack(spacing: spacing) {
            if let star {
                mark("star.fill", theme.warning, star.formatted(.number.precision(.fractionLength(1))))
            }
            if let critics, count > (star == nil ? 0 : 1) {
                HStack(spacing: Space.s1 / 2) {
                    TomatoMark()
                    Text("\(critics)")
                }
            }
            if let audience, count > (star == nil ? 0 : 1) + (critics == nil ? 0 : 1) { mark("person.2.fill", theme.positive, "\(audience)") }
            if star == nil, critics == nil, audience == nil { Text(" ") }
        }
        // Measured as drawn, so a number is never shortened to dots.
        .fixedSize()
    }

    private func mark(_ symbol: String, _ tint: Color, _ text: String) -> some View {
        HStack(spacing: Space.s1 / 2) {
            Image(systemName: symbol)
                .font(.caption2)
                .imageScale(.small)
                .foregroundStyle(tint)
            Text(text)
        }
    }

    /// "IMDb 6.8, Critics 89 percent, Audience 71 percent", for the poster's own spoken value.
    var spoken: String {
        [
            star.map { "\(hasIMDb ? "IMDb" : "Rated") \($0.formatted(.number.precision(.fractionLength(1))))" },
            critics.map { "Critics \($0) percent" },
            audience.map { "Audience \($0) percent" },
        ].compactMap(\.self).joined(separator: ", ")
    }
}

/// The critics' score's mark: a tomato, as people know it from film pages. SF Symbols has none.
struct TomatoMark: View {
    @Environment(\.theme) private var theme
    @ScaledMetric(relativeTo: .caption) private var side = 9

    var body: some View {
        Circle()
            .fill(theme.danger)
            .frame(width: side, height: side)
            .overlay(alignment: .top) {
                Image(systemName: "leaf.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(theme.positive)
                    .frame(width: side / 2)
                    .offset(y: -side / 4)
            }
            .accessibilityHidden(true)
    }
}
