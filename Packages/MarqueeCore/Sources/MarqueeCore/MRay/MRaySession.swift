import Foundation

/// The pause screen's M-Ray content, as plain values for the UI to draw.
public struct MRayState: Sendable, Equatable, Codable {
    public enum Phase: String, Sendable, Codable {
        /// Draw nothing: playing, off, not yet due, or nothing to show.
        case hidden
        /// The server is still working: show the note, and whatever cast and trivia are already here.
        case finding
        /// Faces to tag, plus cast and trivia.
        case ready
        /// Cast and trivia without faces.
        case noFaces
        /// The title's own cast from Plex, because M-Ray could not answer. No trivia and no error text.
        case ownCast
    }

    public var phase: Phase
    public var faces: [MRayFace]
    /// Without the people in `faces`: those the subtitles name first, then billing order.
    public var cast: [MRayPerson]
    public var trivia: [MRayTrivia]
    /// The film picture's size in pixels as the server read it; nil before a reply.
    public var frame: MRaySize?

    public init(
        phase: Phase, faces: [MRayFace] = [], cast: [MRayPerson] = [], trivia: [MRayTrivia] = [], frame: MRaySize? = nil
    ) {
        self.phase = phase
        self.faces = faces
        self.cast = cast
        self.trivia = trivia
        self.frame = frame
    }

    public static let hidden = MRayState(phase: .hidden)

    /// The row is labelled "Voice cast" rather than "Cast".
    public var isVoiceCast: Bool { cast.contains(where: \.voice) }

    /// The cast row when the faces in `unplaced` got no tag (`MRayLayoutResult.fallback`): people the subtitles
    /// name, then those faces' people, then the rest.
    public func castRow(unplaced: [String]) -> [MRayPerson] {
        let dropped = faces.filter { unplaced.contains($0.id) }.map(\.person)
        return cast.filter(\.mentioned) + dropped + cast.filter { !$0.mentioned }
    }
}

/// The rules of one viewing, with time passed in as milliseconds on any steady clock: what to send and when, and
/// what the pause screen shows. It performs nothing itself; `MRayEngine` runs its effects.
struct MRaySession {
    static let debounceMs = 250
    static let showMs = 1000
    static let pollMs = 1000
    static let limitMs = 45_000
    static let sameFrameMs = 120
    static let cacheSize = 8
    static let prepareAfterMs = 5000
    /// The most facts the server takes in one report.
    static let maxReport = 50

    enum Effect: Equatable {
        /// `waitMs`: how long the server may hold the answer for the faces. The first request of a pause does not
        /// wait, so the cast and the trivia it already has are there when the screen appears.
        case scene(id: Int, MRayTitle, positionMs: Int, MRayKeyframe?, waitMs: Int)
        /// The scene request in flight is no longer wanted.
        case cancelScene
        case prepare(MRayTitle, MRayKeyframe?)
        /// What is left to read about the title.
        case trivia(id: Int, MRayTitle)
        /// Facts that were read and that the server does not know of yet.
        case read([Int])
    }

    private struct Pause {
        var title: MRayTitle
        var positionMs: Int
        var keyframe: MRayKeyframe?
        var ownCast: [MRayPerson]
        var scene: MRayScene?
        /// When the next request goes out, when the content appears and when asking stops; nil once passed.
        var requestAt: Int?
        var showAt: Int?
        var giveUpAt: Int?
        var inFlight: Int?
        /// Requests sent for this frame.
        var asked = 0
        /// When the title's facts are asked for; nil once passed.
        var triviaAt: Int?
        var triviaInFlight: Int?
        /// The title's facts; nil without a list, when the scene's own two stand in.
        var trivia: [MRayTrivia]?
        /// What had been read when the pause began: a fact read during it stays on screen until it ends.
        var readBefore: Set<Int>

        var isFinding: Bool { requestAt != nil || inFlight != nil }
    }

    private struct Cached {
        var title: MRayTitle
        var positionMs: Int
        var keyframe: MRayKeyframe?
        var scene: MRayScene

        func matches(_ title: MRayTitle, _ positionMs: Int, _ keyframe: MRayKeyframe?) -> Bool {
            self.title == title && self.keyframe == keyframe && abs(self.positionMs - positionMs) <= MRaySession.sameFrameMs
        }
    }

    private var pause: Pause?
    private var playing: (title: MRayTitle, keyframe: MRayKeyframe?, since: Int)?
    /// Playback seen per title that has not been prepared yet.
    private var playedMs: [MRayTitle: Int] = [:]
    private var prepared: [MRayTitle: MRayKeyframe?] = [:]
    /// Finished scenes, the most recently used first.
    private var cache: [Cached] = []
    private var lastID = 0
    /// The facts read on this device. None of them is shown again.
    var readIDs: Set<Int> = []
    /// Those the server has not taken yet.
    private var untold: [Int] = []

    // MARK: Events

    /// Playback started, resumed or restarted. Hides M-Ray and counts towards preparing the title.
    mutating func playing(_ title: MRayTitle, keyframe: MRayKeyframe?, now: Int) -> [Effect] {
        var effects = stopPause()
        stopPlaying(now: now)
        playing = (title, keyframe, now)
        if let sent = prepared[title] {
            // A conversion restarted on another keyframe: the server is told the new pair.
            if let keyframe, sent != keyframe {
                prepared[title] = keyframe
                effects.append(.prepare(title, keyframe))
            }
        } else {
            effects += prepareIfDue(now: now)
        }
        return effects
    }

    mutating func paused(
        _ title: MRayTitle, positionMs: Int, keyframe: MRayKeyframe?, ownCast: [MRayPerson], now: Int
    ) -> [Effect] {
        stopPlaying(now: now)
        if let current = pause, current.title == title, current.keyframe == keyframe,
           abs(current.positionMs - positionMs) <= Self.sameFrameMs {
            pause?.ownCast = ownCast
            return []
        }
        let effects = stopPause()
        var new = Pause(
            title: title, positionMs: positionMs, keyframe: keyframe, ownCast: ownCast, showAt: now + Self.showMs,
            triviaAt: now + Self.debounceMs, readBefore: readIDs
        )
        if let index = cache.firstIndex(where: { $0.matches(title, positionMs, keyframe) }) {
            let hit = cache.remove(at: index)
            cache.insert(hit, at: 0)
            new.scene = hit.scene
        } else {
            new.requestAt = now + Self.debounceMs
            new.giveUpAt = now + Self.limitMs
        }
        pause = new
        return effects
    }

    /// A seek, or anything else that leaves the paused frame behind without resuming.
    mutating func seeking() -> [Effect] { stopPause() }

    /// The player closed.
    mutating func closed(now: Int) -> [Effect] {
        stopPlaying(now: now)
        return stopPause()
    }

    mutating func tick(now: Int) -> [Effect] {
        var effects = prepareIfDue(now: now)
        guard var current = pause else { return effects }
        if let due = current.showAt, now >= due { current.showAt = nil }
        if let due = current.giveUpAt, now >= due {
            if current.inFlight != nil { effects.append(.cancelScene) }
            current.inFlight = nil
            current.requestAt = nil
            current.giveUpAt = nil
        }
        if let due = current.requestAt, now >= due {
            current.requestAt = nil
            lastID += 1
            current.inFlight = lastID
            effects.append(.scene(
                id: lastID, current.title, positionMs: current.positionMs, current.keyframe,
                waitMs: current.asked == 0 ? 0 : MRayClient.sceneWaitMs
            ))
            current.asked += 1
        }
        if let due = current.triviaAt, now >= due {
            current.triviaAt = nil
            lastID += 1
            current.triviaInFlight = lastID
            effects.append(.trivia(id: lastID, current.title))
        }
        pause = current
        return effects
    }

    /// A fact was on screen long enough to read. A report the server did not take goes along with the next.
    mutating func read(_ fact: Int) -> [Effect] {
        guard readIDs.insert(fact).inserted else { return [] }
        untold.append(fact)
        return [.read(Array(untold.suffix(Self.maxReport)))]
    }

    /// The server took the report of these facts.
    mutating func told(_ facts: [Int]) { untold.removeAll(where: facts.contains) }

    /// The answer to the scene request `id`; a nil scene means it failed. Late answers are ignored.
    mutating func replied(_ id: Int, scene: MRayScene?, now: Int) {
        guard var current = pause, current.inFlight == id else { return }
        current.inFlight = nil
        if let scene, hasContent(scene, trivia: scene.trivia) || current.scene == nil { current.scene = scene }
        if scene?.status == .loading {
            current.requestAt = current.asked == 1 ? now : now + Self.pollMs
        } else {
            current.giveUpAt = nil
        }
        if let scene, scene.status == .ready || scene.status == .noFaces {
            cache.removeAll { $0.matches(current.title, current.positionMs, current.keyframe) }
            cache.insert(Cached(title: current.title, positionMs: current.positionMs, keyframe: current.keyframe, scene: scene), at: 0)
            if cache.count > Self.cacheSize { cache.removeLast() }
        }
        pause = current
    }

    /// The answer to the trivia request `id`; nil means there is no list. Late answers are ignored.
    mutating func replied(trivia id: Int, _ facts: [MRayTrivia]?) {
        guard pause?.triviaInFlight == id else { return }
        pause?.triviaInFlight = nil
        pause?.trivia = facts
    }

    // MARK: Output

    /// When `tick` next has something to do.
    var nextWakeup: Int? {
        var due = [pause?.requestAt, pause?.triviaAt, pause?.showAt, pause?.giveUpAt].compactMap(\.self)
        if let playing, prepared[playing.title] == nil {
            due.append(playing.since + Self.prepareAfterMs - playedMs[playing.title, default: 0])
        }
        return due.min()
    }

    var state: MRayState {
        guard let pause, pause.showAt == nil else { return .hidden }
        let scene = pause.scene
        let trivia = leftToRead(pause)
        if pause.isFinding {
            return MRayState(phase: .finding, cast: linked(scene?.cast ?? [], pause.ownCast), trivia: trivia, frame: scene?.frame)
        }
        if let scene, hasContent(scene, trivia: trivia) {
            let faces = scene.faces.map { face in
                var face = face
                face.person = linked([face.person], pause.ownCast)[0]
                return face
            }
            return MRayState(
                phase: faces.isEmpty ? .noFaces : .ready, faces: faces, cast: linked(scene.cast, pause.ownCast),
                trivia: trivia, frame: scene.frame
            )
        }
        return pause.ownCast.isEmpty ? .hidden : MRayState(phase: .ownCast, cast: pause.ownCast)
    }

    // MARK: Parts

    private func hasContent(_ scene: MRayScene, trivia: [MRayTrivia]) -> Bool {
        !scene.faces.isEmpty || !scene.cast.isEmpty || (scene.status != .unavailable && !trivia.isEmpty)
    }

    /// Nothing before the list is in: the scene's two facts would change under the reader.
    private func leftToRead(_ pause: Pause) -> [MRayTrivia] {
        guard pause.triviaAt == nil, pause.triviaInFlight == nil else { return [] }
        return (pause.trivia ?? pause.scene?.trivia ?? []).filter { fact in
            fact.id.map { !pause.readBefore.contains($0) } ?? true
        }
    }

    /// Gives M-Ray's people their Plex person page, matched by name against the title's own cast.
    private func linked(_ people: [MRayPerson], _ ownCast: [MRayPerson]) -> [MRayPerson] {
        people.map { person in
            var person = person
            if person.plexPersonID == nil {
                person.plexPersonID = ownCast.first { $0.name.caseInsensitiveCompare(person.name) == .orderedSame }?.plexPersonID
            }
            return person
        }
    }

    private mutating func stopPause() -> [Effect] {
        defer { pause = nil }
        return pause?.inFlight == nil ? [] : [.cancelScene]
    }

    private mutating func stopPlaying(now: Int) {
        guard let playing else { return }
        if prepared[playing.title] == nil { playedMs[playing.title, default: 0] += max(0, now - playing.since) }
        self.playing = nil
    }

    private mutating func prepareIfDue(now: Int) -> [Effect] {
        guard let playing, prepared[playing.title] == nil,
              playedMs[playing.title, default: 0] + now - playing.since >= Self.prepareAfterMs else { return [] }
        prepared[playing.title] = playing.keyframe
        playedMs[playing.title] = nil
        return [.prepare(playing.title, playing.keyframe)]
    }
}
