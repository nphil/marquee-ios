#if DEBUG
import AVFoundation
import notify
import UIKit

/// The UI tests' frame source. The simulator decodes no video, so a fixture picture (the path in the
/// fake Plex folder given as `-marquee.uitest.frame`) stands in for it. Its clock reports time the way
/// AVPlayer's periodic observer does: every 0.1 s while playing, and once after a seek or a stop. With
/// `-marquee.uitest.stall` it never starts: playback waits on data for good, as on a dead link.
@MainActor
final class StillFrameBackend: VideoBackend {
    /// Posted when the backend is left with no item, which closes a real Picture in Picture window.
    static let itemDropped = Notification.Name("marquee.uitest.itemDropped")

    let image: UIImage?
    var player: AVPlayer? { nil }
    var onEvent: ((BackendEvent) -> Void)?
    private(set) var itemTime: TimeInterval = 0
    var itemDuration: TimeInterval? { nil }
    var rate: Float = 1
    private var clock: Task<Void, Never>?
    private let stalls = UserDefaults.standard.bool(forKey: "marquee.uitest.stall")
    private let linkTest = UserDefaults.standard.bool(forKey: "marquee.uitest.linkTest")
    private var linkKbps = 40_000
    private var transferred = 0.0
    private var measuredAt = ProcessInfo.processInfo.systemUptime
    private var linkTokens: [Int32] = []

    init(root: URL) {
        let frame = UserDefaults.standard.string(forKey: "marquee.uitest.frame") ?? ""
        image = frame.isEmpty ? nil : UIImage(contentsOfFile: root.appending(path: frame).path(percentEncoded: false))
        if linkTest {
            for (name, speed) in [("poor", 1_000), ("stall", 0), ("healthy", 40_000)] {
                var token: Int32 = 0
                notify_register_dispatch("marquee.uitest.link.\(name)", &token, .main) { [weak self] _ in
                    Task { @MainActor [weak self] in self?.changeLink(speed) }
                }
                linkTokens.append(token)
            }
        }
    }

    func load(_ item: AVPlayerItem?) {
        stopClock()
        itemTime = 0
        guard item != nil else {
            NotificationCenter.default.post(name: Self.itemDropped, object: nil)
            return
        }
        // Answered on the next turn, as AVPlayer would.
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let image { onEvent?(.presentationSize(CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale))) }
            onEvent?(.ready)
        }
    }

    func hold() {
        stopClock()
    }

    func play() {
        guard clock == nil else { return }
        if stalls || (linkTest && linkKbps == 0) {
            onEvent?(.state(isPlaying: true, isBuffering: true))
            return
        }
        onEvent?(.state(isPlaying: true, isBuffering: false))
        clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled else { return }
                itemTime += 0.1 * Double(rate)
                onEvent?(.time(itemTime))
            }
        }
    }

    func pause() {
        stopClock()
        onEvent?(.state(isPlaying: false, isBuffering: false))
        onEvent?(.time(itemTime))
    }

    func seek(to itemTime: TimeInterval, precise: Bool) async -> Bool {
        self.itemTime = itemTime
        // The observer reports the jump on a later turn, after the seek's caller has moved on.
        Task { @MainActor [weak self] in
            guard let self else { return }
            onEvent?(.time(self.itemTime))
        }
        return true
    }

    var transfer: (bytes: Int64, seconds: TimeInterval)? {
        guard linkTest else { return nil }
        let now = ProcessInfo.processInfo.systemUptime
        transferred += (now - measuredAt) * Double(linkKbps) * 125
        measuredAt = now
        return (Int64(transferred), now)
    }
    var bufferedAhead: TimeInterval? { linkTest ? (linkKbps >= 40_000 ? 30 : 5) : nil }

    // One stream only: Auto's moves restart at the playhead.
    func openStandby(_ item: AVPlayerItem) async -> Bool { false }
    func prerollStandby(at itemTime: TimeInterval) async -> AVPlayer? { nil }
    func armSwitch(at itemTime: TimeInterval) {}
    func switchToStandby() {}
    func discardStandby() {}

    func tearDown() {
        stopClock()
        linkTokens.forEach { notify_cancel($0) }
        linkTokens.removeAll()
        onEvent = nil
    }

    private func changeLink(_ speed: Int) {
        _ = transfer
        let wasStalled = linkKbps == 0
        linkKbps = speed
        if speed == 0 {
            stopClock()
            onEvent?(.state(isPlaying: true, isBuffering: true))
        } else if wasStalled {
            play()
        }
    }

    private func stopClock() {
        clock?.cancel()
        clock = nil
    }
}
#endif
