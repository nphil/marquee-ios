import Foundation
import Testing
@testable import MarqueeCore

struct ArrProgressTests {
    static func value(_ object: Any) -> JSONValue {
        JSONValue.parse(try! JSONSerialization.data(withJSONObject: object, options: .fragmentsAllowed))!
    }

    static func record(
        _ status: String = "downloading", size: Int = 1000, left: Int = 400, id: String? = "D1", client: String = "NZBGet",
        time: String? = "00:10:00", state: String? = nil, season: Int? = nil, extra: [String: Any] = [:]
    ) -> [String: Any] {
        var out: [String: Any] = ["status": status, "size": size, "sizeleft": left, "downloadClient": client, "indexer": "NZBgeek"]
        if let id { out["downloadId"] = id }
        if let time { out["timeleft"] = time }
        if let state { out["trackedDownloadState"] = state }
        if let season { out["episode"] = ["seasonNumber": season] }
        return out.merging(extra) { $1 }
    }

    static func download(_ rec: [String: Any]) -> ArrDownload { ArrDownload(record: value(rec)) }

    // MARK: Queue records

    @Test func aQueueRecordsStageFollowsTheAppsOwnOrderOfRules() {
        #expect(Self.download(Self.record("downloading")).stage == .downloading)
        #expect(Self.download(Self.record("downloading", left: 0)).stage == .finishing)
        #expect(Self.download(Self.record("paused")).stage == .paused)
        #expect(Self.download(Self.record("queued")).stage == .queued)
        #expect(Self.download(Self.record("completed", state: "importPending")).stage == .importing)
        #expect(Self.download(Self.record("completed", state: "imported")).stage == .imported)
        #expect(Self.download(Self.record("downloading", state: "importBlocked")).stage == .attention)
        #expect(Self.download(Self.record("warning")).stage == .attention)
        #expect(Self.download(Self.record("downloading", extra: ["trackedDownloadStatus": "error"])).stage == .attention)
        #expect(Self.download(Self.record("failed")).stage == .failed)
        #expect(Self.download(Self.record("downloading", state: "failedPending")).stage == .failed)
    }

    @Test func timeLeftIsReadOnlyWhileDownloadingAndInDotNetSpans() {
        #expect(Self.download(Self.record(time: "00:10:05.1234567")).etaSeconds == 605)
        #expect(Self.download(Self.record(time: "1.02:00:00")).etaSeconds == 93_600)
        #expect(Self.download(Self.record(time: "00:00:00")).etaSeconds == nil)
        #expect(Self.download(Self.record(time: "00:75:00")).etaSeconds == nil)
        #expect(Self.download(Self.record("paused", time: "00:10:00")).etaSeconds == nil)
        #expect(Self.download(Self.record(extra: ["timeLeft": "00:01:00", "timeleft": NSNull()])).etaSeconds == 60)
    }

    @Test func aPercentNeedsBothSizesAndASaneLeft() {
        #expect(Self.download(Self.record(size: 1000, left: 250)).percent == 75)
        #expect(Self.download(Self.record(size: 0, left: 0)).percent == nil)
        #expect(Self.download(Self.record(size: 1000, left: 2000)).percent == nil)
        var rec = Self.record()
        rec["sizeleft"] = nil
        #expect(Self.download(rec).percent == nil)
    }

    @Test func notesKeepThreeDistinctTrimmedLines() {
        let rec = Self.record(extra: [
            "errorMessage": "  Disk is full  ",
            "statusMessages": [
                ["title": "Ignored title", "messages": ["Disk is full", "No files found", "x", String(repeating: "y", count: 400)]],
                ["title": "From title"],
            ],
        ])
        let notes = Self.download(rec).notes
        #expect(notes.count == 3)
        #expect(Array(notes.prefix(3)) == ["Disk is full", "No files found", "x"])
        #expect(Self.download(Self.record(extra: ["statusMessages": [["title": "From title"]]])).notes == ["From title"])
    }

    @Test func episodesOfOnePackAreOneDownloadAcrossTheirSeasons() {
        let packed = ArrDownload.group([
            Self.value(Self.record(size: 5000, left: 2000, season: 2)), Self.value(Self.record(size: 5000, left: 2000, season: 1)),
            Self.value(Self.record(size: 5000, left: 2000, season: 2)),
        ])
        #expect(packed.count == 1)
        #expect(packed[0].seasons == [1, 2])
        #expect(packed[0].percent == 60)

        let disagreeing = ArrDownload.group([
            Self.value(Self.record(size: 5000, left: 2000, time: "00:01:00")), Self.value(Self.record(size: 5000, left: 1000, time: "00:02:00")),
        ])
        #expect(disagreeing[0].percent == nil && disagreeing[0].etaSeconds == nil)

        let nameless = ArrDownload.group([Self.value(Self.record(id: nil)), Self.value(Self.record(id: nil))])
        #expect(nameless.count == 2)
        #expect(DownloadSum(nameless)?.percent == nil)
    }

    @Test func severalDownloadsShowTheMostUrgentStageAndNoTimeLeft() throws {
        let one = Self.download(Self.record("paused", size: 1000, left: 500, id: "A"))
        let two = Self.download(Self.record("downloading", size: 1000, left: 0 + 500, id: "B"))
        let sum = try #require(DownloadSum([one, two]))
        #expect(sum.stage == .downloading)
        #expect(sum.percent == 50 && sum.etaSeconds == nil)
        #expect(sum.bytes?.done == 1000 && sum.bytes?.total == 2000)
        #expect(DownloadSum([one])?.etaSeconds == nil)
        #expect(DownloadSum([two])?.etaSeconds == 600)
        #expect(DownloadSum([]) == nil)
    }

    // MARK: NZBGet merge

    static func nzb(_ groups: [NZBGetGroup], rate: Int64? = 1000, active: Int = 1) -> NZBGetView {
        NZBGetView(groups: groups, rate: rate, activeCount: active)
    }

    static func group(_ id: String, size: Int64 = 10_000, left: Int64 = 4000, phase: NZBGetPhase = .downloading) -> NZBGetGroup {
        NZBGetGroup(id: id, size: size, left: left, phase: phase, isActive: phase == .downloading, post: nil, health: 990)
    }

    @Test func nzbgetsNumbersReplaceTheAppsAndItsStateMovesTheStage() throws {
        let queued = Self.download(Self.record("queued", id: "D1"))
        let live = try #require(queued.live(Self.nzb([Self.group("D1")])))
        #expect(live.stage == .downloading && live.size == 10_000 && live.left == 4000)
        #expect(live.speed == 1000 && live.etaSeconds == 4 && live.health == 990)

        #expect(queued.live(Self.nzb([Self.group("D1", left: 0)]))?.stage == .finishing)
        #expect(queued.live(Self.nzb([Self.group("D1", phase: .paused)]))?.stage == .paused)
        let paused = Self.download(Self.record("paused", id: "D1"))
        #expect(paused.live(Self.nzb([Self.group("D1", phase: .queued)]))?.stage == .queued)
        #expect(queued.live(Self.nzb([Self.group("OTHER")])) == nil)
    }

    @Test func torrentsAndImportingDownloadsAreNeverAskedOfNZBGet() {
        #expect(Self.download(Self.record(extra: ["protocol": "torrent"])).asksNZBGet == false)
        #expect(Self.download(Self.record("completed", state: "importPending")).asksNZBGet == false)
        #expect(Self.download(Self.record(id: nil)).asksNZBGet == false)
        #expect(Self.download(Self.record("downloading")).asksNZBGet)
        #expect(Self.download(Self.record(extra: ["protocol": "torrent"])).live(Self.nzb([Self.group("D1")])) == nil)
    }

    // MARK: Lookups

    @Test func aLookupAnswersOnlyForTheExactIdAsked() throws {
        let movies = Self.value([["id": 3, "tmdbId": 11, "hasFile": false], ["id": 9, "tmdbId": 438_631, "hasFile": true, "status": "inCinemas", "lastSearchTime": "2026-11-20T10:00:00Z"]])
        let held = try #require(ArrHeld(lookup: movies, kind: .movie, tmdbID: 438_631, tvdbID: nil))
        #expect(held.id == 9 && held.have == 1 && held.total == 1 && held.isUnreleased)
        #expect(held.lastSearch == "2026-11-20")
        #expect(ArrHeld(lookup: movies, kind: .movie, tmdbID: 99, tvdbID: nil) == nil)
        #expect(ArrHeld(lookup: Self.value([["id": 0, "tmdbId": 5]]), kind: .movie, tmdbID: 5, tvdbID: nil) == nil)

        let series = Self.value([["id": 4, "tvdbId": 121_361, "statistics": ["episodeFileCount": 3, "episodeCount": 10], "seasons": [
            ["seasonNumber": 1, "statistics": ["episodeFileCount": 3, "episodeCount": 6]], ["seasonNumber": 2, "statistics": ["episodeFileCount": 0, "episodeCount": 4]],
        ]]])
        let show = try #require(ArrHeld(lookup: series, kind: .tv, tmdbID: 1, tvdbID: 121_361))
        #expect(show.have == 3 && show.total == 10 && show.seasons.map(\.have) == [3, 0])
        #expect(ArrHeld(lookup: series, kind: .tv, tmdbID: 1, tvdbID: nil) == nil)
        #expect(ArrHeld.day(Self.value("2026-1x-20")) == nil)
    }

    @Test func seerrsViewReadsRequestsSeasonsAndTheShowsTvdbId() {
        let view = SeerrProgress(Self.value([
            "externalIds": ["tvdbId": 77],
            "mediaInfo": [
                "status": 3, "tvdbId": 0,
                "requests": [
                    ["status": 2, "createdAt": "2026-11-01T08:00:00.000Z", "updatedAt": "2026-11-02T09:00:00.000Z", "seasons": [["seasonNumber": 1]]],
                    ["status": 1, "is4k": true],
                ],
                "seasons": [["seasonNumber": 1, "status": 3]],
                "downloadStatus": [Self.record(season: 1)],
            ],
        ]))
        #expect(view.media == .processing && view.tvdbID == 77)
        #expect(view.requests.count == 1 && view.requests[0].status == .approved)
        #expect(view.requests[0].askedOn == "2026-11-01" && view.requests[0].changedOn == "2026-11-02")
        #expect(view.seasons.map(\.number) == [1] && view.downloads.count == 1)
        #expect(SeerrProgress(json: Data("[]".utf8)) == SeerrProgress())
    }

    // MARK: Snapshot

    static let movie = DownloadKey(kind: .movie, tmdbID: 438_631)
    static let show = DownloadKey(kind: .tv, tmdbID: 90_000)

    static func radarrHeld(have: Bool = false, unreleased: Bool = false) -> ArrHeld {
        ArrHeld(lookup: value([["id": 9, "tmdbId": 438_631, "hasFile": have, "status": unreleased ? "announced" : "released", "lastSearchTime": "2026-11-20T10:00:00Z"]]),
                kind: .movie, tmdbID: 438_631, tvdbID: nil)!
    }

    static func answered(_ watch: inout DownloadWatch, at now: UInt32, _ step: DownloadStep, _ answer: DownloadAnswer) {
        // Ask until the wanted step is the one out, then land it.
        var guardRail = 0
        while let order = watch.advance(now: now), guardRail < 8 {
            guardRail += 1
            if order.step == step {
                watch.land(generation: order.generation, step: step, .success(answer))
                return
            }
            // Park the step we did not want so the loop moves on; a busy answer retries in 500 ms.
            watch.land(generation: order.generation, step: order.step, .failure(.busy))
        }
        Issue.record("\(step) was never asked")
    }

    @Test func aMovieDownloadingShowsItsPercentTimeAndClient() throws {
        var watch = DownloadWatch(key: Self.movie)
        Self.answered(&watch, at: 0, .seerr, .seerr(SeerrProgress(media: .processing, requests: [ProgressRequest(status: .approved, seasons: [], askedOn: "2026-11-01", changedOn: "2026-11-02")])))
        Self.answered(&watch, at: 0, .lookup, .lookup(Self.radarrHeld()))
        Self.answered(&watch, at: 0, .queue, .queue([Self.download(Self.record())]))
        let snap = watch.snapshot()
        #expect(snap.stage == .downloading && snap.percent == 60 && snap.etaSeconds == 600)
        #expect(snap.client == "NZBGet" && snap.from == .arr(.radarr) && !snap.isStale)
        #expect(snap.detail.bytes?.done == 600 && snap.detail.indexer == "NZBgeek")
        #expect(snap.detail.askedOn == "2026-11-01" && snap.detail.approvedOn == "2026-11-02")
        #expect(snap.detail.idle == nil)
    }

    @Test func anApprovedMovieWithNothingDownloadingSaysWhy() throws {
        func idle(unreleased: Bool) -> DownloadSnapshot {
            var watch = DownloadWatch(key: Self.movie)
            Self.answered(&watch, at: 0, .seerr, .seerr(SeerrProgress(media: .processing, requests: [ProgressRequest(status: .approved, seasons: [], askedOn: nil, changedOn: nil)])))
            Self.answered(&watch, at: 0, .lookup, .lookup(Self.radarrHeld(unreleased: unreleased)))
            Self.answered(&watch, at: 0, .queue, .queue([]))
            return watch.snapshot()
        }
        #expect(idle(unreleased: false).stage == .approved && idle(unreleased: false).detail.idle == .searching)
        #expect(idle(unreleased: true).detail.idle == .waitingForRelease)
        #expect(idle(unreleased: true).detail.lastSearch == "2026-11-20")

        var unsent = DownloadWatch(key: Self.movie)
        Self.answered(&unsent, at: 0, .seerr, .seerr(SeerrProgress(media: .processing)))
        Self.answered(&unsent, at: 0, .lookup, .lookup(nil))
        let snap = unsent.snapshot()
        #expect(snap.notSent && snap.detail.idle == nil)
    }

    @Test func seerrSayingAvailableEndsEveryNumberAndAFileInTheLibraryIsImported() {
        var done = DownloadWatch(key: Self.movie)
        Self.answered(&done, at: 0, .seerr, .seerr(SeerrProgress(media: .available)))
        Self.answered(&done, at: 0, .lookup, .lookup(Self.radarrHeld(have: true)))
        Self.answered(&done, at: 0, .queue, .queue([Self.download(Self.record())]))
        #expect(done.snapshot().stage == .available && done.snapshot().percent == nil && done.snapshot().client == nil)

        var landed = DownloadWatch(key: Self.movie)
        Self.answered(&landed, at: 0, .seerr, .seerr(SeerrProgress(media: .processing)))
        Self.answered(&landed, at: 0, .lookup, .lookup(Self.radarrHeld(have: true)))
        Self.answered(&landed, at: 0, .queue, .queue([]))
        #expect(landed.snapshot().stage == .imported)
    }

    @Test func nzbgetsFreshNumbersRefineTheQueueAndLapseAfterTenSeconds() {
        var watch = DownloadWatch(key: Self.movie)
        Self.answered(&watch, at: 0, .seerr, .seerr(SeerrProgress(media: .processing)))
        Self.answered(&watch, at: 0, .lookup, .lookup(Self.radarrHeld()))
        Self.answered(&watch, at: 0, .queue, .queue([Self.download(Self.record("queued"))]))
        Self.answered(&watch, at: 0, .nzb, .nzb(Self.nzb([Self.group("D1")])))
        let live = watch.snapshot()
        #expect(live.from == .nzbGet && live.stage == .downloading && live.percent == 60 && live.detail.speed == 1000)

        // No fresh NZBGet answer 11 s on: the app's own queue (also stale by then) stands alone.
        watch.show(now: 11_000)
        #expect(watch.snapshot().detail.speed == nil)
    }

    @Test func aShowGivesOneRowPerSeasonAndAPackHasNoPercentPerSeason() {
        var watch = DownloadWatch(key: Self.show)
        let held = ArrHeld(lookup: Self.value([["id": 4, "tvdbId": 77, "statistics": ["episodeFileCount": 4, "episodeCount": 10], "seasons": [
            ["seasonNumber": 1, "statistics": ["episodeFileCount": 4, "episodeCount": 4]], ["seasonNumber": 2, "statistics": ["episodeFileCount": 0, "episodeCount": 6]],
            ["seasonNumber": 3, "statistics": ["episodeFileCount": 0, "episodeCount": 6]],
        ]]]), kind: .tv, tmdbID: 90_000, tvdbID: 77)
        Self.answered(&watch, at: 0, .seerr, .seerr(SeerrProgress(
            media: .partiallyAvailable,
            requests: [ProgressRequest(status: .approved, seasons: [2, 3, 4], askedOn: nil, changedOn: nil)],
            seasons: [(1, .available), (2, .processing)], tvdbID: 77)))
        Self.answered(&watch, at: 0, .lookup, .lookup(held))
        Self.answered(&watch, at: 0, .queue, .queue([
            Self.download(Self.record(size: 8000, left: 4000, id: "PACK", season: 2)),
        ]))
        let packed = watch.snapshot()
        #expect(packed.library?.have == 4 && packed.library?.total == 10)
        #expect(packed.seasons.map(\.number) == [1, 2, 3, 4])
        #expect(packed.seasons.map(\.stage) == [.available, .downloading, .approved, .approved])
        #expect(packed.seasons[1].percent == 50)
        #expect(packed.stage == .downloading)

        var shared = DownloadWatch(key: Self.show)
        Self.answered(&shared, at: 0, .seerr, .seerr(SeerrProgress(media: .processing, requests: [ProgressRequest(status: .approved, seasons: [1, 2], askedOn: nil, changedOn: nil)], tvdbID: 77)))
        Self.answered(&shared, at: 0, .lookup, .lookup(held))
        Self.answered(&shared, at: 0, .queue, .queue(ArrDownload.group([Self.value(Self.record(id: "PACK", season: 1)), Self.value(Self.record(id: "PACK", season: 2))])))
        let pack = shared.snapshot()
        #expect(pack.seasons.map(\.percent) == [nil, nil] && pack.percent == 60)
    }

    // MARK: Watch rhythm

    @Test func theWatchAsksSeerrFirstThenTheAppsRecordThenItsQueue() throws {
        var watch = DownloadWatch(key: Self.movie)
        let firstOrder = watch.advance(now: 0)
        let first = try #require(firstOrder)
        #expect(first.step == .seerr && watch.advance(now: 10) == nil, "one call at a time")
        watch.land(generation: first.generation, step: .seerr, .success(.seerr(SeerrProgress(media: .processing))))
        let secondOrder = watch.advance(now: 10)
        let second = try #require(secondOrder)
        #expect(second.step == .lookup)
        watch.land(generation: second.generation, step: .lookup, .success(.lookup(Self.radarrHeld())))
        let thirdOrder = watch.advance(now: 20)
        let third = try #require(thirdOrder)
        #expect(third.step == .queue && third.arrID == 9)
    }

    @Test func aMovingTitleIsAskedEveryThreeSecondsAndASettledOneEveryHalfMinute() throws {
        // Torrents are not NZBGet's, so only the app is asked.
        var watch = DownloadWatch(key: Self.movie)
        Self.answered(&watch, at: 0, .seerr, .seerr(SeerrProgress(media: .processing)))
        Self.answered(&watch, at: 0, .lookup, .lookup(Self.radarrHeld()))
        Self.answered(&watch, at: 0, .queue, .queue([Self.download(Self.record(extra: ["protocol": "torrent"]))]))
        #expect(watch.advance(now: 2_999) == nil)
        let nextOrder = watch.advance(now: 3_000)
        let next = try #require(nextOrder)
        #expect(next.step == .queue)
        watch.land(generation: next.generation, step: .queue, .success(.queue([Self.download(Self.record("paused", extra: ["protocol": "torrent"]))])))
        #expect(watch.advance(now: 3_000 + 5_999) == nil, "paused is not moving: six seconds")
        #expect(watch.advance(now: 3_000 + 6_000)?.step == .queue)

        var settled = DownloadWatch(key: Self.movie)
        Self.answered(&settled, at: 0, .seerr, .seerr(SeerrProgress(media: .available)))
        Self.answered(&settled, at: 0, .lookup, .lookup(Self.radarrHeld(have: true)))
        Self.answered(&settled, at: 0, .queue, .queue([]))
        #expect(settled.advance(now: 29_999) == nil)
        #expect(settled.advance(now: 30_000)?.step == .queue)
    }

    /// A movie's watch with only Seerr left to ask: the app's record is marked not linked.
    static func seerrOnly() -> DownloadWatch {
        var watch = DownloadWatch(key: movie)
        let order = watch.advance(now: 0)
        #expect(order?.step == .seerr)
        watch.land(generation: order!.generation, step: .seerr, .failure(.busy))
        let lookup = watch.advance(now: 500)
        #expect(lookup?.step == .lookup)
        watch.land(generation: lookup!.generation, step: .lookup, .failure(.notSet))
        return watch
    }

    @Test func aFailedStepBacksOffAndARefusedOneIsNeverAskedAgain() {
        var watch = Self.seerrOnly()
        var at: UInt32 = 500
        for (round, wait) in ([5_000, 10_000, 20_000, 40_000, 60_000, 60_000] as [UInt32]).enumerated() {
            at += 0
            let order = watch.advance(now: at)
            #expect(order?.step == .seerr)
            #expect(watch.land(generation: order!.generation, step: .seerr, .failure(.failed)) == (round == 0))
            #expect(watch.advance(now: at + wait - 1) == nil)
            at += wait
        }
        var refused = Self.seerrOnly()
        let order = refused.advance(now: 500)
        refused.land(generation: order!.generation, step: .seerr, .failure(.refused))
        #expect(refused.advance(now: 1_000_000) == nil)
        #expect(refused.snapshot().trouble == .refused(.seerr))
    }

    @Test func anAnswerForACallGivenUpOnChangesNothing() throws {
        var watch = DownloadWatch(key: Self.movie)
        let lostOrder = watch.advance(now: 0)
        let lost = try #require(lostOrder)
        let retryOrder = watch.advance(now: DownloadWatch.lostAfter)
        let retry = try #require(retryOrder)
        #expect(retry.generation != lost.generation)
        #expect(watch.land(generation: lost.generation, step: .seerr, .success(.seerr(SeerrProgress(media: .available)))) == false)
        #expect(watch.snapshot().stage == nil)
    }

    @Test func aHiddenPageAsksNothingAndEverythingIsDueWhenItReturns() throws {
        var watch = DownloadWatch(key: Self.movie)
        Self.answered(&watch, at: 0, .seerr, .seerr(SeerrProgress(media: .available)))
        watch.hide()
        #expect(watch.advance(now: 500_000) == nil)
        watch.show(now: 500_000)
        #expect(watch.advance(now: 500_000)?.step == .seerr)
    }

    @Test func theWatchClockMayWrap() {
        #expect(DownloadWatch.isDue(100, UInt32.max - 50) == false)
        #expect(DownloadWatch.isDue(UInt32.max - 10, 5))
    }

    // MARK: Button and sheet

    static func details(_ kind: SeerrMediaKind, status: SeerrMediaStatus = .unknown, requests: [SeerrRequest] = [], seasons: [(Int, Int, SeerrMediaStatus)] = []) -> SeerrDetails {
        let media = SeerrMedia(status: status, seasons: seasons.map { SeerrMedia.Season(number: $0.0, status: $0.2) }, requests: requests)
        return SeerrDetails(
            title: SeerrTitle(kind: kind, tmdbID: 1, name: "T", media: status == .unknown && requests.isEmpty && seasons.isEmpty ? nil : media),
            seasons: seasons.map { SeerrSeason(number: $0.0, name: "S\($0.0)", episodeCount: $0.1) })
    }

    @Test func theButtonSaysDownloadUntilARequestExistsThenFollowsTheFlight() {
        func button(_ d: SeerrDetails, _ stage: DownloadStage?, sending: Bool = false, inLibrary: Bool = false) -> DownloadButton {
            DownloadButton(ask: DownloadAsk(d, specials: false), flight: DownloadFlight(stage), sending: sending, inLibrary: inLibrary)
        }
        let fresh = Self.details(.movie)
        #expect(button(fresh, nil) == .download && button(fresh, nil).label == "Download")
        #expect(button(fresh, nil, sending: true) == .sending)
        let asked = Self.details(.movie, status: .pending)
        #expect(button(asked, .requested) == .asked)
        #expect(button(asked, .approved) == .requested && button(asked, .approved).label == "Requested")
        #expect(button(asked, .downloading) == .downloading && button(asked, .importing) == .downloading)
        #expect(button(asked, .failed) == .problem && button(asked, .attention) == .problem)
        #expect(button(Self.details(.movie, status: .available), nil) == .available)
        #expect(button(Self.details(.movie, status: .blocklisted), nil) == .unavailable)
        #expect(button(fresh, nil, inLibrary: true) == .play)
        #expect(button(asked, .downloading).isInFlight && !DownloadButton.download.isInFlight)
        let declined = Self.details(.movie, requests: [SeerrRequest(id: 1, status: .declined, kind: .movie)])
        #expect(DownloadAsk(declined, specials: false) == .requested)
    }

    @Test func aShowOffersOnlySeasonsNobodyHasRequestedOrHolds() {
        let open = Self.details(.tv, status: .partiallyAvailable, requests: [SeerrRequest(id: 1, status: .approved, kind: .tv, seasons: [2])], seasons: [(0, 3, .unknown), (1, 8, .available), (2, 8, .processing), (3, 8, .unknown)])
        #expect(DownloadAsk(open, specials: false) == .seasons([3]))
        #expect(DownloadAsk(open, specials: true) == .seasons([0, 3]))
        let taken = Self.details(.tv, status: .processing, seasons: [(1, 8, .available), (2, 8, .processing)])
        #expect(DownloadAsk(taken, specials: false) == .requested)
        #expect(DownloadAsk(Self.details(.tv, status: .available, seasons: [(1, 8, .available)]), specials: false) == .have)
        #expect(DownloadAsk(Self.details(.tv, seasons: [(1, 0, .unknown)]), specials: false) == .notYet)
    }

    @Test func theFillOnlyGrowsAndEasesToItsAim() {
        var fill = DownloadFill()
        var snap = DownloadSnapshot()
        snap.stage = .downloading
        snap.percent = 50
        fill.aim(at: snap)
        #expect(fill.step(0.25) && fill.shown > 0 && fill.shown < 0.5)
        snap.percent = 20
        fill.aim(at: snap)
        for _ in 0..<200 { fill.step(0.25) }
        #expect(abs(fill.shown - 0.5) < 0.001)
        #expect(fill.step(0.25) == false)
        snap.stage = .importing
        fill.aim(at: snap)
        for _ in 0..<200 { fill.step(0.25) }
        #expect(fill.shown == 1)
        fill.clear()
        #expect(fill.shown == 0)
    }

    @Test func theSheetListsTheTimelineFiguresAndSeasonsAThingReported() {
        var snap = DownloadSnapshot()
        snap.stage = .downloading
        snap.percent = 42
        snap.etaSeconds = 3720
        snap.client = "NZBGet"
        snap.from = .arr(.sonarr)
        snap.library = (4, 10)
        snap.detail.bytes = (420, 1000)
        snap.detail.speed = 5_500_000
        snap.detail.health = 995
        snap.detail.post = NZBGetPost(stage: .unpacking, percent: 30)
        snap.detail.indexer = "NZBgeek"
        snap.detail.notes = ["Disk is full"]
        snap.detail.askedOn = "2026-11-01"
        snap.detail.approvedOn = "2026-11-02"
        snap.seasons = [DownloadSeasonRow(number: 2, stage: .downloading, percent: 42, etaSeconds: 600, have: nil), DownloadSeasonRow(number: 0, stage: .approved, percent: nil, etaSeconds: nil, have: nil)]
        let lines = snap.lines(for: .tv)
        #expect(lines.first == .head("Downloading · 42%"))
        #expect(lines.contains(.soft("1 h 2 min left · via NZBGet · 4 of 10 in the library")))
        #expect(lines.contains(.row(label: "Speed", value: "5.5 MB/s")))
        #expect(lines.contains(.row(label: "Size", value: "420 B of 1.0 KB")))
        #expect(lines.contains(.row(label: "Health", value: "99%")))
        #expect(lines.contains(.row(label: "Processing", value: "Unpacking 30%")))
        #expect(lines.contains(.warn("Disk is full")))
        #expect(lines.contains(.step(label: "Requested", mark: .done, when: "2026-11-01")))
        #expect(lines.contains(.step(label: "Approved", mark: .done, when: "2026-11-02")))
        #expect(lines.contains(.step(label: "Found", mark: .done, when: nil)))
        #expect(lines.contains(.step(label: "Downloading", mark: .now, when: nil)))
        #expect(lines.contains(.step(label: "Library", mark: .todo, when: nil)))
        #expect(lines.contains(.season(name: "Season 2", value: "Downloading 42% · 10 min left")))
        #expect(lines.contains(.season(name: "Specials", value: "Approved")))
        #expect(lines.last == .soft("Live from Sonarr"))
    }

    @Test func aProblemMarksItsStepBadAndAQuietApprovalSaysSearchingOrWaiting() {
        var failed = DownloadSnapshot()
        failed.stage = .failed
        #expect(failed.lines(for: .movie).contains(.step(label: "Downloading", mark: .bad, when: nil)))

        var idle = DownloadSnapshot()
        idle.stage = .approved
        idle.detail.idle = .waitingForRelease
        idle.detail.lastSearch = "2026-11-20"
        let lines = idle.lines(for: .movie)
        #expect(lines.contains(.soft("Waiting for a release")) && lines.contains(.row(label: "Last search", value: "2026-11-20")))
        idle.detail.idle = .searching
        #expect(idle.lines(for: .movie).contains(.soft("Searching")))

        var asked = DownloadSnapshot()
        asked.stage = .requested
        #expect(asked.lines(for: .movie).first == .head("Waiting for approval"))
        #expect(DownloadSnapshot().lines(for: .movie).isEmpty)
        var done = DownloadSnapshot()
        done.stage = .available
        #expect(done.lines(for: .movie).first == .section("Timeline"))
    }

    // MARK: Client

    static func client(_ kind: ArrKind, _ answer: @escaping @Sendable (PlexRequest) -> PlexHTTPResponse) -> (ArrClient, FakeTransport) {
        ArrTests.client(kind, answer)
    }

    @Test func radarrIsAskedForTheMovieThenItsQueueByTheAppsOwnId() async throws {
        let (client, transport) = Self.client(.radarr) { request in
            switch request.url.path {
            case "/base/api/v3/movie": json([["id": 9, "tmdbId": 438_631, "hasFile": false]])
            case "/base/api/v3/queue/details":
                json([Self.record(extra: ["movieId": 9]), Self.record(id: "OTHER", extra: ["movieId": 10])])
            default: json([:], status: 404)
            }
        }
        let held = try #require(try await client.held(tmdbID: 438_631))
        let queue = try await client.queue(titleID: held.id)
        #expect(queue.map(\.id) == ["D1"])
        let lookup = try #require(await transport.requests(to: "/base/api/v3/movie").first)
        #expect(lookup.url.query("tmdbId") == "438631" && lookup.headers["X-Api-Key"] == ArrTests.key)
        #expect(try #require(await transport.requests(to: "/base/api/v3/queue/details").first).url.query("movieId") == "9")
    }

    @Test func sonarrIsAskedByTvdbIdAndItsQueueIncludesEpisodes() async throws {
        let (client, transport) = Self.client(.sonarr) { request in
            request.url.path.hasSuffix("/series") ? json([["id": 4, "tvdbId": 77]]) : json(["records": [Self.record(season: 1, extra: ["seriesId": 4])]])
        }
        let held = try #require(try await client.held(tmdbID: 90_000, tvdbID: 77))
        #expect(try await client.queue(titleID: held.id).first?.seasons == [1])
        let queue = try #require(await transport.requests(to: "/base/api/v3/queue/details").first)
        #expect(queue.url.query("seriesId") == "4" && queue.url.query("includeEpisode") == "true")
        await #expect(throws: ArrError.self) { try await client.held(tmdbID: 90_000) }
    }

    @Test func theWholeQueueIsSummedPerTitleAndLosesItsPercentWhenClipped() async throws {
        @Sendable func rows(total: Int) -> PlexHTTPResponse {
            json(["totalRecords": total, "records": [
                Self.record(size: 1000, left: 500, extra: ["movie": ["tmdbId": 11]]),
                Self.record(size: 1000, left: 0, id: "B", extra: ["movie": ["tmdbId": 12]]),
                Self.record(id: "C", extra: ["movie": [:]]),
            ]])
        }
        let (whole, transport) = Self.client(.radarr) { _ in rows(total: 3) }
        let titles = try await whole.liveTitles()
        #expect(titles.map(\.tmdbID) == [11, 12])
        #expect(titles[0].sum.percent == 50 && titles[1].sum.stage == .finishing)
        let request = try #require(await transport.requests(to: "/base/api/v3/queue").first)
        #expect(request.url.query("pageSize") == "100" && request.url.query("includeMovie") == "true")

        let (clipped, _) = Self.client(.radarr) { _ in rows(total: 250) }
        let cut = try await clipped.liveTitles()
        #expect(cut[0].sum.percent == nil && cut[0].sum.etaSeconds == nil)
    }

    @Test func seerrsTitleAnswerFeedsTheWatchAndAFailureMapsToARetryOrARefusal() async throws {
        let transport = FakeTransport { _, _ in json(["mediaInfo": ["status": 5]]) }
        let seerr = SeerrClient(config: SeerrConfig(address: URL(string: "https://seerr.example.net")!, auth: .apiKey(String(repeating: "k", count: 20))), transport: transport)
        #expect(try await seerr.progress(.movie, tmdbID: 7).media == .available)
        #expect(DownloadFail(ArrError.badKey) == .refused && DownloadFail(NZBGetError.refused) == .refused)
        #expect(DownloadFail(ArrError.unreachable) == .failed && DownloadFail(SeerrError.timedOut) == .failed)
    }
}
