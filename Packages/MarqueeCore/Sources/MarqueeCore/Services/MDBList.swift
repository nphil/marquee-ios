import Foundation

public enum MDBListError: Error, Sendable, Equatable {
    /// No key: nothing was sent.
    case notSet
    case unreachable
    case timedOut
    case badKey
    /// The key is fine but its plan does not allow this.
    case forbidden
    case notFound
    /// The key's requests for the day are used up.
    case dailyLimit
    /// MDBList asked to slow down.
    case busy
    /// The address answered, but not like MDBList.
    case notMDBList
    case down

    public var fault: MDBListFault {
        switch self {
        case .notSet, .badKey, .forbidden: .key
        case .dailyLimit, .busy: .limit
        case .unreachable, .timedOut, .notFound, .notMDBList, .down: .down
        }
    }
}

/// What a refusal means to the person: fix the key, wait out the limit, or try later.
public enum MDBListFault: Sendable, Equatable { case key, limit, down }

/// Scores from MDBList's sources. Each is unknown (nil) when MDBList has none: zero, null and values off
/// the scale all count as none.
public struct MDBListRatings: Sendable, Equatable, Codable {
    /// IMDb's score in tenths (78 is 7.8).
    public var imdb: Int?
    /// Rotten Tomatoes' critics, percent.
    public var tomatoes: Int?
    /// Rotten Tomatoes' audience (popcorn), percent.
    public var audience: Int?
    public var metacritic: Int?
    public var letterboxd: Int?

    public init(imdb: Int? = nil, tomatoes: Int? = nil, audience: Int? = nil, metacritic: Int? = nil, letterboxd: Int? = nil) {
        self.imdb = imdb
        self.tomatoes = tomatoes
        self.audience = audience
        self.metacritic = metacritic
        self.letterboxd = letterboxd
    }

    public var isEmpty: Bool { self == MDBListRatings() }

    /// Reads a media record's `ratings` list.
    init(media: JSONValue) {
        for entry in media["ratings"].items {
            switch entry["source"].text {
            case "imdb":
                // IMDb's own score is out of 10, MDBList's normalised one out of 100.
                imdb = Self.positive(entry, "score").flatMap { $0 <= 100 ? $0 : nil }.map { Int($0.rounded()) }
                    ?? Self.positive(entry, "value").flatMap { $0 <= 10 ? $0 : nil }.map { Int(($0 * 10).rounded()) }
            case "tomatoes": tomatoes = Self.percent(entry)
            case "popcorn", "tomatoesaudience": audience = Self.percent(entry)
            case "metacritic": metacritic = Self.percent(entry)
            case "letterboxd": letterboxd = Self.positive(entry, "score").flatMap { $0 <= 100 ? $0 : nil }.map { Int($0.rounded()) }
            default: break
            }
        }
    }

    private static func positive(_ entry: JSONValue, _ key: String) -> Double? {
        let number: Double?
        switch entry[key] {
        case .string(let text): number = Double(text.trimmingCharacters(in: .whitespaces))
        case let other: number = other.double
        }
        guard let number, number.isFinite, number > 0 else { return nil }
        return number
    }

    private static func percent(_ entry: JSONValue) -> Int? {
        [positive(entry, "score"), positive(entry, "value")].compactMap { $0 }.first { $0 <= 100 }.map { Int($0.rounded()) }
    }
}

/// The lowest scores a list may show. A title with no score from a source with a floor fails it.
public struct MDBListFloors: Sendable, Equatable, Hashable {
    public var imdb: Int?
    public var tomatoes: Int?
    public var metacritic: Int?

    public init(imdb: Int? = nil, tomatoes: Int? = nil, metacritic: Int? = nil) {
        self.imdb = imdb
        self.tomatoes = tomatoes
        self.metacritic = metacritic
    }

    public var isEmpty: Bool { self == MDBListFloors() }
    public var count: Int { [imdb, tomatoes, metacritic].compactMap { $0 }.count }

    public func clears(_ ratings: MDBListRatings) -> Bool {
        func met(_ floor: Int?, _ score: Int?) -> Bool { floor.map { min in score.map { $0 >= min } ?? false } ?? true }
        return met(imdb, ratings.imdb) && met(tomatoes, ratings.tomatoes) && met(metacritic, ratings.metacritic)
    }
}

/// An MDBList list as typed: its number, `user/slug`, or its address.
public struct MDBListRef: Sendable, Hashable {
    /// `1234` or `user/slug`, the form that is stored.
    public let key: String

    private init(canonical key: String) { self.key = key }

    private static func isNamePart(_ part: Substring) -> Bool {
        !part.isEmpty && part.utf8.count <= 80 && part != "." && part != ".."
            && part.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122) || $0 == 45 || $0 == 95 || $0 == 46 }
    }

    /// Accepts `1234`, `user/slug`, and `mdblist.com/lists/user/slug` with a scheme, `www.`, a trailing slash, a
    /// query or a fragment.
    public static func parse(_ typed: String) -> MDBListRef? {
        var text = Substring(typed.trimmingCharacters(in: .whitespacesAndNewlines))
        text = text.prefix { $0 != "?" && $0 != "#" }
        while text.last == "/" || text.last?.isWhitespace == true { text = text.dropLast() }
        for scheme in ["https://", "http://"] where text.hasPrefix(scheme) {
            text = text.dropFirst(scheme.count)
            break
        }
        if text.hasPrefix("www.") { text = text.dropFirst(4) }
        if text.hasPrefix("mdblist.com/") {
            text = text.dropFirst("mdblist.com/".count)
            guard text.hasPrefix("lists/") else { return nil }
            text = text.dropFirst("lists/".count)
        } else if text.hasPrefix("lists/") {
            text = text.dropFirst("lists/".count)
        }
        let parts = text.split(separator: "/", omittingEmptySubsequences: false)
        if parts.count == 1, let id = parts.first, !id.isEmpty, id.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }) {
            guard let number = UInt32(id), number > 0 else { return nil }
            return MDBListRef(canonical: String(number))
        }
        if parts.count == 2, isNamePart(parts[0]), isNamePart(parts[1]) { return MDBListRef(canonical: "\(parts[0])/\(parts[1])") }
        return nil
    }

    /// A stored key back to its list; nil when it is not in the canonical form.
    public init?(key: String) {
        guard let list = Self.parse(key), list.key == key else { return nil }
        self = list
    }

    var path: String {
        if let slash = key.firstIndex(of: "/") {
            return "/lists/\(PlexURL.encode(String(key[..<slash])))/\(PlexURL.encode(String(key[key.index(after: slash)...])))"
        }
        return "/lists/\(key)"
    }
}

/// An MDBList key as it may be stored: trimmed, letters and digits only (about 25 of them), so it can sit
/// in a request address as it is.
public enum MDBListKey {
    public static func normalize(_ text: String) -> String? {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key.utf8.count <= 64, key.utf8.allSatisfy({ ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122) })
        else { return nil }
        return key
    }
}

public struct MDBListAccount: Sendable, Equatable {
    public static let freeOwnLists = 4
    public static let freeExternalLists = 1

    public var name: String
    /// Requests the plan allows a day, and how many are used.
    public var daily: Int
    public var used: Int
    public var ownLists: Int
    public var externalLists: Int
}

public struct MDBListInfo: Sendable, Equatable {
    public var name: String
    public var owner: String
}

public struct MDBListItem: Sendable, Equatable {
    public var kind: SeerrMediaKind
    public var tmdbID: Int
}

/// A chunk of a list's items in the list's own order, and where the next chunk starts.
public struct MDBListPage: Sendable, Equatable {
    public static let chunk = 1000

    public var items: [MDBListItem]
    /// Nil when the list has no more.
    public var next: Int?
}

/// How many of MDBList's daily requests this app may spend: 90 % of the free 1,000, so other apps on the
/// key keep their share. A refusal holds every call until the limit's end: a daily one until 00:00 UTC, a
/// busy one for 5 minutes. Times are seconds since 1970. The app keeps `day` and `calls` with the scores.
public struct MDBListBudget: Sendable, Equatable {
    public static let dailyFree = 1000
    public static let sharePercent = 90
    public static let busyHoldSeconds = 300
    static let daySeconds = 86_400

    private var day = 0
    private var calls = 0
    private var daily = MDBListBudget.dailyFree
    private var hold: (until: Int, why: MDBListError)?

    public init() {}

    public static func == (a: MDBListBudget, b: MDBListBudget) -> Bool {
        a.day == b.day && a.calls == b.calls && a.daily == b.daily && a.hold?.until == b.hold?.until && a.hold?.why == b.hold?.why
    }

    private mutating func roll(_ now: Int) {
        let today = now / Self.daySeconds
        guard day != today else { return }
        day = today
        calls = 0
        if let held = hold, held.until <= now { hold = nil }
    }

    /// Takes one call's worth, or says why not.
    public mutating func admit(now: Int) throws {
        roll(now)
        if let held = hold {
            if now < held.until { throw held.why }
            hold = nil
        }
        if calls >= daily * Self.sharePercent / 100 { throw MDBListError.dailyLimit }
        calls += 1
    }

    /// MDBList refused: hold calls until its limit ends.
    public mutating func refused(now: Int, _ why: MDBListError) {
        roll(now)
        let until = why == .dailyLimit ? (now / Self.daySeconds + 1) * Self.daySeconds : now + Self.busyHoldSeconds
        hold = (until, why)
    }

    /// The plan's own numbers: the daily allowance, and calls already used today by anything on the key.
    public mutating func learned(now: Int, daily: Int, used: Int) {
        roll(now)
        if daily > 0 { self.daily = daily }
        calls = max(calls, used)
    }

    /// Today's UTC day number and the calls counted in it, for the app to keep.
    public mutating func counted(now: Int) -> (day: Int, calls: Int) {
        roll(now)
        return (day, calls)
    }

    /// Takes a saved count back, only when it is today's.
    public mutating func restore(now: Int, day savedDay: Int, calls savedCalls: Int) {
        roll(now)
        if day == savedDay { calls = max(calls, savedCalls) }
    }

    /// The key changed: nothing counted under the old one holds.
    public mutating func reset() { self = MDBListBudget() }
}

/// What MDBList said of titles, to keep: a week for a title with scores, a day for one with none, at most
/// 20,000 titles with the oldest dropped first. Keeping it on disk is the app's: `encoded()` and `load`.
public struct MDBListScores: Sendable, Equatable, Codable {
    public static let format = 1
    public static let ttlSeconds = 7 * 24 * 3600
    public static let noneTTLSeconds = 24 * 3600
    public static let entriesMax = 20_000
    /// The largest saved copy worth reading back.
    public static let fileMaxBytes = 4 * 1024 * 1024

    struct Entry: Sendable, Equatable, Codable {
        var at: Int
        var ratings: MDBListRatings

        func isGood(_ now: Int) -> Bool {
            let ttl = ratings.isEmpty ? MDBListScores.noneTTLSeconds : MDBListScores.ttlSeconds
            // An entry stamped in the future cannot be trusted.
            return at <= now && now - at < ttl
        }
    }

    private var format = MDBListScores.format
    /// The budget's count, so a restart does not forget today's calls.
    public var day = 0
    public var calls = 0
    private var movies: [Int: Entry] = [:]
    private var shows: [Int: Entry] = [:]

    public init() {}

    public var count: Int { movies.count + shows.count }

    public func ratings(_ kind: SeerrMediaKind, tmdbID: Int, now: Int) -> MDBListRatings? {
        entry(kind, tmdbID).flatMap { $0.isGood(now) ? $0.ratings : nil }
    }

    public mutating func record(_ kind: SeerrMediaKind, tmdbID: Int, _ ratings: MDBListRatings, now: Int) {
        let entry = Entry(at: now, ratings: ratings)
        if kind == .movie { movies[tmdbID] = entry } else { shows[tmdbID] = entry }
    }

    /// The ids with no good entry, once each, in the order given.
    public func missing(_ kind: SeerrMediaKind, _ ids: [Int], now: Int) -> [Int] {
        var seen = Set<Int>()
        return ids.filter { ratings(kind, tmdbID: $0, now: now) == nil && seen.insert($0).inserted }
    }

    private func entry(_ kind: SeerrMediaKind, _ id: Int) -> Entry? { kind == .movie ? movies[id] : shows[id] }

    /// Drops what has expired and, beyond `entriesMax`, the oldest.
    public mutating func tidy(now: Int) {
        movies = movies.filter { $0.value.isGood(now) }
        shows = shows.filter { $0.value.isGood(now) }
        let excess = count - Self.entriesMax
        guard excess > 0 else { return }
        let oldest = (movies.map { (kind: SeerrMediaKind.movie, id: $0.key, at: $0.value.at) }
            + shows.map { (kind: SeerrMediaKind.tv, id: $0.key, at: $0.value.at) })
            .sorted { ($0.at, $0.id) < ($1.at, $1.id) }
            .prefix(excess)
        for drop in oldest {
            if drop.kind == .movie { movies[drop.id] = nil } else { shows[drop.id] = nil }
        }
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }

    /// A saved copy, tidied; nil when it is unreadable or of another format.
    public static func load(_ data: Data, now: Int) -> MDBListScores? {
        guard data.count <= fileMaxBytes, var scores = try? JSONDecoder().decode(MDBListScores.self, from: data),
              scores.format == format else { return nil }
        scores.tidy(now: now)
        return scores
    }
}

/// MDBList's REST API, which every call has to spend one of the key's daily requests on.
public actor MDBListClient {
    public static let host = URL(string: "https://api.mdblist.com")!
    /// Titles one ratings call takes.
    public static let batch = 200

    private let key: String
    private let transport: any PlexTransport
    private let clock: @Sendable () -> Date
    public private(set) var budget: MDBListBudget

    public init(key: String, transport: any PlexTransport, budget: MDBListBudget = MDBListBudget(), now: @escaping @Sendable () -> Date = { Date() }) {
        self.key = key
        self.transport = transport
        self.budget = budget
        self.clock = now
    }

    private var now: Int { Int(clock().timeIntervalSince1970) }

    // MARK: Calls

    /// Checks the key and reads the plan: its daily allowance, what is used, and the lists it may hold.
    public func test() async throws -> MDBListAccount {
        let value = try await send(.get, "/user")
        let name = value["username"].text
        guard !name.isEmpty else { throw MDBListError.notMDBList }
        let daily = value["api_requests"].integer.flatMap { $0 >= 0 ? $0 : nil } ?? 0
        let used = value["api_requests_count"].integer.flatMap { $0 >= 0 ? $0 : nil } ?? 0
        budget.learned(now: now, daily: daily, used: used)
        func limit(_ name: String, _ free: Int) -> Int { value["limits"][name].integer.flatMap { $0 >= 0 ? $0 : nil } ?? free }
        return MDBListAccount(
            name: name, daily: daily, used: used, ownLists: limit("lists", MDBListAccount.freeOwnLists),
            externalLists: limit("external_lists", MDBListAccount.freeExternalLists))
    }

    /// Ratings of up to `batch` titles by TMDB id. A title MDBList does not know is left out.
    public func ratings(_ kind: SeerrMediaKind, tmdbIDs: [Int]) async throws -> [(tmdbID: Int, ratings: MDBListRatings)] {
        let found = try await lookup("tmdb", kind, ids: tmdbIDs)
        return found.compactMap { media in
            Self.positiveID(media["tmdbid"], media["tmdb_id"], media["ids"]["tmdb"]).map { ($0, MDBListRatings(media: media)) }
        }
    }

    /// Ratings of up to `batch` titles by IMDb id (`tt0133093`), as MDBList's `imdb` lookup takes them.
    public func ratings(_ kind: SeerrMediaKind, imdbIDs: [String]) async throws -> [(imdbID: String, ratings: MDBListRatings)] {
        let found = try await lookup("imdb", kind, ids: imdbIDs)
        return found.compactMap { media in
            let id = [media["imdbid"].text, media["imdb_id"].text, media["ids"]["imdb"].text].first { !$0.isEmpty }
            return id.map { ($0, MDBListRatings(media: media)) }
        }
    }

    public func listInfo(_ list: MDBListRef) async throws -> MDBListInfo {
        let value = try await send(.get, list.path)
        let one = value.array?.first ?? value
        let name = one["name"].text
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw MDBListError.notMDBList }
        return MDBListInfo(name: name, owner: one["user_name"].text)
    }

    /// One chunk of the list's items from `offset`, movies and shows together in the list's own order.
    public func listItems(_ list: MDBListRef, offset: Int = 0) async throws -> MDBListPage {
        let value = try await send(
            .get, list.path + "/items",
            query: [URLQueryItem(name: "limit", value: String(MDBListPage.chunk)), URLQueryItem(name: "offset", value: String(offset))])
        guard value.isObject else { throw MDBListError.notMDBList }
        func side(_ name: String, _ kind: SeerrMediaKind) -> [(rank: Int, item: MDBListItem)] {
            value[name].items.enumerated().compactMap { at, entry in
                guard let tmdb = Self.positiveID(entry["ids"]["tmdb"], entry["id"]) else { return nil }
                return (entry["rank"].integer ?? at + 1, MDBListItem(kind: kind, tmdbID: tmdb))
            }
        }
        let items = (side("movies", .movie) + side("shows", .tv)).enumerated()
            .sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }.map(\.element.item)
        let answered = value["movies"].items.count + value["shows"].items.count
        let more = value["pagination"]["has_more"].bool ?? false
        return MDBListPage(items: items, next: more && answered > 0 ? offset + answered : nil)
    }

    // MARK: Wire

    private func lookup(_ provider: String, _ kind: SeerrMediaKind, ids: [some Sendable]) async throws -> [JSONValue] {
        guard let body = try? JSONSerialization.data(withJSONObject: ["ids": ids]) else { throw MDBListError.notMDBList }
        let value = try await send(.post, "/\(provider)/\(kind == .movie ? "movie" : "show")/", body: body)
        guard let found = value.array else { throw MDBListError.notMDBList }
        return found
    }

    private func send(_ method: HTTPMethod, _ path: String, query: [URLQueryItem] = [], body: Data? = nil) async throws -> JSONValue {
        guard !key.isEmpty else { throw MDBListError.notSet }
        let at = now
        try budget.admit(now: at)
        guard let url = PlexURL.make(base: Self.host, path: path, query: query + [URLQueryItem(name: "apikey", value: key)]) else {
            throw MDBListError.notMDBList
        }
        var headers = ["Accept": "application/json"]
        if body != nil { headers["Content-Type"] = "application/json" }
        let response: PlexHTTPResponse
        do {
            response = try await transport.send(
                PlexRequest(method: method, url: url, headers: headers, body: body, timeout: 20, restrictToOrigin: true))
        } catch let failure as NetworkFailure {
            throw failure == .timedOut ? MDBListError.timedOut : MDBListError.unreachable
        }
        switch response.status {
        case 200..<300:
            guard let value = JSONValue.parse(response.body) else { throw MDBListError.notMDBList }
            return value
        case 401: throw MDBListError.badKey
        case 403: throw Self.says(response.body, "api key") ? MDBListError.badKey : MDBListError.forbidden
        case 404: throw MDBListError.notFound
        case 429:
            let why = Self.says(response.body, "daily") ? MDBListError.dailyLimit : MDBListError.busy
            budget.refused(now: at, why)
            throw why
        case 500..<600: throw MDBListError.down
        default: throw MDBListError.notMDBList
        }
    }

    private static func says(_ body: Data, _ word: String) -> Bool {
        JSONValue.parse(body)?["error"].string?.lowercased().contains(word) ?? false
    }

    /// The first of these that is a positive whole number, as a number or as text.
    private static func positiveID(_ values: JSONValue?...) -> Int? {
        for value in values {
            switch value {
            case .some(.string(let text)): if let id = Int(text.trimmingCharacters(in: .whitespaces)), id > 0 { return id }
            case .some(let other): if let id = other.integer, id > 0 { return id }
            case nil: break
            }
        }
        return nil
    }
}
