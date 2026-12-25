import Foundation
import Testing
@testable import MarqueeCore

struct PlexTVTests {
    let expiry = Date(timeIntervalSince1970: 2_000_000_000)

    func plexTV(_ transport: FakeTransport) -> PlexTV {
        PlexTV(http: PlexHTTPClient(identity: testIdentity, transport: transport, retryDelay: .zero))
    }

    @Test func signInReturnsTheTokenOnceTheCodeIsApproved() async throws {
        let transport = FakeTransport { request, earlier in
            let polls = earlier.filter { $0.url.path == "/api/v2/pins/42" }.count
            var pin: [String: Any] = ["id": 42, "code": "abcd"]
            if polls >= 2 { pin["authToken"] = "account-token" }
            return json(pin)
        }
        let tv = plexTV(transport)
        let pin = PlexPIN(id: 42, code: "abcd", expiresAt: expiry)

        let token = try await tv.waitForToken(pin, now: { Date(timeIntervalSince1970: 0) }, sleep: { _ in })

        #expect(token == "account-token")
        #expect(await transport.requests(to: "/api/v2/pins/42").count == 3)
    }

    @Test func signInStopsWhenTheCodeExpires() async throws {
        let transport = FakeTransport { request, _ in
            request.url.path.hasSuffix("/7")
                ? json(["id": 7, "code": "gone"], status: 404)
                : json(["id": 42, "code": "abcd", "expiresAt": "2033-05-18T03:33:20Z"])
        }
        let tv = plexTV(transport)

        await #expect(throws: PlexError.pinExpired) {
            try await tv.waitForToken(PlexPIN(id: 42, code: "abcd"), now: { expiry }, sleep: { _ in })
        }
        await #expect(throws: PlexError.pinExpired) {
            try await tv.waitForToken(PlexPIN(id: 7, code: "gone"), sleep: { _ in })
        }
    }

    @Test func authURLCarriesClientCodeAndProduct() throws {
        let tv = plexTV(FakeTransport { _, _ in json([String: Any]()) })
        let url = tv.authURL(for: PlexPIN(id: 1, code: "abc123"))
        let fragment = try #require(url.absoluteString.split(separator: "#", maxSplits: 1).last)
        let items = try #require(URLComponents(string: String(fragment))?.queryItems)
        let values = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })

        #expect(url.absoluteString.hasPrefix("https://app.plex.tv/auth#?"))
        #expect(values["clientID"] == "client-1")
        #expect(values["code"] == "abc123")
        #expect(values["context[device][product]"] == "Marquee")
    }

    @Test func homeUsersDecodeFromEitherShape() async throws {
        let user: [String: Any] = ["id": 9, "uuid": "u9", "title": "Kid", "protected": "1", "restricted": true]
        let wrappedBody = json(["users": [user]]), bareBody = json([user])
        let wrapped = plexTV(FakeTransport { _, _ in wrappedBody })
        let bare = plexTV(FakeTransport { _, _ in bareBody })

        let fromWrapped = try await wrapped.homeUsers()
        let fromBare = try await bare.homeUsers()

        #expect(fromWrapped == fromBare)
        #expect(fromWrapped.first?.isProtected == true && fromWrapped.first?.isRestricted == true)
    }

    @Test func homeUsersListTheOwnerFirstAndGuestLast() async throws {
        let body = json([
            ["id": 1, "title": "Guest", "guest": true], ["id": 2, "title": "Zed"], ["id": 3, "title": "Owner", "admin": true],
            ["id": 4, "title": "Amy"],
        ])
        let users = try await plexTV(FakeTransport { _, _ in body }).homeUsers()
        #expect(users.map(\.title) == ["Owner", "Zed", "Amy", "Guest"])
    }

    @Test func accountReadsTheSignedInUser() async throws {
        let body = json(["id": 1, "uuid": "u1", "username": "owner", "title": "Owner", "homeAdmin": true, "protected": false])
        let transport = FakeTransport { _, _ in body }

        let user = try await plexTV(transport).account()

        #expect(user.uuid == "u1" && user.title == "Owner" && user.isAdmin && !user.isProtected)
        #expect(await transport.requests(to: "/api/v2/user").count == 1)
    }

    @Test func serversIncludeSharedOnesAfterOwnAndHome() async throws {
        func server(_ id: String, owned: Bool, home: Bool) -> [String: Any] {
            ["provides": "server", "clientIdentifier": id, "owned": owned, "home": home, "connections": [[String: Any]]()]
        }
        let body = json([
            server("friend", owned: false, home: false), server("home", owned: false, home: true),
            ["provides": "player", "clientIdentifier": "phone"], server("own", owned: true, home: false),
        ])

        let servers = try await plexTV(FakeTransport { _, _ in body }).servers()

        #expect(servers.map(\.id) == ["own", "home", "friend"])
    }

    @Test func serverThatPlexListsAsAControllerStillOpensItsLibrary() async throws {
        let entry: [String: Any] = ["product": "Plex Media Server", "provides": "controller", "owned": true,
                                    "clientIdentifier": "machine", "accessToken": "library-key",
                                    "connections": [["uri": "https://home.example:32400", "local": false]]]
        let directory = json([entry, ["product": "Plex for iOS", "provides": "controller", "clientIdentifier": "phone"]])
        let transport = FakeTransport { request, _ in
            switch (request.url.host, request.url.path) {
            case ("clients.plex.tv", "/api/v2/resources"): return directory
            case ("home.example", "/identity"): return json(["MediaContainer": ["machineIdentifier": "machine"]])
            case ("home.example", "/library/sections") where request.headers[PlexHeader.token] == "library-key":
                return json(["MediaContainer": ["Directory": [["key": "1", "title": "Movies", "type": "movie"]]]])
            default: return json([], status: 403)
            }
        }
        let found = try await plexTV(transport).servers()
        #expect(found.map(\.id) == ["machine"])
        let library = PlexLibrary(server: try #require(found.first), identity: testIdentity, transport: transport)
        #expect(try await library.sections().map(\.title) == ["Movies"])
    }

    @Test func freshSignInDiscoversServerWithTheNewCredential() async throws {
        let transport = FakeTransport { request, _ in
            switch (request.url.host, request.url.path) {
            case ("plex.tv", "/api/v2/pins"):
                return json(["id": 17, "code": "approved"])
            case ("plex.tv", "/api/v2/pins/17"):
                return json(["id": 17, "code": "approved", "authToken": "new-account-token"])
            case ("clients.plex.tv", "/api/v2/resources") where request.headers[PlexHeader.token] == "new-account-token":
                return json([["provides": "server", "clientIdentifier": "library"]])
            default:
                return json([], status: 404)
            }
        }
        let tv = plexTV(transport)
        let pin = try await tv.createPIN()
        let token = try await tv.waitForToken(pin)
        await tv.http.setToken(token)
        #expect(try await tv.servers().map(\.id) == ["library"])
    }

    #if canImport(Darwin) || canImport(FoundationXML)
    @Test func emptyDirectoryRecoversOnlyServersSharedWithThisToken() async throws {
        let xml = """
        <MediaContainer><Device name="TV" clientIdentifier="tv" provides="player"/>
        <Device name="Shared" clientIdentifier="pms" provides="server" accessToken="server-token" sourceTitle="Owner">
        <Connection uri="https://pms.example:32400" local="1"/></Device></MediaContainer>
        """
        let transport = FakeTransport { request, _ in
            if request.url.path == "/api/v2/resources" { return json([] as [String]) }
            guard request.url.host == "plex.tv", request.url.path == "/api/resources",
                  request.headers[PlexHeader.token] == "profile-token", request.restrictToOrigin else { return json([], status: 401) }
            return PlexHTTPResponse(status: 200, body: Data(xml.utf8))
        }
        let tv = plexTV(transport)
        await tv.http.setToken("profile-token")
        let servers = try await tv.servers()
        #expect(servers.map(\.id) == ["pms"])
        #expect(servers.first?.accessToken == "server-token")
        #expect(servers.first?.ownerName == "Owner")
        #expect(servers.first?.connections.first?.uri.absoluteString == "https://pms.example:32400")
    }

    @Test func directoryRefusalNeverBecomesAnEmptyServerList() async throws {
        let denied = FakeTransport { _, _ in json([], status: 401) }
        let tv = plexTV(denied)
        await #expect(throws: PlexError.unauthorized) { try await tv.servers() }
        #expect(await denied.requests(to: "/api/resources").isEmpty)
        let malformed = plexTV(FakeTransport { request, _ in
            request.url.path == "/api/v2/resources" ? json([] as [String]) : PlexHTTPResponse(status: 200, body: Data("<html/>".utf8))
        })
        await #expect(throws: PlexError.decoding("invalid Plex server directory")) { try await malformed.servers() }
    }
    #endif

    @Test func homeUserSurvivesEncoding() throws {
        let kid = try decode(PlexHomeUser.self, ["id": 9, "uuid": "u9", "title": "Kid", "thumb": "https://plex.tv/a.png", "protected": "1", "restricted": true])

        let copy = try JSONDecoder().decode(PlexHomeUser.self, from: JSONEncoder().encode(kid))

        #expect(copy == kid)
    }

    @Test func wrongProfilePINIsReportedAsSuch() async throws {
        let transport = FakeTransport { request, _ in
            request.url.query("pin") == "1234"
                ? json(["authToken": "kid-token"], status: 201)
                : json(["errors": [["code": 1041, "message": "Invalid PIN"]]], status: 403)
        }
        let tv = plexTV(transport)
        let kid = try decode(PlexHomeUser.self, ["id": 9, "uuid": "u9", "title": "Kid", "protected": true])

        #expect(try await tv.switchHomeUser(kid, pin: "1234") == "kid-token")
        await #expect(throws: PlexError.profilePINRejected) {
            try await tv.switchHomeUser(kid, pin: "0000")
        }
        let request = try #require(await transport.requests.first)
        #expect(request.method == .post && request.url.path == "/api/v2/home/users/u9/switch")
    }
}
