import Foundation
import Testing
@testable import MarqueeCore

private func entry(_ id: Int, status: Int? = nil, key: String? = nil, server: String? = "machine-1") -> [String: Any] {
    var entry: [String: Any] = ["id": id, "mediaType": "movie", "title": "T\(id)", "posterPath": "/p.jpg", "voteCount": 900, "releaseDate": "2001-01-01"]
    if let status {
        var media: [String: Any] = ["status": status]
        media["ratingKey"] = key
        media["plexUrl"] = server.map { "https://app.plex.tv/desktop#!/server/\($0)/details?key=1" }
        entry["mediaInfo"] = media
    }
    return entry
}

private func item(_ key: String, tmdb: Int, section: Int = 1, watched: Bool = false, audio: String = "eng") -> [String: Any] {
    [
        "ratingKey": key, "type": "movie", "title": "T\(tmdb)", "librarySectionID": section, "viewCount": watched ? 1 : 0,
        "Guid": [["id": "tmdb://\(tmdb)"]], "Media": [["Part": [["Stream": [["streamType": 2, "languageCode": audio]]]]]],
    ]
}

private let theme = DiscoverTheme(keywordID: 10051, name: "Heist")

@MainActor
struct DiscoverScanTests {
    private func seerr(_ transport: FakeTransport) -> SeerrClient {
        SeerrClient(config: SeerrConfig(address: URL(string: "http://seerr.test")!, auth: .apiKey("k")), transport: transport)
    }

    /// Seerr with `pages` pages, page n holding title n; none owned.
    private func numbered(_ pages: Int) -> FakeTransport {
        FakeTransport { request, _ in
            let page = Int(request.url.query("page")!)!
            return json(["page": page, "totalPages": pages, "results": [entry(page)]])
        }
    }

    @Test func oneScanFillsBothHalvesAndAsksPlexForTheOwnedInOneRequest() async {
        let transport = FakeTransport { _, _ in
            json(["page": 1, "totalPages": 1, "results": [
                entry(1, status: 5, key: "11"), entry(2), entry(3, status: 5, key: "13"), entry(4, status: 5, key: "14", server: "other"),
                entry(5, status: 5, key: "15", server: nil), entry(6, status: 5, key: "16", server: nil),
                entry(7, status: 4, key: "17"), entry(8, status: 5, key: "18"), entry(9, status: 5, key: "19"),
            ]])
        }
        let (library, plex) = PlexLibraryTests.library { _ in
            container(["Metadata": [
                item("19", tmdb: 9), item("11", tmdb: 1), item("13", tmdb: 3, watched: true), item("15", tmdb: 5),
                item("16", tmdb: 600), item("17", tmdb: 7, section: 2), item("18", tmdb: 8, audio: "jpn"),
            ]])
        }
        let scan = DiscoverScan(seerr: seerr(transport), library: library)
        await scan.show(DiscoverFilter(kind: .movie, themes: [theme], language: "en"), sectionKey: "1")
        #expect(scan.library.map(\.ratingKey) == ["11", "15", "19"])
        #expect(scan.more.map(\.tmdbID) == [2])
        #expect(scan.libraryCount == .exact(3) && scan.moreCount == .exact(1))
        let asked = await plex.requests.filter { $0.url.path != "/identity" }
        #expect(asked.map(\.url.path) == ["/library/metadata/11,13,15,16,17,18,19"])
        #expect(await transport.requests.count == 1)
        scan.hiding = { $0.tmdbID == 2 }
        #expect(scan.more.isEmpty)
    }

    /// Seerr's pages move as they are read, and each read asks on its own.
    @Test func aTitleOnTwoReadsIsListedOnce() async throws {
        let transport = FakeTransport { request, _ in
            let page = Int(request.url.query("page")!)!
            return json(["page": page, "totalPages": 2, "results": [entry(1, status: 5, key: "11"), entry(2)]])
        }
        let (library, _) = PlexLibraryTests.library { _ in container(["Metadata": [item("11", tmdb: 1)]]) }
        let filter = DiscoverFilter(kind: .movie, themes: [theme])
        let read = try await DiscoverScan.pages(
            2...2, of: filter, sort: .popular, sectionKey: nil, seerr: seerr(transport), library: library, scores: nil)
        #expect(read.library.map(\.ratingKey) == ["11"] && read.libraryTMDBIDs == [1])
        #expect(read.more.map(\.tmdbID) == [2] && read.totalPages == 2)
        let scan = DiscoverScan(seerr: seerr(transport), library: library)
        await scan.show(filter)
        #expect(scan.library.map(\.ratingKey) == ["11"] && scan.more.map(\.tmdbID) == [2])
        #expect(scan.moreCount == .exact(1))
    }

    @Test func readsAFewPagesAtATimeAndCountsOnlyWhatItHasRead() async {
        let transport = numbered(6)
        let (library, _) = PlexLibraryTests.library { _ in container([:]) }
        let scan = DiscoverScan(seerr: seerr(transport), library: library)
        await scan.show(DiscoverFilter(kind: .movie, themes: [theme]))
        #expect(scan.more.map(\.tmdbID) == [1, 2, 3, 4])
        #expect(scan.moreCount == .atLeast(4) && scan.libraryCount == .atLeast(0) && scan.hasMore)
        await scan.loadMore()
        #expect(scan.more.map(\.tmdbID) == [1, 2, 3, 4, 5, 6])
        #expect(scan.moreCount == .exact(6) && !scan.hasMore && !scan.reachedCap)
        await scan.loadMore()
        #expect(await transport.requests.count == 6)
    }

    @Test func stopsAtThePageCapAndKeepsTheCountOpen() async {
        let transport = numbered(400)
        let (library, _) = PlexLibraryTests.library { _ in container([:]) }
        let scan = DiscoverScan(seerr: seerr(transport), library: library)
        await scan.show(DiscoverFilter(kind: .movie, themes: [theme]))
        while scan.hasMore { await scan.loadMore() }
        #expect(await transport.requests.count == DiscoverScan.pageCap)
        #expect(scan.reachedCap && scan.moreCount == .atLeast(DiscoverScan.pageCap))
    }

    @Test func keepsAChoiceForTheSession() async {
        let transport = numbered(1)
        let (library, _) = PlexLibraryTests.library { _ in container([:]) }
        let scan = DiscoverScan(seerr: seerr(transport), library: library)
        let first = DiscoverFilter(kind: .movie, themes: [theme])
        await scan.show(first)
        await scan.show(first, sort: .newest)
        await scan.show(first)
        #expect(scan.more.map(\.tmdbID) == [1])
        #expect(await transport.requests.count == 2)
    }

    @Test func aLateAnswerForTheChoiceBeforeIsDropped() async {
        let arrived = Gate(), release = Gate()
        let transport = FakeTransport { request, _ in
            let old = request.url.query("sortBy") == "popularity.desc"
            if old {
                await arrived.open()
                await release.wait()
            }
            return json(["page": 1, "totalPages": 1, "results": [entry(old ? 1 : 2)]])
        }
        let (library, _) = PlexLibraryTests.library { _ in container([:]) }
        let scan = DiscoverScan(seerr: seerr(transport), library: library)
        let filter = DiscoverFilter(kind: .movie, themes: [theme])
        let before = Task { await scan.show(filter) }
        await arrived.wait()
        await scan.show(filter, sort: .newest)
        await release.open()
        await before.value
        #expect(scan.more.map(\.tmdbID) == [2])
        #expect(scan.failure == nil && !scan.isLoading)
    }

    @Test func aFailedReadKeepsWhatItHasAndRetries() async {
        let transport = FakeTransport { request, earlier in
            let page = Int(request.url.query("page")!)!
            if page == 2, !earlier.contains(where: { $0.url.query("page") == "2" }) { return json([:], status: 500) }
            return json(["page": page, "totalPages": 2, "results": [entry(page)]])
        }
        let (library, _) = PlexLibraryTests.library { _ in container([:]) }
        let scan = DiscoverScan(seerr: seerr(transport), library: library)
        await scan.show(DiscoverFilter(kind: .movie, themes: [theme]))
        #expect(scan.more.map(\.tmdbID) == [1] && scan.failure != nil && scan.hasMore)
        await scan.loadMore()
        #expect(scan.more.map(\.tmdbID) == [1, 2] && scan.failure == nil)
    }
}
