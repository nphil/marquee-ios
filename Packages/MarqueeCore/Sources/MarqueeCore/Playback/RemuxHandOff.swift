import Foundation

/// When a remux's playlist goes to AVPlayer. The playlist grows while AVPlayer reads it, and AVPlayer
/// joins such a playlist three target durations (10 s each) before its end; given fewer, it waits for
/// a later re-read, which held starts on the iPhone about 5 s after the first segment. Handed over once
/// `lead` seconds are ready past the landing point, AVPlayer can start from its first read.
///
/// A source too slow for that hands over from `cap` on, once the playlist lists enough past the landing point to
/// play until AVPlayer reads it again, a target duration later. A jump that landed in the last second of a 10 s
/// segment froze for want of it, with a minute of output written (2026-12-28).
public struct RemuxHandOff: Sendable {
    public enum Reason: String, Sendable {
        /// `lead` seconds are ready past the landing point.
        case lead
        /// `cap` ran out, and what is listed lasts until the next read.
        case cap
        /// `patience` ran out first.
        case patience
        /// Production waits for the playhead: as far ahead as the remux goes.
        case paced
        /// The whole file is remuxed.
        case end
    }

    public enum Decision: Equatable, Sendable {
        /// Not yet; the share of the lead in hand, nil until the run's timeline is known.
        case wait(Double?)
        case handOver(Reason)
    }

    public static let lead: TimeInterval = 32
    public static let cap: Duration = .milliseconds(1500)
    /// The longest hold. A source this slow keeps AVPlayer waiting whatever it is given, and a dead one ends the run.
    public static let patience: Duration = .seconds(20)
    /// What the listing needs past a target duration, for the read itself.
    static let margin: TimeInterval = 0.5

    /// Where playback lands, on the movie's timeline.
    public let landing: TimeInterval

    public init(landing: TimeInterval) {
        self.landing = landing
    }

    /// - Parameters:
    ///   - origin: The run's start on the movie's timeline, once known.
    ///   - mediaSeconds: Media remuxed so far, on the run's timeline.
    ///   - listedSeconds: How much of it the playlist lists: whole segments.
    ///   - targetDuration: The playlist's, after which AVPlayer reads it again.
    ///   - elapsed: Time since the playlist could have gone to the player.
    public func decide(
        origin: TimeInterval?, mediaSeconds: TimeInterval, listedSeconds: TimeInterval, targetDuration: TimeInterval,
        isPaced: Bool, finished: Bool, elapsed: Duration
    ) -> Decision {
        if finished { return .handOver(.end) }
        if isPaced { return .handOver(.paced) }
        var share: Double?
        if let origin {
            let offset = max(0, landing - origin)
            let needed = offset + Self.lead
            if mediaSeconds >= needed { return .handOver(.lead) }
            if elapsed >= Self.cap, listedSeconds >= offset + targetDuration + Self.margin { return .handOver(.cap) }
            share = max(0, mediaSeconds) / needed
        }
        if elapsed >= Self.patience { return .handOver(.patience) }
        return .wait(share)
    }
}
