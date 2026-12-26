import Foundation

/// A title whose request status is watched.
public struct RequestSubject: Sendable, Hashable, Identifiable {
    public var kind: SeerrMediaKind
    public var tmdbID: Int

    public init(kind: SeerrMediaKind, tmdbID: Int) {
        self.kind = kind
        self.tmdbID = tmdbID
    }

    public var id: String { "\(kind.rawValue)/\(tmdbID)" }
    public var app: ArrKind { kind == .movie ? .radarr : .sonarr }
}

/// A download as Radarr or Sonarr's queue reports it. Nothing is estimated: what the queue does not say
/// is nil.
public struct DownloadProgress: Sendable, Hashable {
    public enum Phase: Sendable, Hashable {
        case downloading, queued, paused, finishing, importing
    }

    public var phase: Phase = .downloading
    /// Whole percent, rounded down.
    public var percent: Int?
    public var bytesTotal: Int64?
    public var bytesLeft: Int64?
    public var secondsLeft: TimeInterval?
    /// From NZBGet only.
    public var bytesPerSecond: Int64?
    /// Percent of the download that can still be had; from NZBGet only.
    public var health: Int?
    /// "Bluray-1080p", as Radarr or Sonarr names the copy.
    public var quality: String?

    public var title: String {
        switch phase {
        case .downloading: "Downloading"
        case .queued: "Queued"
        case .paused: "Paused"
        case .finishing: "Finishing"
        case .importing: "Importing"
        }
    }

    /// "About 5 min left".
    public var timeLeftText: String? {
        guard phase == .downloading, let secondsLeft, secondsLeft > 0 else { return nil }
        return "About \(Int((secondsLeft / 60).rounded(.up))) min left"
    }
}

/// How a requested title stands.
public enum RequestStatus: Sendable, Hashable {
    case notRequested
    case awaitingApproval
    case declined
    /// Accepted, with nothing in a queue and no search recorded.
    case requested
    /// Not out yet; the date is the home release, else the cinema release or the next episode.
    case waitingForRelease(Date?)
    case searching(lastSearch: Date)
    case downloading(DownloadProgress)
    case needsAttention(app: ArrKind, reason: String)
    /// Some of a series; counts only when Sonarr tells them.
    case partlyAvailable(have: Int?, total: Int?)
    case available

    public var title: String {
        switch self {
        case .notRequested: "Not requested"
        case .awaitingApproval: "Awaiting approval"
        case .declined: "Declined"
        case .requested: "Requested"
        case .waitingForRelease: "Waiting for a release"
        case .searching: "Searching"
        case .downloading(let progress): progress.title
        case .needsAttention(let app, _): "Needs attention in \(app.appName)"
        case .partlyAvailable(let have?, let total?): "In the library: \(have) of \(total)"
        case .partlyAvailable: "Partly in the library"
        case .available: "Ready to watch"
        }
    }

    /// Changes within seconds, so it is polled more often.
    var isMoving: Bool {
        if case .downloading(let progress) = self { return progress.phase != .paused }
        return false
    }
}

/// What Radarr or Sonarr says of a title.
enum ArrFacts: Sendable {
    /// Not set up, unreachable, or not asked.
    case unknown
    case notHeld
    case held(ArrHolding, queue: [ArrQueueItem])
}

extension RequestStatus {
    /// Seerr's record and the app's facts into one status. `releaseDate` is TMDB's `YYYY-MM-DD`;
    /// `running` is NZBGet's, by download id.
    static func resolve(
        _ subject: RequestSubject, media: SeerrMedia?, releaseDate: String?, facts: ArrFacts,
        running: [String: NZBGetClient.Running] = [:], today: Date
    ) -> RequestStatus {
        if media?.status == .available || media?.status4K == .available { return .available }
        let requests = (media?.requests ?? []).sorted { $0.id > $1.id }
        let open = requests.filter(\.isActive)
        let awaiting = !open.isEmpty && open.allSatisfy { $0.status == .pending }

        if case .held(let holding, let queue) = facts {
            // A series can have every aired episode and still wait for a new season's approval.
            if holding.complete, !(awaiting && subject.kind == .tv) { return .available }
            if !queue.isEmpty { return progress(queue, app: subject.app, running: running) }
            if awaiting { return .awaitingApproval }
            if let have = holding.have, have > 0 { return .partlyAvailable(have: have, total: holding.total) }
            if !holding.released { return .waitingForRelease(holding.releaseDate) }
            return holding.lastSearch.map { .searching(lastSearch: $0) } ?? .requested
        }
        if awaiting { return .awaitingApproval }
        if !open.isEmpty, media?.isDownloading == true || media?.isDownloading4K == true { return .downloading(DownloadProgress()) }
        if media?.isAvailable == true { return .partlyAvailable(have: nil, total: nil) }
        if !open.isEmpty {
            if let releaseDate, let date = try? Date(releaseDate, strategy: .iso8601.year().month().day()), date > today {
                return .waitingForRelease(date)
            }
            return .requested
        }
        return switch requests.first?.status {
        case .declined: .declined
        case .failed: .needsAttention(app: subject.app, reason: "Seerr could not send the request to \(subject.app.appName).")
        default: .notRequested
        }
    }

    /// Entries with a problem only count while nothing else is moving.
    private static func progress(_ queue: [ArrQueueItem], app: ArrKind, running: [String: NZBGetClient.Running]) -> RequestStatus {
        let moving = queue.filter { !hasProblem($0) }
        guard !moving.isEmpty else {
            let item = queue[0]
            let reason = item.errorMessage
                ?? item.statusMessages?.lazy.compactMap { $0.messages?.first ?? $0.title }.first
                ?? "Check the download in \(app.appName)."
            return .needsAttention(app: app, reason: reason)
        }
        var progress = DownloadProgress()
        let total = moving.reduce(0) { $0 + ($1.size ?? 0) }
        let left = moving.reduce(0) { $0 + ($1.sizeleft ?? 0) }
        if total > 0, moving.allSatisfy({ $0.size != nil && $0.sizeleft != nil }) {
            progress.bytesTotal = Int64(total)
            progress.bytesLeft = Int64(left)
            progress.percent = Int(((total - left) / total * 100).rounded(.down))
        }
        progress.secondsLeft = moving.compactMap(\.secondsLeft).max()
        let live = moving.lazy.compactMap { $0.downloadId.flatMap { running[$0] } }.first
        progress.bytesPerSecond = live?.bytesPerSecond
        progress.health = live?.health
        progress.quality = moving.lazy.compactMap { $0.quality?.quality?.name }.first
        if moving.allSatisfy({ ["importPending", "importing", "imported"].contains($0.trackedDownloadState) }) {
            progress.phase = .importing
        } else if moving.allSatisfy({ $0.status == "paused" }) {
            progress.phase = .paused
        } else if moving.allSatisfy({ $0.status == "queued" || $0.status == "delay" }) {
            progress.phase = .queued
        } else if total > 0, left == 0 {
            progress.phase = .finishing
        }
        return .downloading(progress)
    }

    static func hasProblem(_ item: ArrQueueItem) -> Bool {
        ["warning", "error"].contains(item.trackedDownloadStatus)
            || ["failed", "warning"].contains(item.status)
            || ["importBlocked", "failedPending", "failed"].contains(item.trackedDownloadState)
    }
}
