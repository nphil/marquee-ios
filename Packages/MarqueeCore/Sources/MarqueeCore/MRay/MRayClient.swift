import Foundation

/// The M-Ray server's API, authorized with its bearer token. Redirects and the token stay on the server's origin.
/// Every call throws `MRayError` or `CancellationError`. Apps use `MRayEngine`, which sends nothing while off.
public struct MRayClient: Sendable {
    public let config: MRayConfig
    private let transport: any PlexTransport

    /// How long the server may hold a scene request while it works on the faces.
    public static let sceneWaitMs = 1500

    public init(config: MRayConfig, transport: any PlexTransport = URLSessionTransport()) {
        self.config = config
        self.transport = transport
    }

    public func scene(
        item: MRayTitle, positionMs: Int, keyframe: MRayKeyframe? = nil, waitMs: Int = MRayClient.sceneWaitMs
    ) async throws -> MRayScene {
        let query = [
            URLQueryItem(name: "item", value: item.ratingKey), URLQueryItem(name: "t", value: String(max(0, positionMs))),
            URLQueryItem(name: "wait", value: String(waitMs)),
        ] + Self.query(keyframe)
        return try MRayScene.decode(try await send(.get, "/v1/scene", query: query, timeout: 10))
    }

    /// Asks the server to get a title ready ahead of the first pause.
    public func prepare(item: MRayTitle, keyframe: MRayKeyframe? = nil) async throws {
        let query = [URLQueryItem(name: "item", value: item.ratingKey)] + Self.query(keyframe)
        _ = try await send(.post, "/v1/prepare", query: query, body: Data("{}".utf8), timeout: 10)
    }

    /// The title's trivia that is left to read. A server without this list answers 404.
    public func trivia(item: MRayTitle) async throws -> [MRayTrivia] {
        let query = [URLQueryItem(name: "item", value: item.ratingKey), URLQueryItem(name: "limit", value: String(MRayScene.maxTrivia))]
        return try MRayTrivia.decode(try await send(.get, "/v1/trivia", query: query, timeout: 10))
    }

    /// Tells the server which facts were read. It lets them rest for 14 days, on every screen.
    public func shown(_ facts: [Int]) async throws {
        _ = try await send(.post, "/v1/trivia/shown", body: try JSONEncoder().encode(["ids": facts]), timeout: 10)
    }

    /// A person's photos as far as the server has them now; `PersonPage` asks again while it is building.
    func photos(_ person: MRayPhotoQuery) async throws -> MRayPhotoReply {
        try MRayPhotoReply.decode(try await send(.get, "/v1/photos", query: person.items + [URLQueryItem(name: "limit", value: "60")], timeout: 10))
    }

    public func status() async throws -> MRayStatus {
        try MRayStatus.decode(try await send(.get, "/v1/status", timeout: 10))
    }

    public func enable() async throws -> MRayStatus {
        try MRayStatus.decode(try await send(.post, "/v1/enable", timeout: 15))
    }

    /// Turns M-Ray off on the server, for every device that shares it. Switching it off on one device does not call this.
    public func disable() async throws -> MRayStatus {
        try MRayStatus.decode(try await send(.post, "/v1/disable", timeout: 15))
    }

    private static func query(_ keyframe: MRayKeyframe?) -> [URLQueryItem] {
        keyframe.map { [URLQueryItem(name: "kf", value: String($0.ms)), URLQueryItem(name: "kfsize", value: String($0.size))] } ?? []
    }

    private func send(
        _ method: HTTPMethod, _ path: String, query: [URLQueryItem] = [], body: Data? = nil, timeout: TimeInterval
    ) async throws -> Data {
        guard let url = PlexURL.make(base: config.address, path: path, query: query) else { throw MRayError.notMRay }
        var headers = ["Authorization": "Bearer \(config.token)", "Accept": "application/json"]
        if body != nil { headers["Content-Type"] = "application/json" }
        let response: PlexHTTPResponse
        do {
            response = try await transport.send(PlexRequest(
                method: method, url: url, headers: headers, body: body, timeout: timeout, restrictToOrigin: true
            ))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw MRayError.unreachable
        }
        switch response.status {
        case 200..<300: return response.body
        case 401, 403: throw MRayError.refusedToken
        default: throw MRayError.failed(status: response.status)
        }
    }
}
