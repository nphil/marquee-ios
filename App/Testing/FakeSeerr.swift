#if DEBUG
import Foundation
import MarqueeCore
import Synchronization

/// The fake Seerr's and MDBList's answers, worked out from `seerr/catalogue.json`: its discover lists honour
/// the filters, sorts and pages the app sends, so Refine's counts change as they would on a real one, and a
/// request sent to it shows in the lists, on the title and among the requests.
struct FakeSeerr {
    private typealias Object = [String: Any]

    /// Titles requested since the app started, with the seasons asked for, oldest first.
    private static let sent = Mutex<[(id: Int, seasons: [Int])]>([])
    private static let pageSize = 20

    private let titles: [Object]
    private let cast: [Object]

    init?(catalogue: Any?) {
        guard let catalogue = catalogue as? Object, let titles = catalogue["titles"] as? [Object] else { return nil }
        self.titles = titles
        cast = catalogue["cast"] as? [Object] ?? []
    }

    /// The answer of a Seerr path below `/api/v1`, or nil when the catalogue has none and a fixture must.
    func seerr(_ method: String, _ path: String, query: [URLQueryItem], body: Data?) -> Any? {
        let parts = path.split(separator: "/").dropFirst(2).map(String.init)
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value }
        let page = value("page").flatMap(Int.init) ?? 1
        switch (method, parts.first, parts.count) {
        case ("POST", "request", 1):
            guard let body, let order = try? JSONSerialization.jsonObject(with: body) as? Object, let id = order["mediaId"] as? Int else { return nil }
            Self.sent.withLock { $0.append((id, order["seasons"] as? [Int] ?? [])) }
            return ["id": 501 + Self.sent.withLock(\.count), "status": 2]
        case ("GET", "request", 1):
            return paged(requests(), page: 1)
        case ("GET", "search", 1):
            let text = value("query") ?? ""
            return paged(titles.filter { ($0["name"] as? String ?? "").localizedStandardContains(text) }.map(listed), page: page)
        case ("GET", "discover", 2...):
            guard parts[1] != "genreslider" else { return nil }
            var found = titles.filter { matches($0, kind: ["movies": "movie", "tv": "tv"][parts[1]], query: query) }
            if parts.last == "upcoming" { found = found.filter(isUpcoming) }
            if parts[1] == "trending" { found = found.filter { !isUpcoming($0) } }
            return paged(sorted(found, by: value("sortBy") ?? "").map(listed), page: page)
        case ("GET", "movie", 2...), ("GET", "tv", 2...):
            guard let title = titles.first(where: { $0["id"] as? Int == Int(parts[1]) && $0["kind"] as? String == parts[0] }) else { return nil }
            switch parts.dropFirst(2).first {
            case nil: return details(title)
            case "similar":
                let genres = Set(title["genres"] as? [Int] ?? [])
                return paged(titles.filter {
                    $0["kind"] as? String == parts[0] && $0["id"] as? Int != title["id"] as? Int && !isUpcoming($0)
                        && !genres.isDisjoint(with: $0["genres"] as? [Int] ?? [])
                }.map(listed), page: page)
            case "ratings": return title["critics"] == nil ? nil : tomatoes(title)
            case "ratingscombined":
                guard let imdb = title["imdb"] else { return nil }
                return ["rt": tomatoes(title), "imdb": ["criticsScore": imdb]]
            default: return nil
            }
        default: return nil
        }
    }

    /// MDBList's answer for a batch of titles.
    func scores(kind: String, body: Data?) -> Any {
        let ids = body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? Object }?["ids"] as? [Int] ?? []
        return titles.filter { ids.contains($0["id"] as? Int ?? 0) && $0["kind"] as? String == kind }.map { title -> Object in
            let ratings = [("imdb", "imdb"), ("tomatoes", "critics"), ("popcorn", "audience")].compactMap { source, field -> Object? in
                title[field].map { ["source": source, "value": $0, "score": $0] }
            }
            return ["ids": ["tmdb": title["id"]!], "ratings": ratings]
        }
    }

    // MARK: Lists

    private func matches(_ title: Object, kind: String?, query: [URLQueryItem]) -> Bool {
        if let kind, title["kind"] as? String != kind { return false }
        let date = title["date"] as? String ?? ""
        let runtime = title["runtime"] as? Int ?? 0
        let score = title["score"] as? Double ?? 0
        return query.allSatisfy { item in
            guard let value = item.value else { return true }
            return switch item.name {
            case "genre": has(value, among: title["genres"])
            case "keywords": has(value, among: title["keywords"])
            case "language": value == (title["language"] as? String ?? "en")
            case "primaryReleaseDateGte", "firstAirDateGte": date >= value
            case "primaryReleaseDateLte", "firstAirDateLte": date <= value
            case "voteAverageGte": score >= Double(value) ?? 0
            case "voteCountGte": title["votes"] as? Int ?? 0 >= Int(value) ?? 0
            case "withRuntimeGte": runtime >= Int(value) ?? 0
            case "withRuntimeLte": runtime <= Int(value) ?? 0
            case "watchProviders": value == "9001"
            default: true
            }
        }
    }

    /// `a|b` is any of them, `a,b` all of them.
    private func has(_ value: String, among ids: Any?) -> Bool {
        let ids = Set((ids as? [Int] ?? []).map(String.init))
        let wanted = value.split { $0 == "|" || $0 == "," }.map(String.init)
        return value.contains(",") ? ids.isSuperset(of: wanted) : !ids.isDisjoint(with: wanted)
    }

    private func sorted(_ titles: [Object], by sort: String) -> [Object] {
        func ranked<Value: Comparable>(_ field: String, _ none: Value) -> [Object] {
            titles.sorted { ($0[field] as? Value ?? none) > ($1[field] as? Value ?? none) }
        }
        return switch sort.split(separator: ".").first {
        case "vote_average": ranked("score", 0.0)
        case "vote_count": ranked("votes", 0)
        case "primary_release_date", "first_air_date": ranked("date", "")
        default: titles
        }
    }

    private func isUpcoming(_ title: Object) -> Bool {
        (title["date"] as? String ?? "") > Date.now.formatted(.iso8601.year().month().day())
    }

    private func paged(_ results: [Object], page: Int) -> Object {
        let start = min((page - 1) * Self.pageSize, results.count)
        let pages = max(1, (results.count + Self.pageSize - 1) / Self.pageSize)
        let shown = Array(results[start..<min(start + Self.pageSize, results.count)])
        return [
            "page": page, "totalPages": pages, "totalResults": results.count, "results": shown,
            "pageInfo": ["page": page, "pages": pages, "results": results.count],
        ]
    }

    // MARK: Titles

    private func listed(_ title: Object) -> Object {
        let isFilm = title["kind"] as? String == "movie"
        let art = title["art"] as? String ?? ""
        var wire: Object = [
            "id": title["id"]!, "mediaType": title["kind"]!, isFilm ? "title" : "name": title["name"]!,
            isFilm ? "releaseDate" : "firstAirDate": title["date"]!, "overview": title["overview"] ?? "",
            "posterPath": "/art/\(art)-poster.jpg", "backdropPath": "/art/\(art)-backdrop.jpg",
            "voteCount": title["votes"] ?? 0, "voteAverage": title["score"] ?? 0, "genreIds": title["genres"] ?? [Int](),
        ]
        wire["mediaInfo"] = media(title)
        return wire
    }

    private func media(_ title: Object) -> Object? {
        let seasons = title["seasons"] as? [[Int]] ?? []
        let entry = request(title)
        guard entry != nil || title["status"] != nil else { return nil }
        var media: Object = ["status": title["status"] ?? 3, "requests": entry.map { [$0] } ?? [Object]()]
        media["seasons"] = seasons.map { season -> Object in
            let asked = Self.sent.withLock { $0 }.contains { $0.id == title["id"] as? Int && $0.seasons.contains(season[0]) }
            return ["seasonNumber": season[0], "status": asked ? 3 : season[2]]
        }
        if let key = title["ratingKey"] as? String {
            media["ratingKey"] = key
            media["iOSPlexUrl"] = "plex://preplay/?metadataKey=\(key)&server=fake-server"
        }
        return media
    }

    private func details(_ title: Object) -> Object {
        var wire = listed(title)
        wire["tagline"] = title["tagline"]
        wire["runtime"] = title["runtime"]
        wire["genres"] = (title["genres"] as? [Int] ?? []).map { ["id": $0, "name": DiscoverGenre.title($0) ?? ""] as Object }
        wire["keywords"] = (title["keywords"] as? [Int] ?? []).map { ["id": $0, "name": DiscoverTheme.catalogued($0)?.name ?? "cosy mystery"] as Object }
        wire["credits"] = ["cast": cast, "crew": title["kind"] as? String == "movie" ? [["job": "Director", "name": "Ines Marlow"]] : []]
        wire["createdBy"] = title["kind"] as? String == "tv" ? [["name": "Ines Marlow"]] : []
        wire["externalIds"] = ["tvdbId": title["id"]!]
        wire["seasons"] = (title["seasons"] as? [[Int]] ?? []).map {
            ["seasonNumber": $0[0], "name": $0[0] == 0 ? "Specials" : "Season \($0[0])", "episodeCount": $0[1]] as Object
        }
        return wire
    }

    private func tomatoes(_ title: Object) -> Object {
        ["criticsScore": title["critics"] ?? 0, "audienceScore": title["audience"] ?? 0]
    }

    // MARK: Requests

    private func requests() -> [Object] {
        titles.compactMap(request).sorted { $0["id"] as? Int ?? 0 > $1["id"] as? Int ?? 0 }
    }

    /// The title's request: one sent since the start, else the catalogue's.
    private func request(_ title: Object) -> Object? {
        let id = title["id"] as? Int
        let standing = title["request"] as? Object
        let index = Self.sent.withLock { $0.lastIndex { $0.id == id } }
        guard index != nil || standing != nil else { return nil }
        return [
            "id": index.map { 502 + $0 } ?? standing?["id"] ?? 0, "status": 2, "type": title["kind"]!, "is4k": false,
            "requestedBy": ["id": 1, "displayName": "Jordan"] as Object,
            "createdAt": index == nil ? standing?["date"] ?? "" : Date.now.formatted(.iso8601),
            "media": ["tmdbId": title["id"]!, "mediaType": title["kind"]!, "status": title["status"] ?? 3] as Object,
        ]
    }
}
#endif
