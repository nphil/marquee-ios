import Foundation

/// The Yattee server's API, authorized with its login. Redirects and the login stay on the server's origin. Every
/// call throws `YatteeError` or `CancellationError`.
public struct YatteeClient: Sendable {
    public let config: YatteeConfig
    private let transport: any PlexTransport

    public init(config: YatteeConfig, transport: any PlexTransport = URLSessionTransport()) {
        self.config = config
        self.transport = transport
    }

    /// Whether the address is a Yattee server that accepts the login: the lightest call it asks a login for.
    public func check() async throws {
        let body = try await get("/api/v1/search/suggestions", [URLQueryItem(name: "q", value: "trailer")], timeout: 10)
        guard (try? JSONSerialization.jsonObject(with: body)) is [Any] else { throw YatteeError.notYattee }
    }

    struct Found: Sendable, Equatable {
        var id: String
        var title: String
        /// Seconds.
        var length: Int
    }

    func search(_ text: String) async throws -> [Found] {
        let query = [URLQueryItem(name: "q", value: text), URLQueryItem(name: "type", value: "video")]
        let body = try await get("/api/v1/search", query, timeout: 20)
        guard let entries = try? JSONDecoder().decode([FoundWire].self, from: body) else { throw YatteeError.notYattee }
        return entries.compactMap(\.found)
    }

    /// The best the phone plays untouched of one video, or nil when it has nothing. YouTube makes the server work for
    /// the answer: 3 to 37 seconds were measured (2026-12-25).
    func stream(_ id: String) async throws -> TrailerStream? {
        guard Self.isVideoID(id) else { return nil }
        let body = try await get("/api/v1/videos/\(id)", [URLQueryItem(name: "proxy", value: "true")], timeout: 45)
        guard let video = try? JSONDecoder().decode(VideoWire.self, from: body) else { throw YatteeError.notYattee }
        return video.stream(relayedBy: config.address)
    }

    static func isVideoID(_ id: String) -> Bool {
        (6...20).contains(id.utf8.count) && id.utf8.allSatisfy {
            (0x30...0x39).contains($0) || (0x41...0x5A).contains($0) || (0x61...0x7A).contains($0) || $0 == 0x2D || $0 == 0x5F
        }
    }

    private func get(_ path: String, _ query: [URLQueryItem], timeout: TimeInterval) async throws -> Data {
        guard let url = PlexURL.make(base: config.address, path: path, query: query) else { throw YatteeError.notYattee }
        let login = Data("\(config.username):\(config.password)".utf8).base64EncodedString()
        let response: PlexHTTPResponse
        do {
            response = try await transport.send(PlexRequest(
                url: url, headers: ["Authorization": "Basic \(login)", "Accept": "application/json"],
                timeout: timeout, restrictToOrigin: true
            ))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw YatteeError.unreachable
        }
        switch response.status {
        case 200..<300: return response.body
        case 401, 403: throw YatteeError.refusedLogin
        default: throw YatteeError.failed(status: response.status)
        }
    }
}

private struct FoundWire: Decodable {
    let found: YatteeClient.Found?

    enum CodingKeys: String, CodingKey { case videoId, title, lengthSeconds, liveNow }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = c.string(.videoId), let title = c.string(.title), c.bool(.liveNow) != true else {
            found = nil
            return
        }
        found = .init(id: id, title: title, length: c.int(.lengthSeconds) ?? 0)
    }
}

private struct VideoWire: Decodable {
    let isLive: Bool
    let files: [File]

    enum CodingKeys: String, CodingKey { case liveNow, adaptiveFormats, formatStreams }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard c.contains(.adaptiveFormats) || c.contains(.formatStreams) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "no formats"))
        }
        isLive = c.bool(.liveNow) ?? false
        files = c.list(.adaptiveFormats) + c.list(.formatStreams)
    }

    struct File: Decodable {
        let url: String
        let type: String
        let lines: Int
        let bitrate: Int
        let track: String
        let isDefaultTrack: Bool

        enum CodingKeys: String, CodingKey { case url, type, width, height, bitrate, audioTrack }
        enum TrackKeys: String, CodingKey { case displayName, isDefault }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            url = c.string(.url) ?? ""
            type = (c.string(.type) ?? "").lowercased()
            lines = TrailerStream.lines(width: c.int(.width) ?? 0, height: c.int(.height) ?? 0)
            bitrate = c.int(.bitrate) ?? 0
            let named = try? c.nestedContainer(keyedBy: TrackKeys.self, forKey: .audioTrack)
            track = (named?.string(.displayName) ?? "").lowercased()
            isDefaultTrack = named?.bool(.isDefault) ?? false
        }

        /// The film's own language before a dubbed one, and plain sound before the levelled ("DRC") copy.
        var trackRank: Int {
            (track.contains("original") ? 4 : 0) + (isDefaultTrack ? 2 : 0) + (track.contains("drc") ? 0 : 1)
        }
    }

    /// H.264 with AAC, which every phone and tablet plays: the sharpest picture up to 1080 lines with the sound beside
    /// it, or the small file that holds both when it is all there is.
    func stream(relayedBy server: URL) -> TrailerStream? {
        guard !isLive else { return nil }
        let playable = files.filter { $0.type.contains("avc1") && (1...TrailerStream.most).contains($0.lines) }
        // Yattee names the same AAC file `audio/m4a`, where Invidious says `audio/mp4`.
        let audio = files.filter { ($0.type.hasPrefix("audio/m4a") || $0.type.hasPrefix("audio/mp4")) && $0.type.contains("mp4a.40.2") }
            .max { ($0.trackRank, $0.bitrate) < ($1.trackRank, $1.bitrate) }
            .flatMap { Self.address($0.url, server) }
        func best(_ files: [File]) -> File? { files.max { ($0.lines, $0.bitrate) < ($1.lines, $1.bitrate) } }
        let whole = best(playable.filter { $0.type.contains("mp4a") }).flatMap { file in
            Self.address(file.url, server).map { TrailerStream(source: .youtube, video: $0, lines: file.lines) }
        }
        guard let audio, let file = best(playable.filter { !$0.type.contains("mp4a") }), let video = Self.address(file.url, server),
              file.lines > whole?.lines ?? 0 else { return whole }
        return TrailerStream(source: .youtube, video: video, audio: audio, lines: file.lines)
    }

    /// The server hands out signed addresses on itself, good for six hours and without the login.
    private static func address(_ text: String, _ server: URL) -> URL? {
        guard !text.isEmpty, let url = URL(string: text, relativeTo: server)?.absoluteURL else { return nil }
        return OriginRedirectDelegate.sameOrigin(url, server) ? url : TrailerAddress.absolute(url.absoluteString)
    }
}

/// A title's trailer on YouTube: the videos TMDB lists for it, then a search.
struct YouTubeTrailers: Sendable {
    let client: YatteeClient

    func best(for title: TrailerTitle, listed: @Sendable () async -> [TrailerVideo]) async throws -> TrailerStream? {
        var best: TrailerStream?
        var failure: YatteeError?
        /// True once one good enough was found.
        func consider(_ id: String) async throws -> Bool {
            do {
                guard let stream = try await client.stream(id) else { return false }
                if stream.lines > best?.lines ?? 0 { best = stream }
                return stream.lines >= TrailerStream.least
            } catch YatteeError.failed(let status) {
                // A removed or blocked video is 404; the next one may play.
                if status >= 500 { failure = .failed(status: status) }
                return false
            }
        }
        let videos = await listed().filter { !TrailerName.isSeason($0.name, of: title) }
        for video in (videos.filter { !$0.isTeaser } + videos.filter(\.isTeaser)).prefix(3) {
            if try await consider(video.youTubeID) { return best }
        }
        let tried = Set(videos.map(\.youTubeID))
        let words = ([title.name] + [title.year.map(String.init), "official trailer"].compactMap { $0 }).joined(separator: " ")
        let found = Self.trailers(in: try await client.search(words), for: title).filter { !tried.contains($0.id) }
        for video in found.prefix(2) {
            if try await consider(video.id) { return best }
        }
        if best == nil, let failure { throw failure }
        return best
    }

    private static let unwanted: Set<String> = [
        "reaction", "reacts", "review", "breakdown", "explained", "concept", "fanmade", "fan", "parody", "recap", "spoof",
        "remake", "unofficial", "gameplay", "soundtrack", "analysis",
    ]

    /// The search's answers that are this title's trailer, "official" ones first, otherwise in YouTube's order.
    static func trailers(in results: [YatteeClient.Found], for title: TrailerTitle) -> [YatteeClient.Found] {
        let name = TrailerName.words(title.name)
        let fitting = results.filter { result in
            let words = TrailerName.words(result.title)
            guard TrailerName.contains(words, run: name), (20...360).contains(result.length) else { return false }
            guard words.contains("trailer") || words.contains("teaser") else { return false }
            // Another year is another film of the same name.
            let years = words.compactMap { $0.count == 4 ? Int($0) : nil }.filter { (1900...2100).contains($0) && !name.contains(String($0)) }
            if let year = title.year, !years.isEmpty, !years.contains(where: { abs($0 - year) <= 1 }) { return false }
            let extra = Set(words).subtracting(name)
            return extra.isDisjoint(with: unwanted) && !TrailerName.isSeason(result.title, of: title)
        }
        let official = fitting.filter { TrailerName.words($0.title).contains("official") }
        return official + fitting.filter { !official.contains($0) }
    }
}
