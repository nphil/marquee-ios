import Foundation

/// Finds a title page's trailer: the library's own, then Plex's online one, then YouTube. One finder serves the app,
/// so an answer holds from page to page. A source that showed no picture is left out for that title alone, for a
/// minute; nothing is limited for the app's whole run.
public actor TrailerFinder {
    /// How long a source has, once its player starts, to show a picture.
    public static let patience: Duration = .seconds(8)
    static let dropped: Duration = .seconds(60)
    /// How long an answer is kept; "there is none" is asked again soon, and a failure is not an answer.
    static let plexKept: Duration = .seconds(24 * 3600)
    /// The addresses a Yattee server signs last six hours.
    static let youTubeKept: Duration = .seconds(5 * 3600)
    static let noneKept: Duration = .seconds(600)
    private static let most = 200

    private struct Key: Hashable {
        let title: TrailerTitle
        let source: TrailerSource
    }

    private struct Answer {
        let stream: TrailerStream?
        let until: ContinuousClock.Instant
    }

    private struct Flight {
        let id: UInt64
        let task: Task<TrailerStream?, any Error>
    }

    private let transport: any PlexTransport
    private let now: @Sendable () -> ContinuousClock.Instant
    private var plex: PlexHTTPClient?
    private var youTube: YatteeConfig?
    private var answers: [Key: Answer] = [:]
    private var flights: [Key: Flight] = [:]
    private var drops: [Key: ContinuousClock.Instant] = [:]
    private var lastFlight: UInt64 = 0

    public init(transport: any PlexTransport, now: @escaping @Sendable () -> ContinuousClock.Instant = { .now }) {
        self.transport = transport
        self.now = now
    }

    /// The client for plex.tv with the account token, or nil while signed out.
    public func setPlex(_ http: PlexHTTPClient?) {
        plex = http
    }

    /// The Yattee server to ask, or nil while YouTube trailers are off, which also ends what was being asked.
    public func setYouTube(_ config: YatteeConfig?) {
        guard config != youTube else { return }
        youTube = config
        answers = answers.filter { $0.key.source != .youtube }
        drops = drops.filter { $0.key.source != .youtube }
        for (key, flight) in flights where key.source == .youtube {
            flight.task.cancel()
            flights[key] = nil
        }
    }

    /// Asks Plex for its online trailer as soon as a page opens, beside the page's own details.
    public func prepare(_ title: TrailerTitle) {
        guard !isDropped(title, .plex), answer(title, .plex) == nil else { return }
        _ = flight(title, .plex, listed: { [] })
    }

    /// What to play now, or nil when nothing is left. `library` says whether the server keeps a trailer the phone can
    /// play; `listed` gives the videos TMDB has, and is asked only when YouTube's turn comes.
    public func next(for title: TrailerTitle, library: Bool, listed: @escaping @Sendable () async -> [TrailerVideo]) async -> TrailerPick? {
        if library, !isDropped(title, .library) { return .library }
        let online = await stream(title, .plex, listed: listed)
        if let online, online.lines >= TrailerStream.least { return .online(online) }
        let tube = await stream(title, .youtube, listed: listed)
        // Below 720 lines only when nothing else exists: then the sharper of the two.
        guard let best = [online, tube].compactMap({ $0 }).max(by: { $0.lines < $1.lines }) else { return nil }
        return .online(best)
    }

    /// The source showed no picture or failed: it is out for this title for a minute, and what it answered is forgotten.
    public func drop(_ source: TrailerSource, for title: TrailerTitle) {
        let key = Key(title: title, source: source)
        let time = now()
        drops = drops.filter { $0.value > time }
        drops[key] = time.advanced(by: Self.dropped)
        answers[key] = nil
        DiagHub.emit(.player, "trailer.drop", ["source": source.rawValue])
    }

    private func isDropped(_ title: TrailerTitle, _ source: TrailerSource) -> Bool {
        drops[Key(title: title, source: source)].map { $0 > now() } ?? false
    }

    private func answer(_ title: TrailerTitle, _ source: TrailerSource) -> Answer? {
        answers[Key(title: title, source: source)].flatMap { $0.until > now() ? $0 : nil }
    }

    private func stream(
        _ title: TrailerTitle, _ source: TrailerSource, listed: @escaping @Sendable () async -> [TrailerVideo]
    ) async -> TrailerStream? {
        guard !isDropped(title, source) else { return nil }
        if let answer = answer(title, source) { return answer.stream }
        guard let task = flight(title, source, listed: listed) else { return nil }
        return try? await task.value
    }

    /// One lookup at a time for a title and source; whoever asks meanwhile gets the same answer.
    private func flight(
        _ title: TrailerTitle, _ source: TrailerSource, listed: @escaping @Sendable () async -> [TrailerVideo]
    ) -> Task<TrailerStream?, any Error>? {
        let key = Key(title: title, source: source)
        if let running = flights[key] { return running.task }
        let look: @Sendable () async throws -> TrailerStream?
        switch source {
        case .library:
            return nil
        case .plex:
            guard let plex else { return nil }
            let trailers = PlexTrailers(http: plex, transport: transport)
            look = { try await trailers.best(for: title) }
        case .youtube:
            guard let youTube else { return nil }
            let trailers = YouTubeTrailers(client: YatteeClient(config: youTube, transport: transport))
            look = { try await trailers.best(for: title, listed: listed) }
        }
        lastFlight += 1
        let id = lastFlight
        let task = Task { () async throws -> TrailerStream? in
            let result: Result<TrailerStream?, any Error>
            do { result = .success(try await look()) } catch { result = .failure(error) }
            self.land(key, id: id, result)
            return try result.get()
        }
        flights[key] = Flight(id: id, task: task)
        return task
    }

    private func land(_ key: Key, id: UInt64, _ result: Result<TrailerStream?, any Error>) {
        // A lookup overtaken by a change of server says nothing about the new one.
        guard flights[key]?.id == id else { return }
        flights[key] = nil
        switch result {
        case .success(let stream):
            let kept = stream == nil ? Self.noneKept : key.source == .youtube ? Self.youTubeKept : Self.plexKept
            let time = now()
            if answers.count >= Self.most {
                answers = answers.filter { $0.value.until > time }
                if answers.count >= Self.most, let oldest = answers.min(by: { $0.value.until < $1.value.until })?.key {
                    answers[oldest] = nil
                }
            }
            answers[key] = Answer(stream: stream, until: time.advanced(by: kept))
            DiagHub.emit(.player, "trailer.find", ["source": key.source.rawValue, "lines": stream?.lines ?? 0])
        case .failure(let error):
            DiagHub.emit(.player, "trailer.find.failed", ["source": key.source.rawValue, "error": error], level: .notice)
        }
    }
}
