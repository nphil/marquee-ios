import Foundation

// The Download button's label and fill, and the details sheet behind it. The wording is English
// and short; a port with other languages reads the structured values, not the strings.

/// What the button says about the title, from the progress stage.
public enum DownloadFlight: Sendable, Equatable {
    /// Nothing is under way: the button is the plain request.
    case none
    /// Asked for, waiting for approval.
    case asked
    /// Approved, but nothing is queued or downloading yet: no fill.
    case waiting
    /// Approved and on its way: queued, downloading, finishing or importing.
    case active
    /// Failed or needs attention.
    case problem

    public init(_ stage: DownloadStage?) {
        switch stage {
        case .requested: self = .asked
        case .approved: self = .waiting
        case .queued, .downloading, .paused, .finishing, .importing, .imported: self = .active
        case .attention, .failed: self = .problem
        case .partial, .declined, .available, nil: self = .none
        }
    }
}

/// What a title page may offer, by Seerr's own duplicate rules.
public enum DownloadAsk: Sendable, Equatable {
    /// Ask for the film.
    case movie
    /// Ask for these seasons (numbers nobody has requested or holds).
    case seasons([Int])
    /// Everything askable is asked for already.
    case requested
    /// Seerr says it is there.
    case have
    case blocked
    /// A show with no announced season.
    case notYet

    /// `specials`: season 0 counts as a season that can be asked for.
    public init(_ details: SeerrDetails, specials: Bool) {
        let media = details.title.media
        let status = media?.status ?? .unknown
        if status == .blocklisted {
            self = .blocked
            return
        }
        let requests = (media?.requests ?? []).filter { !$0.is4K }
        switch details.title.kind {
        case .movie:
            switch status {
            case .available, .partiallyAvailable: self = .have
            case .pending, .processing: self = .requested
            default: self = requests.isEmpty ? .movie : .requested
            }
        case .tv:
            struct Row { let number: Int; let status: SeerrMediaStatus; let requested: Bool }
            let rows = details.seasons.filter { ($0.number > 0 || specials) && $0.episodeCount > 0 }.map { season in
                Row(
                    number: season.number,
                    status: media?.seasons.first { $0.number == season.number }?.status ?? .unknown,
                    requested: requests.contains { $0.seasons.contains(season.number) })
            }
            let free = rows.filter { ($0.status == .unknown || $0.status == .deleted) && !$0.requested }.map(\.number)
            if !free.isEmpty {
                self = .seasons(free)
            } else if rows.isEmpty {
                self = .notYet
            } else if rows.contains(where: { $0.requested || $0.status == .pending || $0.status == .processing }) {
                self = .requested
            } else {
                self = .have
            }
        }
    }
}

/// What the first pill of a title shows: Download, Downloading, Requested, Play, Problem and the rest.
public enum DownloadButton: Sendable, Equatable {
    /// Ask for the title.
    case download
    /// The ask is on its way to Seerr.
    case sending
    /// Asked for, waiting for approval.
    case asked
    /// Approved; nothing is downloading yet.
    case requested
    /// Bytes are on their way.
    case downloading
    case problem
    /// The library holds it: the pill plays it.
    case play
    /// Seerr alone knows it is there.
    case available
    case unavailable
    case notYet

    /// `inLibrary`: the library already holds the title, which beats every other state.
    public init(ask: DownloadAsk, flight: DownloadFlight, sending: Bool = false, inLibrary: Bool = false) {
        if inLibrary { self = .play; return }
        switch ask {
        case .movie, .seasons: self = sending ? .sending : .download
        case .requested:
            switch flight {
            case .active: self = .downloading
            case .waiting: self = .requested
            case .problem: self = .problem
            case .asked, .none: self = .asked
            }
        case .have: self = .available
        case .blocked: self = .unavailable
        case .notYet: self = .notYet
        }
    }

    public var label: String {
        switch self {
        case .download, .sending: "Download"
        case .asked: "Already requested"
        case .requested: "Requested"
        case .downloading: "Downloading"
        case .problem: "Problem"
        case .play: "Play"
        case .available: "Available"
        case .unavailable: "Unavailable"
        case .notYet: "Not yet"
        }
    }

    /// The pill is a progress readout that opens the details sheet, not a button that asks.
    public var isInFlight: Bool {
        self == .asked || self == .requested || self == .downloading || self == .problem
    }
}

/// How far the button's fill goes, as a fraction. The aim only grows: bytes already counted are never
/// taken back, so a source lagging behind another leaves the fill where it is.
public struct DownloadFill: Sendable, Equatable {
    /// Per second, the share of the way to the newest sample the fill closes.
    static let follow = 4.0
    /// Closer than this to its aim, the fill lands, so nothing asks for frames any more.
    static let landed = 0.0005

    public private(set) var shown = 0.0
    private var aim = 0.0

    public init() {}

    public mutating func aim(at snapshot: DownloadSnapshot) {
        var to = 0.0
        switch snapshot.stage {
        case .finishing, .importing, .imported: to = 1
        case .downloading, .paused:
            if let bytes = snapshot.detail.bytes, bytes.total > 0 {
                to = Double(bytes.done) / Double(bytes.total)
            } else {
                to = Double(snapshot.percent ?? 0) / 100
            }
        default: break
        }
        aim = max(aim, min(max(to, 0), 1))
    }

    /// Back to empty: the title left flight.
    public mutating func clear() { self = DownloadFill() }

    /// Eases toward the newest sample. True while it moves.
    @discardableResult
    public mutating func step(_ seconds: Double) -> Bool {
        guard shown < aim else { return false }
        let gap = aim - shown
        shown = gap < Self.landed ? aim : shown + gap * (1 - exp(-Self.follow * max(seconds, 0)))
        return true
    }
}

/// How a step of the timeline stands.
public enum DownloadMark: Sendable, Equatable { case done, now, todo, bad }

/// One line of the details sheet.
public enum DownloadLine: Sendable, Equatable {
    case head(String)
    case soft(String)
    case row(label: String, value: String)
    case section(String)
    /// What an app says is wrong, in its own words.
    case warn(String)
    case step(label: String, mark: DownloadMark, when: String?)
    case season(name: String, value: String)
}

public enum DownloadWords {
    /// The chip on a poster or season row: a short word, with the percent while downloading.
    public static func short(_ stage: DownloadStage, percent: Int?) -> String {
        switch stage {
        case .downloading: percent.map { "Downloading \($0)%" } ?? "Downloading"
        case .finishing: "Finishing"
        case .importing: "Importing"
        case .imported: "Imported"
        case .queued: "Queued"
        case .paused: "Paused"
        case .attention: "Attention"
        case .requested: "Requested"
        case .approved: "Approved"
        case .partial: "Partly available"
        case .failed: "Failed"
        case .declined: "Declined"
        case .available: "Available"
        }
    }

    public static func eta(_ seconds: Int) -> String {
        if seconds < 60 { return "Under a minute left" }
        let minutes = (seconds + 59) / 60
        switch (minutes / 60, minutes % 60) {
        case (0, let m): return "\(m) min left"
        case (let h, 0): return "\(h) h left"
        case (let h, let m): return "\(h) h \(m) min left"
        }
    }

    public static func seasonName(_ number: Int) -> String { number == 0 ? "Specials" : "Season \(number)" }

    /// Decimal units, one place under 10: "812 MB", "1.4 GB".
    public static func bytes(_ count: Int64) -> String {
        var value = Double(max(count, 0))
        var unit = 0
        let units = ["B", "KB", "MB", "GB", "TB"]
        while value >= 1000, unit < units.count - 1 {
            value /= 1000
            unit += 1
        }
        let text = value < 10 && unit > 0 ? String(format: "%.1f", value) : String(Int(value.rounded()))
        return "\(text) \(units[unit])"
    }

    static func postWord(_ stage: NZBGetPostStage) -> String {
        switch stage {
        case .waiting: "Waiting to process"
        case .loading: "Reading repair files"
        case .verifying: "Checking"
        case .repairing: "Repairing"
        case .unpacking: "Unpacking"
        case .moving: "Moving"
        case .script: "Running a script"
        case .finished: "Done"
        }
    }

    public static func post(_ post: NZBGetPost) -> String {
        let word = postWord(post.stage)
        return post.percent.map { "\(word) \($0)%" } ?? word
    }

    /// The long word for a stage, with the app's name where the app has to be looked at.
    static func long(_ stage: DownloadStage, arr: ArrKind) -> String {
        switch stage {
        case .requested: "Requested"
        case .approved: "Approved, waiting for a release"
        case .queued: "Queued to download"
        case .downloading: "Downloading"
        case .paused: "Paused"
        case .finishing: "Finishing"
        case .importing: "Importing"
        case .imported: "Imported, not in Plex yet"
        case .partial: "Partly available"
        case .attention: "\(arr.appName) needs attention"
        case .failed: "Failed"
        case .declined: "Declined"
        case .available: "Available"
        }
    }

    /// The note under the headline: what could not be reached, how old the numbers are, where they came from.
    static func note(_ snap: DownloadSnapshot, arr: ArrKind) -> String? {
        func name(_ source: DownloadSource) -> String {
            switch source {
            case .seerr: "Seerr"
            case .arr(let kind): kind.appName
            }
        }
        if let trouble = snap.trouble {
            switch trouble {
            case .refused(let source): return "\(name(source)) refused the key"
            case .unreachable(let source): return "\(name(source)) did not answer"
            }
        }
        if snap.notSent { return "\(arr.appName) does not have it yet" }
        if snap.isStale {
            guard let age = snap.ageSeconds else { return nil }
            return age < 90 ? "Updated \(age) s ago" : "Updated \(age / 60) min ago"
        }
        switch snap.from {
        case .seerr: return "From Seerr"
        case .arr(let kind): return "Live from \(kind.appName)"
        case .nzbGet: return "Live from NZBGet"
        case nil: return nil
        }
    }
}

extension DownloadSnapshot {
    /// The timeline step a stage has reached: those before it are done, it is under way (or the problem),
    /// the rest are to come.
    static func reached(_ stage: DownloadStage) -> (step: Int, bad: Bool) {
        switch stage {
        case .declined: (1, true)
        case .requested: (1, false)
        case .approved: (2, false)
        case .queued, .downloading, .paused: (3, false)
        case .attention, .failed: (3, true)
        case .finishing: (4, false)
        case .importing: (5, false)
        case .imported, .partial: (6, false)
        case .available: (7, false)
        }
    }

    static let timelineSteps = ["Requested", "Approved", "Found", "Downloading", "Repair", "Imported", "Library"]

    /// The sheet's lines for a title's progress: the headline, the figures a source reported, what the apps
    /// say is wrong, the stages and the seasons. A line for something nobody reported is left out.
    public func lines(for kind: SeerrMediaKind) -> [DownloadLine] {
        guard let stage else { return [] }
        let arr = DownloadKey(kind: kind, tmdbID: 0).arr
        var out: [DownloadLine] = []
        let words = stage == .available ? nil : headline(stage, arr: arr)
        if stage == .requested {
            out.append(.head("Waiting for approval"))
        } else if let words {
            out.append(.head(words.headline))
            if let detail = words.detail { out.append(.soft(detail)) }
        }
        switch detail.idle {
        case .waitingForRelease: out.append(.soft("Waiting for a release"))
        case .searching: out.append(.soft("Searching"))
        case nil: break
        }
        if let when = detail.lastSearch { out.append(.row(label: "Last search", value: when)) }
        if let speed = detail.speed { out.append(.row(label: "Speed", value: "\(DownloadWords.bytes(speed))/s")) }
        if let bytes = detail.bytes {
            out.append(.row(label: "Size", value: "\(DownloadWords.bytes(bytes.done)) of \(DownloadWords.bytes(bytes.total))"))
        }
        if let health = detail.health { out.append(.row(label: "Health", value: "\(health / 10)%")) }
        if let post = detail.post { out.append(.row(label: "Processing", value: DownloadWords.post(post))) }
        if let client, !client.isEmpty { out.append(.row(label: "Client", value: client)) }
        if let indexer = detail.indexer { out.append(.row(label: "Indexer", value: indexer)) }
        if !detail.notes.isEmpty {
            out.append(.section("Messages"))
            out += detail.notes.map(DownloadLine.warn)
        }
        let (at, bad) = Self.reached(stage)
        out.append(.section("Timeline"))
        for (i, label) in Self.timelineSteps.enumerated() {
            let mark: DownloadMark = i < at ? .done : i == at ? (bad ? .bad : .now) : .todo
            // Only the two steps Seerr dates carry a day.
            let when = mark == .done ? (i == 0 ? detail.askedOn : i == 1 ? detail.approvedOn : nil) : nil
            out.append(.step(label: label, mark: mark, when: when))
        }
        if !seasons.isEmpty {
            out.append(.section("Seasons"))
            for row in seasons {
                var value = DownloadWords.short(row.stage, percent: row.percent)
                if let eta = row.etaSeconds { value += " · \(DownloadWords.eta(eta))" }
                out.append(.season(name: DownloadWords.seasonName(row.number), value: value))
            }
        }
        if let note = words?.note { out.append(.soft(note)) }
        return out
    }

    private func headline(_ stage: DownloadStage, arr: ArrKind) -> (headline: String, detail: String?, note: String?) {
        var headline = DownloadWords.long(stage, arr: arr)
        if [.downloading, .finishing, .paused].contains(stage), let percent { headline += " · \(percent)%" }
        var parts: [String] = []
        if stage == .downloading, let etaSeconds { parts.append(DownloadWords.eta(etaSeconds)) }
        if let client, [.downloading, .finishing, .paused, .queued].contains(stage) { parts.append("via \(client)") }
        if let library { parts.append("\(library.have) of \(library.total) in the library") }
        return (headline, parts.isEmpty ? nil : parts.joined(separator: " · "), DownloadWords.note(self, arr: arr))
    }
}
