import QuartzCore
import UIKit

/// How evenly a short animation draws, with Diagnostic Logs on Detailed: one `motion` line per animation with
/// its frame rate, longest frame, the 120 Hz slots missed, the same gap buckets as `scroll.end`, how many
/// times its animated view was rebuilt, and every frame's length in ms in order, so a stall shows where in
/// the animation it fell.
///
/// Like `ScrollMonitor`, the display link asks for the screen's top rate, so a longer gap is the main thread
/// stalling; it cannot see a frame only the compositor dropped. While the animation runs the link only
/// appends to an array.
@MainActor
final class MotionMonitor: NSObject {
    static let shared = MotionMonitor()

    /// An animation that never ends should not keep growing the samples: five seconds at 120 Hz.
    private static let capacity = 600

    private var link: CADisplayLink?
    private var name = ""
    private var intervals: [Double] = []
    private var rebuilds = 0
    private var lastTimestamp = 0.0
    private var maximumHz = 60

    private override init() {
        super.init()
    }

    /// An animation called `name` starts. One still being measured ends here, as interrupted.
    func begin(_ name: String) {
        if link != nil { finish(interrupted: true) }
        guard Diag.detailed else { return }
        self.name = name
        intervals.removeAll(keepingCapacity: true)
        rebuilds = 0
        lastTimestamp = 0
        let screen = GlassesCenter.phoneScene()?.screen
        maximumHz = max(60, screen?.maximumFramesPerSecond ?? 60)
        let link = screen?.displayLink(withTarget: self, selector: #selector(fire(_:)))
            ?? CADisplayLink(target: self, selector: #selector(fire(_:)))
        let maximum = Float(maximumHz)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: min(80, maximum), maximum: maximum, preferred: maximum)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// The animation called `name` ended; another's end is ignored.
    func end(_ name: String) {
        guard link != nil, name == self.name else { return }
        finish(interrupted: false)
    }

    /// The animated view was rebuilt for a frame.
    func rebuilt() {
        if link != nil { rebuilds += 1 }
    }

    private func finish(interrupted: Bool) {
        link?.invalidate()
        link = nil
        guard !intervals.isEmpty else { return }
        let seconds = intervals.reduce(0, +)
        let slot = 1 / Double(maximumHz)
        Diag.event(.ui, "motion", [
            "name": name, "interrupted": interrupted, "ms": Int((seconds * 1000).rounded()), "frames": intervals.count,
            "fps": (Double(intervals.count) / max(seconds, 0.001) * 10).rounded() / 10,
            "max_ms": ((intervals.max() ?? 0) * 10000).rounded() / 10,
            "missed_\(maximumHz)": intervals.reduce(0) { $0 + max(0, Int(($1 / slot).rounded()) - 1) },
            "gaps_10_14_20_30_over": ScrollMonitor.gaps(intervals), "rebuilds": rebuilds,
            "frame_ms": intervals.map { String(Int(($0 * 1000).rounded())) }.joined(separator: " "),
        ])
    }

    @objc private func fire(_ link: CADisplayLink) {
        let timestamp = link.timestamp
        if lastTimestamp > 0, intervals.count < Self.capacity { intervals.append(timestamp - lastTimestamp) }
        lastTimestamp = timestamp
    }
}
