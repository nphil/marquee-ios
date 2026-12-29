import Foundation
import Testing
@testable import LiveEngine

/// Each write is one TS packet of a single value, so what a reader gets reads back as those values.
final class TimeshiftBufferTests {
    private let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let clock = TestClock()

    deinit { try? FileManager.default.removeItem(at: temporary) }

    private var folder: URL { temporary.appendingPathComponent("buffer") }

    private var files: [String]? { try? FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() }

    /// Two packets to a segment, so the reads cross segments; the limits are in packets, one of which comes each second.
    private func buffer(
        holds packets: Int64 = 5_000, inMemory: Int64 = 5_000, seconds: Double = 3600, window: Double = 120
    ) -> TimeshiftBuffer {
        let limits = TimeshiftBuffer.Limits(bytes: packets * 188, memoryBytes: inMemory * 188, seconds: seconds, window: window)
        return TimeshiftBuffer(folder: folder, limits: limits, segmentBytes: 2 * 188) { [clock] in clock.now }
    }

    private func firstHeld(by buffer: TimeshiftBuffer) -> UInt8? {
        due(buffer.reader(delay: 3600, preroll: 0)).packets.first
    }

    private func write(_ values: ClosedRange<UInt8>, to buffer: TimeshiftBuffer) {
        for value in values {
            clock.now = Double(value)
            buffer.write(Data(repeating: value, count: 188))
        }
    }

    /// The packets due now, and what the reader says after them.
    private func due(_ reader: TimeshiftReader) -> (packets: [UInt8], then: TimeshiftReader.Poll) {
        var bytes: [UInt8] = []
        var target = [UInt8](repeating: 0, count: 4096)
        while true {
            let poll = target.withUnsafeMutableBytes { reader.poll(into: $0) }
            guard case .bytes(let count) = poll else {
                return (stride(from: 0, to: bytes.count, by: 188).map { bytes[$0] }, poll)
            }
            bytes += target.prefix(count)
        }
    }

    @Test func pauseHoldsTheBytesAndResumesFromTheSameOne() {
        let buffer = buffer()
        let reader = buffer.reader(delay: 0, preroll: 0)
        write(0...0, to: buffer)
        #expect(due(reader) == ([0], .wait(until: nil)))
        clock.now = 1
        reader.setPaused(true)
        write(1...3, to: buffer)
        #expect(due(reader) == ([], .wait(until: nil)))
        clock.now = 4
        reader.setPaused(false)
        #expect(reader.delay == 3)
        // Each packet comes the pause's length after it arrived.
        #expect(due(reader) == ([1], .wait(until: 5)))
        clock.now = 5
        #expect(due(reader) == ([2], .wait(until: 6)))
    }

    @Test func goingBackStartsWithThePrerollAtOnceThenKeepsThePace() {
        let buffer = buffer()
        write(0...9, to: buffer)
        clock.now = 10
        let reader = buffer.reader(delay: 5, preroll: 1)
        #expect(reader.delay == 5)
        #expect(due(reader) == ([4, 5], .wait(until: 11)))
        clock.now = 11
        #expect(due(reader) == ([6], .wait(until: 12)))
    }

    @Test func goingLiveStartsAtTheNewestBytes() {
        let buffer = buffer()
        write(0...9, to: buffer)
        clock.now = 10
        let reader = buffer.reader(delay: 0, preroll: 1)
        #expect(reader.delay == 0)
        #expect(due(reader) == ([9], .wait(until: nil)))
    }

    @Test func theLongestWriteGapIsTakenAndCountsAgain() {
        let buffer = buffer()
        write(0...2, to: buffer)
        clock.now = 7
        buffer.write(Data(repeating: 7, count: 188))
        #expect(buffer.takeLongestWriteGap() == 5)
        clock.now = 8
        buffer.write(Data(repeating: 8, count: 188))
        #expect(buffer.takeLongestWriteGap() == 1)
    }

    @Test func atLiveTheWindowIsHeldAndNothingGoesToDisk() {
        let wide = buffer(window: 10)
        write(0...30, to: wide)
        #expect(firstHeld(by: wide) == 20)
        // Less of it where memory is short.
        let short = buffer(inMemory: 6, window: 10)
        write(0...30, to: short)
        #expect(firstHeld(by: short) == 26)
        #expect(files == nil)
    }

    /// Writes a packet each second and reads what is due after it.
    private func play(_ seconds: ClosedRange<UInt8>, _ reader: TimeshiftReader, from buffer: TimeshiftBuffer) -> [UInt8] {
        seconds.flatMap { second in
            write(second...second, to: buffer)
            return due(reader).packets
        }
    }

    @Test func aPauseFillsMemoryAndTheDiskTakesTheRestOfIt() {
        let buffer = buffer(inMemory: 60, window: 40)
        let reader = buffer.reader(delay: 0, preroll: 0)
        #expect(play(0...40, reader, from: buffer) == Array(0...40))
        clock.now = 41
        reader.setPaused(true)
        // 30 s before the pause stay, so memory has room for 30 s of it.
        write(41...69, to: buffer)
        #expect(files == nil)
        write(70...100, to: buffer)
        #expect(files?.isEmpty == false)
        clock.now = 101
        reader.setPaused(false)
        #expect(play(101...200, reader, from: buffer) == Array(41...140))
        // 60 s behind, with the 30 s before that still there to go back to.
        #expect(firstHeld(by: buffer) == 110)
        // Back at live the files go with their age.
        reader.cancel()
        write(201...240, to: buffer)
        #expect(files == [])
    }

    @Test func aDelayThatFitsInMemoryNeverTouchesTheDisk() {
        let buffer = buffer(inMemory: 100, window: 120)
        write(0...59, to: buffer)
        clock.now = 60
        let reader = buffer.reader(delay: 60, preroll: 0)
        #expect(play(60...250, reader, from: buffer) == Array(0...190))
        #expect(files == nil)
    }

    @Test func aPauseLongerThanTheBufferPlaysOnFromTheFarthestPointKept() {
        let buffer = buffer(holds: 20, inMemory: 4)
        let reader = buffer.reader(delay: 0, preroll: 0)
        write(0...0, to: buffer)
        #expect(due(reader).packets == [0])
        reader.setPaused(true)
        write(1...39, to: buffer)
        // The next evictions keep from packet 22, 17 s back; less the margin, 12 s.
        #expect(buffer.reach == 12)
        reader.setPaused(false)
        #expect(due(reader) == ([27], .wait(until: 40)))
        #expect(reader.delay == 12)
    }

    @Test func aShortageOfMemoryLetsGoOfWhatWasPlayed() {
        let buffer = buffer()
        write(0...39, to: buffer)
        #expect(firstHeld(by: buffer) == 0)
        buffer.saveMemory(to: 10 * 188)
        #expect(firstHeld(by: buffer) == 32)
        write(40...59, to: buffer)
        #expect(firstHeld(by: buffer) == 50)
    }

    @Test func discardDeletesTheFolderAndCancelsAWaitingRead() async {
        let buffer = buffer(inMemory: 2)
        let reader = buffer.reader(delay: 0, preroll: 0)
        reader.setPaused(true)
        write(0...9, to: buffer)
        #expect(files?.isEmpty == false)
        let read = Task.detached {
            var target = [UInt8](repeating: 0, count: 188)
            return target.withUnsafeMutableBytes { reader.read(into: $0) }
        }
        buffer.discard()
        #expect(await read.value == .cancelled)
        #expect(buffer.isDiscarded)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func leftoversOfAnEarlierRunAreDeletedAndNewBuffersKept() throws {
        let root = TimeshiftBuffer.root(in: temporary)
        let leftover = root.appendingPathComponent("earlier")
        try FileManager.default.createDirectory(at: leftover, withIntermediateDirectories: true)
        try Data([0]).write(to: leftover.appendingPathComponent("0.ts"))
        let queue = DispatchQueue(label: "leftovers")
        queue.suspend()
        TimeshiftBuffer.removeLeftovers(in: temporary, on: queue)
        // Made after the folders were listed, before they are deleted.
        let current = root.appendingPathComponent("current")
        try FileManager.default.createDirectory(at: current, withIntermediateDirectories: true)
        queue.resume()
        queue.sync {}
        #expect(!FileManager.default.fileExists(atPath: leftover.path))
        #expect(FileManager.default.fileExists(atPath: current.path))
    }

    @Test func aFolderThatCannotBeMadeLeavesThePauseWhatMemoryHolds() throws {
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        try Data().write(to: folder)
        let buffer = buffer(inMemory: 20)
        let reader = buffer.reader(delay: 0, preroll: 0)
        reader.setPaused(true)
        write(0...39, to: buffer)
        #expect(buffer.reach == 12)
        reader.setPaused(false)
        #expect(due(reader) == ([27], .wait(until: 40)))
    }
}
