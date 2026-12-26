import MarqueeCore
import SwiftUI

/// The profile's requests with the state each is in, read while a screen shows them. All screens share one
/// `RequestMonitor`, so a title that becomes available is heard of everywhere.
@MainActor @Observable
final class RequestCenter {
    struct Entry: Identifiable, Hashable {
        var title: SeerrTitle
        var request: SeerrRequest
        /// From Radarr, Sonarr and NZBGet once they have answered; until then what Seerr says.
        var status: RequestStatus

        var id: String { title.id }
        var subject: RequestSubject { RequestSubject(kind: title.kind, tmdbID: title.tmdbID) }
    }

    private(set) var entries: [Entry]?
    private(set) var loadedAt: Date?
    private(set) var failure: (any Error)?
    private(set) var isLoading = false
    @ObservationIgnored private var source: ObjectIdentifier?
    @ObservationIgnored private var viewers = 0
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var cached: (key: MonitorKey, monitor: RequestMonitor)?
    @ObservationIgnored weak var session: AppSession?

    /// As many titles as are asked about each round; older requests keep Seerr's word.
    private static let followed = 20

    private struct MonitorKey: Equatable {
        var seerr: ObjectIdentifier
        var radarr: ArrConfig?
        var sonarr: ArrConfig?
        var nzbget: NZBGetConfig?
    }

    /// The monitor for the services as they are set up now.
    var monitor: RequestMonitor? {
        guard let session, let seerr = session.seerr.client else { return nil }
        let key = MonitorKey(
            seerr: ObjectIdentifier(seerr), radarr: session.arr.config(.radarr), sonarr: session.arr.config(.sonarr), nzbget: session.nzbget.config
        )
        if let cached, cached.key == key { return cached.monitor }
        let monitor = RequestMonitor(seerr: seerr, radarr: session.arr.client(.radarr), sonarr: session.arr.client(.sonarr), nzbget: session.nzbget.client)
        cached = (key, monitor)
        return monitor
    }

    /// Follows the requests until the calling task ends; the last screen to leave stops the reading.
    func watch() async {
        viewers += 1
        if viewers == 1 { start() }
        defer {
            viewers -= 1
            if viewers == 0 {
                loop?.cancel()
                loop = nil
            }
        }
        // Ends by the view's own cancellation only.
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(3600)) }
    }

    /// Reads the list again now: a request was sent, Seerr changed, or "Try again" was pressed.
    func reload() {
        guard viewers > 0 else { return }
        start()
    }

    private func start() {
        loop?.cancel()
        let client = session?.seerr.client.map(ObjectIdentifier.init)
        if client != source {
            // Another profile or another Seerr: nothing of the one before may show.
            source = client
            (entries, loadedAt, failure) = (nil, nil, nil)
        }
        guard let seerr = session?.seerr.client, let monitor else { return }
        loop = Task {
            while !Task.isCancelled {
                guard await load(seerr) else {
                    try? await Task.sleep(for: RequestMonitor.idleInterval)
                    continue
                }
                let subjects = (entries ?? []).filter { $0.status != .available && $0.status != .declined }.prefix(Self.followed).map(\.subject)
                guard !subjects.isEmpty else { return }
                for await reports in monitor.updates(for: Array(subjects)) {
                    guard !Task.isCancelled else { return }
                    apply(reports)
                }
            }
        }
    }

    private func load(_ seerr: SeerrClient) async -> Bool {
        isLoading = true
        defer { isLoading = false }
        do {
            let items = try await seerr.requests(of: try await seerr.me())
            guard !Task.isCancelled else { return false }
            let known = Dictionary((entries ?? []).map { ($0.id, $0.status) }, uniquingKeysWith: { first, _ in first })
            var seen = Set<String>()
            entries = items.compactMap { item in
                guard let title = item.title, seen.insert(title.id).inserted else { return nil }
                let fromSeerr = Self.status(item.request, title)
                return Entry(title: title, request: item.request, status: fromSeerr == .requested ? known[title.id] ?? fromSeerr : fromSeerr)
            }
            loadedAt = Date()
            failure = nil
            return true
        } catch {
            guard !Task.isCancelled else { return false }
            failure = error
            return false
        }
    }

    private func apply(_ reports: [RequestReport]) {
        guard var entries else { return }
        for report in reports {
            guard let index = entries.firstIndex(where: { $0.subject == report.subject }), entries[index].status != report.status else { continue }
            entries[index].status = report.status
        }
        if entries != self.entries { self.entries = entries }
        loadedAt = Date()
    }

    /// What Seerr alone says of a request.
    private static func status(_ request: SeerrRequest, _ title: SeerrTitle) -> RequestStatus {
        switch request.badge ?? title.badge {
        case .available: .available
        case .partiallyAvailable: .partlyAvailable(have: nil, total: nil)
        case .pending: .awaitingApproval
        case .declined: .declined
        default: .requested
        }
    }
}

extension RequestStatus {
    /// The few words under a poster.
    var posterLine: String {
        switch self {
        case .notRequested: "Not in your library"
        case .awaitingApproval: "Awaiting approval"
        case .declined: "Declined"
        case .requested, .searching: "Requested"
        case .waitingForRelease: "Not out yet"
        case .downloading(let progress):
            switch progress.phase {
            case .downloading: progress.percent.map { "Getting \($0)%" } ?? "Downloading"
            case .queued: "Queued"
            case .paused: "Paused"
            case .finishing, .importing: "Finishing"
            }
        case .needsAttention: "Needs attention"
        case .partlyAvailable(let have?, let total?): "\(have) of \(total) episodes"
        case .partlyAvailable: "Partly available"
        case .available: "Available"
        }
    }

    /// 0 to 1, only while a real percentage is known.
    var fraction: Double? {
        guard case .downloading(let progress) = self, let percent = progress.percent else { return nil }
        return Double(percent) / 100
    }

    var needsAttention: Bool {
        if case .needsAttention = self { return true }
        return false
    }

    var symbol: String {
        switch self {
        case .available: "checkmark.circle.fill"
        case .partlyAvailable: "circle.lefthalf.filled"
        case .needsAttention: "exclamationmark.triangle.fill"
        case .declined: "xmark.circle"
        case .awaitingApproval: "hourglass"
        case .waitingForRelease: "calendar"
        case .downloading: "arrow.down.circle"
        case .searching: "magnifyingglass"
        case .requested, .notRequested: "clock"
        }
    }
}
