import Foundation

// A Plex Media Server pushes what its clients are doing and what its library gains or loses over one
// long-lived event-stream request. Core's transport answers whole requests, so opening that request and
// feeding its bytes in is the app's job; everything that decides what the bytes mean, and when to open the
// request again, is here.

/// One frame of a server-sent-events stream.
public enum SSEFrame: Sendable, Equatable {
    /// A `:` line: the server's keep-alive.
    case comment
    case message(event: String, data: String)
}

/// Reads server-sent events from bytes in whatever pieces they arrive. Lines end in CR, LF or CRLF (also
/// when the CRLF is split between pieces). A line over `maxLine` bytes drops its whole frame, and so does a
/// frame whose data would pass `maxData`, so a frame is never dispatched with its middle missing.
public struct SSEParser: Sendable {
    public static let maxLine = 64 * 1024
    public static let maxData = 256 * 1024

    private var line: [UInt8] = []
    private var afterCR = false
    private var lineOverflow = false
    private var event = ""
    private var data = ""
    private var hasData = false
    private var dataOverflow = false

    public init() {}

    /// The frames the bytes completed.
    public mutating func feed(_ bytes: some Sequence<UInt8>) -> [SSEFrame] {
        var frames: [SSEFrame] = []
        for byte in bytes {
            if afterCR {
                afterCR = false
                if byte == 0x0A { continue }
            }
            switch byte {
            case 0x0D, 0x0A:
                afterCR = byte == 0x0D
                endLine(&frames)
            default:
                if line.count >= Self.maxLine { lineOverflow = true } else { line.append(byte) }
            }
        }
        return frames
    }

    private mutating func endLine(_ frames: inout [SSEFrame]) {
        let overflow = lineOverflow
        let raw = line
        lineOverflow = false
        line.removeAll(keepingCapacity: true)
        if overflow {
            dataOverflow = true
            return
        }
        if raw.isEmpty {
            let name = event, text = data, had = hasData, tooBig = dataOverflow
            event = ""
            data = ""
            hasData = false
            dataOverflow = false
            if !tooBig, had { frames.append(.message(event: name.isEmpty ? "message" : name, data: text)) }
            return
        }
        if raw[0] == 0x3A {
            frames.append(.comment)
            return
        }
        var field = raw[...]
        var value = raw[raw.endIndex...]
        if let colon = raw.firstIndex(of: 0x3A) {
            field = raw[..<colon]
            value = raw[(colon + 1)...]
            if value.first == 0x20 { value = value.dropFirst() }
        }
        let text = String(decoding: value, as: UTF8.self)
        switch String(decoding: field, as: UTF8.self) {
        case "event": event = text
        case "data":
            if hasData { data += "\n" }
            hasData = true
            if data.utf8.count + text.utf8.count > Self.maxData { dataOverflow = true } else { data += text }
        default: break
        }
    }
}

public enum PlexPlayState: Sendable, Equatable { case playing, paused, buffering, stopped, other }

/// One playback session another client reported.
public struct PlexPlaySession: Sendable, Equatable {
    public var sessionKey: String?
    public var clientIdentifier: String?
    public var ratingKey: String?
    public var key: String?
    public var viewOffsetMS: Int?
    public var state: PlexPlayState
}

public enum PlexLibraryKind: Sendable, Equatable { case movie, show, episode }
public enum PlexLibraryChange: Sendable, Equatable { case created, deleted }

/// An item a server finished adding to its library, or removed from it.
public struct PlexLibraryEntry: Sendable, Equatable {
    /// The item's `ratingKey`.
    public var itemID: String
    public var kind: PlexLibraryKind
    public var change: PlexLibraryChange
    /// The library section it is in.
    public var section: String?
}

public enum PlexNotification: Sendable, Equatable {
    case play([PlexPlaySession])
    case library([PlexLibraryEntry])
    /// Proof the feed is alive.
    case ping
    /// Something this app does not use.
    case ignored
}

/// How one notification feed is opened and read.
public enum PlexNotifications {
    /// Silence this long (the server pings well within it) means the feed is dead.
    public static let idleSeconds = 25
    static let libraryIdentifier = "com.plexapp.plugins.library"

    /// The request that opens the feed on a server the account owns. It never ends on its own: the app reads
    /// its body as it arrives, feeds the bytes to an `SSEParser` and gives up after `idleSeconds` of silence.
    public static func request(server: URL, token: String, identity: PlexClientIdentity) -> PlexRequest? {
        guard !token.isEmpty,
              let url = PlexURL.make(base: server, path: "/:/eventsource/notifications", query: [URLQueryItem(name: "filters", value: "playing,timeline")])
        else { return nil }
        var headers = identity.headers(token: token)
        headers["Accept"] = "text/event-stream"
        return PlexRequest(url: url, headers: headers, timeout: TimeInterval(idleSeconds), isIdempotent: false, restrictToOrigin: true)
    }

    /// What a frame says. A hint, never a playback event: the app may re-read what it shows, but a stranger's
    /// `stopped` session must not mark anything watched. Sessions of this app (`ownClientID`) are dropped.
    public static func classify(_ frame: SSEFrame, ownClientID: String) -> PlexNotification {
        let event: String, data: String
        switch frame {
        case .comment: return .ping
        case .message(let name, let text): (event, data) = (name, text)
        }
        if event == "ping" { return .ping }
        guard let root = JSONValue.parse(Data(data.utf8)) else { return .ignored }
        let container = root["NotificationContainer"].isObject ? root["NotificationContainer"] : root
        if event == "timeline" { return library(container) }
        switch container["type"].string {
        case "timeline": return library(container)
        case .some(let kind) where kind != "playing": return .ignored
        default: break
        }
        guard let entries = container["PlaySessionStateNotification"].array else { return .ignored }
        let sessions = entries.filter(\.isObject).map(playSession).filter {
            ownClientID.isEmpty || $0.clientIdentifier != ownClientID
        }
        return sessions.isEmpty ? .ignored : .play(sessions)
    }

    private static func library(_ payload: JSONValue) -> PlexNotification {
        let entry = payload["TimelineEntry"]
        let kept: [PlexLibraryEntry]
        switch entry {
        case .array(let entries): kept = entries.compactMap(libraryEntry)
        case .object: kept = libraryEntry(entry).map { [$0] } ?? []
        default: return .ignored
        }
        return kept.isEmpty ? .ignored : .library(kept)
    }

    /// A movie, show or episode a server finished adding (state 5) or removed (state 9). An item still being
    /// analysed (`metadataState` or `mediaState` set) is not finished. The delete state is [UNVERIFIED]: LG
    /// takes 9 from Plex's documentation and has not seen it on a real server.
    private static func libraryEntry(_ entry: JSONValue) -> PlexLibraryEntry? {
        if let identifier = entry["identifier"].string, identifier != libraryIdentifier { return nil }
        guard let itemID = text(entry["itemID"]), !itemID.isEmpty, let type = whole(entry["type"]), let state = whole(entry["state"]) else { return nil }
        let kind: PlexLibraryKind
        switch type {
        case 1: kind = .movie
        case 2: kind = .show
        case 4: kind = .episode
        default: return nil
        }
        let change: PlexLibraryChange
        switch state {
        case 5:
            if ["metadataState", "mediaState"].contains(where: { !(text(entry[$0]) ?? "").isEmpty }) { return nil }
            change = .created
        case 9: change = .deleted
        default: return nil
        }
        return PlexLibraryEntry(itemID: itemID, kind: kind, change: change, section: text(entry["sectionID"]))
    }

    private static func playSession(_ entry: JSONValue) -> PlexPlaySession {
        let offset: Int?
        switch entry["viewOffset"] {
        case .string(let text): offset = Int(text.trimmingCharacters(in: .whitespaces))
        case .int(let n): offset = Int(exactly: n)
        case .double(let d): offset = d.isFinite ? Int(exactly: d.rounded(.towardZero)) : nil
        default: offset = nil
        }
        let state: PlexPlayState = switch entry["state"].string {
        case "playing": .playing
        case "paused": .paused
        case "buffering": .buffering
        case "stopped": .stopped
        default: .other
        }
        return PlexPlaySession(
            sessionKey: text(entry["sessionKey"]), clientIdentifier: text(entry["clientIdentifier"]), ratingKey: text(entry["ratingKey"]),
            key: text(entry["key"]), viewOffsetMS: offset, state: state)
    }

    private static func text(_ value: JSONValue) -> String? {
        switch value {
        case .string(let text): text
        case .int(let n): String(n)
        case .double(let d): String(d)
        default: nil
        }
    }

    private static func whole(_ value: JSONValue) -> Int? {
        switch value {
        case .string(let text): Int(text.trimmingCharacters(in: .whitespaces))
        case .int(let n): Int(exactly: n)
        default: nil
        }
    }
}

/// Why a feed ended.
public enum PlexNotifyEnd: Sendable, Equatable {
    /// The app closed it on purpose.
    case cancelled
    /// `idleSeconds` of silence.
    case silent
    /// The server closed it.
    case closed
    /// An answer that is not a stream; status 0 for a refusal without one.
    case refused(status: Int)
    case transport
    /// This device cannot hold an open request.
    case unsupported
}

/// When to open one server's feed again, and when the screens owe a re-read because the feed was down.
/// A pure state machine: the app tells it what happened (`heard`, `ended`, …) with the time in seconds and it
/// says what to do.
///
/// - Retries wait 2 s, doubling to 60 s, with up to a quarter more so servers do not retry in step.
/// - A feed that stays live for 25 s is healthy: the backoff starts over.
/// - A feed that is lost while live and comes back owes a re-read (`resyncEpoch` moves; `heard` and `tick`
///   return true then). A feed that keeps flapping owes one per stable stretch, not one per reconnect.
/// - 401 parks it until the token changes; another 4xx, or a device that cannot stream, until `resume`.
public struct PlexNotifyLink: Sendable {
    public static let backoffBase = 2
    public static let backoffMax = 60
    public static let stableSeconds = 25.0

    public enum State: Sendable, Equatable {
        /// Nothing open and nothing owed: opens as soon as `connectIfDue` is asked.
        case idle
        /// Opened, nothing heard yet.
        case connecting
        case live(since: Double)
        case backoff(until: Double)
        case parkedForToken
        case parkedForSession
    }

    public private(set) var state = State.idle
    /// Consecutive short-lived feeds.
    public private(set) var attempts = 0
    /// How many times the feed came back after having been live.
    public private(set) var resyncEpoch = 0
    private var gapOwed = false
    private var resyncedWhileUnstable = false
    private let jitter: @Sendable () -> Double

    /// `jitter` is a number in 0..<1 that spreads retries; a test passes a constant.
    public init(jitter: @escaping @Sendable () -> Double = { Double.random(in: 0..<1) }) {
        self.jitter = jitter
    }

    /// True when the app should open the feed now (it is then `connecting`).
    public mutating func connectIfDue(now: Double) -> Bool {
        switch state {
        case .idle: break
        case .backoff(let until) where now >= until: break
        default: return false
        }
        state = .connecting
        return true
    }

    /// The feed could not even be started.
    public mutating func couldNotStart(now: Double) { backOff(now) }

    /// A frame of any kind arrived, pings included: the first one makes the feed live. True when the
    /// screens now owe a re-read.
    @discardableResult
    public mutating func heard(now: Double) -> Bool {
        var owed = false
        if state == .connecting {
            state = .live(since: now)
            if gapOwed && !resyncedWhileUnstable {
                resyncEpoch += 1
                gapOwed = false
                resyncedWhileUnstable = true
                owed = true
            }
        }
        return tick(now: now) || owed
    }

    /// Time passed: a feed live for `stableSeconds` resets the backoff and delivers a re-read it skipped
    /// while flapping. Call it from `heard` times and at least every few seconds.
    @discardableResult
    public mutating func tick(now: Double) -> Bool {
        guard case .live(let since) = state, now - since >= Self.stableSeconds else { return false }
        attempts = 0
        resyncedWhileUnstable = false
        guard gapOwed else { return false }
        gapOwed = false
        resyncEpoch += 1
        resyncedWhileUnstable = true
        return true
    }

    /// The feed ended.
    public mutating func ended(_ end: PlexNotifyEnd, now: Double) {
        if case .live = state { gapOwed = true }
        switch end {
        case .refused(status: 401): state = .parkedForToken
        case .refused(status: 400...499), .unsupported: state = .parkedForSession
        default: backOff(now)
        }
    }

    /// The app closed the feed on purpose (suspend, network change, no permission). Losing a live feed
    /// this way still owes a re-read; the foreground may do its own and call `forgetGap` instead.
    public mutating func dropped() {
        if case .live = state { gapOwed = true }
        if state == .connecting || isLive { state = .idle }
    }

    /// The token or the server's address changed: the feed is opened again at once, unless parked for the
    /// session.
    public mutating func credentialsChanged() {
        attempts = 0
        if case .live = state { gapOwed = true }
        if state != .parkedForSession { state = .idle }
    }

    /// Lifts a park and starts over.
    public mutating func resume() {
        if case .parkedForSession = state { state = .idle }
        if case .parkedForToken = state { state = .idle }
    }

    /// The caller re-reads on its own after a gap, so the feed owes nothing for it.
    public mutating func forgetGap() { gapOwed = false }

    private var isLive: Bool { if case .live = state { true } else { false } }

    private mutating func backOff(_ now: Double) {
        let seconds = Double(min(Self.backoffBase << min(attempts, 8), Self.backoffMax))
        attempts += 1
        state = .backoff(until: now + seconds + jitter() * seconds / 4)
    }
}

/// What each playing session last reported, so a steady `playing` ping is no news. A session is news when it
/// is new or its item or state changed. `buffering` counts as `playing` (a stalled stream flips between them
/// on its own), and an `other` report is no state at all. The ledger is bounded: beyond `sessionsMax` the
/// session quiet longest goes, a stopped one first, and an evicted session is at worst news once more.
public struct PlexSessionLedger: Sendable {
    public static let sessionsMax = 64

    private var entries: [(key: String, ratingKey: String, state: PlexPlayState)] = []

    public init() {}

    public var count: Int { entries.count }

    /// Records the latest report; true when it is news. `server` keeps two servers' session keys apart.
    public mutating func observe(server: String, session: PlexPlaySession) -> Bool {
        guard let sessionKey = session.sessionKey else { return false }
        let state: PlexPlayState
        switch session.state {
        case .other: return false
        case .buffering: state = .playing
        default: state = session.state
        }
        let ratingKey = session.ratingKey ?? ""
        let key = server + "\u{0}" + sessionKey
        if let at = entries.firstIndex(where: { $0.key == key }) {
            let was = entries.remove(at: at)
            entries.append((key, ratingKey, state))
            return was.ratingKey != ratingKey || was.state != state
        }
        if entries.count >= Self.sessionsMax { entries.remove(at: entries.firstIndex { $0.state == .stopped } ?? 0) }
        entries.append((key, ratingKey, state))
        return true
    }

    /// Forgets a server's sessions: after a gap nothing said before it is known to still hold.
    public mutating func forget(server: String) {
        entries.removeAll { $0.key.hasPrefix(server + "\u{0}") }
    }
}
