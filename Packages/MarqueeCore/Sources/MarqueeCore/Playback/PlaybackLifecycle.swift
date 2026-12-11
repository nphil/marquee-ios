import Foundation

public enum PlaybackCloseReason: String, Sendable {
    /// Close, Stop, or a different title asked for.
    case user
    /// The title played to its end.
    case titleEnd
    /// Sign-out, a profile switch, or the screens that host the player going away.
    case sessionEnded
}

public enum PlaybackLifecycle {
    public enum End: Equatable, Sendable { case ignore, recover, finish }

    /// What the current item's end notification means. `sourceComplete` is the source's own word that nothing
    /// follows; a clock against the listed length is not, since a file can be shorter than its listing.
    public static func end(transitioning: Bool, sourceComplete: Bool) -> End {
        if transitioning { return .ignore }
        return sourceComplete ? .finish : .recover
    }

    public static func canRetryMetadata(_ error: PlexError) -> Bool {
        switch error {
        case .unreachable, .noConnections: true
        case .server(let status, _): status == 408 || status == 429 || (500...599).contains(status)
        default: false
        }
    }

    public static func resumeOffset(offset: Double, duration: Double, lastViewed: Date?, rewatchSince: Date?) -> Double {
        if let rewatchSince, !(lastViewed.map { $0 > rewatchSince } ?? false) { return 0 }
        return offset > 0 && (duration == 0 || offset < duration * 0.95) ? offset : 0
    }

    /// Where an episode reached by going on from another (Up Next, binge, Next) starts. An episode already
    /// watched starts from its beginning: a place left in it belongs to an earlier, abandoned viewing (The
    /// Apothecary Diaries S1 E10, watched 8 times, opened at 1141 s of 1372 when S1 E9 went on to it). A place
    /// at or past the credits the episode ends on starts it from the beginning too; otherwise as `resumeOffset`.
    public static func continuingOffset(offset: Double, duration: Double, viewCount: Int, endingCreditsStart: Double?) -> Double {
        guard viewCount == 0 else { return 0 }
        if let endingCreditsStart, offset >= endingCreditsStart { return 0 }
        return resumeOffset(offset: offset, duration: duration, lastViewed: nil, rewatchSince: nil)
    }
}

/// Sample once per moving title second while a local video track is on screen. A discontinuity is a seek or a different stream.
public struct FrozenPictureWatch: Sendable {
    private var last: Double?
    private var stoppedAt: Double?
    public init() {}

    public mutating func sample(at position: Double, displayedFPS: Float?) -> Bool {
        defer { last = position }
        guard displayedFPS == 0 else { stoppedAt = nil; return false }
        if let last, position < last || position - last > 3 { stoppedAt = nil }
        let start = stoppedAt ?? position
        stoppedAt = start
        guard position - start >= 5 else { return false }
        stoppedAt = nil
        return true
    }
}
