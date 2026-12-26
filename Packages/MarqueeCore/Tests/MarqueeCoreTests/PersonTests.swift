import Foundation
import Synchronization
import Testing
@testable import MarqueeCore

// The replies below have the shape of real Seerr, Plex and photo service answers, with made-up people.

private let config = MRayConfig(address: URL(string: "https://mray.example")!, token: "secret-token-value")
private let on: @Sendable () async -> MRaySettings = { MRaySettings(isOn: true, config: config) }
private let portraitURL = "https://image.tmdb.org/t/p/w780/face.jpg"

private func credit(
    _ id: Int, _ name: String, kind: String = "movie", votes: Int = 0, date: String = "2001-01-01",
    character: String = "Role", genres: [Int] = [], poster: String? = "/p.jpg", ratingKey: String? = nil,
    department: String? = nil
) -> [String: Any] {
    var c: [String: Any] = ["id": id, "mediaType": kind, "voteCount": votes, "genreIds": genres, "character": character]
    c[kind == "movie" ? "title" : "name"] = name
    c[kind == "movie" ? "releaseDate" : "firstAirDate"] = date
    if let poster { c["posterPath"] = poster }
    if let ratingKey { c["mediaInfo"] = ["status": 5, "ratingKey": ratingKey] }
    if let department { c["department"] = department }
    return c
}

private func item(
    _ key: String, _ title: String, type: String = "movie", date: String = "2001-01-01", tmdb: Int? = nil
) -> [String: Any] {
    var m: [String: Any] = [
        "ratingKey": key, "key": "/library/metadata/\(key)", "type": type, "title": title, "thumb": "/thumb/\(key)",
        "originallyAvailableAt": date, "year": Int(date.prefix(4))!,
    ]
    if let tmdb { m["Guid"] = [["id": "imdb://tt\(tmdb)"], ["id": "tmdb://\(tmdb)"]] }
    return m
}

private func photo(
    _ id: String, date: String = "", dated: String = "", source: String = "commons", credit: String = "A. Snapper",
    license: String = "CC BY 2.0", file: String? = nil, caption: String = ""
) -> [String: Any] {
    let commons = "https://thumb.wikimedia.org/wikipedia/commons/thumb/a/ab/x.jpg"
    let name = file ?? "\(id).jpg"
    let isTMDB = source == "tmdb"
    return [
        "id": id, "source": source, "date": date, "dated": dated, "caption": caption, "credit": credit,
        "license": license, "w": 1200, "h": 800, "face": [0.25, 0.1, 0.2, 0.3],
        "thumb": isTMDB ? "https://image.tmdb.org/t/p/w185/\(name)" : "\(commons)/250px-\(name)",
        "url": isTMDB ? "https://image.tmdb.org/t/p/w780/\(name)" : "\(commons)/1920px-\(name)",
    ]
}

private func answer(_ status: String, _ photos: [[String: Any]]) -> [String: Any] {
    ["status": status, "person": ["tmdb_id": 500, "name": "Dana Rivers"], "photos": photos]
}

private func parsed(_ photos: [[String: Any]]) throws -> [MRayPhotoReply.Photo] {
    try MRayPhotoReply.decode(JSONSerialization.data(withJSONObject: answer("ready", photos))).photos
}

/// A clock that jumps to whatever it is asked to sleep until.
private final class SkipClock: Sendable {
    private let time = Mutex(0)
    var now: Int { time.withLock { $0 } }
    var clock: MRayClock {
        MRayClock(now: { self.now }, sleep: { until in
            try Task.checkCancellation()
            self.time.withLock { $0 = until }
        })
    }
}

/// Sleeping ends only when the task is cancelled.
private let stoppedClock = MRayClock(now: { 0 }, sleep: { _ in try await Task.sleep(for: .seconds(3600)) })

nonisolated(unsafe) private let person: [String: Any] = [
    "id": 500, "name": "Dana Rivers", "knownForDepartment": "Acting", "birthday": "1980-05-20", "deathday": NSNull(),
    "placeOfBirth": "Springfield, Ohio, USA", "profilePath": "/face.jpg",
    "biography": "Dana Rivers is an actor.[1][2]\n\nRivers was born in Springfield.<br/>She lives there &amp; works.",
]

private func seerr(cast: [[String: Any]] = [], credits: [[String: Any]] = [], crew: [[String: Any]] = []) -> (SeerrClient, FakeTransport) {
    nonisolated(unsafe) let cast = cast, credits = credits, crew = crew
    return SeerrTests.client(session: "connect.sid=abc") { request, _ in
        switch request.url.path {
        case "/api/v1/person/500": json(person)
        case "/api/v1/person/500/combined_credits": json(["id": 500, "cast": credits, "crew": crew])
        case "/api/v1/movie/900", "/api/v1/tv/900": json(["id": 900, "credits": ["cast": cast]])
        default: json([:], status: 404)
        }
    }
}

/// Item 10 is TMDB title 900; `people` maps a Plex person id to their titles.
private func plex(_ people: [String: [[String: Any]]], named: [String] = []) -> (PlexLibrary, FakeTransport) {
    nonisolated(unsafe) let people = people
    return PlexLibraryTests.library { request in
        let path = request.url.path
        if path == "/library/metadata/10" { return container(["Metadata": [item("10", "Pilot", tmdb: 900)]]) }
        if path == "/hubs/search" {
            return container(["Hub": [["type": "actor", "title": "Actors", "hubIdentifier": "actor", "size": named.count,
                                       "Directory": named.map { ["id": Int($0)!, "tag": "Dana Rivers", "key": "/x"] }]]])
        }
        let id = path.split(separator: "/").dropFirst(2).first.map(String.init) ?? ""
        guard path.hasPrefix("/library/people/"), let titles = people[id] else { return json([:], status: 404) }
        return container(["Metadata": titles])
    }
}

private let film = PersonSubject(
    name: "Dana Rivers", portrait: "https://metadata-static.plex.tv/p.jpg", plexPersonID: "7", character: "Sam",
    plexTitle: PersonSubject.PlexTitle(ratingKey: "10", kind: .movie)
)
private let known = PersonSubject(name: "Dana Rivers", portrait: portraitURL, tmdbID: 500)

private func page(
    _ subject: PersonSubject, library: PlexLibrary? = nil, seerr: SeerrClient? = nil,
    mray: @escaping @Sendable () async -> MRaySettings = { MRaySettings() },
    photos: FakeTransport = FakeTransport { _, _ in json([:], status: 404) }, clock: MRayClock = stoppedClock
) -> PersonPage {
    PersonPage(
        subject, library: library, seerr: seerr, mray: mray, transport: photos, clock: clock,
        today: { Date(timeIntervalSince1970: 1_800_000_000) }  // January 2027
    )
}

struct PersonIdentityTests {
    private let cast = [
        SeerrCastMember(tmdbID: 1, name: "Dana Rivers", character: "Sam"),
        SeerrCastMember(tmdbID: 2, name: "Dana Rivers", character: "Alex"),
        SeerrCastMember(tmdbID: 3, name: "Lee Moss", character: "Sam"),
    ]

    @Test func twoPeopleOfOneNameAreToldApartByTheCharacter() {
        #expect(PersonSubject.match("dana rivers", character: "Alex", in: cast) == 2)
        #expect(PersonSubject.match("Dana Rivers", character: "Jo", in: cast) == nil)
        #expect(PersonSubject.match("Dana Rivers", character: nil, in: cast) == nil)
        #expect(PersonSubject.match("Lee Moss", character: nil, in: cast) == 3)
        #expect(PersonSubject.match("Dana", character: "Sam", in: cast) == nil)
    }

    @Test func aPlexCastEntryIsResolvedThroughItsTitlesCredits() async {
        let (library, _) = plex(["7": []])
        let (client, sent) = seerr(cast: [
            ["id": 1, "name": "Dana Rivers", "character": "Alex"], ["id": 500, "name": "Dana Rivers", "character": "Sam"],
        ])
        let subject = page(film, library: library, seerr: client)
        await subject.run()
        #expect(await subject.state.tmdbID == 500)
        #expect(await sent.requests(to: "/api/v1/movie/900").count == 1)
        #expect(await sent.requests(to: "/api/v1/search").isEmpty)
    }

    @Test func withoutSeerrOrACertainMatchThePageIsPortraitNameAndTitles() async {
        let (library, _) = plex(["7": [item("1", "Held")]])
        let namesakes: [[String: Any]] = [["id": 1, "name": "Dana Rivers"], ["id": 2, "name": "Dana Rivers"]]
        for client in [nil, seerr(cast: namesakes).0] {
            let subject = page(film, library: library, seerr: client)
            await subject.run()
            let state = await subject.state
            #expect(state.tmdbID == nil && state.facts.isEmpty && state.biography.isEmpty && state.others.isEmpty)
            #expect(state.portrait == film.portrait && state.library.map(\.name) == ["Held"])
            #expect(!state.isLoading && !state.libraryFailed)
        }
    }
}

struct PersonFactsTests {
    private let today = Date(timeIntervalSince1970: 1_800_000_000)  // 15 January 2027

    private func facts(_ fields: [String: Any]) throws -> [String] {
        PersonFacts.facts(try decode(SeerrPerson.self, ["name": "Dana Rivers"].merging(fields) { $1 }), today: today)
    }

    @Test func roleAgeAndBirthplaceInPlainWords() throws {
        #expect(try facts(["knownForDepartment": "Acting", "birthday": "1980-05-20", "placeOfBirth": "Springfield, Ohio, USA"])
            == ["Actor", "46 years", "Springfield, Ohio"])
        #expect(try facts(["knownForDepartment": "Directing", "birthday": "1980-01-15", "placeOfBirth": "Leeds, England, UK"])
            == ["Director", "47 years", "Leeds, England, UK"])
        #expect(try facts(["birthday": "1930-03-01", "deathday": "2020-09-09"]) == ["1930–2020"])
        #expect(try facts(["deathday": "2020-09-09", "placeOfBirth": ""]) == ["Died 2020"])
        #expect(try facts(["birthday": "1980"]) == [])
    }

    @Test func biographyLosesFootnotesAndMarkupAndKeepsParagraphs() {
        let text = "Born in 1980,[17] Rivers [a] acts.[citation needed]\r\n\r\n<p>She said &quot;[Sam] &amp; me&quot; .</p><i>Later</i>[note 2]<br>Then."
        #expect(PersonFacts.paragraphs(text) == ["Born in 1980, Rivers acts.", "She said \"[Sam] & me\" .", "Later", "Then."])
        #expect(PersonFacts.paragraphs(nil) == [])
        #expect(PersonFacts.paragraphs("  \n ") == [])
    }
}

struct PersonTitlesTests {
    private func credits(_ cast: [[String: Any]], crew: [[String: Any]] = []) throws -> SeerrPersonCredits {
        try decode(SeerrPersonCredits.self, ["id": 500, "cast": cast, "crew": crew])
    }

    private func owned(_ items: [[String: Any]]) throws -> [IdentifiedItem] {
        try decode([IdentifiedItem].self, items)
    }

    @Test func otherTitlesLeaveOutOwnedAndPosterlessOnesAndPutAppearancesLast() throws {
        let found = try credits([
            credit(1, "Held by id", votes: 900),
            credit(2, "Held by key", votes: 900, ratingKey: "22"),
            credit(3, "Held: by Name", votes: 900, date: "2005-03-01"),
            credit(4, "Held by Name", votes: 5, date: "1970-01-01"),
            credit(5, "No Poster", votes: 900, poster: nil),
            credit(6, "Late Night", kind: "tv", votes: 999, character: "Guest", genres: [10767]),
            credit(7, "Awards", votes: 998, character: "Self - Presenter"),
            credit(8, "Selfie", votes: 7, character: "Selfridge"),
            credit(9, "Both ways", votes: 6, character: "Herself"),
            credit(9, "Both ways", votes: 6, character: "Mira"),
        ], crew: [
            credit(10, "Directed", votes: 4000, department: "Directing"),
            credit(11, "Produced", votes: 3, department: "Production"),
        ])
        let library = try owned([
            item("21", "Anything", tmdb: 1), item("22", "Renamed"), item("23", "Held by name", date: "2006-01-01"),
        ])
        let others = PersonTitles.others(found, department: "Production", owned: library)
        #expect(others.map(\.tmdbID) == [8, 9, 4, 11, 6, 7])
    }

    @Test func otherTitlesStopAtForty() throws {
        let found = try credits((1...60).map { credit($0, "Film \($0)", votes: $0) })
        let others = PersonTitles.others(found, department: "Acting", owned: [])
        #expect(others.count == 40 && others.first?.tmdbID == 60 && others.last?.tmdbID == 21)
    }

    @Test func thePageListsOwnedTitlesNewestFirstThenDiscoverOnes() async {
        let (library, sent) = plex(["7": [item("1", "Older", date: "1999-05-01", tmdb: 1), item("2", "Newer", date: "2020-05-01", tmdb: 2)]])
        let (client, _) = seerr(
            cast: [["id": 500, "name": "Dana Rivers"]], credits: [credit(1, "Older", votes: 9), credit(3, "Missing", votes: 1)]
        )
        let subject = page(film, library: library, seerr: client)
        await subject.run()
        let state = await subject.state
        #expect(state.library.map(\.target) == [.library(ratingKey: "2"), .library(ratingKey: "1")])
        #expect(state.others.map(\.target) == [.discover(kind: .movie, tmdbID: 3)])
        #expect(state.others.first?.poster == "https://image.tmdb.org/t/p/w342/p.jpg")
        #expect(await subject.libraryItems.map(\.ratingKey) == ["2", "1"])
        #expect(await subject.otherTitles.map(\.tmdbID) == [3])
        #expect(state.facts == ["Actor", "46 years", "Springfield, Ohio"])
        #expect(state.biography.first == "Dana Rivers is an actor.")
        // Plex's portrait gives way to TMDB's once the person is known.
        #expect(state.portrait == portraitURL)
        #expect(await sent.requests(to: "/library/people/7/media").first?.url.query("includeGuids") == "1")
    }

    @Test func aPersonWithoutAPlexIdTakesTheNamesakeWhoseTitlesMatch() async {
        let (library, _) = plex(
            ["3": [item("1", "Someone else's", tmdb: 77)], "4": [item("2", "Theirs", tmdb: 3)]], named: ["3", "4"]
        )
        let (client, _) = seerr(credits: [credit(3, "Theirs")])
        let subject = page(known, library: library, seerr: client)
        await subject.run()
        #expect(await subject.state.library.map(\.name) == ["Theirs"])

        let (other, _) = plex(["3": [item("1", "Someone else's", tmdb: 77)]], named: ["3"])
        let none = page(known, library: other, seerr: client)
        await none.run()
        #expect(await none.state.library.isEmpty)
    }

    @Test func aServerThatDoesNotAnswerIsSaid() async {
        let (library, _) = plex([:])
        let subject = page(film, library: library)
        await subject.run()
        #expect(await subject.state.libraryFailed)
    }
}

struct PersonPhotoRuleTests {
    @Test func portraitFirstThenTakenNewestThenAdded() throws {
        let photos = PersonPhotos.gallery(try parsed([
            photo("t:/old.jpg", date: "2024-02-02", dated: "added", source: "tmdb", credit: "", license: "", file: "old.jpg"),
            photo("c:1", date: "2019-03-02", dated: "taken", caption: "A premiere"),
            photo("t:/face.jpg", source: "tmdb", credit: "", license: "", file: "face.jpg"),
            photo("c:2", date: "2019-11-30", dated: "taken"),
            photo("c:3", date: "2012", dated: "taken"),
        ]), portrait: portraitURL)
        #expect(photos.map(\.id) == ["t:/face.jpg", "c:2", "c:1", "c:3", "t:/old.jpg"])
        #expect(photos.map(\.date) == [nil, "November 30, 2019", "March 2, 2019", "2012", "Added February 2, 2024"])
        #expect(photos.map(\.year) == [nil, "2019", nil, "2012", nil])
        #expect(photos[2].event == "A premiere")
        #expect(photos[2].credit == "Photo: A. Snapper · Wikimedia Commons · CC BY 2.0")
        #expect(photos[2].page == "https://commons.wikimedia.org/?curid=1")
        #expect(photos[0].credit == nil && photos[0].page == nil && photos[1].width == 1200)
        #expect(photos[1].face == MRayRect(x: 0.25, y: 0.1, width: 0.2, height: 0.3))
    }

    @Test func aPortraitTheServiceDoesNotListGetsItsOwnEntry() throws {
        let photos = PersonPhotos.gallery(try parsed([photo("c:1", date: "2019-03-02", dated: "taken")]), portrait: portraitURL)
        #expect(photos.map(\.id) == ["portrait", "c:1"])
        #expect(photos[0].large == portraitURL && photos[0].thumb == "https://image.tmdb.org/t/p/w185/face.jpg")
    }

    @Test func photosThatNeedANameAndHaveNoneAreLeftOut() throws {
        let photos = PersonPhotos.gallery(try parsed([
            photo("c:1", credit: ""), photo("c:2", credit: "", license: ""),
            photo("c:3", credit: "", license: "Public domain"), photo("c:4", credit: "", license: "CC0"),
        ]), portrait: nil)
        #expect(photos.map(\.id) == ["c:3", "c:4"])
        #expect(photos[0].credit == "Wikimedia Commons · Public domain")
    }

    @Test func smallTMDBHeadshotsAreAskedForAtPortraitSize() {
        #expect(TMDBImage.portrait("https://image.tmdb.org/t/p/w185/face.jpg") == portraitURL)
        #expect(TMDBImage.portrait("/library/people/1/thumb") == "/library/people/1/thumb")
    }

    @Test func onlyTMDBAndResizedWikimediaPicturesAreLoaded() {
        #expect(PersonPhotos.isAllowed("https://image.tmdb.org/t/p/w780/a.jpg"))
        #expect(PersonPhotos.isAllowed("https://upload.wikimedia.org/wikipedia/commons/thumb/a/ab/x.jpg/960px-x.jpg"))
        #expect(!PersonPhotos.isAllowed("https://upload.wikimedia.org/wikipedia/commons/a/ab/x.jpg"))
        #expect(!PersonPhotos.isAllowed("http://image.tmdb.org/t/p/w780/a.jpg"))
        #expect(!PersonPhotos.isAllowed("https://image.tmdb.org.example/a.jpg"))
        #expect(!PersonPhotos.isAllowed("https://user@image.tmdb.org/a.jpg"))
    }
}

struct PersonPhotoServiceTests {
    private let first = answer("building", [photo("c:1", date: "2019-03-02", dated: "taken")])
    private let full = answer("ready", [
        photo("c:1", date: "2019-03-02", dated: "taken"), photo("c:2", date: "2020-03-02", dated: "taken"),
    ])

    private func service(_ replies: @escaping @Sendable (Int) async -> [String: Any]) -> FakeTransport {
        FakeTransport { _, earlier in
            nonisolated(unsafe) let reply = await replies(earlier.count)
            return json(reply)
        }
    }

    @Test func nothingIsAskedWhileMRayIsOff() async {
        let transport = service { _ in [:] }
        for settings in [MRaySettings(), MRaySettings(config: config), MRaySettings(isOn: true)] {
            let subject = page(known, mray: { settings }, photos: transport)
            await subject.run()
            #expect(await subject.photos.photos.map(\.id) == ["portrait"])
        }
        #expect(await transport.requests.isEmpty)
    }

    @Test func asksByTMDBIdWithTheTokenAndByNameAndBirthdayWithoutOne() async {
        let transport = service { _ in answer("ready", []) }
        await page(known, mray: on, photos: transport).run()
        await page(PersonSubject(name: "Dana Rivers", born: "1980-05-20"), mray: on, photos: transport).run()
        await page(PersonSubject(name: "Dana Rivers"), mray: on, photos: transport).run()
        let sent = await transport.requests
        #expect(sent.count == 2)
        #expect(sent[0].url.path == "/v1/photos" && sent[0].url.query("person") == "500")
        #expect(sent[0].headers["Authorization"] == "Bearer secret-token-value" && sent[0].restrictToOrigin)
        #expect(sent[1].url.query("name") == "Dana Rivers" && sent[1].url.query("born") == "1980-05-20")
    }

    @Test func aBuildingListIsAskedForAgainAndReplacedOnce() async {
        let time = SkipClock()
        let asked = Mutex<[Int]>([])
        let (first, full) = (self.first, self.full)
        nonisolated(unsafe) let partial = answer("building", [])
        nonisolated(unsafe) let a = first, b = full
        let transport = service { count in
            asked.withLock { $0.append(time.now) }
            return count == 0 ? a : count < 3 ? partial : b
        }
        let subject = page(known, mray: on, photos: transport, clock: time.clock)
        await subject.run()
        #expect(asked.withLock { $0 } == [0, 10_000, 20_000, 30_000])
        #expect(await subject.photos.photos.map(\.id) == ["portrait", "c:2", "c:1"])
        #expect(await subject.photos.isBuilding == false)
    }

    @Test func askingEndsAfterTenMinutes() async {
        let time = SkipClock()
        nonisolated(unsafe) let a = first
        let transport = service { _ in a }
        let subject = page(known, mray: on, photos: transport, clock: time.clock)
        await subject.run()
        #expect(await transport.requests.count == 61)
        #expect(time.now == 600_000)
        #expect(await subject.photos.photos.count == 2)
        #expect(await subject.photos.isBuilding == false)
    }

    @Test func noFirstAnswerEndsAskingAndShowsThePortraitAlone() async {
        let transport = FakeTransport { _, _ in json([:], status: 404) }
        let subject = page(known, mray: on, photos: transport, clock: SkipClock().clock)
        await subject.run()
        #expect(await transport.requests.count == 1)
        #expect(await subject.photos == PersonPhotosState(photos: PersonPhotos.gallery([], portrait: portraitURL)))
    }

    @Test func switchingMRayOffStopsTheAsking() async {
        let asks = Mutex(0)
        nonisolated(unsafe) let a = first
        let transport = service { _ in a }
        let subject = page(known, mray: {
            let count = asks.withLock { $0 += 1; return $0 }
            return MRaySettings(isOn: count < 3, config: config)
        }, photos: transport, clock: SkipClock().clock)
        await subject.run()
        #expect(await transport.requests.count == 2)
    }

    @Test func closingThePageStopsTheAsking() async {
        nonisolated(unsafe) let a = first
        let transport = service { _ in a }
        let subject = page(known, mray: on, photos: transport)
        let open = Task { await subject.run() }
        for await state in subject.galleries where state.isBuilding { break }
        open.cancel()
        await open.value
        #expect(await transport.requests.count == 1)
    }

    @Test func openPhotosKeepTheirOrderUntilClosed() async {
        let gate = Gate()
        let time = SkipClock()
        nonisolated(unsafe) let a = first, b = full
        let transport = service { count in
            if count == 0 { return a }
            await gate.wait()
            return b
        }
        let subject = page(known, mray: on, photos: transport, clock: time.clock)
        let open = Task { await subject.run() }
        for await state in subject.galleries where state.photos.count == 2 { break }
        await subject.setGalleryOpen(true)
        await gate.open()
        await open.value
        #expect(await subject.photos.photos.map(\.id) == ["portrait", "c:1"])
        await subject.setGalleryOpen(false)
        #expect(await subject.photos.photos.map(\.id) == ["portrait", "c:2", "c:1"])
    }

    @Test func theStatesCrossToAndroidWithoutTheToken() async throws {
        nonisolated(unsafe) let b = full
        let subject = page(known, mray: on, photos: service { _ in b })
        await subject.run()
        let photos = await subject.photos
        let state = await subject.state
        let text = String(decoding: try JSONEncoder().encode(photos), as: UTF8.self)
            + String(decoding: try JSONEncoder().encode(state), as: UTF8.self)
        #expect(!text.contains("secret-token-value") && !text.contains("mray.example"))
        #expect(try JSONDecoder().decode(PersonPhotosState.self, from: JSONEncoder().encode(photos)) == photos)
        #expect(try JSONDecoder().decode(PersonPageState.self, from: JSONEncoder().encode(state)) == state)
    }
}
