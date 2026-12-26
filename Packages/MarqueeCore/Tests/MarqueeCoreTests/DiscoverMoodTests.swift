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

    @Test func saysPlainlyWhereAMoodCannotNarrowTheLibrary() throws {
        let christmas = try mood("Christmas")
        #expect(!christmas.narrowsLibrary(for: .movie))
        #expect(christmas.libraryNote(for: .movie).hasPrefix("Cannot narrow your library"))
        #expect(try mood("Heists").narrowsLibrary(for: .movie))
        #expect(!(try mood("Heists").narrowsLibrary(for: .tv)))
        let narrowing = christmas.filter(for: .movie).narrowing(SectionQuery(type: .movie))
        #expect(narrowing.unapplied == [.themes])
        #expect(narrowing.applied.isEmpty)
    }

    @Test func everyMoodIsInItsFamily() {
        #expect(DiscoverMood.families.flatMap(\.moods).count == DiscoverMood.all.count)
        #expect(DiscoverMood.all.count == 13)
    }
}
