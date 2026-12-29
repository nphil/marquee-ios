import Foundation
import LiveEngine
import VideoEngine

/// The files the app leaves on the phone: what an earlier run could not delete, and how much each folder takes.
enum StorageCare {
    /// Deletes what a run that crashed or that iOS ended left behind. Call at launch, before anything plays.
    static func sweep() {
        TimeshiftBuffer.removeLeftovers()
        // Files of a whole film each, from the versions before 0.1.139.
        RemuxSession.sweepStaleFiles(prefixes: [RemuxOptions().tempFilePrefix, "marquee-subtitle-"])
    }

    /// The system's cache of web answers in memory only. The app keeps on disk what it wants to find again, and Plex's
    /// answers are asked for anew each time, so its copies there were written for nothing.
    static func keepAnswersOffDisk() {
        let old = URL.cachesDirectory.appending(path: Bundle.main.bundleIdentifier ?? "-", directoryHint: .isDirectory)
        for name in ["Cache.db", "Cache.db-shm", "Cache.db-wal", "fsCachedData"] {
            try? FileManager.default.removeItem(at: old.appending(path: name))
        }
        URLCache.shared = URLCache(memoryCapacity: 4 << 20, diskCapacity: 0)
    }

    /// The app and each folder of its data that takes 1 MB or more, largest first, for reports.
    @concurrent
    static func summary() async -> String {
        let manager = FileManager.default
        var sizes = [("app", size(of: Bundle.main.bundleURL)), ("tmp", size(of: manager.temporaryDirectory))]
        for folder in [URL.documentsDirectory, .applicationSupportDirectory, .cachesDirectory] {
            for child in (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
                sizes.append(("\(folder.lastPathComponent)/\(child.lastPathComponent)", size(of: child)))
            }
        }
        let total = sizes.reduce(0) { $0 + $1.1 }
        let named = sizes.filter { $0.1 >= 1 << 20 }.sorted { $0.1 > $1.1 }
        return ([("all", total)] + named).map { "\($0) \($1.formatted(.byteCount(style: .file)))" }.joined(separator: " · ")
    }

    private static func size(of url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey]
        func allocated(_ file: URL) -> Int64 { Int64((try? file.resourceValues(forKeys: keys))?.totalFileAllocatedSize ?? 0) }
        guard let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) else { return allocated(url) }
        var total = allocated(url)
        for case let file as URL in files { total += allocated(file) }
        return total
    }
}
