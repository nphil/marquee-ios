import Foundation
import Testing
@testable import MarqueeCore

struct DiscoverMoodTests {
    private func mood(_ name: String) throws -> DiscoverMood {
        try #require(DiscoverMood.moods(includingUnverified: true).first { $0.name == name })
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

    @Test func feelGoodStaysHiddenUntilAskedFor() throws {
        #expect(DiscoverMood.moods().count == 13)
        #expect(!DiscoverMood.families().contains { $0.family == .feelGood })
        let all = DiscoverMood.families(includingUnverified: true)
        #expect(all.first { $0.family == .feelGood }?.moods.map(\.name) == ["Cosy", "Joyful", "Calm", "Relaxed"])
        #expect(all.flatMap(\.moods).count == DiscoverMood.moods(includingUnverified: true).count)
        #expect(try mood("Cosy").filter(for: .movie).keywordParameter == "326004|326774")
    }
}
