import MarqueeCore
import LumaRemoteCore
import Observation
import SwiftUI
import UIKit

/// The Plex sign-in, the chosen server and the active Home profile (DESIGN §8.0). The account token
/// and the server list live in the Keychain, so a signed-in phone opens straight on its server and
/// checks plex.tv in the background.
@MainActor @Observable
final class AppSession {
    enum State: Equatable {
        case signedOut
        case signingIn
        case choosingServer([PlexServer])
        case ready
        case failed(PlexError)
    }

    private(set) var state: State = .signedOut
    /// The chosen server's library; set while `state` is `.ready`.
    private(set) var library: PlexLibrary?
    /// The active profile: the account itself or the Home profile switched to.
    private(set) var user: PlexHomeUser?
    private(set) var server: PlexServer?
    /// What the chosen server's owner allows and pays for; nothing until the server answers.
    private(set) var serverInfo = PlexServerInfo()
    /// Said on the sign-in screen after Delete All Local Data, until the next sign-in starts.
    private(set) var signedOutNotice: SignedOutNotice?
    /// plex.tv with the active profile's token; set while signed in.
    private(set) var plexTV: PlexTV? {
        didSet { trailers.setAccount(plexTV?.http) }
    }
    /// The account's own servers, its Plex Home's and those friends share.
    private(set) var servers: [PlexServer] = []
    private(set) var homeUsers: [PlexHomeUser] = []
    /// The code to type at plex.tv/link while the code sign-in waits.
    private(set) var linkCode: String?
    /// Counts network changes, so a visible server list knows to check its servers again.
    private(set) var networkChanges = 0
    private(set) var presenceNetworkRevision = 0
    private(set) var presencePath: NetworkPath?
    /// On mobile data, a personal hotspot or Low Data Mode, where Save Data caps video quality.
    private(set) var isMetered = false
    private(set) var place: HomePresence.Verdict = .unknown
    @ObservationIgnored private var presenceGeneration = 0
    @ObservationIgnored private var presence = HomePresence(gracePeriod: 30)
    /// Settings, in a sheet opened from Home's profile button.
    var showsSettings = false
    /// The full-screen player and whatever keeps playing in Picture in Picture.
    let player = PlayerCenter()
    /// Watch-state changes this app made on the server, the player's included, so the screens showing them refetch.
    let changes = LibraryChanges()
    /// The theme tune of the show page on screen.
    let themeMusic = ThemeMusicPlayer()
    /// Which shows are anime, for the track rules; one read per show.
    let anime = AnimeLookup()
    let downloads: DownloadCenter
    /// The profile switcher sheet, opened from the Settings Account row.
    var showsProfileSwitcher = false
    /// The active profile's playback, audio and subtitle settings; every change is saved at once.
    var settings: ProfileSettings {
        get { profileSettings }
        set {
            Diag.changes("profile", from: profileSettings, to: newValue)
            profileSettings = newValue
            storage.profileSettings.save(newValue, profile: settingsProfile)
        }
    }
    /// The active profile's subtitle look and the presets it saved, which the style page changes together.
    var subtitles: SubtitleStyle {
        get { SubtitleStyle(look: profileSettings.subtitleStyle, presets: subtitlePresets) }
        set {
            if newValue.look != profileSettings.subtitleStyle { settings.subtitleStyle = newValue.look }
            guard newValue.presets != subtitlePresets else { return }
            Diag.event(.app, "subtitle.presets", ["count": newValue.presets.all.count])
            subtitlePresets = newValue.presets
            storage.subtitlePresets.save(newValue.presets, profile: settingsProfile)
        }
    }
    /// SpeechDock (DESIGN §8.7 Integrations). A service address is not a viewing preference, so it is
    /// kept per iPhone rather than per profile, like Bazarr's.
    let speechDock: SpeechDockSettings
    private var profileSettings = ProfileSettings()
    private var subtitlePresets = SubtitlePresets()
    /// The profile `profileSettings` was read for and is saved under, so a save and the next read use one key.
    private var settingsProfile = ""
    private var settingsLoaded = false
    /// Bazarr (DESIGN §8.7 Integrations), kept per iPhone.
    let bazarr: BazarrSettings
    /// Radarr and Sonarr (DESIGN §8.7 Integrations), kept per iPhone: where a deleted title is also removed.
    let arr: ArrSettings
    /// HomeLabber's quality map for download sizes (DESIGN §8.7 Integrations), kept per iPhone.
    let homelabber: HomeLabberSettings
    /// M-Ray, who is on screen when paused (DESIGN §8.7 Integrations), kept per iPhone.
    let mray: MRayCenter
    /// Title pages' trailers and the YouTube trailers plugin (DESIGN §8.7 Integrations), kept per iPhone.
    let trailers: TrailerCenter
    /// Seerr (DESIGN §8.7 Integrations, §8.8 Requests), kept per iPhone.
    let seerr: SeerrSettings
    /// NZBGet's download speed and MDBList's scores (DESIGN §8.7 Integrations), kept per iPhone.
    let nzbget: NZBGetSettings
    let mdblist: MDBListSettings
    /// The active profile's marks and history in Discover (DESIGN §8.5).
    let discover: DiscoverCenter
    /// The scores under Discover's posters.
    let scores: ScoreBook
    /// The active profile's requests, followed while a screen shows them.
    let requests = RequestCenter()
    /// The Chromecast plugin (DESIGN §8.7 Integrations), kept per iPhone.
    let cast: CastCenter
    /// The LumaTV remote (DESIGN §8.7 Integrations), kept per iPhone.
    let remote: TVRemote
    /// The XR glasses plugin (DESIGN §8.9), kept per iPhone.
    let glasses: GlassesCenter
    /// Linked phones (DESIGN §8.10), kept per iPhone.
    let link: PhoneLink
    /// Diagnostic Logs (DESIGN §8.12), kept per iPhone.
    let diagnostics: DiagnosticsSettings
    /// Backup & Sync (DESIGN §8.13), kept per iPhone.
    let backup: BackupCenter

    /// Made again by Delete All Local Data, which removes the stored client identifier.
    private(set) var identity: PlexClientIdentity
    let transport: URLSessionTransport
    private let storage: SessionStorage
    /// Home's last content, kept in Caches per server and profile (DESIGN §11); nil in UI tests that do not ask for it.
    let homeSnapshots: SnapshotStore?
    @ObservationIgnored private var signInTask: Task<Void, Never>?
    @ObservationIgnored private let signInBrowser = PlexSignInBrowser()
    /// plex.tv's approval page while a browser sign-in waits, so it can be opened again.
    private(set) var signInPage: URL?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var addressTask: Task<Void, Never>?
    @ObservationIgnored private var networkTask: Task<Void, Never>?
    @ObservationIgnored private var foregroundObserver: (any NSObjectProtocol)?
    @ObservationIgnored private let localNetwork = LocalNetworkAccess()

    init() {
        let storage: SessionStorage = FakePlex.isActive ? .uiTest() : .live()
        self.storage = storage
        identity = Self.identity(defaults: storage.defaults)
        let configuration = URLSessionConfiguration.default
        FakePlex.install(into: configuration)
        transport = URLSessionTransport(session: URLSession(configuration: configuration))
        let downloads = DownloadCenter()
        self.downloads = downloads
        bazarr = BazarrSettings(storage: storage, transport: transport)
        arr = ArrSettings(storage: storage, transport: transport)
        homelabber = HomeLabberSettings(storage: storage, transport: transport, downloads: downloads)
        mray = MRayCenter(
            storage: storage, transport: transport,
            readFile: FakePlex.isActive ? nil : .applicationSupportDirectory.appending(path: "mray-read.json")
        )
        trailers = TrailerCenter(storage: storage, transport: transport)
        seerr = SeerrSettings(storage: storage)
        nzbget = NZBGetSettings(storage: storage, transport: transport)
        mdblist = MDBListSettings(storage: storage, transport: transport)
        discover = DiscoverCenter(storage: storage)
        scores = ScoreBook(inMemory: FakePlex.isActive)
        speechDock = SpeechDockSettings(storage: storage, transport: transport)
        cast = CastCenter(storage: storage)
        remote = TVRemote(storage: storage, inMemory: FakePlex.isActive)
        glasses = GlassesCenter(storage: storage)
        link = PhoneLink(storage: storage, inMemory: FakePlex.isActive)
        diagnostics = DiagnosticsSettings(storage: storage)
        backup = BackupCenter(storage: storage)
        homeSnapshots = Self.snapshotStore()
        requests.session = self
        mdblist.onSwitch = { [scores] in scores.reset() }
        restore()
        watchNetwork()
        watchForeground()
        // The fake server is plain HTTP on the test host; no prompt should cover the UI tests' screens.
        if !FakePlex.isActive { localNetwork.request() }
        ReportCenter.shared.session = self
        backup.start()
    }

    // MARK: Sign-in

    /// Opens plex.tv's approval page and waits for the code to be approved there. The page closes
    /// itself once it is, whether or not plex.tv forwards back to the app.
    func signIn() {
        let tv = beginSignIn()
        signInTask = Task {
            await finishSignIn(tv) {
                let pin = try await tv.createPIN(strong: true)
                // The UI tests' fake plex.tv approves every code, and no browser can run there.
                if FakePlex.isActive { return try await tv.waitForToken(pin) }
                let url = tv.authURL(for: pin)
                self.signInPage = url
                self.signInBrowser.open(url)
                defer {
                    self.signInBrowser.close()
                    self.signInPage = nil
                }
                return try await tv.waitForToken(pin)
            }
        }
    }

    /// Opens plex.tv's approval page again, for someone who closed it before approving.
    func reopenSignInPage() {
        if let signInPage { signInBrowser.open(signInPage) }
    }

    /// The fallback: a 4-character code typed at plex.tv/link on any device.
    func signInWithCode() {
        let tv = beginSignIn()
        signInTask = Task {
            await finishSignIn(tv) {
                let pin = try await tv.createPIN(strong: false)
                self.linkCode = pin.code
                return try await tv.waitForToken(pin)
            }
        }
    }

    func cancelSignIn() {
        signInTask?.cancel()
        signInTask = nil
        linkCode = nil
        state = .signedOut
    }

    /// Checks the kept sign-in again after plex.tv could not be reached.
    func retry() {
        guard let tv = plexTV else {
            state = .signedOut
            return
        }
        state = .signingIn
        refreshTask?.cancel()
        refreshTask = Task { await refreshAccount(tv) }
    }

    /// Whether a failure can be retried with the kept sign-in, rather than needing a new one.
    var canRetry: Bool {
        plexTV != nil && state != .failed(.unauthorized)
    }

    // MARK: Servers

    func choose(_ server: PlexServer) {
        storage.serverID = server.id
        connect(to: server)
    }

    /// Asks plex.tv for the servers again, for the server list's Retry.
    func reloadServers() async {
        guard let tv = plexTV else { return }
        do {
            let found = try await tv.servers()
            guard !Task.isCancelled, plexTV?.http === tv.http else { return }
            storage.servers = found
            servers = found
            if case .choosingServer = state { show(found) }
        } catch PlexError.unauthorized {
            guard plexTV?.http === tv.http else { return }
            state = .failed(.unauthorized)
        } catch is CancellationError {
            return
        } catch {
            guard plexTV?.http === tv.http else { return }
            if servers.isEmpty { state = .failed(error as? PlexError ?? .unreachable(.other)) }
        }
    }

    /// A fresh connection to `server` that probes its addresses, for the server list's connection labels.
    func probe(_ server: PlexServer) -> PlexServerConnection {
        PlexServerConnection(server: server, identity: identity, transport: transport)
    }

    // MARK: Home snapshot

    /// Whose Home snapshot this is: the chosen server as the active profile sees it. Nothing before a server is chosen.
    var snapshotScope: SnapshotScope? {
        server.map { SnapshotScope(server: $0.id, profile: user?.uuid ?? "") }
    }

    /// Home's snapshot for the current scope in `mode`; nil without a store or a server.
    func homeSnapshot(_ mode: ResponseSnapshot.Mode) -> ResponseSnapshot? {
        guard let homeSnapshots, let snapshotScope else { return nil }
        return ResponseSnapshot(store: homeSnapshots, scope: snapshotScope, mode: mode)
    }

    /// UI tests share one app container, so a snapshot exists only for a test that launches with
    /// `-marquee.uitest.homeSnapshot YES`; `-marquee.uitest.homeSnapshotReset YES` starts it empty.
    private static func snapshotStore() -> SnapshotStore? {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let store = SnapshotStore(directory: caches.appending(path: "HomeSnapshots", directoryHint: .isDirectory))
        guard FakePlex.isActive else { return store }
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: "marquee.uitest.homeSnapshot") else { return nil }
        if defaults.bool(forKey: "marquee.uitest.homeSnapshotReset") { store.removeAll() }
        return store
    }

    // MARK: Profiles

    /// Switches to a Home profile. Throws `PlexError.profilePINRejected` for a wrong PIN. The chosen
    /// server stays when the profile can use it.
    func switchUser(_ profile: PlexHomeUser, pin: String?) async throws {
        guard let tv = plexTV else { return }
        let token = try await tv.switchHomeUser(profile, pin: pin)
        player.stopAll(.sessionEnded)
        let profileTV = makePlexTV(token: token)
        let found = try await profileTV.servers()
        storage.accountToken = token
        storage.servers = found
        plexTV = profileTV
        servers = found
        homeSnapshots?.remove(profile: user?.uuid ?? "")
        setUser(profile)
        if let id = server?.id, let same = found.first(where: { $0.id == id }) {
            connect(to: same)
        } else if found.count == 1, let only = found.first {
            choose(only)
        } else {
            library = nil
            server = nil
            downloads.connect(library: nil, scope: nil)
            state = .choosingServer(found)
        }
    }

    /// Forgets the sign-in: the token and the server list leave the Keychain. Settings and themes stay.
    func signOut() {
        for task in [signInTask, refreshTask, addressTask] { task?.cancel() }
        showsProfileSwitcher = false
        showsSettings = false
        player.stopAll(.sessionEnded)
        storage.clearSignIn()
        backup.setAccount(nil)
        plexTV = nil
        library = nil
        server = nil
        serverInfo = PlexServerInfo()
        servers = []
        homeUsers = []
        linkCode = nil
        setUser(nil)
        homeSnapshots?.removeAll()
        downloads.connect(library: nil, scope: nil)
        state = .signedOut
    }

    /// Deleting a title from the server: the owner's own server, with "Allow media deletion" on in its
    /// settings, from the owner's profile. Anyone else gets 401 or 403.
    var canDeleteMedia: Bool {
        serverInfo.allowsMediaDeletion && server?.isOwned == true && isOwnerProfile
    }

    /// The signed-in account, or in a Plex Home its admin profile. An account without a Home may report
    /// itself as no admin.
    private var isOwnerProfile: Bool {
        guard let user else { return true }
        return user.isAdmin || !(homeUsers.contains(where: \.isAdmin) || user.isRestricted || user.isGuest)
    }

    struct SignedOutNotice: Equatable {
        var title: String
        var detail: String?
    }

    /// Signs out and removes everything the app keeps on the iPhone: the Keychain items, every saved
    /// preference (the client identifier among them, so the next sign-in is a new device), cached
    /// artwork, the guide cache and URL caches. Themes are reset by the caller, which owns them.
    func deleteAllLocalData() async {
        signOut()
        mray.eraseAll()
        trailers.setOn(false)
        trailers.save(nil)
        storage.eraseAll()
        backup.reset()
        for kind in ArrKind.allCases { arr.save(nil, for: kind) }
        nzbget.save(nil)
        mdblist.setOn(false)
        mdblist.save(key: nil)
        scores.reset()
        diagnostics.eraseAll()
        remote.eraseAll()
        glasses.reset()
        link.eraseAll()
        downloads.eraseAll()
        identity = Self.identity(defaults: storage.defaults)
        URLCache.shared.removeAllCachedResponses()
        HTTPCookieStorage.shared.removeCookies(since: .distantPast)
        var removedAll = await ImagePipeline.shared.removeAll()
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let temporary = FileManager.default.temporaryDirectory
        for folder in [caches, temporary] {
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            // The artwork folder stays for the pipeline to write into; its files went above.
            for file in files where file.lastPathComponent != "Artwork" && (try? FileManager.default.removeItem(at: file)) == nil {
                removedAll = false
            }
        }
        signedOutNotice = removedAll
            ? SignedOutNotice(title: "Local data deleted")
            : SignedOutNotice(
                title: "Signed out, and most local data deleted",
                detail: "Some files could not be removed. Deleting the app removes the rest."
            )
    }

    // MARK: Backup

    /// A backup opened from Files. The Backup page takes it up once the iPhone is signed in and past the server
    /// choice; before that the copy iOS made is removed and the event counted.
    func openBackup(_ url: URL) {
        guard state == .ready else {
            BackupFiles.removeInboxCopy(url)
            Diag.event(.app, "backup.open.ignored", ["signedIn": state != .signedOut], .notice)
            return
        }
        backup.open(file: url)
        showsSettings = true
    }

    /// Backups belong to the Plex Home's admin, so a switch of profile keeps them reachable. An account not yet
    /// known leaves the last one in place.
    private func recordBackupAccount() {
        if let id = BackupAccount.id(user: user, homeUsers: homeUsers) { backup.setAccount(id) }
    }

    func play(item: PlexMetadata, mediaIndex: Int = 0, fromStart: Bool = false) {
        // A rewatch card starts its episode over, except where this rewatch already got to: the card may be older than that.
        let request = PlaybackRequest(item: item, mediaIndex: mediaIndex, fromStart: fromStart, resumesAfter: fromStart ? nil : item.rewatchedAt)
        player.play(request, session: self)
    }

    /// The audio and subtitle picks remembered for the item's show (or the movie) on this server and profile.
    func trackMemory(for item: PlexMetadata) -> TrackMemory? {
        storage.trackMemory(forKey: trackKey(for: item))
    }

    func remember(_ memory: TrackMemory, for item: PlexMetadata) {
        storage.setTrackMemory(memory, forKey: trackKey(for: item))
    }

    private func trackKey(for item: PlexMetadata) -> String {
        TrackMemory.storageKey(server: server?.id ?? "", profile: user?.uuid ?? "", item: item)
    }

    // MARK: Private

    private enum ServerPick {
        /// The remembered server, or the only one.
        case remembered
        /// The first server; UI-test launches only.
        case first
        /// Always the list; UI-test launches only.
        case list
    }

    private static func identity(defaults: UserDefaults) -> PlexClientIdentity {
        let device = UIDevice.current
        return PlexClientIdentity(
            clientIdentifier: PlexClientIdentity.storedClientIdentifier(in: defaults),
            version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0",
            platformVersion: device.systemVersion,
            device: device.model,
            deviceName: device.name
        )
    }

    private func makePlexTV(token: String?) -> PlexTV {
        PlexTV(http: PlexHTTPClient(identity: identity, token: token, transport: transport))
    }

    private func restore() {
        if FakePlex.isActive {
            restoreUITest()
            return
        }
        guard let token = storage.accountToken else { return }
        let tv = makePlexTV(token: token)
        plexTV = tv
        servers = storage.servers
        setUser(storage.profile, sameAccount: true)
        if let server = rememberedServer(in: servers) {
            connect(to: server)
        } else {
            state = servers.isEmpty ? .signingIn : .choosingServer(servers)
        }
        refreshTask = Task { await refreshAccount(tv) }
    }

    /// UI-test launches start signed out unless `-marquee.fakeSignedIn YES` (open on the first server)
    /// or `-marquee.fakeServerList YES` (open on the server list) is passed. `-marquee.uitest.bazarr`
    /// with an address saves a Bazarr there, answered by the fake Plex's `bazarr` fixtures;
    /// `-marquee.uitest.seerr` saves a Seerr signing in with an API key, answered by the `seerr`
    /// fixtures; `-marquee.uitest.radarr`, `.sonarr` and `.nzbget` save those services at an address, and
    /// `-marquee.uitest.mdblist YES` turns MDBList on; `-marquee.uitest.speechDock` does the same for
    /// SpeechDock and its `speechdock` fixtures, `-marquee.uitest.homelabber` for HomeLabber and its `homelabber` fixtures,
    /// `-marquee.uitest.mray` turns M-Ray on at an address answered by the `mray` fixtures,
    /// `-marquee.uitest.yattee` YouTube trailers at one answered by the `yattee` fixtures, and
    /// `-marquee.uitest.remote YES` turns the LumaTV remote on, and `-marquee.uitest.remoteAccess` chooses its
    /// access (`miniBar`; anything else is the Button by Profile). `-marquee.uitest.ntfy` with a server saves
    /// Diagnostic Logs sending to its `marquee-test` topic, answered by the `ntfy` fixtures, and
    /// `-marquee.uitest.subtitlePresets` with a number starts the profile with that many saved presets.
    private func restoreUITest() {
        let arguments = UserDefaults.standard
        if let address = arguments.string(forKey: "marquee.uitest.bazarr").flatMap(URL.init(string:)) {
            // Bazarr's page offers Test Connection only for a key of Bazarr's format, 16 to 64 letters and digits.
            bazarr.save(BazarrConfig(address: address, apiKey: "fakefakefakefakefakefakefakefake"))
        }
        if let address = arguments.string(forKey: "marquee.uitest.homelabber").flatMap(URL.init(string:)) {
            // The page validates the token's prefix, as it does on a real phone.
            homelabber.save(HomeLabberConfig(address: address, token: HomeLabberConfig.tokenPrefix + "fakefakefakefakefakefake"))
        }
        if let address = arguments.string(forKey: "marquee.uitest.mray").flatMap(URL.init(string:)) {
            mray.save(MRayConfig(address: address, token: "fakefakefakefakefakefakefakefake"))
            mray.setOn(true)
        }
        if let address = arguments.string(forKey: "marquee.uitest.yattee").flatMap(URL.init(string:)) {
            trailers.save(YatteeConfig(address: address, username: "viewer", password: "fakefakefake"))
            trailers.setOn(true)
        }
        if let address = arguments.string(forKey: "marquee.uitest.seerr").flatMap(URL.init(string:)) {
            // The fake server cannot set Seerr's session cookie, so the tests sign in with a key.
            seerr.save(SeerrConfig(address: address, auth: .apiKey("fakefakefakefakefakefakefakefake")))
        }
        for kind in ArrKind.allCases {
            if let address = arguments.string(forKey: "marquee.uitest.\(kind.rawValue)").flatMap(URL.init(string:)) {
                arr.save(ArrConfig(address: address, apiKey: "fakefakefakefakefakefakefakefake"), for: kind)
            }
        }
        if let address = arguments.string(forKey: "marquee.uitest.nzbget").flatMap(URL.init(string:)) {
            nzbget.save(NZBGetConfig(address: address, username: "viewer", password: "fakefakefake"))
        }
        if arguments.bool(forKey: "marquee.uitest.mdblist") {
            mdblist.save(key: "fakefakefakefakefakefakefakefake")
            mdblist.setOn(true)
        }
        if let origin = arguments.string(forKey: "marquee.uitest.speechDock").flatMap({ try? SpeechDock.origin($0).get() }) {
            speechDock.save(origin)
        }
        if let server = arguments.string(forKey: "marquee.uitest.ntfy").flatMap(URL.init(string:)) {
            diagnostics.save(NtfyConfig(server: server, topic: "marquee-test", token: "fake-token-fake"))
        }
        let presets = arguments.integer(forKey: "marquee.uitest.subtitlePresets")
        if presets > 0 {
            var style = SubtitleStyle(look: SubtitleLook(), presets: SubtitlePresets())
            let names = ["Night", "Anime", "Loud Room", "Documentaries", "Cinema", "Foreign Films", "Bedroom", "Kids", "Sunday", "Travel"]
            for (index, name) in names.prefix(presets).enumerated().reversed() {
                style.apply(SubtitleLook.Preset.allCases[(index + 2) % SubtitleLook.Preset.allCases.count])
                style.look.colour = index.isMultiple(of: 2) ? .yellow : .cyan
                try? style.save(as: name)
            }
            // The profile signing in inherits what is kept without one.
            storage.subtitlePresets.save(style.presets, profile: "")
        }
        if arguments.bool(forKey: "marquee.uitest.remote") {
            remote.setEnabled(true)
        }
        if let access = arguments.string(forKey: "marquee.uitest.remoteAccess") {
            remote.setAccess(RemoteAccess(stored: access))
        }
        #if DEBUG
        glasses.simulate(arguments: arguments)
        link.simulate(arguments: arguments)
        #endif
        let pick: ServerPick
        if arguments.bool(forKey: "marquee.fakeSignedIn") {
            pick = .first
        } else if arguments.bool(forKey: "marquee.fakeServerList") {
            pick = .list
        } else {
            return
        }
        state = .signingIn
        let token = "fake-account-token"
        let tv = makePlexTV(token: token)
        signInTask = Task { await completeSignIn(token: token, tv: tv, pick: pick) }
    }

    /// Cancels any sign-in under way and shows the waiting state. Returns plex.tv without a token.
    private func beginSignIn() -> PlexTV {
        signInTask?.cancel()
        refreshTask?.cancel()
        linkCode = nil
        signedOutNotice = nil
        state = .signingIn
        return makePlexTV(token: nil)
    }

    /// Runs `obtainToken`, then loads the account with the token it returns. Nil means the browser
    /// closed without an approval.
    private func finishSignIn(_ tv: PlexTV, obtainToken: () async throws -> String?) async {
        do {
            guard let token = try await obtainToken() else {
                state = .signedOut
                return
            }
            await tv.http.setToken(token)
            await completeSignIn(token: token, tv: tv, pick: .remembered)
        } catch is CancellationError {
            // cancelSignIn() already reset the state.
        } catch {
            linkCode = nil
            state = .failed(error as? PlexError ?? .unreachable(.other))
        }
    }

    private func completeSignIn(token: String, tv: PlexTV, pick: ServerPick) async {
        do {
            let found = try await tv.servers()
            let account = try? await tv.account()
            let profiles = (try? await tv.homeUsers()) ?? []
            guard !Task.isCancelled else { return }
            storage.accountToken = token
            storage.servers = found
            plexTV = tv
            servers = found
            homeUsers = profiles
            linkCode = nil
            setUser(account ?? profiles.first(where: \.isAdmin), sameAccount: true)
            recordBackupAccount()
            switch pick {
            case .remembered: show(found)
            case .first: if let first = found.first { choose(first) } else { state = .choosingServer(found) }
            case .list: state = .choosingServer(found)
            }
        } catch is CancellationError {
        } catch {
            linkCode = nil
            state = .failed(error as? PlexError ?? .unreachable(.other))
        }
    }

    /// Brings a kept sign-in up to date: the servers (their tokens can change), the profile and the Home.
    private func refreshAccount(_ tv: PlexTV) async {
        do {
            let found = try await tv.servers()
            let account = try? await tv.account()
            let profiles = try? await tv.homeUsers()
            guard !Task.isCancelled, plexTV?.http === tv.http else { return }
            storage.servers = found
            servers = found
            if let account { setUser(account, sameAccount: true) }
            if let profiles { homeUsers = profiles }
            recordBackupAccount()
            switch state {
            case .ready:
                // The open screens keep their library unless the server's token changed.
                if let server, let fresh = found.first(where: { $0.id == server.id }), fresh.accessToken != server.accessToken {
                    connect(to: fresh)
                }
            case .signingIn, .choosingServer:
                show(found)
            case .signedOut, .failed:
                break
            }
        } catch is CancellationError {
        } catch PlexError.unauthorized {
            state = .failed(.unauthorized)
        } catch {
            // Offline: the kept servers stay usable. Only a launch with nothing kept reports it.
            if state == .signingIn { state = .failed(error as? PlexError ?? .unreachable(.other)) }
        }
    }

    private func show(_ found: [PlexServer]) {
        if let server = rememberedServer(in: found) {
            choose(server)
        } else {
            state = .choosingServer(found)
        }
    }

    private func rememberedServer(in list: [PlexServer]) -> PlexServer? {
        if let id = storage.serverID, let server = list.first(where: { $0.id == id }) { return server }
        return list.count == 1 ? list.first : nil
    }

    private func connect(to server: PlexServer) {
        let library = PlexLibrary(server: server, identity: identity, transport: transport, rememberedURI: storage.address(for: server.id))
        self.server = server
        self.library = library
        downloads.connect(library: library, scope: DownloadScope(server: server.id, profile: user?.uuid ?? ""))
        serverInfo = PlexServerInfo()
        state = .ready
        addressTask?.cancel()
        addressTask = Task {
            await keepAddress(of: library.connection, reprobe: false)
            await loadServerInfo(from: library)
        }
        #if DEBUG
        playForUITest(library)
        #endif
    }

    #if DEBUG
    /// UI tests open the player straight on an item, paused where they want it, against the fake server.
    /// `marquee.uitest.introSkipDelay` lengthens the intro countdown for this launch only, so a test can
    /// wait for the controls to hide before it taps the offer; `marquee.uitest.directPlay` sets Direct Play
    /// (`disabled` sends the item through a server transcode); `marquee.uitest.quality` sets the quality by its raw
    /// value, -1 for Auto; `marquee.uitest.creditsAutoplay` sets what autoplay does at the credits by its raw value; `marquee.uitest.videoOrientation` sets Video Orientation by its raw value.
    private func playForUITest(_ library: PlexLibrary) {
        let defaults = UserDefaults.standard
        guard FakePlex.isActive, let key = defaults.string(forKey: "marquee.uitest.play") else { return }
        PlaybackProbe.install(session: self)
        Task {
            guard let item = try? await library.metadata(key) else { return }
            let delay = defaults.integer(forKey: "marquee.uitest.introSkipDelay")
            if delay > 0 { profileSettings.introSkipDelay = delay }
            if let mode = defaults.string(forKey: "marquee.uitest.directPlay").flatMap(DirectPlayMode.init(rawValue:)) {
                profileSettings.directPlay = mode
            }
            if let mode = defaults.string(forKey: "marquee.uitest.creditsAutoplay").flatMap(CreditsAutoplay.init(rawValue:)) {
                profileSettings.creditsAutoplay = mode
            }
            if let raw = defaults.string(forKey: "marquee.uitest.quality").flatMap(Int.init) {
                profileSettings.quality = VideoQuality(rawValue: raw).map(QualitySetting.fixed) ?? .auto
            }
            if let turn = defaults.string(forKey: "marquee.uitest.videoOrientation").flatMap(VideoOrientation.init(rawValue:)) {
                profileSettings.videoOrientation = turn
            }
            let time = defaults.double(forKey: "marquee.uitest.playerTime")
            let request = PlaybackRequest(item: item, startAt: time > 0 ? time : nil, startsPaused: defaults.bool(forKey: "marquee.uitest.paused"))
            player.play(request, session: self)
            player.active?.showsStats = defaults.bool(forKey: "marquee.uitest.stats")
        }
    }
    #endif

    /// Finds the server's address now, so the first screen does not wait for it, and keeps the one
    /// that answered for the next launch.
    private func keepAddress(of connection: PlexServerConnection, reprobe: Bool) async {
        let found: PlexConnection?
        if reprobe {
            found = try? await connection.refresh()
        } else {
            found = try? await connection.connection()
        }
        guard let found, !Task.isCancelled else { return }
        storage.setAddress(found.uri, for: connection.server.id)
    }

    private func loadServerInfo(from library: PlexLibrary) async {
        guard let info = try? await library.serverInfo(), !Task.isCancelled else { return }
        serverInfo = info
    }

    /// Loads the profile's own settings along with it. `sameAccount` is for the profile the sign-in
    /// already belongs to (restoring, refreshing, signing in): settings kept under another uuid for it
    /// carry over, and settings already in use stay. Switching to another profile passes false.
    private func setUser(_ profile: PlexHomeUser?, sameAccount: Bool = false) {
        let key = profile?.uuid ?? ""
        let previous = settingsProfile
        user = profile
        diagnostics.profileName = profile?.title
        Diag.event(.app, "profile", ["profile": profile?.title, "admin": profile?.isAdmin, "restricted": profile?.isRestricted, "sameAccount": sameAccount])
        storage.profile = profile
        if let library, let server { downloads.connect(library: library, scope: DownloadScope(server: server.id, profile: key)) }
        guard key != previous || !settingsLoaded else { return }
        settingsLoaded = true
        settingsProfile = key
        profileSettings = storage.profileSettings.load(profile: key, inheriting: sameAccount ? previous : nil)
        subtitlePresets = storage.subtitlePresets.load(profile: key, inheriting: sameAccount ? previous : nil)
        discover.setProfile(key)
    }

    private func watchNetwork() {
        networkTask = Task { [weak self] in
            var last: NetworkPath?
            for await path in NetworkPath.updates() {
                guard let self else { return }
                let initial = last == nil
                let changed = last.map { $0 != path } ?? false
                // Low Data Mode turns on and off on the same network: only Save Data's cap follows it.
                if isMetered != path.isMetered {
                    isMetered = path.isMetered
                    if !initial && !changed { player.active?.dataCapMayHaveChanged() }
                }
                guard initial || changed else { continue }
                last = path
                presencePath = path
                if initial { continue }
                invalidatePresence()
                presenceNetworkRevision += 1
                if path.isConnected { networkChanged() }
            }
        }
    }

    /// A restarted task invalidates its predecessor before accepting any further proof.
    func trackPresence(enabled: Bool, foreground: Bool, tv: PairedTV?) async {
        presenceGeneration += 1
        let generation = presenceGeneration
        presence.invalidate()
        setPlace(.unknown)
        #if DEBUG
        if FakePlex.isActive {
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("--ui-testing-place-home") { setPlace(.home); return }
            if arguments.contains("--ui-testing-place-away") { setPlace(.away); return }
            if arguments.contains("--ui-testing-place-unknown") { return }
        }
        #endif
        guard enabled, foreground, let tv, let path = presencePath, path.isConnected,
              let interface = path.wifiInterface else { return }
        while !Task.isCancelled {
            // The remote's own session with this TV is the same proof while it is open, so the TV is asked
            // only without one.
            var proved = remote.model.current?.id == tv.id
                && remote.model.connectionPath.map { HomePresenceProbe.isDirect($0, over: interface) } ?? false
            if !proved { proved = await HomePresenceProbe.check(tv: tv, interface: interface) }
            guard !Task.isCancelled, generation == presenceGeneration else { return }
            if proved { presence.proofSucceeded(at: Date()) } else { presence.proofFailed(at: Date()) }
            setPlace(presence.verdict(at: Date()))
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
        }
    }

    private func invalidatePresence() {
        presenceGeneration += 1
        presence.invalidate()
        setPlace(.unknown)
    }


    private func setPlace(_ value: HomePresence.Verdict) {
        guard place != value else { return }
        Diag.event(.net, "place", ["from": "\(place)", "to": "\(value)"])
        place = value
        networkChanges += 1
    }


    /// A phone that comes home should move back to the LAN address, and one that leaves to a remote one.
    /// The player is then told which address answered; it starts its item again only on another address or
    /// place (`PlayerModel.networkChanged`).
    private func networkChanged() {
        networkChanges += 1
        downloads.syncWatch()
        guard let connection = library?.connection else { return }
        Diag.event(.plex, "network.changed", ["revision": presenceNetworkRevision, "playing": player.active != nil])
        let revision = presenceNetworkRevision
        let playback = player.active
        addressTask?.cancel()
        addressTask = Task { [weak self] in
            guard let self else { return }
            await keepAddress(of: connection, reprobe: true)
            let current = await connection.currentConnection
            guard !Task.isCancelled, revision == presenceNetworkRevision, player.active === playback else { return }
            Diag.event(.plex, "address.after-network", ["class": current?.kindWord, "address": current?.displayAddress, "playing": playback != nil])
            playback?.networkChanged(to: current)
        }
    }

    /// A remote address may have won while iOS asked for Local Network access, or while a VPN was on;
    /// coming back to the foreground, which is also when that prompt closes, is when either changes.
    private func watchForeground() {
        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.preferLocalAddress() }
        }
    }

    private func preferLocalAddress() {
        guard let connection = library?.connection else { return }
        Task {
            guard let found = await connection.preferLocal() else { return }
            Diag.event(.plex, "address.local", ["address": found.displayAddress])
            storage.setAddress(found.uri, for: connection.server.id)
        }
    }
}
