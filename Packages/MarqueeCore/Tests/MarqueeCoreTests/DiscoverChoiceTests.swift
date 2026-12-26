import Foundation
import Testing
@testable import MarqueeCore

struct DiscoverChoiceTests {
    private func mood(_ name: String) -> DiscoverMood { DiscoverMood.all.first { $0.name == name }! }

    @Test func refineGenresTakeTheMoodsPlaceAndThemesAddUp() {
        var choice = DiscoverChoice(hidesWatched: false)
        choice.mood = mood("Heists")
        #expect(choice.filter.genres == [53] && choice.filter.themes == [.heist])
        #expect(choice.isActive && !choice.refineIsActive)
        choice.refine.genres = [35]
        choice.refine.themes = [.heist, .christmas]
        #expect(choice.filter.genres == [35] && choice.filter.themes == [.heist, .christmas])
        #expect(choice.refineIsActive)
    }

    @Test func everyChipIsRemovableAndClearKeepsTheKind() {
        var choice = DiscoverChoice(kind: .movie, hidesWatched: false)
        choice.mood = mood("Heists")
        choice.refine.genres = [35, 80]
        choice.refine.years = .decade(1990)
        choice.refine.setMinimum(7, .imdb)
        choice.refine.setMinimum(60, .rottenTomatoes)
        choice.refine.language = "fr"
        choice.refine.length = .short
        choice.refine.hideWatched = true
        #expect(choice.chips.map(\.title) == [
            "Heists", "Comedy", "Crime", "1990s", "IMDb 7+", "Critics 60+", "French", "90 min or less", "Unwatched",
        ])
        for chip in choice.chips { #expect(!choice.without(chip.part).chips.contains(chip)) }
        for chip in choice.chips { choice.remove(chip.part) }
        #expect(choice == DiscoverChoice(kind: .movie, hidesWatched: false))
        choice.setKind(.tv)
        choice.refine.upcoming = true
        choice.clear()
        #expect(choice == DiscoverChoice(kind: .tv, hidesWatched: false))
    }

    @Test func discoverHidingWatchedTitlesIsNotAChoice() {
        #expect(!DiscoverChoice(hidesWatched: true).isActive)
    }

    @Test func changingTheKindKeepsWhatTheOtherHas() {
        var choice = DiscoverChoice(kind: .movie, hidesWatched: true)
        choice.refine.genres = [28, 12, 27, 35]
        choice.refine.setMinimum(7, .imdb)
        choice.refine.setMinimum(6, .tmdb)
        choice.refine.length = .long
        choice.setKind(.tv)
        #expect(choice.refine.genres == [10759, 35])
        #expect(choice.chips.map(\.title) == ["Action & Adventure", "Comedy", "TMDB 6+"])
    }

    @Test func namesYearRanges() {
        let today = Date(timeIntervalSince1970: 1_790_000_000) // 2026
        #expect(YearRange.thisYear(today: today).title(today: today) == "This year")
        #expect(YearRange.lastFiveYears(today: today).title(today: today) == "Last 5 years")
        #expect(YearRange(from: 1994, to: 1998).title(today: today) == "1994–1998")
        #expect(YearRange(from: 1994, to: 1994).title(today: today) == "1994")
        #expect(YearRange(to: 1959).title(today: today) == "Up to 1959")
        #expect(YearRange(from: 2010).title(today: today) == "Since 2010")
    }
}
