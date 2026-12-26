import Foundation
import Testing
@testable import MarqueeCore

private final class Blobs: SettingsBlobStore {
    var values: [String: Data] = [:]
    func blob(forKey key: String) -> Data? { values[key] }
    func setBlob(_ data: Data?, forKey key: String) { values[key] = data }
}

private func film(_ id: Int, _ name: String = "Film", year: Int? = 1995) -> SeerrTitle {
    SeerrTitle(kind: .movie, tmdbID: id, name: name, year: year)
}

struct DiscoverFeedbackTests {
    @Test func notInterestedAlwaysHidesAndWatchedOnlyWhileHideWatchedIsOn() {
        var feedback = DiscoverFeedback()
        feedback.mark(film(1), as: .notInterested)
        feedback.mark(film(2), as: .watched)
        #expect(feedback.hides(film(1), hideWatched: false))
        #expect(feedback.hides(film(2), hideWatched: true))
        #expect(!feedback.hides(film(2), hideWatched: false))
        #expect(feedback.isWatched(film(2)))
    }

    @Test func undoPutsBackWhatWasThereBefore() {
        var feedback = DiscoverFeedback()
        feedback.mark(film(1), as: .watched, date: Date(timeIntervalSince1970: 1))
        let undo = feedback.mark(film(1), as: .notInterested, date: Date(timeIntervalSince1970: 2))
        feedback.undo(undo)
        #expect(feedback.reason(for: film(1)) == .watched)
        let first = feedback.mark(film(3), as: .watched)
        feedback.undo(first)
        #expect(feedback.reason(for: film(3)) == nil)
    }

    @Test func keepsTheNewestMarksOnly() {
        var feedback = DiscoverFeedback()
        for id in 0...DiscoverFeedback.limit { feedback.mark(film(id), as: .watched) }
        #expect(feedback.marks.count == DiscoverFeedback.limit)
        #expect(feedback.reason(for: film(0)) == nil)
    }

    @Test func isKeptPerProfileAndBackedUp() {
        let blobs = Blobs()
        var feedback = DiscoverFeedback()
        feedback.mark(film(1), as: .watched, date: Date(timeIntervalSince1970: 1))
        DiscoverFeedback.store(blobs).save(feedback, profile: "u1")
        #expect(DiscoverFeedback.store(blobs).load(profile: "u1") == feedback)
        #expect(DiscoverFeedback.store(blobs).load(profile: "u2").marks.isEmpty)
        #expect(blobs.values.keys.allSatisfy { BackupScope.phone.classify(store: BackupScope.Phone.defaults, key: $0) != nil })
    }

    @Test func plexHistoryMatchesByTitleAndYearAcrossPages() async throws {
        let transport = FakeTransport { request, earlier in
            let items: [[String: Any]] = earlier.isEmpty
                ? [["metadataItem": ["title": "Amélie", "type": "MOVIE", "year": 2001]],
                   ["metadataItem": ["title": "Pilot", "type": "EPISODE", "year": 2001]]]
                : [["metadataItem": ["title": "Heat", "type": "movie", "year": 1995]]]
            let page: [String: Any] = ["hasNextPage": earlier.isEmpty, "endCursor": "c1"]
            return json(["data": ["user": ["watchHistory": ["nodes": items, "pageInfo": page]]]])
        }
        let history = PlexWatchHistory(http: PlexHTTPClient(identity: testIdentity, token: "account", transport: transport), userID: "u1")
        let watched = try await history.movies()
        #expect(watched == [WatchedMovie(name: "amelie", year: 2001), WatchedMovie(name: "Heat", year: 1995)])
        let sent = await transport.requests
        #expect(sent.count == 2)
        #expect(sent[0].headers["X-Plex-Token"] == "account")
        #expect(String(decoding: sent[1].body ?? Data(), as: UTF8.self).contains("\"after\":\"c1\""))
        #expect(DiscoverFeedback().hides(film(9, "Amelie", year: 2001), hideWatched: true, history: watched))
    }
}
