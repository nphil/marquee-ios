import Darwin
import Foundation
import MachO
import MarqueeCore

/// The app's own record of a crash, for the next launch's log (DESIGN §8.12): the signal, the frames of the
/// thread that died and the ones that took the most stack. It runs on a stack of its own, so running out
/// of the main thread's is recorded too, which MetricKit reports without frames. iOS still makes its report.
enum CrashRecorder {
    /// Words before the frames: signal, fault address, pc, main image, `malloc`, the thread's stack bounds, sp and fp.
    private static let headerWords = 9
    private static let maximumFrames = 2_048
    private static let alternateStackSize = 64 << 10
    /// The rest of a return address may hold its signature.
    #if arch(arm64) && !targetEnvironment(simulator)
    private static let addressBits: UInt = 0x7F_FFFF_FFFF
    #else
    private static let addressBits: UInt = 0x7FFF_FFFF_FFFF
    #endif

    nonisolated(unsafe) private static var file: Int32 = -1
    nonisolated(unsafe) private static var words: UnsafeMutablePointer<UInt>?
    nonisolated(unsafe) private static var image: UInt = 0
    nonisolated(unsafe) private static var anchor: UInt = 0
    nonisolated(unsafe) private static var mainStack: (low: UInt, top: UInt) = (0, 0)

    /// Logs what the last launch left, then watches this one. The alternate stack belongs to the calling
    /// thread, so this runs on the main one.
    @MainActor
    static func start() {
        guard words == nil else { return }
        image = UInt(bitPattern: _dyld_get_image_header(0))
        // The system's libraries move together between launches: `malloc` tells by how much.
        anchor = UInt(bitPattern: dlsym(UnsafeMutableRawPointer(bitPattern: -2), "malloc"))
        mainStack = threadStack()
        let path = URL.cachesDirectory.appending(path: "crash.frames").path
        report(path)
        file = open(path, O_CREAT | O_WRONLY | O_TRUNC, 0o600)
        guard file >= 0 else { return }
        words = .allocate(capacity: headerWords + 2 * maximumFrames)
        var stack = stack_t(ss_sp: .allocate(byteCount: alternateStackSize, alignment: 16), ss_size: alternateStackSize, ss_flags: 0)
        sigaltstack(&stack, nil)
        for number in [SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGABRT] {
            var action = sigaction()
            action.__sigaction_u.__sa_sigaction = { number, info, context in CrashRecorder.record(number, info, context) }
            action.sa_flags = SA_SIGINFO | SA_ONSTACK
            sigaction(number, &action, nil)
        }
    }

    /// Only calls that are safe in a signal handler: the default action comes back first, so a fault in here,
    /// or the same one as the thread goes on, ends the app as it would have.
    private static func record(_ number: Int32, _ info: UnsafeMutablePointer<siginfo_t>?, _ context: UnsafeMutableRawPointer?) {
        for other in 1..<Int32(NSIG) where other == SIGSEGV || other == SIGBUS || other == SIGILL || other == SIGTRAP || other == SIGABRT {
            signal(other, SIG_DFL)
        }
        guard let words, let state = context?.assumingMemoryBound(to: ucontext_t.self).pointee.uc_mcontext else { return }
        #if arch(arm64)
        var frame = UInt(state.pointee.__ss.__fp)
        let sp = UInt(state.pointee.__ss.__sp)
        let pc = UInt(state.pointee.__ss.__pc)
        #else
        var frame = UInt(state.pointee.__ss.__rbp)
        let sp = UInt(state.pointee.__ss.__rsp)
        let pc = UInt(state.pointee.__ss.__rip)
        #endif
        let (low, top) = sp >= mainStack.low && sp < mainStack.top ? mainStack : threadStack()
        words[0] = UInt(number)
        words[1] = UInt(bitPattern: info?.pointee.si_addr)
        words[2] = pc
        words[3] = image
        words[4] = anchor
        words[5] = low
        words[6] = top
        words[7] = sp
        words[8] = frame
        var count = headerWords
        while count < headerWords + 2 * maximumFrames, frame >= low, frame < top - 16, frame % 8 == 0 {
            guard let record = UnsafePointer<UInt>(bitPattern: frame) else { break }
            words[count] = frame
            words[count + 1] = record[1]
            count += 2
            guard record[0] > frame else { break }
            frame = record[0]
        }
        write(file, words, count * MemoryLayout<UInt>.size)
        if number == SIGABRT { raise(number) }
    }

    /// Asked of the main thread before anything goes wrong: in a handler the answer may be the handler's own stack.
    private static func threadStack() -> (low: UInt, top: UInt) {
        let top = UInt(bitPattern: pthread_get_stackaddr_np(pthread_self()))
        return (top - UInt(pthread_get_stacksize_np(pthread_self())), top)
    }

    @MainActor
    private static func report(_ path: String) {
        guard let data = FileManager.default.contents(atPath: path) else { return }
        // Gone before it is read: a record that cannot be read must not end every launch.
        try? FileManager.default.removeItem(atPath: path)
        guard data.count >= headerWords * 8 else { return }
        let words = data.withUnsafeBytes { Array($0.bindMemory(to: UInt.self)) }
        let frames = stride(from: headerWords, to: words.count - 1, by: 2).map { (at: words[$0], from: words[$0 + 1]) }
        let name = { (address: UInt) in Self.name(address, image: words[3], anchor: words[4]) }
        // A frame's size is the distance to its caller's, and belongs to the code the frame below returns to.
        let sizes = zip(frames, frames.dropFirst()).enumerated().map { index, pair in
            (size: pair.1.at - pair.0.at, name: name(index == 0 ? words[2] : frames[index - 1].from))
        }
        Diag.event(.app, "crash.previous", [
            "signal": Int(words[0]), "address": "0x" + String(words[1], radix: 16),
            // The stack itself is always writable, so a fault beside its pointer is past the end of it.
            "overflow": max(words[1], words[7]) - min(words[1], words[7]) < 64 << 10,
            "stackKB": words[6] > words[7] ? Int((words[6] - words[7]) >> 10) : 0, "depth": frames.count,
            // Two fields: one holds 300 characters.
            "frames": ([words[2]] + frames.prefix(10).map(\.from)).map(name).joined(separator: " "),
            "callers": frames.dropFirst(10).prefix(11).map(\.from).map(name).joined(separator: " "),
            "largest": sizes.sorted { $0.size > $1.size }.prefix(10).map { "\($0.name)=\($0.size >> 10)KB" }.joined(separator: " "),
        ], .error)
    }

    /// `Marquee+0x1f2c` for the build's dSYM, or a system library's name and offset.
    private static func name(_ raw: UInt, image: UInt, anchor: UInt) -> String {
        let address = raw & addressBits
        let distance = address > image ? address - image : .max
        let isMain = distance < 512 << 20
        let now = isMain ? Self.image + distance : address &- (anchor & addressBits) &+ (Self.anchor & addressBits)
        var found = Dl_info()
        guard dladdr(UnsafeRawPointer(bitPattern: now), &found) != 0, let path = found.dli_fname, let base = found.dli_fbase else {
            return "0x" + String(address, radix: 16)
        }
        let file = String(cString: path).split(separator: "/").last.map(String.init) ?? "?"
        #if DEBUG
        let symbol = found.dli_sname.map { ":" + String(cString: $0).prefix(160) } ?? ""
        #else
        let symbol = ""
        #endif
        return "\(file)+0x\(String(now - UInt(bitPattern: base), radix: 16))\(symbol)"
    }
}
