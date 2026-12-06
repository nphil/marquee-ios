import Foundation

// How far one request has got, from the three places that know: Seerr (the request and what it holds
// of the title), Radarr/Sonarr (the title's record and download queue) and, behind the queue, NZBGet.
// Nothing is estimated: a percentage is (size - left) / size of a download that reported both, a
// time left comes from NZBGet's own rate, and what no source reports stays nil.

/// A title the Requests area names.
public struct DownloadKey: Sendable, Hashable {
    public var kind: SeerrMediaKind
    public var tmdbID: Int

    public init(kind: SeerrMediaKind, tmdbID: Int) {
        self.kind = kind
        self.tmdbID = tmdbID
    }

    /// The app that keeps the title's downloads: Radarr for a film, Sonarr for a show.
    public var arr: ArrKind { kind == .movie ? .radarr : .sonarr }
}

/// Where a request stands, from asked to watchable.
public enum DownloadStage: Sendable, Hashable, CaseIterable {
    /// Asked for; waiting for approval.
    case requested
    /// Approved; no download has started that anything reports.
    case approved
    /// In the download client's list, not started.
    case queued
    case downloading
    case paused
    /// Every byte has arrived and the download client is still working on it (checking, unpacking).
    case finishing
    /// Downloaded; the app is moving it into the library.
    case importing
    /// In the app's library; Seerr has not seen it in Plex yet.
    case imported
    /// Some episodes are there, others are not.
    case partial
    /// The app reports a problem the viewer has to look at.
    case attention
    case failed
    case declined
    /// Seerr says it is all there.
    case available

    /// What a headline over several parts shows: work in motion first, then what is stuck, then what
    /// waits, then what is done.
    var rank: Int {
        switch self {
        case .downloading: 0
        case .finishing: 1
        case .importing: 2
        case .queued: 3
        case .paused: 4
        case .attention: 5
        case .failed: 6
        case .approved: 7
        case .requested: 8
        case .declined: 9
        case .partial: 10
        case .imported: 11
        case .available: 12
        }
    }

    /// Bytes are moving or about to: ask often.
    public var isMoving: Bool {
        self == .downloading || self == .finishing || self == .importing || self == .queued
    }

    /// Nothing more will happen unless something outside changes.
    public var isSettled: Bool {
        self == .available || self == .declined || self == .failed
    }
}

/// One download as an app's queue reports it. A season pack is one download however many episodes it carries.
public struct ArrDownload: Sendable, Equatable {
    public var stage: DownloadStage
    /// Bytes; 0 when the app did not say.
    public var size: Int64
    public var left: Int64?
    /// Seconds left, only while the download is moving.
    public var etaSeconds: Int?
    /// The seasons its episodes belong to (a show), sorted.
    public var seasons: [Int]
    /// The download client as the app names it ("NZBGet").
    public var client: String
    /// The id the download client knows it by too (`downloadId`).
    public var id: String?
    /// A torrent client has it, so NZBGet does not.
    public var isTorrent: Bool
    public var speed: Int64?
    public var post: NZBGetPost?
    /// 0...1000, from NZBGet.
    public var health: Int?
    public var indexer: String
    /// What the app says is wrong with it, in its own words.
    public var notes: [String]

    static let maxNotes = 3
    static let noteLength = 160

    public var percent: Int? {
        guard let left else { return nil }
        return Self.percent(size: size, left: left)
    }

    static func percent(size: Int64, left: Int64) -> Int? {
        size > 0 && left >= 0 && left <= size ? Int((size - left) * 100 / size) : nil
    }

    /// One queue record of Radarr or Sonarr, or of Seerr's copy of one (`sizeLeft`, `timeLeft`).
    init(record rec: JSONValue) {
        let size = Int64(rec["size"].integer ?? 0)
        let left = (rec["sizeleft"].integer ?? rec["sizeLeft"].integer).map(Int64.init)
        let status = rec["status"].text.lowercased()
        let state = rec["trackedDownloadState"].text
        let tracked = rec["trackedDownloadStatus"].text
        let stage: DownloadStage
        switch (state, status) {
        case ("importBlocked", _), ("ignored", _): stage = .attention
        case ("failedPending", _), ("failed", _), (_, "failed"): stage = .failed
        case ("imported", _): stage = .imported
        case _ where tracked == "error": stage = .attention
        case ("importPending", _), ("importing", _), (_, "completed"): stage = .importing
        case (_, "paused"): stage = .paused
        case (_, "downloadclientunavailable"), (_, "warning"): stage = .attention
        case (_, "downloading") where size > 0 && left == 0: stage = .finishing
        case (_, "downloading"): stage = .downloading
        default: stage = .queued
        }
        let span = (rec["timeleft"].string ?? rec["timeLeft"].string).flatMap(Self.span)
        self.stage = stage
        self.size = size
        self.left = left
        etaSeconds = stage == .downloading ? span.flatMap { $0 > 0 ? $0 : nil } : nil
        seasons = (rec["episode"]["seasonNumber"].integer ?? rec["seasonNumber"].integer).map { [$0] } ?? []
        client = rec["downloadClient"].text
        id = rec["downloadId"].string.flatMap { $0.isEmpty ? nil : $0 }
        isTorrent = rec["protocol"].text == "torrent"
        indexer = rec["indexer"].text
        notes = Self.notes(rec)
    }

    /// A .NET time span (`[d.]hh:mm:ss[.fffffff]`) in seconds.
    static func span(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let colon = trimmed.firstIndex(of: ":") else { return nil }
        let head = trimmed[..<colon]
        let rest = trimmed[trimmed.index(after: colon)...].split(separator: ":", omittingEmptySubsequences: false)
        guard rest.count == 2 else { return nil }
        let days: Int, hours: Int
        let dayParts = head.split(separator: ".", omittingEmptySubsequences: false)
        if dayParts.count == 2 {
            guard let d = UInt(dayParts[0]), let h = UInt(dayParts[1]) else { return nil }
            (days, hours) = (Int(d), Int(h))
        } else {
            guard dayParts.count == 1, let h = UInt(head) else { return nil }
            (days, hours) = (0, Int(h))
        }
        guard let minutes = UInt(rest[0]), let seconds = rest[1].split(separator: ".", omittingEmptySubsequences: false).first.flatMap({ UInt($0) }),
              minutes < 60, seconds < 60 else { return nil }
        return ((days * 24 + hours) * 60 + Int(minutes)) * 60 + Int(seconds)
    }

    /// What a queue record says is wrong: its `errorMessage` and the `messages` of its `statusMessages`
    /// (a message-less one gives its `title`).
    static func notes(_ rec: JSONValue) -> [String] {
        var out: [String] = []
        func add(_ line: String) {
            let line = String(line.trimmingCharacters(in: .whitespacesAndNewlines).prefix(noteLength))
            if !line.isEmpty, out.count < maxNotes, !out.contains(line) { out.append(line) }
        }
        add(rec["errorMessage"].text)
        for entry in rec["statusMessages"].items {
            let messages = entry["messages"].items.compactMap(\.string)
            if messages.isEmpty { add(entry["title"].text) }
            messages.forEach(add)
        }
        return out
    }

    /// Pack records share an exact download id and client. Records without an id stay separate: their
    /// bytes are not added up, since they might be copies of one pack.
    static func group(_ records: [JSONValue]) -> [ArrDownload] {
        struct Key: Equatable { let id: String; let client: String? }
        var keys: [Key?] = []
        var out: [ArrDownload] = []
        for rec in records where rec.isObject {
            let one = ArrDownload(record: rec)
            let key = rec["downloadId"].string.flatMap { $0.isEmpty ? nil : Key(id: $0, client: rec["downloadClient"].string) }
            if let key, let at = keys.firstIndex(where: { $0 == key }) {
                for season in one.seasons where !out[at].seasons.contains(season) {
                    out[at].seasons.append(season)
                    out[at].seasons.sort()
                }
                // Inconsistent copies do not support a single percentage or estimate.
                if out[at].size != one.size || out[at].left != one.left { out[at].left = nil }
                if out[at].etaSeconds != one.etaSeconds { out[at].etaSeconds = nil }
                for note in one.notes where out[at].notes.count < maxNotes && !out[at].notes.contains(note) {
                    out[at].notes.append(note)
                }
            } else {
                keys.append(key)
                out.append(one)
            }
        }
        return out
    }

    /// NZBGet may hold this one: it has an id, is not for a torrent client, and is waiting, running or
    /// paused (what a fresher reading can change).
    var asksNZBGet: Bool {
        id != nil && !isTorrent && (stage == .queued || stage == .downloading || stage == .paused)
    }

    /// This download as NZBGet reads it, when NZBGet holds one with exactly this id: size, bytes left and
    /// time left from its rate. The stage stays the app's unless the client's own state moves it.
    func live(_ view: NZBGetView) -> ArrDownload? {
        guard !isTorrent, let id, let read = view.reading(id) else { return nil }
        var stage = stage
        let movable = [.queued, .downloading, .paused, .finishing].contains(stage)
        switch read.phase {
        case .paused where movable: stage = .paused
        case .downloading where movable: stage = read.left == 0 ? .finishing : .downloading
        case .queued where stage == .paused || stage == .finishing: stage = .queued
        default: break
        }
        var out = self
        out.stage = stage
        out.size = read.size
        out.left = read.left
        out.etaSeconds = stage == .downloading ? read.etaSeconds : nil
        out.speed = read.speed
        out.post = read.post
        out.health = read.health
        return out
    }
}

/// What a set of downloads add up to.
public struct DownloadSum: Sendable, Equatable {
    public var stage: DownloadStage
    public var percent: Int?
    public var etaSeconds: Int?
    /// Bytes received and bytes in all, when every download said both.
    public var bytes: (done: Int64, total: Int64)?

    public static func == (a: DownloadSum, b: DownloadSum) -> Bool {
        a.stage == b.stage && a.percent == b.percent && a.etaSeconds == b.etaSeconds
            && a.bytes?.done == b.bytes?.done && a.bytes?.total == b.bytes?.total
    }

    /// The stage is the most urgent one; the percent is known only when every download is identified
    /// and sized, and a time left only for a single download.
    public init?(_ downloads: [ArrDownload]) {
        guard let first = downloads.first else { return nil }
        var stage = first.stage
        var size = first.size
        var left = first.left ?? first.size
        var sized = first.left.map { first.size > 0 && $0 <= first.size } ?? false
        var identified = first.id != nil
        var eta = first.etaSeconds
        for d in downloads.dropFirst() {
            if d.stage.rank < stage.rank { stage = d.stage }
            size += d.size
            left += d.left ?? d.size
            identified = identified && d.id != nil
            sized = sized && identified && (d.left.map { d.size > 0 && $0 <= d.size } ?? false)
            eta = nil
        }
        self.stage = stage
        percent = sized ? ArrDownload.percent(size: size, left: left) : nil
        etaSeconds = eta
        bytes = sized ? (size - left, size) : nil
    }
}

/// One title's record in Radarr or Sonarr.
public struct ArrHeld: Sendable, Equatable {
    public struct SeasonCount: Sendable, Equatable {
        public var number: Int
        public var have: Int
        public var total: Int
    }

    /// The app's own id, which selects its queue.
    public var id: Int
    /// Files in the library and what there is to have (a film is 0 or 1 of 1).
    public var have: Int
    public var total: Int
    public var seasons: [SeasonCount]
    /// In cinemas, announced or upcoming: no release is expected to exist yet.
    public var isUnreleased: Bool
    /// When the app last searched for it, as `YYYY-MM-DD`.
    public var lastSearch: String?

    public var hasFile: Bool { have > 0 }

    /// The entry of a lookup answer that carries exactly the id asked for: Radarr by TMDB, Sonarr by TVDB.
    init?(lookup answer: JSONValue, kind: SeerrMediaKind, tmdbID: Int, tvdbID: Int?) {
        guard let entries = answer.array else { return nil }
        let match = entries.first { entry in
            kind == .movie ? entry["tmdbId"].integer == tmdbID : tvdbID != nil && entry["tvdbId"].integer == tvdbID
        }
        guard let entry = match, let id = entry["id"].integer, id > 0 else { return nil }
        func count(_ node: JSONValue) -> (Int, Int) {
            (node["statistics"]["episodeFileCount"].integer ?? 0, node["statistics"]["episodeCount"].integer ?? 0)
        }
        self.id = id
        isUnreleased = ["inCinemas", "announced", "upcoming"].contains(entry["status"].text)
        lastSearch = Self.day(entry["lastSearchTime"])
        if kind == .movie {
            have = entry["hasFile"].bool == true ? 1 : 0
            total = 1
            seasons = []
        } else {
            (have, total) = count(entry)
            seasons = entry["seasons"].items.compactMap { season in
                guard let number = season["seasonNumber"].integer else { return nil }
                let (have, total) = count(season)
                return SeasonCount(number: number, have: have, total: total)
            }
        }
    }

    /// The `YYYY-MM-DD` that opens one of the services' ISO timestamps.
    static func day(_ value: JSONValue) -> String? {
        guard let head = value.string?.prefix(10), head.count == 10 else { return nil }
        let ok = head.enumerated().allSatisfy { i, c in i == 4 || i == 7 ? c == "-" : c.isASCII && c.isNumber }
        return ok ? String(head) : nil
    }
}

/// A Seerr request's standing as the progress reads it.
public struct ProgressRequest: Sendable, Equatable {
    public var status: SeerrRequestStatus
    public var seasons: [Int]
    /// The day Seerr says it was asked for and last changed (`YYYY-MM-DD`).
    public var askedOn: String?
    public var changedOn: String?

    var isOpen: Bool { status == .pending || status == .approved }
}

/// What Seerr says of the title, read from `/api/v1/movie/{id}` or `/api/v1/tv/{id}`.
public struct SeerrProgress: Sendable, Equatable {
    public var media: SeerrMediaStatus
    /// The requests that are not 4K, in Seerr's order.
    public var requests: [ProgressRequest]
    public var seasons: [(number: Int, status: SeerrMediaStatus)]
    /// Seerr's copy of the app's queue.
    public var downloads: [ArrDownload]
    /// The show's TheTVDB id, which is Sonarr's exact key.
    public var tvdbID: Int?

    public static func == (a: SeerrProgress, b: SeerrProgress) -> Bool {
        a.media == b.media && a.requests == b.requests && a.downloads == b.downloads && a.tvdbID == b.tvdbID
            && a.seasons.map(\.number) == b.seasons.map(\.number) && a.seasons.map(\.status) == b.seasons.map(\.status)
    }

    public init(media: SeerrMediaStatus = .unknown, requests: [ProgressRequest] = [],
                seasons: [(number: Int, status: SeerrMediaStatus)] = [], downloads: [ArrDownload] = [], tvdbID: Int? = nil) {
        self.media = media
        self.requests = requests
        self.seasons = seasons
        self.downloads = downloads
        self.tvdbID = tvdbID
    }

    /// A title answer. Anything unreadable gives an empty view.
    public init(json data: Data) {
        self.init(JSONValue.parse(data) ?? .null)
    }

    init(_ v: JSONValue) {
        let info = v["mediaInfo"]
        let requests: [ProgressRequest] = info["requests"].items
            .filter { $0["is4k"].bool != true }
            .compactMap { r in
                guard let status = r["status"].integer.flatMap(SeerrRequestStatus.init(rawValue:)) else { return nil }
                return ProgressRequest(
                    status: status, seasons: r["seasons"].items.compactMap { $0["seasonNumber"].integer },
                    askedOn: ArrHeld.day(r["createdAt"]), changedOn: ArrHeld.day(r["updatedAt"]))
            }
        let seasons: [(number: Int, status: SeerrMediaStatus)] = info["seasons"].items.compactMap { s in
            guard let number = s["seasonNumber"].integer else { return nil }
            return (number, s["status"].integer.flatMap(SeerrMediaStatus.init(rawValue:)) ?? .unknown)
        }
        let tvdb = [info["tvdbId"].integer, v["externalIds"]["tvdbId"].integer].compactMap { $0 }.first { $0 > 0 }
        self.init(
            media: info["status"].integer.flatMap(SeerrMediaStatus.init(rawValue:)) ?? .unknown, requests: requests,
            seasons: seasons, downloads: ArrDownload.group(info["downloadStatus"].items), tvdbID: tvdb)
    }
}

/// The stage a Seerr media status states.
func downloadStage(of media: SeerrMediaStatus) -> DownloadStage? {
    switch media {
    case .pending: .requested
    case .processing: .approved
    case .partiallyAvailable: .partial
    case .available: .available
    case .unknown, .blocklisted, .deleted: nil
    }
}

/// The stage a request states; a completed one says nothing, Seerr's media status does.
func downloadStage(of request: ProgressRequest) -> DownloadStage? {
    switch request.status {
    case .pending: .requested
    case .approved: .approved
    case .declined: .declined
    case .failed: .failed
    case .completed: nil
    }
}

/// What one title's downloads add up to on a Requests list.
public struct ArrLiveTitle: Sendable, Equatable {
    public var tmdbID: Int
    public var sum: DownloadSum
}
