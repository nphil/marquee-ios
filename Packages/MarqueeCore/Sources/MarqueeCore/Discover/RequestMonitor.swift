import Foundation

/// One title's status at the last check.
public struct RequestReport: Sendable, Hashable {
    public var subject: RequestSubject
    public var status: RequestStatus
    /// Radarr or Sonarr is set up but did not answer, so the status is only what Seerr knows.
    public var unreachable: ArrKind?
}

/// Reads request status from Seerr, Radarr, Sonarr and NZBGet, only while a screen reads `updates`.
/// One per app and profile, so every screen hears that a title became available.
public actor RequestMonitor {
    public static let activeInterval: Duration = .seconds(10)
    public static let idleInterval: Duration = .seconds(60)

    private let seerr: SeerrClient
    private let radarr: ArrClient?
    private let sonarr: ArrClient?
    private let nzbget: NZBGetClient?
    private let sleep: @Sendable (Duration) async throws -> Void
    private let now: @Sendable () -> Date
    private var known: [RequestSubject: RequestStatus] = [:]
    private var listeners: [UUID: AsyncStream<RequestSubject>.Continuation] = [:]

    public init(
        seerr: SeerrClient, radarr: ArrClient? = nil, sonarr: ArrClient? = nil, nzbget: NZBGetClient? = nil,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.seerr = seerr
        self.radarr = radarr
        self.sonarr = sonarr
        self.nzbget = nzbget
        self.sleep = sleep
        self.now = now
    }

    /// Reports now and then every 10 s while something downloads, else every 60 s, until the reader's
    /// task ends. A title Seerr could not be asked about is left out of that round.
    public nonisolated func updates(for subjects: [RequestSubject]) -> AsyncStream<[RequestReport]> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task {
                while !Task.isCancelled {
                    let reports = await self.check(subjects)
                    continuation.yield(reports)
                    let moving = reports.contains { $0.status.isMoving }
                    do { try await self.sleep(moving ? Self.activeInterval : Self.idleInterval) } catch { break }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Titles that turn available while watched: open pages reload them.
    public func becameAvailable() -> AsyncStream<RequestSubject> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: RequestSubject.self)
        listeners[id] = continuation
        continuation.onTermination = { _ in Task { await self.stop(id) } }
        return stream
    }

    private func stop(_ id: UUID) {
        listeners[id] = nil
    }

    /// One round over `subjects`; each queue and NZBGet are read at most once.
    public func check(_ subjects: [RequestSubject]) async -> [RequestReport] {
        var queues: [ArrKind: [ArrQueueItem]] = [:]
        var speeds: [String: Int64]?
        var down: Set<ArrKind> = []
        var reports: [RequestReport] = []
        for subject in subjects where !Task.isCancelled {
            guard let details = try? await seerr.details(subject.kind, tmdbID: subject.tmdbID) else { continue }
            let media = details.title.media
            var facts = ArrFacts.unknown
            let app = subject.app
            let client = app == .radarr ? radarr : sonarr
            // A title Seerr has no record of, or calls available, needs no look at the app.
            if let client, !down.contains(app), let media, media.status != .available, media.status4K != .available {
                do {
                    let holding: ArrHolding? = if app == .radarr {
                        try await client.movie(tmdbID: subject.tmdbID)
                    } else if let tvdbID = details.tvdbID {
                        try await client.series(tvdbID: tvdbID)
                    } else {
                        nil
                    }
                    if let holding {
                        if queues[app] == nil { queues[app] = try await client.queue() }
                        let queue = queues[app, default: []].filter { (app == .radarr ? $0.movieId : $0.seriesId) == holding.id }
                        facts = .held(holding, queue: queue)
                        if let nzbget, speeds == nil, !queue.isEmpty {
                            speeds = (try? await nzbget.speeds()) ?? [:]
                        }
                    } else {
                        facts = .notHeld
                    }
                } catch {
                    down.insert(app)
                }
            }
            let status = RequestStatus.resolve(
                subject, media: media, releaseDate: details.title.releaseDate, facts: facts, speeds: speeds ?? [:], today: now())
            reports.append(RequestReport(subject: subject, status: status, unreachable: down.contains(app) ? app : nil))
            note(subject, status)
        }
        return reports
    }

    private func note(_ subject: RequestSubject, _ status: RequestStatus) {
        let before = known.updateValue(status, forKey: subject)
        guard status == .available, let before, before != .available else { return }
        listeners.values.forEach { $0.yield(subject) }
    }
}
