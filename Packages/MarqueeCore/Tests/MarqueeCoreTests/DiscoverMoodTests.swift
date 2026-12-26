import Foundation
import Testing
@testable import MarqueeCore

struct DiscoverMoodTests {
    private func mood(_ name: String) throws -> DiscoverMood {
        try #require(DiscoverMood.all.first { $0.name == name })
    }

    @Test func aMoodIsARefineChoiceThatAlsoMatchesItsRelatedThemes() throws {
        let filter = try mood("Capers").filter(for: .movie)
        #expect(filter.genres == [35])
        #expect(filter.keywordParameter == "10051|9728|10453|15363")
        #expect(filter.hideWatched && filter.realFilmsOnly)
        #expect(try mood("Noir").filter(for: .movie).keywordParameter == "207268|9807")
    }

    @Test func seriesTakeTheirOwnGenresOrNone() throws {
        #expect(try mood("Time travel").filter(for: .tv).genres == [10765])
        #expect(try mood("Haunted houses").filter(for: .tv).genres.isEmpty)
    }

    @Test func saysPlainlyWhereAMoodCannotNarrowTheLibraryWithoutSeerr() throws {
        let christmas = try mood("Christmas")
        #expect(christmas.narrowsLibrary(for: .movie, seerr: true) && christmas.libraryNote(for: .movie, seerr: true) == nil)
        #expect(!christmas.narrowsLibrary(for: .movie, seerr: false))
        #expect(christmas.libraryNote(for: .movie, seerr: false) == "Cannot narrow your library without Seerr.")
        #expect(try mood("Heists").narrowsLibrary(for: .movie, seerr: false))
        #expect(!(try mood("Heists").narrowsLibrary(for: .tv, seerr: false)))
        let filter = christmas.filter(for: .movie)
        #expect(filter.libraryNeedsScan)
        #expect(filter.narrowing(SectionQuery(type: .movie)).unapplied == [.themes])
    }

    @Test func aFeelGoodMoodAsksForAnyToneWithinItsGenresAndLeavesOutTheSeriousOnes() throws {
        let cosy = try mood("Cosy").filter(for: .movie)
        #expect(cosy.keywordParameter == "325784|325820|324713|319357|194088|326004|326774")
        #expect(cosy.genres == [10751, 10749, 35])
        #expect(cosy.excludedGenres == [27, 10752, 80, 53])
        let series = try mood("Feel good").filter(for: .tv)
        #expect(series.genres == [35, 10751] && series.excludedGenres == [10768, 80])
        #expect(try mood("Cosy").libraryNote(for: .movie, seerr: false)
            == "Narrows your library to Family, Romance or Comedy only. The theme needs Seerr.")
        #expect(DiscoverMood.families.first { $0.family == .feelGood }?.moods.map(\.name) == ["Cosy", "Feel good", "Rom-coms"])
    }

    @Test func withoutSeerrPlexIsAskedToLeaveTheExcludedGenresOut() throws {
        let genres = try [("1", "Comedy"), ("2", "Crime"), ("3", "Family")].map {
            try decode(PlexDirectory.self, ["key": $0.0, "title": $0.1])
        }
        let narrowed = try mood("Cosy").filter(for: .movie).narrowing(SectionQuery(type: .movie), genres: genres)
        #expect(narrowed.query.filters.contains(URLQueryItem(name: "genre", value: "1,3")))
        #expect(narrowed.query.filters.contains(URLQueryItem(name: "genre!", value: "2")))
    }
}
