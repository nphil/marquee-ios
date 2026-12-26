import Foundation

public enum MDBListError: Error, Sendable, Equatable {
    case badKey
    /// The key's calls for the day are used up, or MDBList asked the app to slow down.
    case limit
    /// It could not be reached or answered wrongly.
    case down

    public var message: String {
        switch self {
        case .badKey: "MDBList refused this key. Check it and try again."
        case .limit: "Today's MDBList calls are used up. It works again after midnight UTC."
        case .down: "MDBList could not be reached. Try again later."
        }
    }
}

/// The key's account, for the settings page.
public struct MDBListAccount: Sendable, Hashable {
    public var name: String
    public var callsToday: Int
    public var dailyLimit: Int
}

/// IMDb, Rotten Tomatoes and Metacritic scores from mdblist.com with the person's own key. Off until a
/// key is set. A free key has 1,000 calls a day (UTC): scores are asked 200 titles at a time, kept for a
/// week in `cache` (a day when MDBList has none), and the app stops at 900 calls.
public actor MDBListClient: ScoreProvider {
    static let softDailyLimit = 900
    static let batch = 200
    static let keptEntries = 5000
    private static let keep: TimeInterval = 7 * 86400
    private static let keepUnknown: TimeInterval = 86400
    private static let base = URL(string: "https://api.mdblist.com")!

    private struct Entry: Codable {
        var scores: TitleScores
        var expires: Date
    }

    private struct State: Codable {
        var day = ""
        var calls = 0
        var entries: [String: Entry] = [:]
    }

    private let apiKey: String
    private let userAgent: String
    private let cache: URL?
    private let transport: any PlexTransport
    private let now: @Sendable () -> Date
    private var state: State

    /// Keys are letters and digits.
    public static func isKey(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    /// `cache` is a file in the app's caches; MDBList refuses requests without a `userAgent`.
    public init(
        apiKey: String, userAgent: String, cache: URL? = nil, transport: any PlexTransport = URLSessionTransport(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.apiKey = apiKey
        self.userAgent = userAgent
        self.cache = cache
        self.transport = transport
        self.now = now
        state = cache.flatMap { try? JSONDecoder().decode(State.self, from: Data(contentsOf: $0)) } ?? State()
    }

    /// Proves the key and says how much of the day is used.
    public func account() async throws -> MDBListAccount {
        struct User: Decodable {
            let username: String?
            let api_requests: Int?
            let api_requests_count: Int?
        }
        let user = try await call(User.self, .get, "/user")
        state.calls = max(state.calls, user.api_requests_count ?? 0)
        save()
        return MDBListAccount(name: user.username ?? "", callsToday: user.api_requests_count ?? state.calls, dailyLimit: user.api_requests ?? 1000)
    }

    public func scores(_ kind: SeerrMediaKind, tmdbIDs: [Int]) async throws -> [Int: TitleScores] {
        func key(_ id: Int) -> String { "\(kind.rawValue)/\(id)" }
        let time = now()
        let wanted = Set(tmdbIDs).filter { (state.entries[key($0)]?.expires ?? .distantPast) <= time }.sorted()
        for start in stride(from: 0, to: wanted.count, by: Self.batch) {
            let ids = Array(wanted[start..<min(start + Self.batch, wanted.count)])
            let found = try await ask(kind, ids)
            for id in ids {
                let scores = found[id]
                state.entries[key(id)] = Entry(
                    scores: scores ?? TitleScores(), expires: time.addingTimeInterval(scores == nil ? Self.keepUnknown : Self.keep))
            }
            save()
        }
        return tmdbIDs.reduce(into: [:]) { result, id in
            if let scores = state.entries[key(id)]?.scores, scores != TitleScores() { result[id] = scores }
        }
    }

    /// Deletes the cached scores, when the key is forgotten.
    public func forget() {
        state = State()
        if let cache { try? FileManager.default.removeItem(at: cache) }
    }

    private func ask(_ kind: SeerrMediaKind, _ ids: [Int]) async throws -> [Int: TitleScores] {
        struct Title: Decodable {
            struct IDs: Decodable { let tmdb: Int? }
            struct Rating: Decodable {
                let source: String?
                let value: Double?
                let score: Double?
            }
            let ids: IDs?
            let ratings: [Rating]?
        }
        let path = kind == .movie ? "/tmdb/movie/" : "/tmdb/show/"
        let body = try JSONEncoder().encode(["ids": ids])
        let titles = try await call([Title].self, .post, path, body: body)
        return titles.reduce(into: [:]) { result, title in
            guard let id = title.ids?.tmdb else { return }
            var scores = TitleScores()
            for rating in title.ratings ?? [] {
                switch rating.source {
                case "imdb": scores.imdb = rating.value ?? rating.score.map { $0 / 10 }
                case "tomatoes": scores.rottenTomatoes = rating.score.map { Int($0.rounded()) }
                case "popcorn": scores.rottenAudience = rating.score.map { Int($0.rounded()) }
                case "metacritic": scores.metacritic = rating.score.map { Int($0.rounded()) }
                default: break
                }
            }
            if scores != TitleScores() { result[id] = scores }
        }
    }

    private func call<T: Decodable>(_ type: T.Type, _ method: HTTPMethod, _ path: String, body: Data? = nil) async throws -> T {
        let today = now().formatted(.iso8601.year().month().day())
        if state.day != today {
            state.day = today
            state.calls = 0
        }
        guard state.calls < Self.softDailyLimit else { throw MDBListError.limit }
        guard let url = PlexURL.make(base: Self.base, path: path, query: [URLQueryItem(name: "apikey", value: apiKey)]) else {
            throw MDBListError.down
        }
        var headers = ["Accept": "application/json", "User-Agent": userAgent]
        if body != nil { headers["Content-Type"] = "application/json" }
        state.calls += 1
        let response: PlexHTTPResponse
        do {
            response = try await transport.send(
                PlexRequest(method: method, url: url, headers: headers, body: body, restrictToOrigin: true))
        } catch is NetworkFailure {
            throw MDBListError.down
        }
        switch response.status {
        case 200..<300:
            guard let value = try? JSONDecoder().decode(T.self, from: response.body) else { throw MDBListError.down }
            return value
        case 401, 403: throw MDBListError.badKey
        case 429:
            if String(decoding: response.body, as: UTF8.self).localizedCaseInsensitiveContains("daily") {
                state.calls = Self.softDailyLimit
                save()
            }
            throw MDBListError.limit
        default: throw MDBListError.down
        }
    }

    private func save() {
        guard let cache else { return }
        if state.entries.count > Self.keptEntries {
            let oldest = state.entries.sorted { $0.value.expires < $1.value.expires }.prefix(state.entries.count - Self.keptEntries)
            oldest.forEach { state.entries[$0.key] = nil }
        }
        try? JSONEncoder().encode(state).write(to: cache, options: .atomic)
    }
}
