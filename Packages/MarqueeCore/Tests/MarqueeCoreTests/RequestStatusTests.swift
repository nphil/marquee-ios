import Foundation
import Testing
@testable import MarqueeCore

private let movie = RequestSubject(kind: .movie, tmdbID: 1)
private let now = Date(timeIntervalSince1970: 1_790_000_000) // 2026

private func media(_ status: SeerrMediaStatus = .processing, request: SeerrRequestStatus = .approved) -> SeerrMedia {
    SeerrMedia(status: status, requests: [SeerrRequest(id: 1, status: request, kind: .movie)])
}

private func holding(complete: Bool = false, released: Bool = true, lastSearch: Date? = nil) -> ArrHolding {
    ArrHolding(id: 7, complete: complete, released: released, releaseDate: now, lastSearch: lastSearch)
}

private func resolve(_ media: SeerrMedia?, _ facts: ArrFacts, releaseDate: String? = nil, running: [String: NZBGetClient.Running] = [:]) -> RequestStatus {
    RequestStatus.resolve(movie, media: media, releaseDate: releaseDate, facts: facts, running: running, today: now)
}

private func item(_ fields: [String: Any]) throws -> ArrQueueItem {
    try decode(ArrQueueItem.self, fields)
}

private actor Sleeps {
    private(set) var durations: [Duration] = []
    func record(_ duration: Duration) -> Int {
        durations.append(duration)
        return durations.count
    }
}

struct RequestStatusTests {
    @Test func aDownloadShowsOnlyWhatTheQueueSays() throws {
        let entry = try item(["size": 1000.0, "sizeleft": 334.0, "timeleft": "1.02:00:30", "status": "downloading", "downloadId": "n1",
                              "quality": ["quality": ["name": "Bluray-1080p"]]])
        guard case .downloading(let progress) = resolve(media(), .held(holding(), queue: [entry]), running: ["n1": .init(bytesPerSecond: 5000, health: 98)]) else {
            Issue.record("not downloading")
            return
        }
        #expect(progress.percent == 66)
        #expect(progress.bytesLeft == 334)
        #expect(progress.secondsLeft == 93630)
        #expect(progress.bytesPerSecond == 5000)
        #expect(progress.health == 98)
        #expect(progress.quality == "Bluray-1080p")

        let unsized = try item(["status": "queued"])
        #expect(resolve(media(), .held(holding(), queue: [unsized])) == .downloading(DownloadProgress(phase: .queued)))
    }

    @Test func aBlockedImportNeedsAttentionWithTheAppsReason() throws {
        let entry = try item([
            "size": 10.0, "sizeleft": 0.0, "status": "completed", "trackedDownloadStatus": "warning",
            "trackedDownloadState": "importPending", "statusMessages": [["title": "f.mkv", "messages": ["No audio tracks"]]],
        ])
        #expect(resolve(media(), .held(holding(), queue: [entry])) == .needsAttention(app: .radarr, reason: "No audio tracks"))
    }

    @Test func nothingQueuedSaysWhyItIsWaiting() {
        #expect(resolve(media(), .held(holding(released: false), queue: [])) == .waitingForRelease(now))
        #expect(resolve(media(), .held(holding(lastSearch: now), queue: [])) == .searching(lastSearch: now))
        #expect(resolve(media(), .held(holding(), queue: [])) == .requested)
        #expect(resolve(media(.pending, request: .pending), .notHeld) == .awaitingApproval)
        #expect(resolve(media(.unknown, request: .declined), .notHeld) == .declined)
        #expect(resolve(media(), .unknown, releaseDate: "2027-05-01").title == "Waiting for a release")
        #expect(resolve(nil, .unknown) == .notRequested)
        #expect(resolve(media(.available), .held(holding(), queue: [])) == .available)
    }

    @Test func theStepsMarkWhatIsBehindAndWhatStopped() {
        let unpacking = RequestStatus.downloading(DownloadProgress(phase: .finishing)).steps()
        #expect(unpacking.map(\.kind) == [.requested, .found, .downloaded, .unpacked, .inLibrary])
        #expect(unpacking.map(\.state) == [.done, .done, .done, .now, .ahead])
        let blocked = RequestStatus.needsAttention(app: .radarr, reason: "No files")
        #expect(blocked.steps(isImport: true).map(\.state) == [.done, .done, .done, .failed])
        #expect(blocked.steps().map(\.state) == [.done, .done, .failed, .ahead])
        #expect(RequestStatus.waitingForRelease(nil).steps().first { $0.state == .now }?.kind == .released)
        #expect(RequestStatus.declined.steps().isEmpty)
    }

    @Test func pollsSlowlyWhenIdleAndQuicklyWhileDownloadingAndTellsWhenAvailable() async throws {
        let step = Sleeps()
        let transport = FakeTransport { request, earlier in
            switch request.url.path {
            case "/api/v1/movie/1":
                let checks = earlier.count { $0.url.path == "/api/v1/movie/1" }
                return json(["id": 1, "title": "Film", "mediaInfo": ["status": checks < 2 ? 3 : 5, "requests": [["id": 1, "status": 2]]]])
            case "/api/v3/movie":
                return json([["id": 7, "hasFile": false, "isAvailable": true]])
            case "/api/v3/queue/details":
                let checks = earlier.count { $0.url.path == "/api/v3/queue/details" }
                return json(checks == 0 ? [] : [["movieId": 7, "size": 100, "sizeleft": 50, "downloadId": "n1"] as [String: Any]])
            default:
                let asked = String(decoding: request.body ?? Data(), as: UTF8.self)
                return asked.contains("listgroups")
                    ? json(["result": [["NZBID": 3, "Status": "DOWNLOADING", "Parameters": [["Name": "drone", "Value": "n1"]]]]])
                    : json(["result": ["DownloadRate": 900]])
            }
        }
        let monitor = RequestMonitor(
            seerr: SeerrClient(config: SeerrConfig(address: URL(string: "http://seerr.test")!, auth: .apiKey("k")), transport: transport),
            radarr: ArrClient(kind: .radarr, config: ArrConfig(address: URL(string: "http://radarr.test")!, apiKey: "k"), transport: transport),
            nzbget: NZBGetClient(config: NZBGetConfig(address: URL(string: "http://nzb.test")!, username: "u", password: "p"), transport: transport),
            sleep: { if await step.record($0) == 3 { throw CancellationError() } })
        let available = await monitor.becameAvailable()

        var statuses: [RequestStatus] = []
        for await reports in monitor.updates(for: [movie]) { statuses += reports.map(\.status) }

        #expect(statuses.last == .available)
        #expect(await step.durations == [.seconds(60), .seconds(10), .seconds(60)])
        #expect(await available.first { _ in true } == movie)
    }

    @Test func anotherCopyTakesTheBlockedOneOffTheQueueForGood() async throws {
        let transport = FakeTransport { request, _ in
            switch request.url.path {
            case "/api/v3/movie": json([["id": 7, "hasFile": false]])
            case "/api/v3/queue/details":
                json([["id": 4, "movieId": 7, "size": 10.0, "sizeleft": 0.0, "trackedDownloadStatus": "warning",
                       "trackedDownloadState": "importBlocked", "errorMessage": "No files"]])
            case "/api/v3/queue/4": json([:])
            default: json(["id": 1, "title": "Film", "mediaInfo": ["status": 3, "requests": [["id": 1, "status": 2]]]])
            }
        }
        let monitor = RequestMonitor(
            seerr: SeerrClient(config: SeerrConfig(address: URL(string: "http://seerr.test")!, auth: .apiKey("k")), transport: transport),
            radarr: ArrClient(kind: .radarr, config: ArrConfig(address: URL(string: "http://radarr.test")!, apiKey: "k"), transport: transport))
        let report = try #require(await monitor.check([movie]).first)
        #expect(report.problem?.isImport == true)
        try await monitor.lookForAnotherCopy(of: report)
        let sent = try #require(await transport.requests.last)
        #expect(sent.method == .delete)
        #expect(sent.url.query?.contains("blocklist=true") == true)
        #expect(sent.url.query?.contains("skipRedownload=false") == true)
    }

    @Test func servicesThatAreNotSetUpGetNothing() async {
        let transport = FakeTransport { _, _ in json(["id": 1, "title": "Film", "mediaInfo": ["status": 3, "requests": [["id": 1, "status": 2]]]]) }
        let monitor = RequestMonitor(
            seerr: SeerrClient(config: SeerrConfig(address: URL(string: "http://seerr.test")!, auth: .apiKey("k")), transport: transport))
        #expect(await monitor.check([movie]).map(\.status) == [.requested])
        #expect(await transport.requests.map(\.url.host) == ["seerr.test"])
    }
}
