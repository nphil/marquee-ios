import Foundation
import Testing
@testable import MarqueeCore

private func title(_ id: Int, _ type: String = "movie", status: Int? = nil, poster: Bool = true) -> [String: Any] {
    var entry: [String: Any] = ["id": id, "mediaType": type, "title": "T\(id)", "name": "T\(id)", "voteCount": 3, "releaseDate": "2001-01-01"]
    if poster { entry["posterPath"] = "/p.jpg" }
    if let status { entry["mediaInfo"] = ["status": status] }
    return entry
}

struct MoreToDownloadTests {
    private func client(_ results: [[String: Any]]) -> (FakeTransport, SeerrClient) {
        let response = json(["page": 1, "totalPages": 1, "results": results])
        let transport = FakeTransport { _, _ in response }
        let config = SeerrConfig(address: URL(string: "http://seerr.test:5055")!, auth: .apiKey("key"))
        return (transport, SeerrClient(config: config, transport: transport))
    }

    @Test func leavesOutWhateverPlexHoldsInPartAndTitlesWithoutPosters() async throws {
        let (_, seerr) = client([title(1, "tv"), title(2, "tv", status: 4), title(3, "tv", status: 5), title(4, "tv", status: 2), title(5, "tv", poster: false)])
        var filter = DiscoverFilter(kind: .tv)
        filter.realFilmsOnly = false
        #expect(try await seerr.moreToDownload(filter).titles.map(\.tmdbID) == [1, 4])
    }

    @Test func aLibrarySearchListsOnlyThatKindAndKeepsLittleKnownTitles() async throws {
        let (transport, seerr) = client([title(1), title(2, "tv"), title(3, status: 5), title(4, "person")])
        #expect(try await seerr.moreToDownload(search: " heat ", kind: .movie).titles.map(\.tmdbID) == [1])
        #expect(await transport.requests.first?.url.query("query") == "heat")
        #expect(try await seerr.moreToDownload(search: "  ", kind: .movie).titles.isEmpty)
        #expect(await transport.requests.count == 1)
    }
}
