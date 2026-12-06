import Foundation

/// A service that could not be reached or would not answer.
public enum DownloadSource: Sendable, Equatable {
    case seerr
    case arr(ArrKind)
}

public enum DownloadTrouble: Sendable, Equatable {
    case unreachable(DownloadSource)
    case refused(DownloadSource)
}

/// Where the downloads shown were read.
public enum DownloadOrigin: Sendable, Equatable {
    case arr(ArrKind)
    /// The numbers are NZBGet's own, read a moment ago; the stage is still the app's.
    case nzbGet
    case seerr
}

/// One season of a show.
public struct DownloadSeasonRow: Sendable, Equatable {
    public var number: Int
    public var stage: DownloadStage
    /// Only when the season's own download reported it.
    public var percent: Int?
    public var etaSeconds: Int?
    /// Files in the library and what there is to have, from the app.
    public var have: (have: Int, total: Int)?

    public static func == (a: DownloadSeasonRow, b: DownloadSeasonRow) -> Bool {
        a.number == b.number && a.stage == b.stage && a.percent == b.percent && a.etaSeconds == b.etaSeconds
            && a.have?.have == b.have?.have && a.have?.total == b.have?.total
    }
}

/// Why an approved title with no file and no download is quiet.
public enum DownloadIdle: Sendable, Equatable {
    /// Not released yet and nothing acceptable has turned up: "Waiting for a release".
    case waitingForRelease
    /// Released; the app has not grabbed anything yet: "Searching".
    case searching
}

/// The finer facts of a title's download, for the details sheet: only what a source reported.
public struct DownloadDetail: Sendable, Equatable {
    public var idle: DownloadIdle?
    /// When the app last searched for it, as `YYYY-MM-DD`.
    public var lastSearch: String?
    public var bytes: (done: Int64, total: Int64)?
    /// Bytes a second, from NZBGet.
    public var speed: Int64?
    public var indexer: String?
    /// 0...1000.
    public var health: Int?
    public var post: NZBGetPost?
    public var notes: [String] = []
    public var askedOn: String?
    public var approvedOn: String?

    public init() {}

    public static func == (a: DownloadDetail, b: DownloadDetail) -> Bool {
        a.idle == b.idle && a.lastSearch == b.lastSearch && a.bytes?.done == b.bytes?.done && a.bytes?.total == b.bytes?.total
            && a.speed == b.speed && a.indexer == b.indexer && a.health == b.health && a.post == b.post && a.notes == b.notes
            && a.askedOn == b.askedOn && a.approvedOn == b.approvedOn
    }
}

public struct DownloadSnapshot: Sendable, Equatable {
    /// Nothing has answered yet.
    public var isLoading = false
    /// Nil when there is nothing to report: the title has not been asked for.
    public var stage: DownloadStage?
    public var percent: Int?
    public var etaSeconds: Int?
    /// The download client as the app names it, while a download runs.
    public var client: String?
    /// Files in the library of a show, from the app.
    public var library: (have: Int, total: Int)?
    public var seasons: [DownloadSeasonRow] = []
    public var from: DownloadOrigin?
    /// Seconds since the answer the downloads were read from, once it is old enough that its numbers may have moved on.
    public var ageSeconds: Int?
    public var isStale = false
    /// Approved, an app is linked, and the app does not hold the title yet.
    public var notSent = false
    public var trouble: DownloadTrouble?
    public var detail = DownloadDetail()

    public init() {}

    public static func == (a: DownloadSnapshot, b: DownloadSnapshot) -> Bool {
        a.isLoading == b.isLoading && a.stage == b.stage && a.percent == b.percent && a.etaSeconds == b.etaSeconds
            && a.client == b.client && a.library?.have == b.library?.have && a.library?.total == b.library?.total
            && a.seasons == b.seasons && a.from == b.from && a.ageSeconds == b.ageSeconds && a.isStale == b.isStale
            && a.notSent == b.notSent && a.trouble == b.trouble && a.detail == b.detail
    }
}

public enum DownloadStep: Int, Sendable, CaseIterable {
    /// The title as Seerr holds it.
    case seerr
    /// The title's record in Radarr/Sonarr: its id and its files.
    case lookup
    /// The title's queue in Radarr/Sonarr.
    case queue
    /// NZBGet's own queue and rate, for the downloads of the title's queue it can be asked about.
    case nzb
}

/// One call the watch asks its driver to make. The driver keeps no state.
public struct DownloadOrder: Sendable, Equatable {
    /// The outstanding call's identifier; a superseded answer is dropped.
    public var generation: UInt32
    public var key: DownloadKey
    public var step: DownloadStep
    /// The app's id for the title, once a lookup found it (the queue step).
    public var arrID: Int?
    /// The show's TheTVDB id, once Seerr said it (a show's lookup).
    public var tvdbID: Int?
    /// The download ids to look for in NZBGet (the nzb step), exact.
    public var downloadIDs: [String]
}

public enum DownloadAnswer: Sendable {
    case seerr(SeerrProgress)
    /// Nil when the app does not hold the title.
    case lookup(ArrHeld?)
    case queue([ArrDownload])
    case nzb(NZBGetView)
}

public enum DownloadFail: Error, Sendable, Equatable {
    /// No answer, or an error: a later try may work.
    case failed
    /// The key or sign-in was refused: trying again changes nothing.
    case refused
    /// The driver already has a call out: ask again shortly.
    case busy
    /// The service is not linked.
    case notSet

    public init(_ error: any Error) {
        switch error {
        case ArrError.badKey, NZBGetError.refused, SeerrError.badKey, SeerrError.notAllowed: self = .refused
        default: self = .failed
        }
    }
}

/// What a page that shows a request's progress holds. The page feeds it a millisecond clock (which may
/// wrap); it says which call to make, takes each answer, and describes what is known. At most one call
/// is outstanding and nothing is asked while the page is hidden.
public struct DownloadWatch: Sendable {
    static let busyRetry: UInt32 = 500
    /// A call that has not answered this long is given up on: longer than the transport's own deadline.
    static let lostAfter: UInt32 = 40_000
    static let retryBackoff: [UInt32] = [5_000, 10_000, 20_000, 40_000, 60_000]
    /// A queue answer this old is shown with its age and without a time left.
    static let queueStale: UInt32 = 20_000
    /// Seerr syncs the apps' queues about once a minute, so its copy is as old as that plus our read.
    static let seerrStale: UInt32 = 150_000
    /// How often NZBGet is asked while a download of the title is waiting or running.
    static let nzbEvery: UInt32 = 2_500
    /// An NZBGet answer this old is no longer used.
    static let nzbStale: UInt32 = 10_000

    private struct Slot {
        var answeredAt: UInt32?
        var due: UInt32 = 0
        var fails = 0
        var failed: DownloadFail?
        /// Never to be asked again on this page (not linked, or the key was refused).
        var off = false
    }

    public let key: DownloadKey
    private var generation: UInt32
    private var now: UInt32 = 0
    private var visible = true
    private var out: (step: DownloadStep, generation: UInt32, since: UInt32)?
    private var seerr: SeerrProgress?
    /// `.some(nil)`: the app answered and does not hold the title.
    private var held: ArrHeld??
    private var queue: [ArrDownload]?
    private var nzb: NZBGetView?
    private var slots = [Slot](repeating: Slot(), count: DownloadStep.allCases.count)

    public init(key: DownloadKey, generation: UInt32 = 0) {
        self.key = key
        self.generation = generation
    }

    private func slot(_ step: DownloadStep) -> Slot { slots[step.rawValue] }

    /// The page is on screen again: what it holds is old, so every step is due.
    public mutating func show(now: UInt32) {
        self.now = now
        guard !visible else { return }
        visible = true
        for i in slots.indices {
            slots[i].due = now
            slots[i].off = false
        }
    }

    /// A covered or leaving page retires its outstanding call and asks nothing.
    public mutating func hide() {
        visible = false
        out = nil
    }

    private func isReady(_ step: DownloadStep) -> Bool {
        if slot(step).off { return false }
        switch step {
        case .seerr: return true
        case .lookup: return key.kind == .movie || seerr?.tvdbID != nil
        case .queue: if case .some(.some) = held { return true } else { return false }
        case .nzb: return queue?.contains(where: \.asksNZBGet) ?? false
        }
    }

    private var heldRecord: ArrHeld? {
        if case .some(.some(let record)) = held { return record }
        return nil
    }

    /// The call to make now, if one is due and none is out.
    public mutating func advance(now: UInt32) -> DownloadOrder? {
        self.now = now
        guard visible else { return nil }
        if let pending = out {
            if now &- pending.since < Self.lostAfter { return nil }
            out = nil
        }
        let due = DownloadStep.allCases.filter { isReady($0) && Self.isDue(slot($0).due, now) }
        guard let step = due.max(by: { now &- slot($0).due < now &- slot($1).due }) else { return nil }
        let id = generation
        generation &+= 1
        out = (step, id, now)
        return DownloadOrder(
            generation: id, key: key, step: step, arrID: heldRecord?.id, tvdbID: seerr?.tvdbID,
            downloadIDs: step == .nzb ? (queue ?? []).filter(\.asksNZBGet).compactMap(\.id) : [])
    }

    /// Takes an answer. True when what the page shows may have changed. An answer for a call this
    /// watch gave up on changes nothing.
    @discardableResult
    public mutating func land(generation id: UInt32, step: DownloadStep, _ outcome: Result<DownloadAnswer, DownloadFail>) -> Bool {
        guard let pending = out, pending.step == step, pending.generation == id else { return false }
        out = nil
        let i = step.rawValue
        switch outcome {
        case .failure(.busy):
            slots[i].due = now &+ Self.busyRetry
            return false
        case .failure(.notSet):
            slots[i].off = true
            return false
        case .failure(let fail):
            let changed = slots[i].failed != fail || slots[i].fails == 0
            slots[i].failed = fail
            slots[i].fails += 1
            if fail == .refused {
                slots[i].off = true
            } else {
                slots[i].due = now &+ Self.retryBackoff[min(slots[i].fails - 1, Self.retryBackoff.count - 1)]
            }
            return changed
        case .success(let answer):
            slots[i].answeredAt = now
            slots[i].fails = 0
            slots[i].failed = nil
            switch answer {
            case .seerr(let view):
                if key.kind == .tv, seerr?.tvdbID != view.tvdbID {
                    held = nil
                    queue = nil
                    slots[DownloadStep.lookup.rawValue] = Slot(due: now)
                    slots[DownloadStep.queue.rawValue] = Slot(due: now)
                }
                seerr = view
            case .lookup(let record):
                if heldRecord?.id != record?.id {
                    queue = nil
                    slots[DownloadStep.queue.rawValue] = Slot(due: now)
                }
                held = .some(record)
            case .queue(let downloads):
                queue = downloads
            case .nzb(let view):
                nzb = view
            }
            reschedule()
            return true
        }
    }

    /// Sets each step's next time from what the page now shows.
    private mutating func reschedule() {
        let stage = snapshot().stage
        let arr = !slot(.queue).off && !slot(.lookup).off
        var queueEvery: UInt32, lookupEvery: UInt32, seerrEvery: UInt32
        if let stage, stage.isMoving {
            (queueEvery, lookupEvery, seerrEvery) = (3_000, stage == .importing ? 4_000 : 15_000, 30_000)
        } else if let stage, !stage.isSettled {
            (queueEvery, lookupEvery, seerrEvery) = (6_000, 15_000, 30_000)
        } else {
            (queueEvery, lookupEvery, seerrEvery) = (30_000, 60_000, 60_000)
        }
        if !arr, let stage, !stage.isSettled { seerrEvery = 15_000 }
        for (step, every) in [(DownloadStep.queue, queueEvery), (.lookup, lookupEvery), (.seerr, seerrEvery), (.nzb, Self.nzbEvery)] {
            let i = step.rawValue
            if slots[i].fails == 0, slots[i].answeredAt == now { slots[i].due = now &+ every }
        }
        // The app has it but Seerr has not caught up: look at Seerr sooner, never faster than every 10 s.
        if stage == .imported, let last = slot(.seerr).answeredAt {
            let soon = last &+ 10_000
            if !Self.isDue(slot(.seerr).due, soon) { slots[DownloadStep.seerr.rawValue].due = soon }
        }
    }

    /// `deadline` has come, in a clock that wraps.
    static func isDue(_ deadline: UInt32, _ now: UInt32) -> Bool {
        now &- deadline < UInt32.max / 2
    }

    /// What the page can say now.
    public func snapshot() -> DownloadSnapshot {
        var snap = stages()
        // Approved with no queue record and no NZBGet download: nothing is moving, so say why.
        if snap.stage == .approved, !snap.notSent, let h = heldRecord, h.have == 0 {
            snap.detail.idle = h.isUnreleased ? .waitingForRelease : .searching
            snap.detail.lastSearch = h.lastSearch
        }
        return snap
    }

    private func openRequest(_ seerr: SeerrProgress) -> ProgressRequest? {
        seerr.requests.first(where: \.isOpen) ?? seerr.requests.last
    }

    private func detail(_ downloads: [ArrDownload], total: DownloadSum?, seerr: SeerrProgress?, stale: Bool) -> DownloadDetail {
        var out = DownloadDetail()
        out.bytes = total?.bytes
        // One download is what a speed, a health and a post-processing step belong to.
        if downloads.count == 1, let one = downloads.first {
            out.speed = stale ? nil : one.speed
            out.health = one.health
            out.post = one.post
        }
        if let indexer = downloads.first?.indexer, !indexer.isEmpty, downloads.allSatisfy({ $0.indexer == indexer }) {
            out.indexer = indexer
        }
        for note in downloads.flatMap(\.notes) where out.notes.count < ArrDownload.maxNotes && !out.notes.contains(note) {
            out.notes.append(note)
        }
        if let seerr, let request = openRequest(seerr) {
            out.askedOn = request.askedOn
            out.approvedOn = request.status == .pending ? nil : request.changedOn
        }
        return out
    }

    /// `downloads` with NZBGet's numbers where its last answer holds the download, and whether it held every
    /// one. Nil when there is no fresh answer or it holds none of them.
    private func liveDownloads(_ downloads: [ArrDownload]) -> (all: Bool, downloads: [ArrDownload])? {
        guard let answered = slot(.nzb).answeredAt, now &- answered <= Self.nzbStale, let view = nzb else { return nil }
        var held = 0
        let live = downloads.map { d -> ArrDownload in
            guard let live = d.live(view) else { return d }
            held += 1
            return live
        }
        return held > 0 ? (held == live.count, live) : nil
    }

    private func stages() -> DownloadSnapshot {
        var snap = DownloadSnapshot()
        let arrKind = key.arr
        for (slot, who) in [(slot(.queue), DownloadSource.arr(arrKind)), (slot(.lookup), .arr(arrKind)), (slot(.seerr), .seerr)]
        where snap.trouble == nil && slot.fails > 0 {
            snap.trouble = slot.failed == .refused ? .refused(who) : .unreachable(who)
        }
        snap.isLoading = snap.trouble == nil && slots.allSatisfy { $0.answeredAt == nil }

        // The downloads come from the app's queue while it answers, else from Seerr's copy of it.
        let arrAge = slot(.queue).answeredAt.map { now &- $0 }
        let arrFresh = arrAge.map { $0 <= Self.queueStale } ?? false
        let seerrAge = slot(.seerr).answeredAt.map { now &- $0 }
        let seerrOlder = arrAge != nil && seerrAge != nil && arrAge! > seerrAge!
        var downloads: [ArrDownload] = []
        var origin: DownloadOrigin?
        var age: UInt32?
        var limit: UInt32 = 0
        if let queue, arrFresh || seerr == nil || !seerrOlder {
            (downloads, origin, age, limit) = (queue, .arr(arrKind), arrAge, Self.queueStale)
        } else if let seerr {
            (downloads, origin, age, limit) = (seerr.downloads, .seerr, seerrAge, Self.seerrStale)
        }
        if origin == .arr(arrKind), arrFresh, let merged = liveDownloads(downloads) {
            downloads = merged.downloads
            if merged.all { origin = .nzbGet }
        }
        snap.from = origin
        snap.isStale = age.map { $0 > limit } ?? false
        // The age is only worth saying once the numbers may have moved on.
        snap.ageSeconds = snap.isStale ? age.map { Int($0 / 1000) } : nil
        let known = heldRecord
        if case .some(.none) = held, let seerr {
            snap.notSent = seerr.requests.contains { $0.status == .approved } || seerr.media == .processing
        }

        let total = DownloadSum(downloads)
        if let total {
            snap.percent = total.percent
            snap.etaSeconds = snap.isStale ? nil : total.etaSeconds
            if let first = downloads.first?.client, !first.isEmpty, downloads.allSatisfy({ $0.client == first }) {
                snap.client = first
            }
        }
        snap.detail = detail(downloads, total: total, seerr: seerr, stale: snap.isStale)
        guard let seerr else {
            // The app alone: what its queue and files say, nothing about the request.
            snap.stage = total?.stage ?? (known.map { $0.have > 0 && $0.have >= $0.total } == true ? .imported : nil)
            return snap
        }

        if key.kind == .movie {
            if seerr.media == .available {
                snap.percent = nil
                snap.etaSeconds = nil
                snap.client = nil
                snap.stage = .available
            } else if let total, !downloads.isEmpty {
                snap.stage = total.stage
            } else if let known, known.have > 0 {
                snap.stage = .imported
            } else {
                snap.stage = openRequest(seerr).flatMap { downloadStage(of: $0) } ?? downloadStage(of: seerr.media)
            }
            return snap
        }

        // A show: one row per season that has something to say.
        if let known, known.total > 0 { snap.library = (known.have, known.total) }
        var numbers: [Int] = []
        func note(_ n: Int) { if !numbers.contains(n) { numbers.append(n) } }
        seerr.requests.flatMap(\.seasons).forEach(note)
        for s in seerr.seasons where !Self.isNothing(s.status) { note(s.number) }
        downloads.flatMap(\.seasons).forEach(note)
        for s in known?.seasons ?? [] where s.have > 0 { note(s.number) }
        numbers.sort()
        let unidentified = downloads.count > 1 && downloads.contains { $0.id == nil }
        for number in numbers {
            let hasPack = downloads.contains { $0.seasons.count > 1 && $0.seasons.contains(number) }
            let counts = known?.seasons.first { $0.number == number }.map { (have: $0.have, total: $0.total) }
            let rowSum = DownloadSum(downloads.filter { $0.seasons.contains(number) })
            let asked = seerr.requests.filter { $0.seasons.contains(number) }
            let seerrHave = seerr.seasons.first { $0.number == number }?.status ?? .unknown
            let stage = Self.seasonStage(
                sum: rowSum, seerrHave: seerrHave, counts: counts, asked: asked)
            guard let stage else { continue }
            // A pack shared with other seasons has one progress for all of them: no number per season.
            let alone = !hasPack && !unidentified
            snap.seasons.append(DownloadSeasonRow(
                number: number, stage: stage, percent: alone ? rowSum?.percent : nil,
                etaSeconds: alone && !snap.isStale ? rowSum?.etaSeconds : nil, have: counts))
        }
        let candidates = [total?.stage].compactMap { $0 } + snap.seasons.map(\.stage)
        snap.stage = candidates.min { $0.rank < $1.rank }
            ?? openRequest(seerr).flatMap { downloadStage(of: $0) } ?? downloadStage(of: seerr.media)
        if snap.stage == .available, seerr.media == .partiallyAvailable { snap.stage = .partial }
        return snap
    }

    private static func isNothing(_ status: SeerrMediaStatus) -> Bool {
        status == .unknown || status == .deleted
    }

    /// A season's stage: its own download first, then what Seerr and the app's file counts say.
    private static func seasonStage(
        sum: DownloadSum?, seerrHave: SeerrMediaStatus, counts: (have: Int, total: Int)?, asked: [ProgressRequest]
    ) -> DownloadStage? {
        if let sum { return sum.stage }
        if seerrHave == .available { return .available }
        if let counts {
            if counts.total > 0, counts.have >= counts.total { return .imported }
            if counts.have > 0 { return .partial }
        }
        if let have = downloadStage(of: seerrHave), have != .available { return have }
        return (asked.first(where: \.isOpen) ?? asked.last).flatMap { downloadStage(of: $0) }
    }
}
