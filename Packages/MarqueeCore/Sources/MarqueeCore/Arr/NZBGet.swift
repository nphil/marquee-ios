import Foundation

/// Where NZBGet answers and its control login. Optional: it only adds download speed to request status.
public struct NZBGetConfig: Sendable, Hashable, Codable {
    public var address: URL
    public var username: String
    public var password: String

    public init(address: URL, username: String, password: String) {
        self.address = address
        self.username = username
        self.password = password
    }

    /// The same address rules as the other services; the password may be anything.
    public static func parse(address: String, username: String, password: String) -> Result<NZBGetConfig, BazarrConfig.Problem> {
        BazarrConfig.parse(address: address, key: String(repeating: "0", count: 16)).map {
            NZBGetConfig(address: $0.address, username: username.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
        }
    }
}

public enum NZBGetError: Error, Sendable, Equatable {
    case unreachable
    case badLogin
    case notNZBGet
}

/// NZBGet's JSON-RPC, read only.
public struct NZBGetClient: Sendable {
    public let config: NZBGetConfig
    private let transport: any PlexTransport

    public init(config: NZBGetConfig, transport: any PlexTransport = URLSessionTransport()) {
        self.config = config
        self.transport = transport
    }

    /// Its version, which proves the address and the login.
    public func version() async throws -> String {
        try await call("version", as: String.self)
    }

    /// Bytes a second of the download running now, by the id Radarr and Sonarr know it by.
    func speeds() async throws -> [String: Int64] {
        struct Status: Decodable { let DownloadRate: Int64 }
        struct Group: Decodable {
            struct Parameter: Decodable {
                let Name: String
                let Value: String
            }
            let NZBID: Int
            let Status: String
            let Parameters: [Parameter]?
        }
        let rate = try await call("status", as: Status.self).DownloadRate
        let running = try await call("listgroups", as: [Group].self).filter { $0.Status == "DOWNLOADING" }
        return Dictionary(
            running.map { group in (group.Parameters?.first { $0.Name == "drone" }?.Value ?? String(group.NZBID), rate) },
            uniquingKeysWith: { first, _ in first })
    }

    private func call<T: Decodable>(_ method: String, as type: T.Type) async throws -> T {
        guard let url = PlexURL.make(base: config.address, path: "/jsonrpc", query: []) else { throw NZBGetError.notNZBGet }
        let login = Data("\(config.username):\(config.password)".utf8).base64EncodedString()
        let request = PlexRequest(
            method: .post, url: url, headers: ["Authorization": "Basic \(login)", "Content-Type": "application/json"],
            body: Data(#"{"method":"\#(method)","params":[],"id":1}"#.utf8), timeout: 10, restrictToOrigin: true)
        let response: PlexHTTPResponse
        do {
            response = try await transport.send(request)
        } catch is NetworkFailure {
            throw NZBGetError.unreachable
        }
        if response.status == 401 || response.status == 403 { throw NZBGetError.badLogin }
        guard (200..<300).contains(response.status), let answer = try? JSONDecoder().decode(Answer<T>.self, from: response.body) else {
            throw NZBGetError.notNZBGet
        }
        return answer.result
    }

    private struct Answer<Result: Decodable>: Decodable { let result: Result }
}
