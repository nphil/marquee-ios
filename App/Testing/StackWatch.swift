#if DEBUG
import Foundation

/// Gives the UI tests the 1 MB of stack the main thread has on a phone (a simulator gives 8 MB), and writes how
/// much of it each screen needed to their app log: `STACK 212 of 1024 KB tab=home path=item/101 sheets=-`.
/// A closed page of memory ends the stack at 1 MB; the rest is filled with a pattern, and the deepest word that
/// changed is the mark.
@MainActor
enum StackWatch {
    private static let pattern: [UInt8] = Array(repeating: 0xA5, count: 4_096)
    private static var low: UnsafeMutableRawPointer?
    private static var painted: UnsafeMutableRawPointer?
    private static let size = 1 << 20
    private static var peaks: [String: Int] = [:]

    static func install() {
        guard low == nil, FakePlex.isActive else { return }
        let top = pthread_get_stackaddr_np(pthread_self())
        let page = Int(getpagesize())
        let end = UnsafeMutableRawPointer(bitPattern: UInt(bitPattern: top - size) & ~UInt(page - 1))!
        guard mprotect(end, page, PROT_NONE) == 0 else { return Diag.event(.app, "stack.guard.failed", [:], .error) }
        low = end + page
        paint()
        let timer = Timer(timeInterval: 0.05, repeats: true) { _ in MainActor.assumeIsolated { measure() } }
        RunLoop.main.add(timer, forMode: .common)
    }

    /// Fills up to a little under this frame, which leaves room for the calls that do it.
    private static func paint() {
        guard let low else { return }
        var here: UInt8 = 0
        let end = withUnsafeMutablePointer(to: &here) { UnsafeMutableRawPointer($0) } - (16 << 10)
        let count = (end - low) & ~4_095
        memset(low, 0xA5, count)
        painted = low + count
    }

    private static func measure() {
        guard let low, let painted else { return }
        var clean = low
        while clean < painted, memcmp(clean, pattern, 4_096) == 0 { clean += 4_096 }
        let used = (pthread_get_stackaddr_np(pthread_self()) - clean) >> 10
        let screen = DiagScreen.summary
        if used > peaks[screen, default: 64] {
            peaks[screen] = used
            fputs("STACK \(used) of \(size >> 10) KB \(screen)\n", stderr)
        }
        paint()
    }
}
#endif
