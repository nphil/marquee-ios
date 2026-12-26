import Foundation
import MarqueeCore

/// Where the sign-in is kept between launches: the account token and the server list (which carries
/// each server's access token) in the Keychain; the chosen server, the active profile, the last working
/// addresses, each profile's settings and the device's integrations in UserDefaults. UI-test launches
/// keep secrets in memory and start from an emptied defaults suite.
@MainActor
final class SessionStorage {
    let defaults: UserDefaults
    /// The defaults domain Delete All Local Data empties: the app's own, or the UI tests' suite. Backups read it.
    let domain: String
    /// Nil for UI-test launches, which keep secrets in `memory` instead.
    let keychain: KeychainStore?
    private var memory: [String: Data] = [:]

    private enum Key {
        static let token = "plex.accountToken"
        static let servers = "plex.servers"
        static let serverID = "marquee.server.id"
        static let profile = "marquee.profile"
        static let addressPrefix = "marquee.server.address."
        static let settingsPrefix = "marquee.settings."
        static let speechDockAddress = "marquee.speechDock.address"
        static let bazarrAddress = "marquee.bazarr.address"
        static let bazarrKey = "marquee.bazarr.key"
        static func arrAddress(_ kind: ArrKind) -> String { "marquee.\(kind.rawValue).address" }
        static func arrKey(_ kind: ArrKind) -> String { "marquee.\(kind.rawValue).key" }
        static let homelabberAddress = "marquee.homelabber.address"
        static let homelabberToken = "marquee.homelabber.token"
        static let mrayEnabled = "marquee.mray.enabled"
        static let mrayAddress = "marquee.mray.address"
        static let mrayToken = "marquee.mray.token"
        static let yatteeEnabled = "marquee.yattee.enabled"
        static let yatteeAddress = "marquee.yattee.address"
        static let yatteeUsername = "marquee.yattee.username"
        static let yatteePassword = "marquee.yattee.password"
        static let seerrAddress = "marquee.seerr.address"
        static let seerrKey = "marquee.seerr.key"
        static let seerrSession = "marquee.seerr.session"
        static let seerrPulsarr = "marquee.seerr.pulsarr"
        static let seerrRealFilms = "marquee.seerr.realFilms"
        static let nzbgetAddress = "marquee.nzbget.address"
        static let nzbgetUser = "marquee.nzbget.user"
        static let nzbgetPassword = "marquee.nzbget.password"
        static let mdblistEnabled = "marquee.mdblist.enabled"
        static let mdblistKey = "marquee.mdblist.key"
        static let castEnabled = "marquee.cast.enabled"
        static let linkEnabled = "marquee.link.enabled"
        static let linkName = "marquee.link.name"
        static let remoteEnabled = "marquee.remote.enabled"
        static let remoteAccess = "marquee.remote.access"
        static let remoteModules = "marquee.remote.modules"
        static let remoteMode = "marquee.remote.mode"
        static let remoteAirMouse = "marquee.remote.airMouse"
        static let glassesEnabled = "marquee.glasses.enabled"
        static let glassesUse = "marquee.glasses.use"
        static let glassesTilt = "marquee.glasses.tilt"
        static let glassesLeftRemote = "marquee.glasses.leftRemote"
        static let glassesKind = "marquee.glasses.kind"
        static let glassesDisplays = "marquee.glasses.displays"
        static let diagServer = "marquee.diag.server"
        static let diagTopic = "marquee.diag.topic"
        static let diagToken = "marquee.diag.token"
        static let diagName = "marquee.diag.name"
        static let diagLive = "marquee.diag.live"
        static let diagDetailed = "marquee.diag.detail"
        static let diagButton = "marquee.diag.button"
        static let tracksPrefix = "marquee."
        static let accountID = "marquee.account.id"
    }

    private init(defaults: UserDefaults, domain: String, keychain: KeychainStore?) {
        self.defaults = defaults
        self.domain = domain
        self.keychain = keychain
    }

    static func live() -> SessionStorage {
        SessionStorage(defaults: .standard, domain: Bundle.main.bundleIdentifier ?? "", keychain: KeychainStore())
    }

    /// Settings saved by an earlier test must not leak into the next screenshot, so the suite is wiped.
    static func uiTest() -> SessionStorage {
        let suite = "com.nphil.marquee.uitest"
        // Nil only for the app's own bundle identifier or the global domain.
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return SessionStorage(defaults: defaults, domain: suite, keychain: nil)
    }

    var accountToken: String? {
        get { secret(Key.token).map { String(decoding: $0, as: UTF8.self) } }
        set { setSecret(newValue.map { Data($0.utf8) }, for: Key.token) }
    }

    var servers: [PlexServer] {
        get { secret(Key.servers).flatMap { try? JSONDecoder().decode([PlexServer].self, from: $0) } ?? [] }
        set { setSecret(try? JSONEncoder().encode(newValue), for: Key.servers) }
    }

    var serverID: String? {
        get { defaults.string(forKey: Key.serverID) }
        set { defaults.set(newValue, forKey: Key.serverID) }
    }

    var profile: PlexHomeUser? {
        get { defaults.data(forKey: Key.profile).flatMap { try? JSONDecoder().decode(PlexHomeUser.self, from: $0) } }
        set { defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Key.profile) }
    }

    /// The Plex account backups belong to (`BackupAccount.id`), kept so they work offline and between the
    /// launch and the first answer from plex.tv. Not a secret, and not in a backup.
    var accountID: String? {
        get { defaults.string(forKey: Key.accountID) }
        set { defaults.set(newValue, forKey: Key.accountID) }
    }

    /// The address that answered last time, tried alone first on the next launch.
    func address(for serverID: String) -> URL? {
        defaults.url(forKey: Key.addressPrefix + serverID)
    }

    func setAddress(_ uri: URL, for serverID: String) {
        defaults.set(uri, forKey: Key.addressPrefix + serverID)
    }

    /// Each profile's settings, keyed by its Plex uuid.
    var profileSettings: ProfileSettingsStore<ProfileSettings> {
        ProfileSettingsStore(prefix: Key.settingsPrefix, blobs: DefaultsBlobs(defaults: defaults), defaults: { ProfileSettings() })
    }

    /// Each profile's own subtitle presets.
    var subtitlePresets: ProfileSettingsStore<SubtitlePresets> {
        SubtitlePresets.store(DefaultsBlobs(defaults: defaults))
    }

    /// Each profile's "Mark Watched" and "Not Interested" marks in Discover.
    var discoverFeedback: ProfileSettingsStore<DiscoverFeedback> {
        DiscoverFeedback.store(DefaultsBlobs(defaults: defaults))
    }

    /// The audio and subtitle picks remembered for a show or movie, under `TrackMemory.storageKey`.
    func trackMemory(forKey key: String) -> TrackMemory? {
        defaults.data(forKey: Key.tracksPrefix + key).flatMap { try? JSONDecoder().decode(TrackMemory.self, from: $0) }
    }

    func setTrackMemory(_ memory: TrackMemory, forKey key: String) {
        defaults.set(try? JSONEncoder().encode(memory), forKey: Key.tracksPrefix + key)
    }

    var speechDockAddress: String {
        get { defaults.string(forKey: Key.speechDockAddress) ?? "" }
        set { defaults.set(newValue, forKey: Key.speechDockAddress) }
    }

    /// The Chromecast plugin is on; kept per iPhone, as the receivers are on its network.
    var castEnabled: Bool {
        get { defaults.bool(forKey: Key.castEnabled) }
        set { defaults.set(newValue, forKey: Key.castEnabled) }
    }

    /// The linked-phones plugin is on, and the name the other phones show for this one (empty for the
    /// default). Kept per iPhone; the links themselves are in the Keychain (`LinkStore`).
    var linkEnabled: Bool {
        get { defaults.bool(forKey: Key.linkEnabled) }
        set { defaults.set(newValue, forKey: Key.linkEnabled) }
    }

    var linkName: String {
        get { defaults.string(forKey: Key.linkName) ?? "" }
        set { defaults.set(newValue, forKey: Key.linkName) }
    }

    /// Bazarr's address and API key; the key is a secret like the Plex sign-in. Kept through sign-out.
    var bazarr: BazarrConfig? {
        get {
            guard let address = defaults.url(forKey: Key.bazarrAddress), let key = secret(Key.bazarrKey) else { return nil }
            return BazarrConfig(address: address, apiKey: String(decoding: key, as: UTF8.self))
        }
        set {
            defaults.set(newValue?.address, forKey: Key.bazarrAddress)
            setSecret(newValue.map { Data($0.apiKey.utf8) }, for: Key.bazarrKey)
        }
    }

    /// Radarr's or Sonarr's address and API key; the key is a secret like Bazarr's. Kept through sign-out.
    func arr(_ kind: ArrKind) -> ArrConfig? {
        guard let address = defaults.url(forKey: Key.arrAddress(kind)), let key = secret(Key.arrKey(kind)) else { return nil }
        return ArrConfig(address: address, apiKey: String(decoding: key, as: UTF8.self))
    }

    func setArr(_ config: ArrConfig?, for kind: ArrKind) {
        defaults.set(config?.address, forKey: Key.arrAddress(kind))
        setSecret(config.map { Data($0.apiKey.utf8) }, for: Key.arrKey(kind))
    }

    /// NZBGet's address and control login; the password is a secret like Bazarr's key. Kept through sign-out.
    var nzbget: NZBGetConfig? {
        get {
            guard let address = defaults.url(forKey: Key.nzbgetAddress) else { return nil }
            return NZBGetConfig(
                address: address, username: defaults.string(forKey: Key.nzbgetUser) ?? "",
                password: secret(Key.nzbgetPassword).map { String(decoding: $0, as: UTF8.self) } ?? ""
            )
        }
        set {
            defaults.set(newValue?.address, forKey: Key.nzbgetAddress)
            defaults.set(newValue?.username, forKey: Key.nzbgetUser)
            setSecret(newValue.map { Data($0.password.utf8) }, for: Key.nzbgetPassword)
        }
    }

    /// MDBList's switch, off until turned on, and the person's own key, a secret like Bazarr's. Kept through sign-out.
    var mdblistEnabled: Bool {
        get { defaults.bool(forKey: Key.mdblistEnabled) }
        set { defaults.set(newValue, forKey: Key.mdblistEnabled) }
    }

    var mdblistKey: String? {
        get { secret(Key.mdblistKey).map { String(decoding: $0, as: UTF8.self) } }
        set { setSecret(newValue.map { Data($0.utf8) }, for: Key.mdblistKey) }
    }

    /// HomeLabber's address and its read-only token for the quality map; the token is a secret like
    /// Bazarr's key. Kept through sign-out.
    var homelabber: HomeLabberConfig? {
        get {
            guard let address = defaults.url(forKey: Key.homelabberAddress), let token = secret(Key.homelabberToken) else { return nil }
            return HomeLabberConfig(address: address, token: String(decoding: token, as: UTF8.self))
        }
        set {
            defaults.set(newValue?.address, forKey: Key.homelabberAddress)
            setSecret(newValue.map { Data($0.token.utf8) }, for: Key.homelabberToken)
        }
    }

    /// M-Ray's switch, off until turned on, and its server; the token is a secret like Bazarr's key. Kept through
    /// sign-out.
    var mray: MRaySettings {
        get {
            var config: MRayConfig?
            if let address = defaults.url(forKey: Key.mrayAddress), let token = secret(Key.mrayToken) {
                config = MRayConfig(address: address, token: String(decoding: token, as: UTF8.self))
            }
            return MRaySettings(isOn: defaults.bool(forKey: Key.mrayEnabled), config: config)
        }
        set {
            defaults.set(newValue.isOn, forKey: Key.mrayEnabled)
            defaults.set(newValue.config?.address, forKey: Key.mrayAddress)
            setSecret(newValue.config.map { Data($0.token.utf8) }, for: Key.mrayToken)
        }
    }

    /// Seerr's address, and its API key when it signs in with one rather than the Plex profile; the key
    /// is a secret like Bazarr's. Kept through sign-out.
    var seerr: SeerrConfig? {
        get {
            guard let address = defaults.url(forKey: Key.seerrAddress) else { return nil }
            let key = secret(Key.seerrKey).map { String(decoding: $0, as: UTF8.self) }
            return SeerrConfig(address: address, auth: key.map { .apiKey($0) } ?? .plex)
        }
        set {
            defaults.set(newValue?.address, forKey: Key.seerrAddress)
            var key: String?
            if case .apiKey(let value) = newValue?.auth { key = value }
            setSecret(key.map { Data($0.utf8) }, for: Key.seerrKey)
        }
    }

    /// Seerr's cookie from the last sign-in with Plex, so a launch need not sign in again.
    var seerrSession: SeerrSession? {
        get { secret(Key.seerrSession).flatMap { try? JSONDecoder().decode(SeerrSession.self, from: $0) } }
        set { setSecret(newValue.flatMap { try? JSONEncoder().encode($0) }, for: Key.seerrSession) }
    }

    /// Pulsarr also requests what goes on a Plex Watchlist.
    var seerrPulsarr: Bool {
        get { defaults.bool(forKey: Key.seerrPulsarr) }
        set { defaults.set(newValue, forKey: Key.seerrPulsarr) }
    }

    /// Discover's "Real films only", on unless turned off.
    var seerrRealFilms: Bool {
        get { defaults.object(forKey: Key.seerrRealFilms) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.seerrRealFilms) }
    }

    /// Whether the LumaTV remote is on. Its paired TVs and settings are LumaRemoteKit's own.
    var remoteEnabled: Bool {
        get { defaults.bool(forKey: Key.remoteEnabled) }
        set { defaults.set(newValue, forKey: Key.remoteEnabled) }
    }

    var remoteAccess: RemoteAccess {
        get { RemoteAccess(stored: defaults.string(forKey: Key.remoteAccess)) }
        set { defaults.set(newValue.rawValue, forKey: Key.remoteAccess) }
    }

    /// The remote's layout, per iPhone: the groups of controls it shows, the pad it
    /// opens on and whether the touchpad points by the phone's turns. Absent means the default.
    var remoteModules: Set<RemoteModule> {
        get { decodeRemoteModules(defaults.string(forKey: Key.remoteModules)) }
        set { defaults.set(encodeRemoteModules(newValue), forKey: Key.remoteModules) }
    }

    var remoteMode: RemotePadMode {
        get { RemotePadMode(decoding: defaults.string(forKey: Key.remoteMode)) }
        set { defaults.set(newValue.rawValue, forKey: Key.remoteMode) }
    }

    var remoteAirMouse: Bool {
        get { defaults.bool(forKey: Key.remoteAirMouse) }
        set { defaults.set(newValue, forKey: Key.remoteAirMouse) }
    }

    /// Arrange › Reset: the panel, the groups and the pad go back to the defaults.
    func resetRemoteLayout() {
        for key in [Key.remoteModules, Key.remoteMode] {
            defaults.removeObject(forKey: key)
        }
    }

    /// The big-screen plugin (XR glasses and TVs) is on, what a connected display is for, which kind a
    /// display not told apart yet is taken for, the answers kept per display, and whether tilting the phone
    /// moves things while the thumb holds. Kept per iPhone, like the display.
    var glassesEnabled: Bool {
        get { defaults.bool(forKey: Key.glassesEnabled) }
        set { defaults.set(newValue, forKey: Key.glassesEnabled) }
    }

    var glassesUse: BigScreenUse {
        get { defaults.string(forKey: Key.glassesUse).flatMap(BigScreenUse.init(rawValue:)) ?? .ask }
        set { defaults.set(newValue.rawValue, forKey: Key.glassesUse) }
    }

    /// Glasses until a display is told apart, as before TVs were supported.
    var glassesKind: DisplayKind {
        get { defaults.string(forKey: Key.glassesKind).flatMap(DisplayKind.init(rawValue:)) ?? .glasses }
        set { defaults.set(newValue.rawValue, forKey: Key.glassesKind) }
    }

    var glassesDisplays: DisplayMemory {
        get { defaults.data(forKey: Key.glassesDisplays).flatMap { try? JSONDecoder().decode(DisplayMemory.self, from: $0) } ?? DisplayMemory() }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Key.glassesDisplays) }
    }

    var glassesTilt: Bool {
        get { defaults.object(forKey: Key.glassesTilt) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.glassesTilt) }
    }

    /// The person has put the remote away once, and been told how to bring it back.
    var glassesLeftRemote: Bool {
        get { defaults.bool(forKey: Key.glassesLeftRemote) }
        set { defaults.set(newValue, forKey: Key.glassesLeftRemote) }
    }

    /// Diagnostic Logs: the ntfy server and topic, and the access token as a secret like Bazarr's key. Kept
    /// per iPhone through sign-out, with the name its messages carry, whether the log is sent live, how much
    /// it keeps and whether the floating report button shows.
    var ntfy: NtfyConfig? {
        get {
            guard let server = defaults.url(forKey: Key.diagServer), let topic = defaults.string(forKey: Key.diagTopic) else { return nil }
            return NtfyConfig(server: server, topic: topic, token: secret(Key.diagToken).map { String(decoding: $0, as: UTF8.self) })
        }
        set {
            defaults.set(newValue?.server, forKey: Key.diagServer)
            defaults.set(newValue?.topic, forKey: Key.diagTopic)
            setSecret(newValue?.token.map { Data($0.utf8) }, for: Key.diagToken)
        }
    }

    var diagName: String {
        get { defaults.string(forKey: Key.diagName) ?? "" }
        set { defaults.set(newValue, forKey: Key.diagName) }
    }

    var diagLive: Bool {
        get { defaults.object(forKey: Key.diagLive) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.diagLive) }
    }

    var diagDetailed: Bool {
        get { defaults.bool(forKey: Key.diagDetailed) }
        set { defaults.set(newValue, forKey: Key.diagDetailed) }
    }

    /// YouTube trailers' switch, off until turned on, and its Yattee server; the password is a secret. Kept through
    /// sign-out.
    var yattee: YatteeSettings {
        get {
            var config: YatteeConfig?
            if let address = defaults.url(forKey: Key.yatteeAddress), let username = defaults.string(forKey: Key.yatteeUsername),
               let password = secret(Key.yatteePassword) {
                config = YatteeConfig(address: address, username: username, password: String(decoding: password, as: UTF8.self))
            }
            return YatteeSettings(isOn: defaults.bool(forKey: Key.yatteeEnabled), config: config)
        }
        set {
            defaults.set(newValue.isOn, forKey: Key.yatteeEnabled)
            defaults.set(newValue.config?.address, forKey: Key.yatteeAddress)
            defaults.set(newValue.config?.username, forKey: Key.yatteeUsername)
            setSecret(newValue.config.map { Data($0.password.utf8) }, for: Key.yatteePassword)
        }
    }

    var diagButton: Bool {
        get { defaults.bool(forKey: Key.diagButton) }
        set { defaults.set(newValue, forKey: Key.diagButton) }
    }

    /// Sign-out: the token, the servers and the Seerr session made with the token leave the Keychain;
    /// settings and themes stay.
    func clearSignIn() {
        accountToken = nil
        setSecret(nil, for: Key.servers)
        serverID = nil
        seerrSession = nil
        profile = nil
        accountID = nil
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(Key.addressPrefix) {
            defaults.removeObject(forKey: key)
        }
    }

    /// Delete All Local Data: the Keychain items and every saved preference, including the client
    /// identifier, each profile's settings, remembered tracks, themes and Live TV lists.
    func eraseAll() {
        clearSignIn()
        seerr = nil
        homelabber = nil
        mray = MRaySettings()
        yattee = YatteeSettings()
        ntfy = nil
        setArr(nil, for: .radarr)
        setArr(nil, for: .sonarr)
        nzbget = nil
        mdblistKey = nil
        defaults.removePersistentDomain(forName: domain)
    }

    private func secret(_ key: String) -> Data? {
        guard let keychain else { return memory[key] }
        return try? keychain.data(for: key)
    }

    private func setSecret(_ data: Data?, for key: String) {
        guard let keychain else {
            memory[key] = data
            return
        }
        try? keychain.setData(data, for: key)
    }
}

private final class DefaultsBlobs: SettingsBlobStore {
    let defaults: UserDefaults
    init(defaults: UserDefaults) { self.defaults = defaults }
    func blob(forKey key: String) -> Data? { defaults.data(forKey: key) }
    func setBlob(_ data: Data?, forKey key: String) { defaults.set(data, forKey: key) }
}
