import Foundation

/// Milliseconds on a steady clock, and the wait for a moment on it.
public struct MRayClock: Sendable {
    public var now: @Sendable () -> Int
    public var sleep: @Sendable (_ until: Int) async throws -> Void

    public init(now: @escaping @Sendable () -> Int, sleep: @escaping @Sendable (_ until: Int) async throws -> Void) {
        self.now = now
        self.sleep = sleep
    }

    /// The clock that keeps running while the device sleeps.
    public static func steady() -> MRayClock {
        let start = ContinuousClock.now
        return MRayClock(
            now: { Int((ContinuousClock.now - start) / .milliseconds(1)) },
            sleep: { try await Task.sleep(until: start.advanced(by: .milliseconds($0)), clock: .continuous) }
        )
    }
}

/// M-Ray for one app: the player reports what it does, the engine asks the server at the right moments and publishes
/// what the pause screen shows. It starts off, and while off it sends nothing. The player's reports are awaited in
/// the order they happen (from one task), since that order is the viewing.
public actor MRayEngine {
    /// Each new state, for one consumer. Only the latest unread one is kept.
    public nonisolated let updates: AsyncStream<MRayState>
    public private(set) var state = MRayState.hidden

    private let continuation: AsyncStream<MRayState>.Continuation
    private let transport: any PlexTransport
    private let clock: MRayClock
    private var client: MRayClient?
    private var session = MRaySession()
    private var sceneTask: Task<Void, Never>?
    private var prepareTask: Task<Void, Never>?
    private var triviaTask: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var timerDue: Int?
    private var readFile: URL?

    public init(transport: any PlexTransport = URLSessionTransport(), clock: MRayClock = .steady()) {
        self.transport = transport
        self.clock = clock
        (updates, continuation) = AsyncStream.makeStream(of: MRayState.self, bufferingPolicy: .bufferingNewest(1))
    }

    // MARK: Settings

    /// Where the numbers of the facts read on this device are kept between launches. Call it before `apply`.
    public func remember(in file: URL) {
        readFile = file
        session.readIDs = (try? JSONDecoder().decode(Set<Int>.self, from: Data(contentsOf: file))) ?? []
    }

    /// Forgets which facts were read.
    public func forget() {
        session.readIDs = []
        if let readFile { try? FileManager.default.removeItem(at: readFile) }
    }

    /// The stored settings, at launch and after any change to the address or token. Sends nothing by itself.
    public func apply(_ settings: MRaySettings) {
        let config = settings.activeConfig
        guard config != client?.config else { return }
        sceneTask?.cancel()
        prepareTask?.cancel()
        triviaTask?.cancel()
        client = config.map { MRayClient(config: $0, transport: transport) }
        let readIDs = session.readIDs
        session = MRaySession()
        session.readIDs = readIDs
        settle([])
    }

    /// The settings switch turned on: applies the server and enables M-Ray there.
    public func turnOn(_ config: MRayConfig) async throws -> MRayStatus {
        apply(MRaySettings(isOn: true, config: config))
        return try await MRayClient(config: config, transport: transport).enable()
    }

    /// The settings switch turned off. Nothing is sent: other devices share the server.
    public func turnOff() {
        apply(MRaySettings())
    }

    /// The server's state for the settings page, or nil while off.
    public func status() async throws -> MRayStatus? {
        try await client?.status()
    }

    // MARK: Player

    /// Playback started, resumed or restarted. `keyframe` only for a remux. A nil title is one M-Ray ignores.
    public func playing(_ title: MRayTitle?, keyframe: MRayKeyframe? = nil) {
        guard client != nil else { return }
        guard let title else { return closed() }
        settle(session.playing(title, keyframe: keyframe, now: clock.now()))
    }

    /// Playback paused at `positionMs`. `ownCast` (`MRayPerson.ownCast`) is shown if M-Ray cannot answer; calling
    /// again for the same frame updates it.
    public func paused(_ title: MRayTitle?, positionMs: Int, keyframe: MRayKeyframe? = nil, ownCast: [MRayPerson] = []) {
        guard client != nil else { return }
        guard let title else { return closed() }
        settle(session.paused(title, positionMs: positionMs, keyframe: keyframe, ownCast: ownCast, now: clock.now()))
    }

    /// The viewer is seeking: M-Ray hides until the next `paused` or `playing`.
    public func seeking() {
        guard client != nil else { return }
        settle(session.seeking())
    }

    /// The player closed.
    public func closed() {
        guard client != nil else { return }
        settle(session.closed(now: clock.now()))
    }

    /// The fact with this number was on screen for `MRayTrivia.readingTime`: it is not shown again.
    public func read(_ fact: Int) {
        guard client != nil else { return }
        settle(session.read(fact))
    }

    // MARK: Running the session

    private func settle(_ effects: [MRaySession.Effect]) {
        for effect in effects { run(effect) }
        let next = session.state
        if next != state {
            DiagHub.emit(.integration, "mray.state", [
                "phase": next.phase.rawValue, "faces": next.faces.count, "cast": next.cast.count, "trivia": next.trivia.count,
            ])
            state = next
            continuation.yield(next)
        }
        let due = session.nextWakeup
        guard due != timerDue else { return }
        timer?.cancel()
        timerDue = due
        timer = due.map { due in
            Task { [clock] in
                do { try await clock.sleep(due) } catch { return }
                self.tick()
            }
        }
    }

    private func tick() {
        timerDue = nil
        settle(session.tick(now: clock.now()))
    }

    private func run(_ effect: MRaySession.Effect) {
        guard let client else { return }
        switch effect {
        case .scene(let id, let title, let positionMs, let keyframe, let waitMs):
            sceneTask = Task {
                do {
                    let scene = try await client.scene(item: title, positionMs: positionMs, keyframe: keyframe, waitMs: waitMs)
                    self.replied(id, scene: scene)
                } catch is CancellationError {
                } catch {
                    DiagHub.emit(.integration, "mray.scene.failed", ["error": error], level: .notice)
                    self.replied(id, scene: nil)
                }
            }
        case .cancelScene:
            sceneTask?.cancel()
        case .prepare(let title, let keyframe):
            prepareTask = Task {
                do {
                    try await client.prepare(item: title, keyframe: keyframe)
                } catch is CancellationError {
                } catch {
                    DiagHub.emit(.integration, "mray.prepare.failed", ["error": error], level: .notice)
                }
            }
        case .trivia(let id, let title):
            triviaTask?.cancel()
            triviaTask = Task {
                do {
                    let facts = try await client.trivia(item: title)
                    self.replied(trivia: id, facts)
                } catch is CancellationError {
                } catch {
                    DiagHub.emit(.integration, "mray.trivia.failed", ["error": error], level: .notice)
                    self.replied(trivia: id, nil)
                }
            }
        case .read(let facts):
            DiagHub.emit(.integration, "mray.trivia.read", ["facts": facts.map(String.init).joined(separator: ",")])
            keepRead()
            Task {
                do {
                    try await client.shown(facts)
                    session.told(facts)
                } catch {
                    DiagHub.emit(.integration, "mray.shown.failed", ["error": error], level: .notice)
                }
            }
        }
    }

    private func keepRead() {
        guard let readFile, let data = try? JSONEncoder().encode(session.readIDs.sorted()) else { return }
        try? FileManager.default.createDirectory(at: readFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: readFile, options: .atomic)
    }

    private func replied(trivia id: Int, _ facts: [MRayTrivia]?) {
        session.replied(trivia: id, facts)
        settle([])
    }

    private func replied(_ id: Int, scene: MRayScene?) {
        session.replied(id, scene: scene, now: clock.now())
        settle([])
    }
}
