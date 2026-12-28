import AVFoundation
import MarqueeCore
import UIKit

/// What a backend reports to the player model.
enum BackendEvent {
    /// Ten times a second while playing, and after each seek; seconds on the item's timeline.
    case time(TimeInterval)
    case state(isPlaying: Bool, isBuffering: Bool)
    case ready
    case failed(PlaybackFailure)
    case ended
    case externalPlayback(Bool)
    /// The picture's size in pixels, adjusted for its pixel aspect.
    case presentationSize(CGSize)
    /// The playing item reached the time `armSwitch` set: the standby stream is due.
    case switchDue
    /// A segment of the stream answered 404 (AVPlayer's error log): the server no longer has what makes it.
    case segmentNotFound
}

/// Why a stream stopped: plain words for the screen, and the error's domain, code and AVPlayer's comment
/// for stats and Playback info, which say more than the words when a stream will not open.
struct PlaybackFailure: Equatable {
    let text: String
    let detail: String
    /// The error, or the one beneath it, is a 404: the server no longer has the stream's files.
    let isNotFound: Bool
    /// A new try may play: not a refusal that stays (401, 403, 404, 410) or a file the player cannot open
    /// (`StreamReconnect`).
    let isRetryable: Bool
    /// The phone's decoder refuses the stream (`StreamReconnect.isUndecodable`).
    let isUndecodable: Bool

    init(
        text: String, detail: String? = nil, isNotFound: Bool = false, isRetryable: Bool = true, isUndecodable: Bool = false
    ) {
        self.text = text
        self.detail = detail ?? text
        self.isNotFound = isNotFound
        self.isRetryable = isRetryable && !isNotFound
        self.isUndecodable = isUndecodable
    }

    init(_ error: NSError?, comment: String? = nil) {
        guard let error else {
            self.init(text: "The player stopped without saying why.")
            return
        }
        let cause = (error.userInfo[NSUnderlyingErrorKey] as? NSError) ?? error
        var detail = "\(error.localizedDescription) (\(cause.domain) \(cause.code))"
        if let comment, !comment.isEmpty { detail += " " + comment }
        let notFound = [error, cause].contains { ConversionWatch.isNotFound(domain: $0.domain, code: $0.code) }
            || ConversionWatch.isNotFound(domain: nil, code: 0, comment: comment)
        let retryable = [error, cause].allSatisfy { StreamReconnect.isRetryable(domain: $0.domain, code: $0.code, comment: comment) }
        self.init(
            text: error.localizedDescription, detail: detail, isNotFound: notFound, isRetryable: retryable,
            isUndecodable: [error, cause].contains { StreamReconnect.isUndecodable(code: $0.code) }
        )
    }
}

/// Plays one stream for the player model: AVPlayer on a phone, a still frame in the UI tests. For Auto
/// quality's switch (docs/adaptive-playback.md) it can hold a second stream ready beside the playing one.
@MainActor
protocol VideoBackend: AnyObject {
    /// The player behind the picture, Picture in Picture and AirPlay; nil for the still frame.
    var player: AVPlayer? { get }
    var onEvent: ((BackendEvent) -> Void)? { get set }
    var itemTime: TimeInterval { get }
    /// The loaded item's length once known; a server stream started at an offset may be shorter than
    /// the movie.
    var itemDuration: TimeInterval? { get }
    /// Replaces the stream; nil unloads it.
    func load(_ item: AVPlayerItem?)
    /// Pauses the stream and stops reporting on it but leaves it in the player until the next `load`.
    /// Picture in Picture closes the moment its player has no item, which ended playback whenever
    /// autoplay moved to the next episode in the window.
    func hold()
    /// Playback speed, 1 for normal. Kept across loads, pauses and seeks.
    var rate: Float { get set }
    func play()
    func pause()
    func seek(to itemTime: TimeInterval, precise: Bool) async -> Bool
    /// Bytes the playing item has fetched and the time spent fetching them; nil when unknown.
    var transfer: (bytes: Int64, seconds: TimeInterval)? { get }
    /// Seconds of media loaded past the playhead; nil when unknown.
    var bufferedAhead: TimeInterval? { get }
    /// Opens `item` on a second, silent player while the playing one carries on; false when it fails, is
    /// discarded first, or the backend cannot hold a second stream.
    func openStandby(_ item: AVPlayerItem) async -> Bool
    /// Holds the standby at `itemTime`, primed to play; returns its player, or nil when that failed.
    func prerollStandby(at itemTime: TimeInterval) async -> AVPlayer?
    /// Reports `.switchDue` when the playing item reaches `itemTime`.
    func armSwitch(at itemTime: TimeInterval)
    /// Plays the standby in place of the playing stream, which is let go.
    func switchToStandby()
    func discardStandby()
    /// Removes every observer; the backend is not used again.
    func tearDown()
}

extension AVPlayerItem {
    /// Seconds loaded past the playhead.
    var bufferedAhead: TimeInterval {
        let now = currentTime()
        for value in loadedTimeRanges {
            let range = value.timeRangeValue
            if range.containsTime(now) { return max(0, (range.end - now).seconds) }
        }
        return 0
    }
}

@MainActor
final class AVPlayerBackend: VideoBackend, GainSink {
    /// The player on screen; a switch to the standby replaces it.
    private(set) var avPlayer = AVPlayer()
    var player: AVPlayer? { avPlayer }
    var onEvent: ((BackendEvent) -> Void)?

    private var timeObserver: Any?
    private var switchObserver: Any?
    private var playerObservations: [NSKeyValueObservation] = []
    private var itemObservations: [NSKeyValueObservation] = []
    private var itemNotifications: [any NSObjectProtocol] = []
    private var observedItem: AVPlayerItem?
    private var playerNotifications: [any NSObjectProtocol] = []
    /// The second, silent player holding the next stream (`openStandby`).
    private var standby: AVPlayer?

    init() {
        avPlayer.allowsExternalPlayback = true
        observePlayer()
        PlaybackGain.shared.register(self)
    }

    /// The sound follows `PlaybackGain`, which stands in for a system volume the app cannot set.
    func apply(gain: Float) {
        avPlayer.volume = gain
        standby?.volume = gain
    }

    var itemTime: TimeInterval {
        let seconds = avPlayer.currentTime().seconds
        return seconds.isFinite ? seconds : 0
    }

    var itemDuration: TimeInterval? {
        guard let seconds = avPlayer.currentItem?.duration.seconds, seconds.isFinite, seconds > 0 else { return nil }
        return seconds
    }

    var rate: Float = 1 {
        didSet {
            // `play()` starts at the default rate; a playing stream changes at once.
            avPlayer.defaultRate = rate
            if avPlayer.timeControlStatus != .paused { avPlayer.rate = rate }
        }
    }

    func load(_ item: AVPlayerItem?) {
        clearItem()
        // Keeps voices at their pitch away from normal speed.
        item?.audioTimePitchAlgorithm = .spectral
        avPlayer.replaceCurrentItem(with: item)
        if let item { observe(item) }
    }

    func hold() {
        avPlayer.pause()
        clearItem()
    }

    func play() {
        avPlayer.play()
    }

    func pause() {
        avPlayer.pause()
    }

    func seek(to itemTime: TimeInterval, precise: Bool) async -> Bool {
        let tolerance = precise ? CMTime.zero : CMTime(seconds: 0.5, preferredTimescale: 600)
        return await avPlayer.seek(
            to: CMTime(seconds: max(0, itemTime), preferredTimescale: 600),
            toleranceBefore: tolerance,
            toleranceAfter: tolerance
        )
    }

    var transfer: (bytes: Int64, seconds: TimeInterval)? {
        guard let events = avPlayer.currentItem?.accessLog()?.events else { return nil }
        var bytes: Int64 = 0
        var seconds: TimeInterval = 0
        // Each event counts from its own start; negative values are unknown.
        for event in events {
            bytes += max(0, event.numberOfBytesTransferred)
            seconds += max(0, event.transferDuration)
        }
        return (bytes, seconds)
    }

    var bufferedAhead: TimeInterval? { avPlayer.currentItem?.bufferedAhead }

    func openStandby(_ item: AVPlayerItem) async -> Bool {
        discardStandby()
        item.audioTimePitchAlgorithm = .spectral
        let next = AVPlayer(playerItem: item)
        next.isMuted = true
        next.allowsExternalPlayback = true
        standby = next
        // The model discards a standby that misses its preparation deadline.
        while item.status == .unknown {
            try? await Task.sleep(for: .milliseconds(100))
            guard standby === next, !Task.isCancelled else { return false }
        }
        return item.status == .readyToPlay && standby === next
    }

    func prerollStandby(at itemTime: TimeInterval) async -> AVPlayer? {
        guard let next = standby else { return nil }
        let time = CMTime(seconds: max(0, itemTime), preferredTimescale: 600)
        guard await next.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero), standby === next,
              // Preroll raises an exception on a player that is not ready or not paused.
              next.status == .readyToPlay, next.rate == 0
        else { return nil }
        guard await next.preroll(atRate: rate), standby === next else { return nil }
        return next
    }

    func armSwitch(at itemTime: TimeInterval) {
        if let switchObserver { avPlayer.removeTimeObserver(switchObserver) }
        let time = NSValue(time: CMTime(seconds: itemTime, preferredTimescale: 600))
        switchObserver = avPlayer.addBoundaryTimeObserver(forTimes: [time], queue: .main) { [weak self] in
            MainActor.assumeIsolated { self?.onEvent?(.switchDue) }
        }
    }

    func switchToStandby() {
        guard let next = standby else { return }
        standby = nil
        let old = avPlayer
        // Unobserved first, so the old player's pause does not read as the playback pausing.
        stopObservingPlayer()
        clearItem()
        old.pause()
        old.replaceCurrentItem(with: nil)
        avPlayer = next
        next.defaultRate = rate
        next.isMuted = false
        next.volume = PlaybackGain.shared.applied
        observePlayer()
        if let item = next.currentItem { observe(item) }
        next.play()
        sizeChanged()
    }

    func discardStandby() {
        if let switchObserver { avPlayer.removeTimeObserver(switchObserver) }
        switchObserver = nil
        standby?.cancelPendingPrerolls()
        standby?.replaceCurrentItem(with: nil)
        standby = nil
    }

    func tearDown() {
        discardStandby()
        avPlayer.pause()
        load(nil)
        stopObservingPlayer()
        onEvent = nil
    }

    private func observePlayer() {
        timeObserver = avPlayer.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { [weak self] time in
            let seconds = time.seconds
            MainActor.assumeIsolated { self?.onEvent?(.time(seconds.isFinite ? seconds : 0)) }
        }
        playerObservations = [
            avPlayer.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.stateChanged() }
            },
            avPlayer.observe(\.isExternalPlaybackActive, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.externalChanged() }
            },
        ]
        playerNotifications = [
            NotificationCenter.default.addObserver(forName: AVPlayer.rateDidChangeNotification, object: avPlayer, queue: .main) { note in
                let reason = note.userInfo?[AVPlayer.rateDidChangeReasonKey] as? String
                let rate = (note.object as? AVPlayer)?.rate
                // A rate the app did not set: an interruption, or the app leaving the screen.
                let unasked = reason.map { $0 != AVPlayer.RateDidChangeReason.setRateCalled.rawValue } ?? false
                Diag.event(.player, "avplayer.rate", [
                    "rate": rate, "reason": reason.map { Self.short($0, prefix: "AVPlayerRateDidChangeReason", suffix: "") },
                ], unasked ? .notice : .debug)
            },
        ]
    }

    private func stopObservingPlayer() {
        stallTask?.cancel()
        for observer in [timeObserver, switchObserver].compactMap({ $0 }) { avPlayer.removeTimeObserver(observer) }
        timeObserver = nil
        switchObserver = nil
        playerObservations.forEach { $0.invalidate() }
        playerObservations = []
        for token in playerNotifications { NotificationCenter.default.removeObserver(token) }
        playerNotifications = []
    }

    private func observe(_ item: AVPlayerItem) {
        observedItem = item
        itemObservations = [
            item.observe(\.status, options: [.new]) { [weak self, weak item] _, _ in
                Task { @MainActor in
                    guard let self, let item, self.observedItem === item, self.avPlayer.currentItem === item else { return }
                    self.statusChanged()
                }
            },
            item.observe(\.presentationSize, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.sizeChanged() }
            },
        ]
        let center = NotificationCenter.default
        itemNotifications = [
            center.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self, weak item] _ in
                MainActor.assumeIsolated {
                    guard let self, let item, self.observedItem === item, self.avPlayer.currentItem === item else { return }
                    self.onEvent?(.ended)
                }
            },
            center.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main) { [weak self, weak item] note in
                let failure = PlaybackFailure(note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError)
                MainActor.assumeIsolated {
                    guard let self, let item, self.observedItem === item, self.avPlayer.currentItem === item else { return }
                    self.onEvent?(.failed(failure))
                }
            },
            center.addObserver(forName: AVPlayerItem.playbackStalledNotification, object: item, queue: .main) { [weak self, weak item] _ in
                Diag.event(.player, "item.stalled", [:], .notice)
                MainActor.assumeIsolated {
                    guard let self, let item else { return }
                    self.logStall(item, again: false)
                    self.stallTask?.cancel()
                    self.stallTask = Task { @MainActor [weak self, weak item] in
                        try? await Task.sleep(for: .seconds(4.5))
                        guard !Task.isCancelled, let self, let item, self.avPlayer.currentItem === item,
                              self.avPlayer.timeControlStatus == .waitingToPlayAtSpecifiedRate else { return }
                        self.logStall(item, again: true)
                    }
                }
            },
            center.addObserver(forName: AVPlayerItem.newErrorLogEntryNotification, object: item, queue: .main) { [weak self] note in
                // The entry's address is a stream's, token and all, so it stays out of the log.
                guard let event = (note.object as? AVPlayerItem)?.errorLog()?.events.last else { return }
                Diag.event(.player, "item.error-log", [
                    "status": event.errorStatusCode, "domain": event.errorDomain, "comment": event.errorComment,
                ], .notice)
                // AVPlayer retries a missing segment for about 30 s before it fails the item; the model hears the 404 now.
                guard ConversionWatch.isNotFound(domain: event.errorDomain, code: event.errorStatusCode, comment: event.errorComment) else { return }
                MainActor.assumeIsolated { self?.onEvent?(.segmentNotFound) }
            },
            center.addObserver(forName: AVPlayerItem.newAccessLogEntryNotification, object: item, queue: .main) { note in
                guard let event = (note.object as? AVPlayerItem)?.accessLog()?.events.last else { return }
                Diag.event(.player, "item.access-log", list: Self.accessFields(event))
            },
        ]
    }

    private var stallTask: Task<Void, Never>?

    /// One line of buffer and log state for a stall; the logs' addresses carry tokens and stay out.
    private func logStall(_ item: AVPlayerItem, again: Bool) {
        let ranges = item.loadedTimeRanges.map { value -> String in
            let r = value.timeRangeValue
            return String(format: "%.1f-%.1f", r.start.seconds, r.end.seconds)
        }.joined(separator: ",")
        let access = item.accessLog()?.events.last
        let error = item.errorLog()?.events.last
        func yn(_ b: Bool) -> String { b ? "yes" : "no" }
        Diag.event(.player, "player-stall", list: [
            ("again", again ? "yes" : nil),
            ("loaded", ranges.isEmpty ? "none" : ranges),
            ("full", yn(item.isPlaybackBufferFull)),
            ("empty", yn(item.isPlaybackBufferEmpty)),
            ("likelyToKeepUp", yn(item.isPlaybackLikelyToKeepUp)),
            ("control", String(describing: avPlayer.timeControlStatus.rawValue)),
            ("waitReason", avPlayer.reasonForWaitingToPlay?.rawValue),
            ("outputs", item.outputs.count),
            ("requests", access?.numberOfMediaRequests),
            ("stalls", access?.numberOfStalls),
            ("bytes", access?.numberOfBytesTransferred),
            ("errDomain", error?.errorDomain),
            ("errCode", error?.errorStatusCode),
            ("errComment", error?.errorComment),
        ], .notice)
    }

    private func clearItem() {
        observedItem = nil
        stallTask?.cancel()
        stallTask = nil
        itemObservations.forEach { $0.invalidate() }
        itemObservations = []
        for token in itemNotifications { NotificationCenter.default.removeObserver(token) }
        itemNotifications = []
    }

    private func stateChanged() {
        let status = avPlayer.timeControlStatus
        if status != .waitingToPlayAtSpecifiedRate { stallTask?.cancel() }
        let reason = status == .waitingToPlayAtSpecifiedRate ? avPlayer.reasonForWaitingToPlay?.rawValue : nil
        Diag.event(.player, "avplayer.state", [
            "status": Self.word(status), "reason": reason.map { Self.short($0, prefix: "AVPlayerWaiting", suffix: "Reason") },
            "rate": avPlayer.rate, "keepUp": avPlayer.currentItem?.isPlaybackLikelyToKeepUp, "ahead": bufferedAhead,
        ], reason == nil ? .debug : .info)
        onEvent?(.state(isPlaying: status != .paused, isBuffering: status == .waitingToPlayAtSpecifiedRate))
    }

    private func externalChanged() {
        onEvent?(.externalPlayback(avPlayer.isExternalPlaybackActive))
    }

    private func statusChanged() {
        guard let item = avPlayer.currentItem else { return }
        switch item.status {
        case .readyToPlay:
            Diag.event(.player, "item.ready", ["duration": itemDuration, "keepUp": item.isPlaybackLikelyToKeepUp])
            onEvent?(.ready)
        case .failed:
            let comment = item.errorLog()?.events.last?.errorComment
            Diag.event(.player, "item.failed", ["error": item.error.map { DiagFormat.describe($0) }, "comment": comment], .error)
            onEvent?(.failed(PlaybackFailure(item.error as NSError?, comment: comment)))
        default:
            break
        }
    }

    private func sizeChanged() {
        guard let size = avPlayer.currentItem?.presentationSize, size.width > 0 else { return }
        onEvent?(.presentationSize(size))
    }

    nonisolated private static func word(_ status: AVPlayer.TimeControlStatus) -> String {
        switch status {
        case .paused: "paused"
        case .waitingToPlayAtSpecifiedRate: "waiting"
        case .playing: "playing"
        @unknown default: "unknown"
        }
    }

    /// AVFoundation's constant names without their common prefix and suffix.
    nonisolated private static func short(_ name: String, prefix: String, suffix: String) -> String {
        var name = Substring(name)
        if name.hasPrefix(prefix) { name = name.dropFirst(prefix.count) }
        if !suffix.isEmpty, name.hasSuffix(suffix) { name = name.dropLast(suffix.count) }
        return String(name)
    }

    nonisolated private static func accessFields(_ event: AVPlayerItemAccessLogEvent) -> [(String, Any?)] {
        // Negative values are unknown.
        func kbps(_ bits: Double) -> Int? { bits.isFinite && bits > 0 ? Int(bits / 1000) : nil }
        return [
            ("indicatedKbps", kbps(event.indicatedBitrate)), ("observedKbps", kbps(event.observedBitrate)),
            ("switchKbps", kbps(event.switchBitrate)), ("stalls", event.numberOfStalls),
            ("dropped", event.numberOfDroppedVideoFrames), ("requests", event.numberOfMediaRequests),
            ("watched", event.durationWatched), ("startup", event.startupTime),
        ]
    }
}
