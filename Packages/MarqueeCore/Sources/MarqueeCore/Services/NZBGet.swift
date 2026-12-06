import Foundation

public enum NZBGetError: Error, Sendable, Equatable {
    case unreachable
    case timedOut
    /// The address answered but refused the login.
    case refused
    /// The address answered, but not like NZBGet.
    case notNZBGet
    case failed
}

/// Where a download is in NZBGet's queue.
public enum NZBGetPhase: Sendable, Equatable {
    case paused, queued, downloading
}

/// The post-processing step NZBGet is in after the last article arrived.
public enum NZBGetPostStage: Sendable, Equatable {
    case waiting, loading, verifying, repairing, unpacking, moving, script, finished

    static func of(_ status: String) -> NZBGetPostStage? {
        switch status {
        case "PP_QUEUED": .waiting
        case "LOADING_PARS": .loading
        case "VERIFYING_SOURCES", "VERIFYING_REPAIRED": .verifying
        case "REPAIRING": .repairing
        case "UNPACKING": .unpacking
        case "RENAMING", "MOVING": .moving
        case "EXECUTING_SCRIPT": .script
        case "PP_FINISHED": .finished
        default: nil
        }
    }
}

public struct NZBGetPost: Sendable, Equatable {
    public var stage: NZBGetPostStage
    /// 0...100; nil while the step is only waiting its turn.
    public var percent: Int?
}

/// One queued download as NZBGet states it, keyed by the id Sonarr or Radarr gave it.
public struct NZBGetGroup: Sendable, Equatable {
    /// The `drone` parameter Sonarr and Radarr set to their download id, else NZBGet's own `NZBID`.
    public var id: String
    public var size: Int64
    /// Bytes still to fetch, without the files NZBGet holds back (par2 repair files).
    public var left: Int64
    public var phase: NZBGetPhase
    public var isActive: Bool
    public var post: NZBGetPost?
    /// 0...1000, 1000 meaning every article is healthy.
    public var health: Int?
}

/// What the queue says about one download.
public struct NZBGetReading: Sendable, Equatable {
    public var size: Int64
    public var left: Int64
    public var phase: NZBGetPhase
    /// Seconds to go; known only for the one download that is fetching, at the current speed.
    public var etaSeconds: Int?
    public var speed: Int64?
    public var post: NZBGetPost?
    public var health: Int?
}

/// The downloads asked about, the server's speed, and how many are fetching.
public struct NZBGetView: Sendable, Equatable {
    public var groups: [NZBGetGroup]
    public var rate: Int64?
    public var activeCount: Int

    public init(groups: [NZBGetGroup] = [], rate: Int64? = nil, activeCount: Int = 0) {
        self.groups = groups
        self.rate = rate
        self.activeCount = activeCount
    }

    /// A download of unknown size gives no reading. Speed and time left are shared by every download
    /// that is fetching, so they are given only while exactly one is.
    public func reading(_ id: String) -> NZBGetReading? {
        guard let group = groups.first(where: { $0.id == id }), group.size > 0 else { return nil }
        var eta: Int?
        var speed: Int64?
        if let rate, rate > 0, group.phase == .downloading, group.isActive, activeCount == 1, group.left > 0 {
            eta = Int(min(max((group.left + rate - 1) / rate, 1), Int64(UInt32.max)))
            speed = rate
        }
        return NZBGetReading(
            size: group.size, left: group.left, phase: group.phase, etaSeconds: eta, speed: speed,
            post: group.post, health: group.health)
    }
}

/// How a finished download ended.
public enum NZBGetOutcome: Sendable, Equatable {
    case success, warning, failure, deleted, other
}

public struct NZBGetHistoryEntry: Sendable, Equatable {
    public var id: String
    public var name: String
    public var outcome: NZBGetOutcome
    public var size: Int64
}

/// NZBGet's JSON-RPC, with the login as HTTP Basic.
public struct NZBGetClient: Sendable {
    public let login: BasicLogin
    private let transport: any PlexTransport

    public init(login: BasicLogin, transport: any PlexTransport = URLSessionTransport()) {
        self.login = login
        self.transport = transport
    }

    /// Proves the address and the login together: the queue answers, then the version. Returns the version.
    public func test() async throws -> String {
        let _: [RawGroup] = try await call("listgroups", "[0]")
        return try await call("version", "[]")
    }

    /// The queue entries for these download ids. A failing `status` call costs only the speed.
    public func view(_ wanted: [String]) async throws -> NZBGetView {
        let raw: [RawGroup] = try await call("listgroups", "[0]")
        let status: RawStatus? = try? await call("status", "[]")
        let rate = status?.rate
        let paused = status?.paused ?? false
        let groups = raw.compactMap { group -> NZBGetGroup? in
            let id = group.downloadID
            return wanted.contains(id) ? group.make(id: id, serverPaused: paused) : nil
        }
        return NZBGetView(groups: groups, rate: rate, activeCount: raw.filter { $0.activeDownloads > 0 }.count)
    }

    /// Finished downloads for these ids, newest first as NZBGet lists them.
    public func history(_ wanted: [String]) async throws -> [NZBGetHistoryEntry] {
        let raw: [RawHistory] = try await call("history", "[false]")
        return raw.compactMap { entry in
            let id = entry.downloadID
            guard wanted.contains(id) else { return nil }
            return NZBGetHistoryEntry(id: id, name: entry.name, outcome: entry.outcome, size: entry.size ?? 0)
        }
    }

    private func call<R: Decodable>(_ method: String, _ params: String) async throws -> R {
        guard let url = PlexURL.make(base: login.address, path: "/jsonrpc", query: []) else { throw NZBGetError.notNZBGet }
        var headers = ["Accept": "application/json", "Content-Type": "application/json"]
        if let authorization = login.authorization { headers["Authorization"] = authorization }
        let body = Data(#"{"method":"\#(method)","params":\#(params),"id":1}"#.utf8)
        let response: PlexHTTPResponse
        do {
            response = try await transport.send(
                PlexRequest(method: .post, url: url, headers: headers, body: body, timeout: 20, isIdempotent: true, restrictToOrigin: true))
        } catch let failure as NetworkFailure {
            throw failure == .timedOut ? NZBGetError.timedOut : NZBGetError.unreachable
        }
        switch response.status {
        case 401, 403: throw NZBGetError.refused
        case 200..<300: break
        case 500..<600: throw NZBGetError.failed
        default: throw NZBGetError.notNZBGet
        }
        guard response.body.count <= 4 * 1024 * 1024,
              let envelope = try? JSONDecoder().decode(Envelope<R>.self, from: response.body)
        else { throw NZBGetError.notNZBGet }
        if let result = envelope.result { return result }
        guard let code = envelope.errorCode else { throw NZBGetError.notNZBGet }
        throw code == 401 || code == 403 ? NZBGetError.refused : NZBGetError.failed
    }

    private struct Envelope<R: Decodable>: Decodable {
        let result: R?
        let errorCode: Int?

        enum Keys: String, CodingKey { case result, error }
        enum ErrorKeys: String, CodingKey { case code }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            result = try? c.decodeIfPresent(R.self, forKey: .result)
            if c.contains(.error), (try? c.decodeNil(forKey: .error)) != true {
                errorCode = (try? c.nestedContainer(keyedBy: ErrorKeys.self, forKey: .error))?.int(.code) ?? 0
            } else {
                errorCode = nil
            }
        }
    }

    private struct Parameter: Decodable {
        let name: String
        let value: String?

        enum Keys: String, CodingKey { case name = "Name", value = "Value" }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            name = c.string(.name) ?? ""
            value = c.string(.value)
        }
    }

    private static func wide(_ lo: Int64?, _ hi: Int64?) -> Int64? {
        lo.map { ((hi ?? 0) << 32) | ($0 & 0xFFFF_FFFF) }
    }

    private static func downloadID(_ parameters: [Parameter], nzbID: Int) -> String {
        if let drone = parameters.first(where: { $0.name == "drone" })?.value, !drone.isEmpty { return drone }
        return String(nzbID)
    }

    private struct RawGroup: Decodable {
        let nzbID: Int
        let size: Int64?
        let remaining: Int64?
        let paused: Int64
        let activeDownloads: Int
        let parameters: [Parameter]
        let status: String
        let postProgress: Int?
        let health: Int?

        enum Keys: String, CodingKey {
            case nzbID = "NZBID", sizeLo = "FileSizeLo", sizeHi = "FileSizeHi", leftLo = "RemainingSizeLo", leftHi = "RemainingSizeHi"
            case pausedLo = "PausedSizeLo", pausedHi = "PausedSizeHi", active = "ActiveDownloads", parameters = "Parameters"
            case status = "Status", postProgress = "PostStageProgress", health = "Health"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            nzbID = c.int(.nzbID) ?? 0
            size = NZBGetClient.wide(c.int64(.sizeLo), c.int64(.sizeHi))
            remaining = NZBGetClient.wide(c.int64(.leftLo), c.int64(.leftHi))
            paused = NZBGetClient.wide(c.int64(.pausedLo), c.int64(.pausedHi)) ?? 0
            activeDownloads = c.int(.active) ?? 0
            parameters = c.list(.parameters)
            status = c.string(.status) ?? ""
            postProgress = c.int(.postProgress)
            health = c.int(.health)
        }

        var downloadID: String { NZBGetClient.downloadID(parameters, nzbID: nzbID) }

        /// A group with no sizes is dropped. Paused when the server is, or when everything left is held back.
        func make(id: String, serverPaused: Bool) -> NZBGetGroup? {
            guard let size, let remaining else { return nil }
            let active = activeDownloads > 0
            let post = NZBGetPostStage.of(status).map { stage in
                NZBGetPost(stage: stage, percent: stage == .waiting ? nil : postProgress.map { min(max($0, 0) / 10, 100) })
            }
            let health = health.map { min($0, 1000) }
            if serverPaused || (remaining == paused && remaining != 0) {
                return NZBGetGroup(id: id, size: size, left: remaining, phase: .paused, isActive: active, post: post, health: health)
            }
            let phase: NZBGetPhase = !active && remaining != 0 ? .queued : .downloading
            return NZBGetGroup(
                id: id, size: size, left: max(remaining - paused, 0), phase: phase, isActive: active, post: post, health: health)
        }
    }

    private struct RawStatus: Decodable {
        let rate: Int64?
        let paused: Bool

        enum Keys: String, CodingKey { case rateLo = "DownloadRateLo", rateHi = "DownloadRateHi", rate = "DownloadRate", paused = "DownloadPaused" }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            rate = NZBGetClient.wide(c.int64(.rateLo), c.int64(.rateHi)) ?? c.int64(.rate)
            paused = c.bool(.paused) ?? false
        }
    }

    private struct RawHistory: Decodable {
        let nzbID: Int
        let name: String
        let status: String
        let size: Int64?
        let parameters: [Parameter]

        enum Keys: String, CodingKey {
            case nzbID = "NZBID", name = "Name", status = "Status", sizeLo = "FileSizeLo", sizeHi = "FileSizeHi", parameters = "Parameters"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            nzbID = c.int(.nzbID) ?? 0
            name = c.string(.name) ?? ""
            status = c.string(.status) ?? ""
            size = NZBGetClient.wide(c.int64(.sizeLo), c.int64(.sizeHi))
            parameters = c.list(.parameters)
        }

        var downloadID: String { NZBGetClient.downloadID(parameters, nzbID: nzbID) }

        /// `SUCCESS/ALL`, `FAILURE/HEALTH`, `DELETED/MANUAL`: the word before the slash is the outcome.
        var outcome: NZBGetOutcome {
            switch status.split(separator: "/").first {
            case "SUCCESS": .success
            case "WARNING": .warning
            case "FAILURE": .failure
            case "DELETED": .deleted
            default: .other
            }
        }
    }
}
