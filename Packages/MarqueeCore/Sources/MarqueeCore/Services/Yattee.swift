import Foundation

public enum YatteeError: Error, Sendable, Equatable {
    /// The address answered but refused the login.
    case refused
    case unreachable
    /// The address answered, but not like Yattee Server.
    case notYattee
    case failed
}

/// A trailer to play: one file with sound at 360p, and when the server has them, the picture and the sound
/// as separate files at up to 1080p for a player that can merge them.
public struct YatteeClip: Sendable, Equatable {
    public var title: String
    /// The 360p MP4 (H.264 and AAC) the server relays. Always present; the fallback when `split` fails.
    public var muxed: URL
    public var split: Split?

    public struct Split: Sendable, Equatable {
        /// The tallest H.264 video-only MP4 up to 1080p.
        public var video: URL
        /// The highest-bitrate AAC audio-only M4A.
        public var audio: URL
    }
}

/// How a TMDB video is labelled, as far as picking a trailer cares.
public enum YatteeVideoKind: Sendable, Equatable { case trailer, teaser, other }

/// A video TMDB lists for a title; `key` is its YouTube id.
public struct YatteeCandidate: Sendable, Equatable {
    public var key: String
    public var name: String
    public var kind: YatteeVideoKind

    public init(key: String, name: String, kind: YatteeVideoKind) {
        self.key = key
        self.name = name
        self.kind = kind
    }
}

/// Yattee Server, an Invidious-style YouTube relay that is connected with HTTP Basic. It relays the
/// media (`?proxy=true`), so only streams under its own `/proxy/` path are taken: a direct YouTube address
/// would need the player to reach YouTube itself.
public struct YatteeClient: Sendable {
    /// Lengths a trailer may have, in seconds.
    public static let lengths = 10...420
    /// How many of TMDB's picks are tried before searching.
    public static let tmdbTries = 2

    public let login: BasicLogin
    private let transport: any PlexTransport

    public init(login: BasicLogin, transport: any PlexTransport = URLSessionTransport()) {
        self.login = login
        self.transport = transport
    }

    /// Proves the address and the login: a search answers with a list.
    public func test() async throws {
        let found = try await get("/api/v1/search", [("q", "trailer"), ("type", "video")])
        guard found.array != nil else { throw YatteeError.notYattee }
    }

    /// The relayed streams of a YouTube video, or nil when it cannot be played here: not a video id, live,
    /// upcoming, outside `lengths`, or with no relayed 360p file.
    public func clip(videoID: String) async throws -> YatteeClip? {
        guard Self.isVideoKey(videoID) else { return nil }
        let video = try await get("/api/v1/videos/\(videoID)", [("proxy", "true")])
        let seconds = video["lengthSeconds"].integer ?? 0
        guard video["liveNow"].bool != true, video["isUpcoming"].bool != true, Self.lengths.contains(seconds),
              let muxed = muxed360(in: video) else { return nil }
        return YatteeClip(title: video["title"].text, muxed: muxed, split: split(in: video))
    }

    /// A trailer for a title: TMDB's own picks first (the first `tmdbTries` that play), then the best
    /// search result that passes every check in `pick`. Failed lookups are skipped, not thrown.
    public func trailer(title: String, year: Int, tmdb: [YatteeCandidate]) async -> YatteeClip? {
        for candidate in Self.order(tmdb).prefix(Self.tmdbTries) {
            if let clip = try? await clip(videoID: candidate.key) { return clip }
        }
        let query = "\(title.trimmingCharacters(in: .whitespacesAndNewlines)) \(year == 0 ? "" : String(year)) official trailer"
        guard let found = try? await get("/api/v1/search", [("q", query.trimmingCharacters(in: .whitespaces)), ("type", "video")]),
              let id = Self.pick(found, title: title, year: year) else { return nil }
        return try? await clip(videoID: id)
    }

    // MARK: Streams

    /// The tallest H.264 and AAC MP4 with sound that the server relays: the 360p fallback.
    func muxed360(in video: JSONValue) -> URL? {
        video["formatStreams"].items
            .filter { $0["container"].string == "mp4" && Self.mentions($0, "avc1") && Self.mentions($0, "mp4a") }
            .compactMap { stream in relayed(stream).map { (stream["height"].integer ?? 0, $0) } }
            .max { $0.0 < $1.0 }?.1
    }

    /// The picture and the sound of the best 1080p-or-less pair, both relayed; nil unless both exist.
    func split(in video: JSONValue) -> YatteeClip.Split? {
        let formats = video["adaptiveFormats"].items
        let picture = formats
            .filter { $0["container"].string == "mp4" && Self.mentions($0, "avc1") }
            .compactMap { stream -> (Int, URL)? in
                guard let height = stream["height"].integer, height <= 1080, let url = relayed(stream) else { return nil }
                return (height, url)
            }
            .max { $0.0 < $1.0 }
        let sound = formats
            .filter { $0["container"].string == "m4a" && Self.mentions($0, "mp4a.40.2") }
            .compactMap { stream -> (Int, URL)? in
                // The bitrate comes as text or as a number.
                let bitrate = stream["bitrate"].string.flatMap { Int($0) } ?? stream["bitrate"].integer
                guard let bitrate, let url = relayed(stream) else { return nil }
                return (bitrate, url)
            }
            .max { $0.0 < $1.0 }
        guard let picture, let sound else { return nil }
        return YatteeClip.Split(video: picture.1, audio: sound.1)
    }

    private static func mentions(_ stream: JSONValue, _ codec: String) -> Bool { stream["type"].text.contains(codec) }

    /// The stream's address when this server relays it: its own host and a `/proxy/` path.
    private func relayed(_ stream: JSONValue) -> URL? {
        guard let text = stream["url"].string, let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http", let host = url.host(), let own = login.address.host(),
              host.caseInsensitiveCompare(own) == .orderedSame, url.port == login.address.port,
              URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath.hasPrefix("/proxy/") == true
        else { return nil }
        return url
    }

    /// A YouTube video id: 11 letters, digits, `-` or `_`.
    public static func isVideoKey(_ text: String) -> Bool {
        text.utf8.count == 11 && text.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122) || $0 == 45 || $0 == 95 }
    }

    // MARK: Choosing a trailer

    /// TMDB's videos in the order to try: trailers before teasers, and within each the "official" ones first,
    /// never a reaction, review or the like.
    public static func order(_ videos: [YatteeCandidate]) -> [YatteeCandidate] {
        let notATrailer = ["reaction", "review", "breakdown", "recap", "behind the scenes", "interview", "fan made", "fan-made"]
        return videos
            .filter { $0.kind != .other }
            .filter { video in !notATrailer.contains { video.name.lowercased().contains($0) } }
            .enumerated()
            .map { at, video in
                let official = video.name.lowercased().contains("official")
                return (rank: (video.kind == .teaser ? 2 : 0) + (official ? 0 : 1), at: at, video: video)
            }
            .sorted { ($0.rank, $0.at) < ($1.rank, $1.at) }
            .map(\.video)
    }

    private static let ownChannel = [
        "warner", "disney", "netflix", "universal", "paramount", "lionsgate", "searchlight", "lucasfilm", "marvel", "pixar",
        "dreamworks", "legendary", "blumhouse", "miramax", "magnolia", "criterion", "crunchyroll", "funimation", "shudder",
        "peacock", "starz", "showtime", "sony", "pictures", "studios", "entertainment", "films", "mgm", "hbo", "fx", "amc",
        "a24", "ifc", "neon", "bbc", "itv", "max", "apple", "focus", "amazon", "hulu", "mubi", "primevideo", "sky",
    ]
    private static let notOwnChannel: Set = [
        "ign", "rotten", "tomatoes", "movieclips", "joblo", "trailers", "trailer", "fandango", "reaction", "reacts", "review",
        "reviews", "fan", "fans",
    ]

    /// Lowercase words, apostrophes dropped, so "Ocean's" and "oceans" agree.
    static func tokens(_ text: String) -> [String] {
        text.replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "\u{2019}", with: "")
            .split { !$0.isLetter && !$0.isNumber }.map { $0.lowercased() }
    }

    private static func isOwnChannel(_ author: String) -> Bool {
        let words = tokens(author)
        return words.contains { word in ownChannel.contains { $0 == word || ($0.count >= 5 && word.hasPrefix($0)) } }
            && !words.contains { notOwnChannel.contains($0) }
    }

    private static func namedYear(_ title: String) -> Int? {
        tokens(title).filter { $0.count == 4 }.compactMap { Int($0) }.first { (1900..<2100).contains($0) }
    }

    /// The first search result that is that title's official trailer from a studio's own channel: the title
    /// leads the name and is followed by "official", "trailer", "teaser", "final", "new" or a year within one of
    /// the film's; the name says official and trailer or teaser, no reaction and the like; it is not live,
    /// 10...420 seconds, and no other year is named. Returns its id.
    static func pick(_ results: JSONValue, title: String, year: Int) -> String? {
        let wanted = tokens(title)
        guard !wanted.isEmpty else { return nil }
        let banned: Set = ["reaction", "reacts", "review", "breakdown", "explained", "recap", "parody", "fan"]
        return results.items.lazy.compactMap { result -> String? in
            guard let text = result["title"].string, let id = result["videoId"].string, isVideoKey(id) else { return nil }
            let name = tokens(text)
            let continues = name.count > wanted.count && {
                let next = name[wanted.count]
                if ["official", "trailer", "teaser", "final", "new"].contains(next) { return true }
                return Int(next).map { year != 0 && abs($0 - year) <= 1 } ?? false
            }()
            let isVideo = result["type"].string.map { $0 == "video" } ?? true
            let yearFits = namedYear(text).map { year == 0 || abs($0 - year) <= 1 } ?? true
            let ok = isVideo && name.starts(with: wanted) && continues && name.contains("official")
                && (name.contains("trailer") || name.contains("teaser")) && !name.contains { banned.contains($0) }
                && result["liveNow"].bool != true && result["isUpcoming"].bool != true
                && lengths.contains(result["lengthSeconds"].integer ?? 0) && yearFits
                && result["author"].string.map(isOwnChannel) == true
            return ok ? id : nil
        }.first
    }

    // MARK: Wire

    private func get(_ path: String, _ query: [(String, String)]) async throws -> JSONValue {
        guard let url = PlexURL.make(base: login.address, path: path, query: query.map { URLQueryItem(name: $0.0, value: $0.1) }) else {
            throw YatteeError.notYattee
        }
        var headers = ["Accept": "application/json"]
        if let authorization = login.authorization { headers["Authorization"] = authorization }
        let response: PlexHTTPResponse
        do {
            response = try await transport.send(PlexRequest(url: url, headers: headers, timeout: 20, restrictToOrigin: true))
        } catch is NetworkFailure {
            throw YatteeError.unreachable
        }
        switch response.status {
        case 200..<300:
            guard response.body.count <= 2 * 1024 * 1024, let value = JSONValue.parse(response.body) else { throw YatteeError.notYattee }
            return value
        case 401, 403: throw YatteeError.refused
        default: throw YatteeError.failed
        }
    }
}
