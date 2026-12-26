import Foundation
import Testing
@testable import MarqueeCore

private func film(_ id: Int, status: Int? = nil) -> [String: Any] {
    var entry: [String: Any] = ["id": id, "mediaType": "movie", "title": "T\(id)", "posterPath": "/p.jpg", "voteCount": 900, "releaseDate": "2001-01-01"]
    if let status { entry["mediaInfo"] = ["status": status, "ratingKey": "\(id)", "plexUrl": "https://app.plex.tv/desktop#!/server/machine-1/details?key=1"] }
    return entry
}

@MainActor
struct DiscoverResultsTests {
    private func seerr(_ transport: FakeTransport) -> SeerrClient {
        SeerrClient(config: SeerrConfig(address: URL(string: "http://seerr.test")!, auth: .apiKey("k")), transport: transport)
    }

    /// `sizes` titles in each section, keyed by section and position.
    private func plex(_ sizes: [String: Int]) -> (PlexLibrary, FakeTransport) {
        PlexLibraryTests.library { request in
            let parts = request.url.path.split(separator: "/").map(String.init)
            guard parts.last == "all", let total = sizes[parts[2]] else {
                return container(["Directory": [["key": "7", "title": "Comedy"]]])
            }
            let start = Int(request.headers[PlexHeader.containerStart] ?? "0")!
            let size = Int(request.headers[PlexHeader.containerSize] ?? "60")!
            let keys = (start..<max(start, min(total, start + size))).map { ["ratingKey": "\(parts[2])-\($0)", "type": "movie"] }
            return container(["totalSize": total, "Metadata": keys])
        }
    }

    @Test func ownedTitlesOfSeveralLibrariesFollowEachOther() async {
        let (library, _) = plex(["1": 70, "2": 3])
        let results = DiscoverResults()
        var choice = DiscoverChoice(hidesWatched: false)
        choice.refine.genres = [35]
        await results.show(choice, sort: .popular, sources: .init(library: library, sections: ["1", "2"], seerr: nil))
        #expect(results.ownedCount == .exact(73) && results.owned.count == 60 && results.moreCount == nil)
        await results.loadMoreOwned()
        #expect(results.owned.count == 73 && results.owned.last?.ratingKey == "2-2" && !results.hasMoreOwned)
    }

    @Test func ownedTitlesComeFromPlexAndTheRestFromSeerr() async {
        let (library, _) = plex(["1": 2])
        let transport = FakeTransport { request, _ in
            let page = Int(request.url.query("page")!)!
            return json(["page": page, "totalPages": 2, "results": [film(page * 10, status: 5), film(page)]])
        }
        let results = DiscoverResults()
        var choice = DiscoverChoice(hidesWatched: false)
        choice.refine.years = .decade(1990)
        await results.show(choice, sort: .popular, sources: .init(library: library, sections: ["1"], seerr: seerr(transport)))
        #expect(!results.isScan && results.owned.count == 2)
        // Two pages are few enough to read to the end, so the count is exact.
        #expect(results.more.map(\.tmdbID) == [1, 2] && results.moreCount == .exact(2))
        results.hiding = { $0.tmdbID == 1 }
        #expect(results.more.map(\.tmdbID) == [2] && results.moreCount == .exact(1))
    }

    @Test func aThemeReadsBothHalvesFromSeerr() async {
        let (library, plex) = PlexLibraryTests.library { _ in
            container(["Metadata": [
                ["ratingKey": "1", "type": "movie", "librarySectionID": 1], ["ratingKey": "2", "type": "movie", "librarySectionID": 9],
            ]])
        }
        let transport = FakeTransport { _, _ in json(["page": 1, "totalPages": 1, "results": [film(1, status: 5), film(2, status: 5), film(3)]]) }
        let results = DiscoverResults()
        var choice = DiscoverChoice(hidesWatched: false)
        choice.mood = DiscoverMood.all.first { $0.name == "Heists" }
        // Section 9 is a library the profile hides.
        await results.show(choice, sort: .popular, sources: .init(library: library, sections: ["1", "4"], seerr: seerr(transport)))
        #expect(results.isScan && results.owned.map(\.ratingKey) == ["1"] && results.more.map(\.tmdbID) == [3])
        #expect(results.ownedCount == .exact(1) && results.moreCount == .exact(1))
        #expect(await plex.requests.allSatisfy { !$0.url.path.hasSuffix("/all") })
    }

    @Test func withoutSeerrAThemeSaysTheLibraryCannotFollowIt() async {
        let (library, _) = plex(["1": 4])
        let results = DiscoverResults()
        var choice = DiscoverChoice(hidesWatched: false)
        choice.refine.themes = [.heist]
        await results.show(choice, sort: .popular, sources: .init(library: library, sections: ["1"], seerr: nil))
        #expect(results.libraryUnapplied == [.themes])
    }

    @Test func nothingFoundCountsWhatEachPartKeepsAway() async {
        let transport = FakeTransport { request, _ in
            let found = request.url.query("keywords") == nil ? (1...3).map { film($0) } : []
            return json(["page": 1, "totalPages": 1, "results": found])
        }
        let results = DiscoverResults()
        var choice = DiscoverChoice(hidesWatched: true)
        choice.mood = DiscoverMood.all.first { $0.name == "Noir" }
        choice.refine.genres = [35]
        await results.show(choice, sort: .popular, sources: .init(library: nil, sections: [], seerr: seerr(transport)))
        #expect(results.isEmpty)
        await results.readSuggestions()
        #expect(results.suggestions?.map(\.chip.title) == ["Noir"] && results.suggestions?.first?.count == .exact(3))
    }

    @Test func aLateAnswerForTheChoiceBeforeIsDropped() async {
        let arrived = Gate(), release = Gate()
        let transport = FakeTransport { request, _ in
            let old = request.url.query("genre") == "35"
            if old {
                await arrived.open()
                await release.wait()
            }
            return json(["page": 1, "totalPages": 1, "results": [film(old ? 1 : 2)]])
        }
        let results = DiscoverResults()
        let sources = DiscoverResults.Sources(library: nil, sections: [], seerr: seerr(transport))
        var choice = DiscoverChoice(hidesWatched: true)
        choice.refine.genres = [35]
        let first = choice
        let before = Task { await results.show(first, sort: .popular, sources: sources) }
        await arrived.wait()
        choice.refine.genres = [18]
        await results.show(choice, sort: .popular, sources: sources)
        await release.open()
        await before.value
        #expect(results.more.map(\.tmdbID) == [2] && !results.isLoading)
    }

    @Test func aFailureOnOneSideKeepsTheOther() async {
        let (library, _) = plex(["1": 2])
        let results = DiscoverResults()
        var choice = DiscoverChoice(hidesWatched: false)
        choice.refine.years = .decade(1990)
        let down = FakeTransport { _, _ in json([:], status: 500) }
        await results.show(choice, sort: .popular, sources: .init(library: library, sections: ["1"], seerr: seerr(down)))
        #expect(results.owned.count == 2 && results.moreFailure != nil && results.moreCount == nil && !results.isEmpty)
    }
}
