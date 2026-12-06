import Foundation
import Testing
@testable import MarqueeCore

struct NZBGetTests {
    static let login = BasicLogin(address: URL(string: "https://nzb.example.net/base")!, username: "viewer", password: "pw")

    static func group(
        _ id: Int, drone: String? = nil, size: Int64 = 4_000_000_000, left: Int64? = nil, paused: Int64 = 0,
        active: Int = 0, status: String = "QUEUED", post: Int? = nil, health: Int? = nil
    ) -> [String: Any] {
        let left = left ?? size
        var out: [String: Any] = [
            "NZBID": id, "FileSizeLo": size & 0xFFFF_FFFF, "FileSizeHi": size >> 32, "RemainingSizeLo": left & 0xFFFF_FFFF,
            "RemainingSizeHi": left >> 32, "PausedSizeLo": paused, "PausedSizeHi": 0, "ActiveDownloads": active, "Status": status,
        ]
        if let drone { out["Parameters"] = [["Name": "*Unpack:", "Value": "yes"], ["Name": "drone", "Value": drone]] }
        if let post { out["PostStageProgress"] = post }
        if let health { out["Health"] = health }
        return out
    }

    static func client(
        groups: [[String: Any]], status: [String: Any]? = ["DownloadRateLo": 2_000_000, "DownloadRateHi": 0, "DownloadPaused": false],
        login: BasicLogin = login
    ) -> (NZBGetClient, FakeTransport) {
        let list = json(["result": groups])
        let state = status.map { json(["result": $0]) } ?? json([:], status: 500)
        let transport = FakeTransport { request, _ in
            let method = (try? JSONSerialization.jsonObject(with: request.body ?? Data()) as? [String: Any])?["method"] as? String
            switch method {
            case "listgroups": return list
            case "status": return state
            case "version": return json(["result": "24.3"])
            default: return json([:], status: 404)
            }
        }
        return (NZBGetClient(login: login, transport: transport), transport)
    }

    @Test func sizesJoinTheirTwoHalvesAndTheDroneParameterIsTheId() async throws {
        let (client, _) = Self.client(groups: [Self.group(7, drone: "ABC123", size: 6_000_000_000, left: 3_000_000_000, active: 1)])
        let view = try await client.view(["ABC123"])
        let reading = try #require(view.reading("ABC123"))
        #expect(reading.size == 6_000_000_000 && reading.left == 3_000_000_000)
        #expect(reading.phase == .downloading)
        #expect(reading.speed == 2_000_000 && reading.etaSeconds == 1500)
        #expect(view.reading("7") == nil)
    }

    @Test func withoutTheParameterTheQueueNumberIsTheId() async throws {
        let (client, _) = Self.client(groups: [Self.group(7, active: 1)])
        #expect(try await client.view(["7"]).reading("7") != nil)
    }

    @Test func aDownloadWithNothingFetchingIsQueuedAndHeldBackBytesAreNotLeft() async throws {
        let (client, _) = Self.client(groups: [
            Self.group(1, size: 1000, left: 1000, active: 0),
            Self.group(2, size: 1000, left: 600, paused: 100, active: 1),
            Self.group(3, size: 1000, left: 1000, paused: 1000, active: 0),
        ])
        let view = try await client.view(["1", "2", "3"])
        #expect(view.reading("1")?.phase == .queued)
        #expect(view.reading("2")?.left == 500)
        #expect(view.reading("3")?.phase == .paused)
        #expect(view.reading("3")?.left == 1000)
    }

    @Test func aPausedServerPausesEveryDownload() async throws {
        let (client, _) = Self.client(groups: [Self.group(1, active: 1)], status: ["DownloadPaused": true, "DownloadRate": 0])
        #expect(try await client.view(["1"]).reading("1")?.phase == .paused)
    }

    @Test func speedAndTimeLeftAreGivenOnlyWhileOneDownloadIsFetching() async throws {
        let (two, _) = Self.client(groups: [Self.group(1, active: 1), Self.group(2, active: 1)])
        let reading = try #require(try await two.view(["1", "2"]).reading("1"))
        #expect(reading.speed == nil && reading.etaSeconds == nil)

        let (noStatus, _) = Self.client(groups: [Self.group(1, active: 1)], status: nil)
        let slow = try #require(try await noStatus.view(["1"]).reading("1"))
        #expect(slow.speed == nil && slow.phase == .downloading)
    }

    @Test func postProcessingShowsItsStepAndPercentAndHealthIsCapped() async throws {
        let (client, _) = Self.client(groups: [
            Self.group(1, size: 1000, left: 0, status: "UNPACKING", post: 455, health: 1200),
            Self.group(2, size: 1000, left: 0, status: "PP_QUEUED", post: 300),
            Self.group(3, size: 1000, left: 0, status: "VERIFYING_REPAIRED", post: 5000),
        ])
        let view = try await client.view(["1", "2", "3"])
        #expect(view.reading("1")?.post == NZBGetPost(stage: .unpacking, percent: 45))
        #expect(view.reading("1")?.health == 1000)
        #expect(view.reading("2")?.post == NZBGetPost(stage: .waiting, percent: nil))
        #expect(view.reading("3")?.post?.percent == 100)
    }

    @Test func aGroupWithoutSizesOrWithZeroSizeGivesNoReading() async throws {
        let (client, _) = Self.client(groups: [["NZBID": 1], Self.group(2, size: 0, left: 0)])
        let view = try await client.view(["1", "2"])
        #expect(view.reading("1") == nil && view.reading("2") == nil)
    }

    @Test func theLoginRidesAsBasicOnAPostToJsonrpc() async throws {
        let (client, transport) = Self.client(groups: [])
        #expect(try await client.test() == "24.3")
        let request = try #require(await transport.requests(to: "/base/jsonrpc").first)
        #expect(request.method == .post)
        #expect(request.headers["Authorization"] == "Basic " + Data("viewer:pw".utf8).base64EncodedString())
        #expect(request.restrictToOrigin)
        #expect(await transport.requests.count == 2)
    }

    @Test func noLoginSendsNoAuthorization() async throws {
        let (client, transport) = Self.client(groups: [], login: BasicLogin(address: Self.login.address))
        _ = try await client.test()
        #expect(await transport.requests.first?.headers["Authorization"] == nil)
    }

    @Test func answersAreSortedIntoRefusedFailedAndNotNZBGet() async throws {
        func fail(_ response: PlexHTTPResponse) async -> NZBGetError? {
            let client = NZBGetClient(login: Self.login, transport: FakeTransport { _, _ in response })
            return await #expect(throws: NZBGetError.self) { try await client.test() }
        }
        #expect(await fail(json([:], status: 401)) == .refused)
        #expect(await fail(json([:], status: 500)) == .failed)
        #expect(await fail(json([:], status: 404)) == .notNZBGet)
        #expect(await fail(json(["error": ["code": 403]])) == .refused)
        #expect(await fail(json(["error": ["code": 1]])) == .failed)
        #expect(await fail(json(["unrelated": true])) == .notNZBGet)
        #expect(await fail(PlexHTTPResponse(status: 200, body: Data("<html>".utf8))) == .notNZBGet)
    }

    @Test func aDroppedConnectionIsUnreachableAndASlowOneTimedOut() async throws {
        let down = NZBGetClient(login: Self.login, transport: FakeTransport { _, _ in throw NetworkFailure.cannotConnect })
        await #expect(throws: NZBGetError.unreachable) { try await down.test() }
        let slow = NZBGetClient(login: Self.login, transport: FakeTransport { _, _ in throw NetworkFailure.timedOut })
        await #expect(throws: NZBGetError.timedOut) { try await slow.test() }
    }

    @Test func historyNamesHowADownloadEnded() async throws {
        let transport = FakeTransport { _, _ in
            json(["result": [
                ["NZBID": 4, "Name": "Dune", "Status": "SUCCESS/ALL", "FileSizeLo": 100, "FileSizeHi": 0, "Parameters": [["Name": "drone", "Value": "D1"]]],
                ["NZBID": 5, "Name": "Other", "Status": "FAILURE/HEALTH", "FileSizeLo": 1, "FileSizeHi": 0],
            ]])
        }
        let entries = try await NZBGetClient(login: Self.login, transport: transport).history(["D1", "5"])
        #expect(entries.map(\.outcome) == [.success, .failure])
        #expect(entries.map(\.id) == ["D1", "5"])
    }

    @Test func theLoginIsHeldToWhatBasicAuthCanCarry() {
        #expect((try? BasicLogin.parse(address: " https://nzb.example.net:6789 ", username: " viewer ", password: " a b:c ").get())?.username == "viewer")
        #expect(BasicLogin.parse(address: "http://192.168.1.5:6789").isSuccess)
        #expect(BasicLogin.parse(address: "http://nzb.example.net") == .failure(.plaintext))
        #expect(BasicLogin.parse(address: "nzb.example.net") == .failure(.scheme))
        #expect(BasicLogin.parse(address: "https://nzb.example.net", username: "a:b") == .failure(.username))
        #expect(BasicLogin.parse(address: "https://nzb.example.net", username: "tab\tname") == .failure(.username))
        #expect(BasicLogin.parse(address: "https://nzb.example.net", password: "line\nbreak") == .failure(.password))
        #expect(BasicLogin.parse(address: "https://nzb.example.net", password: String(repeating: "x", count: 129)) == .failure(.password))
    }
}

private extension Result {
    var isSuccess: Bool { if case .success = self { true } else { false } }
}
