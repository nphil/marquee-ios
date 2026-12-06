import Foundation
import Testing
@testable import MarqueeCore

struct MDBListTests {
    static let day = 20_000 * 86_400

    static func client(
        now: @escaping @Sendable () -> Date = { Date(timeIntervalSince1970: Double(MDBListTests.day + 3600)) },
        budget: MDBListBudget = MDBListBudget(), key: String = "abc123",
        _ answer: @escaping @Sendable (PlexRequest) -> PlexHTTPResponse
    ) -> (MDBListClient, FakeTransport) {
        let transport = FakeTransport { request, _ in answer(request) }
        return (MDBListClient(key: key, transport: transport, budget: budget, now: now), transport)
    }

    static func body(_ request: PlexRequest) -> [String: Any] {
        request.body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
    }

    // MARK: Ratings

    @Test func eachSourceIsReadOnItsOwnScaleAndNothingIsZero() {
        let media = JSONValue.parse(Data(#"""
        {"ratings":[{"source":"imdb","value":7.76,"score":null},{"source":"tomatoes","score":91},{"source":"popcorn","value":"88"},
        {"source":"metacritic","score":0},{"source":"letterboxd","score":78.4},{"source":"trakt","score":50}]}
        """#.utf8))!
        let ratings = MDBListRatings(media: media)
        #expect(ratings == MDBListRatings(imdb: 78, tomatoes: 91, audience: 88, metacritic: nil, letterboxd: 78))
        let normalised = MDBListRatings(media: .parse(Data(#"{"ratings":[{"source":"imdb","score":81,"value":8.1},{"source":"tomatoes","value":250}]}"#.utf8))!)
        #expect(normalised == MDBListRatings(imdb: 81))
        #expect(MDBListRatings(media: .parse(Data("{}".utf8))!).isEmpty)
    }

    @Test func aFloorNeedsEveryScoreItNamesAndAMissingOneFailsIt() {
        let floors = MDBListFloors(imdb: 70, tomatoes: 80)
        #expect(floors.count == 2 && !floors.isEmpty && MDBListFloors().isEmpty)
        #expect(floors.clears(MDBListRatings(imdb: 70, tomatoes: 80, metacritic: 10)))
        #expect(!floors.clears(MDBListRatings(imdb: 69, tomatoes: 99)))
        #expect(!floors.clears(MDBListRatings(imdb: 90)), "no Tomatoes score fails a Tomatoes floor")
        #expect(MDBListFloors().clears(MDBListRatings()))
    }

    // MARK: Lists

    @Test func aListIsTypedAsItsNumberItsNameOrItsAddress() {
        #expect(MDBListRef.parse("1234")?.key == "1234")
        #expect(MDBListRef.parse(" user/top-films ")?.key == "user/top-films")
        #expect(MDBListRef.parse("https://www.mdblist.com/lists/linaspurinis/top-watched-movies-of-the-week/?sort=rank#x")?.key == "linaspurinis/top-watched-movies-of-the-week")
        #expect(MDBListRef.parse("mdblist.com/lists/user/slug")?.key == "user/slug")
        #expect(MDBListRef.parse("lists/user/slug")?.key == "user/slug")
        for bad in ["", "0", "4294967296", "a/b/c", "user/", "../x", "user/..", "mdblist.com/user/slug", "us er/slug", "-1", "user/sl\u{00FC}g"] {
            #expect(MDBListRef.parse(bad) == nil, "\(bad)")
        }
        #expect(MDBListRef.parse("u/" + String(repeating: "a", count: 81)) == nil)
        #expect(MDBListRef(key: "user/slug") != nil && MDBListRef(key: "0123") == nil && MDBListRef(key: "www.x/y") == nil)
        #expect(MDBListKey.normalize(" abcDEF123 ") == "abcDEF123" && MDBListKey.normalize("ab cd") == nil && MDBListKey.normalize("") == nil)
        #expect(MDBListKey.normalize(String(repeating: "a", count: 65)) == nil)
    }

    // MARK: Budget

    @Test func theBudgetSpendsNinetyPercentOfTheDayThenHoldsUntilMidnightUTC() throws {
        var budget = MDBListBudget()
        let now = Self.day + 100
        for _ in 0..<900 { try budget.admit(now: now) }
        #expect(throws: MDBListError.dailyLimit) { try budget.admit(now: now) }
        try budget.admit(now: Self.day + 86_400)
        #expect(budget.counted(now: Self.day + 86_400).calls == 1)
    }

    @Test func aRefusalHoldsCallsForItsOwnSpan() throws {
        var busy = MDBListBudget()
        busy.refused(now: Self.day + 10, .busy)
        #expect(throws: MDBListError.busy) { try busy.admit(now: Self.day + 309) }
        try busy.admit(now: Self.day + 310)

        var daily = MDBListBudget()
        daily.refused(now: Self.day + 10, .dailyLimit)
        #expect(throws: MDBListError.dailyLimit) { try daily.admit(now: Self.day + 86_399) }
        try daily.admit(now: Self.day + 86_400)
    }

    @Test func thePlansNumbersAndASavedCountOnlyEverRaiseTheCount() throws {
        var budget = MDBListBudget()
        let now = Self.day + 5
        budget.learned(now: now, daily: 100, used: 50)
        for _ in 0..<40 { try budget.admit(now: now) }
        #expect(throws: MDBListError.dailyLimit) { try budget.admit(now: now) }
        budget.restore(now: now, day: Self.day / 86_400 - 1, calls: 5000)
        #expect(budget.counted(now: now).calls == 90, "a count from another day is not today's")
        var fresh = MDBListBudget()
        fresh.restore(now: now, day: Self.day / 86_400, calls: 7)
        #expect(fresh.counted(now: now) == (Self.day / 86_400, 7))
        fresh.reset()
        #expect(fresh.counted(now: now).calls == 0)
    }

    // MARK: Scores cache

    @Test func scoresLastAWeekAndEmptyOnesADayAndAFutureStampIsNotServed() {
        var scores = MDBListScores()
        let t = 1_000_000
        scores.record(.movie, tmdbID: 1, MDBListRatings(imdb: 80), now: t)
        scores.record(.movie, tmdbID: 2, MDBListRatings(), now: t)
        scores.record(.tv, tmdbID: 1, MDBListRatings(tomatoes: 90), now: t + 500)
        #expect(scores.ratings(.movie, tmdbID: 1, now: t + 7 * 86_400 - 1) == MDBListRatings(imdb: 80))
        #expect(scores.ratings(.movie, tmdbID: 1, now: t + 7 * 86_400) == nil)
        #expect(scores.ratings(.movie, tmdbID: 2, now: t + 86_399) == MDBListRatings())
        #expect(scores.ratings(.movie, tmdbID: 2, now: t + 86_400) == nil)
        #expect(scores.ratings(.tv, tmdbID: 1, now: t) == nil, "stamped in the future")
        #expect(scores.ratings(.tv, tmdbID: 9, now: t) == nil)
        #expect(scores.missing(.movie, [1, 2, 3, 3, 4, 1], now: t + 86_400) == [2, 3, 4])
    }

    @Test func tidyingDropsTheExpiredThenTheOldestBeyondTheCap() {
        var scores = MDBListScores()
        let t = 5_000_000
        for id in 1...(MDBListScores.entriesMax + 3) { scores.record(.movie, tmdbID: id, MDBListRatings(imdb: 50), now: t - id) }
        scores.record(.tv, tmdbID: 1, MDBListRatings(imdb: 50), now: t - 8 * 86_400)
        scores.tidy(now: t)
        #expect(scores.count == MDBListScores.entriesMax)
        #expect(scores.ratings(.movie, tmdbID: MDBListScores.entriesMax + 3, now: t) == nil, "the oldest went first")
        #expect(scores.ratings(.movie, tmdbID: 1, now: t) != nil)
    }

    @Test func aSavedCopyRoundTripsAndANewerFormatIsRefused() throws {
        var scores = MDBListScores()
        scores.record(.movie, tmdbID: 7, MDBListRatings(imdb: 61, metacritic: 40), now: 100)
        scores.day = 3
        scores.calls = 12
        let saved = try #require(scores.encoded())
        let back = try #require(MDBListScores.load(saved, now: 200))
        #expect(back.ratings(.movie, tmdbID: 7, now: 200) == MDBListRatings(imdb: 61, metacritic: 40) && back.calls == 12 && back.day == 3)
        #expect(MDBListScores.load(Data("{}".utf8), now: 0) == nil)
        let other = String(decoding: saved, as: UTF8.self).replacingOccurrences(of: "\"format\":1", with: "\"format\":2")
        #expect(MDBListScores.load(Data(other.utf8), now: 200) == nil)
    }

    // MARK: Client

    @Test func theKeyTestReadsThePlanAndTeachesTheBudget() async throws {
        let answer = json(["username": "nitin", "api_requests": 1000, "api_requests_count": 120, "limits": ["lists": 10]])
        let (client, transport) = Self.client { _ in answer }
        let account = try await client.test()
        #expect(account == MDBListAccount(name: "nitin", daily: 1000, used: 120, ownLists: 10, externalLists: 1))
        let request = try #require(await transport.requests.first)
        #expect(request.url.path == "/user" && request.url.query("apikey") == "abc123" && request.method == .get)
        var budget = await client.budget
        #expect(budget.counted(now: Self.day + 3600).calls == 120)
    }

    @Test func ratingsPostTheIdsAndMatchEachAnswerByItsOwnId() async throws {
        let tmdbAnswer = json([["tmdbid": 603, "ratings": [["source": "imdb", "value": 8.7]]], ["ids": ["tmdb": "11"], "ratings": []], ["title": "no id"]])
        let imdbAnswer = json([["imdbid": "tt0133093", "ratings": [["source": "tomatoes", "score": 83]]]])
        let (client, transport) = Self.client { request in request.url.absoluteString.contains("/tmdb/movie/?") ? tmdbAnswer : imdbAnswer }
        let byTMDB = try await client.ratings(.movie, tmdbIDs: [603, 11, 5])
        #expect(byTMDB.map(\.tmdbID) == [603, 11] && byTMDB[0].ratings.imdb == 87 && byTMDB[1].ratings.isEmpty)
        let first = try #require(await transport.requests.first)
        #expect(Self.body(first)["ids"] as? [Int] == [603, 11, 5])
        let byIMDb = try await client.ratings(.tv, imdbIDs: ["tt0133093"])
        #expect(byIMDb.map(\.imdbID) == ["tt0133093"] && byIMDb[0].ratings.tomatoes == 83)
        let shows = try #require(await transport.requests.last)
        #expect(shows.url.absoluteString.contains("/imdb/show/?apikey=") && shows.method == .post && Self.body(shows)["ids"] as? [String] == ["tt0133093"])
    }

    @Test func aListReadsItsNameAndItsItemsInRankOrderChunkByChunk() async throws {
        let info = json([["name": "Top", "user_name": "user"], ["name": "other"]])
        let items = json(["movies": [["id": 5, "rank": 2], ["ids": ["tmdb": 6]]], "shows": [["id": 9, "rank": 1], ["id": 0]], "pagination": ["has_more": true]])
        let missing = json([:], status: 404)
        let (client, transport) = Self.client { request in
            switch request.url.path {
            case "/lists/user/slug": info
            case "/lists/user/slug/items": items
            default: missing
            }
        }
        let list = try #require(MDBListRef.parse("user/slug"))
        #expect(try await client.listInfo(list) == MDBListInfo(name: "Top", owner: "user"))
        let page = try await client.listItems(list, offset: 1000)
        #expect(page.items == [MDBListItem(kind: .tv, tmdbID: 9), MDBListItem(kind: .movie, tmdbID: 5), MDBListItem(kind: .movie, tmdbID: 6)])
        #expect(page.next == 1004)
        let request = try #require(await transport.requests(to: "/lists/user/slug/items").first)
        #expect(request.url.query("limit") == "1000" && request.url.query("offset") == "1000")
    }

    @Test func aRefusalMapsToItsFaultAndAnEmptyKeyAsksNothing() async throws {
        func fail(_ status: Int, _ error: String = "") async -> MDBListError? {
            let answer = json(["error": error], status: status)
            let (client, _) = Self.client { _ in answer }
            do {
                _ = try await client.test()
                return nil
            } catch { return error as? MDBListError }
        }
        let badKey = await fail(401), badKeyText = await fail(403, "Invalid API key"), plan = await fail(403, "Plan")
        let notFound = await fail(404), down = await fail(502), odd = await fail(418)
        let daily = await fail(429, "Daily limit reached"), busy = await fail(429, "Too many")
        #expect(badKey == .badKey && badKeyText == .badKey && plan == .forbidden)
        #expect(notFound == .notFound && down == .down && odd == .notMDBList)
        #expect(daily == .dailyLimit && busy == .busy)
        #expect(MDBListError.badKey.fault == .key && MDBListError.busy.fault == .limit && MDBListError.notFound.fault == .down)

        let empty = json([:])
        let (silent, transport) = Self.client(key: "") { _ in empty }
        await #expect(throws: MDBListError.notSet) { try await silent.test() }
        #expect(await transport.requests.isEmpty)
    }

    @Test func aLimitRefusalHoldsLaterCallsWithoutSendingThem() async throws {
        let limited = json(["error": "daily"], status: 429)
        let (client, transport) = Self.client { _ in limited }
        await #expect(throws: MDBListError.dailyLimit) { try await client.test() }
        await #expect(throws: MDBListError.dailyLimit) { try await client.test() }
        #expect(await transport.requests.count == 1)
    }
}
