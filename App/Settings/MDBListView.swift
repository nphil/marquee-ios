import MarqueeCore
import SwiftUI

/// MDBList's switch and key: IMDb, Critics, Audience and Metacritic scores for the posters in Discover and the
/// Rating choices in Refine. Nothing is asked of it while it is off.
@MainActor @Observable
final class MDBListSettings {
    enum Check: Equatable {
        case untested
        case testing
        case connected(MDBListAccount)
        case failed(MDBListError)
    }

    private(set) var isOn: Bool
    private(set) var key: String?
    private(set) var check = Check.untested
    /// Set while it is on with a key.
    private(set) var client: MDBListClient?
    @ObservationIgnored private let storage: SessionStorage
    @ObservationIgnored private let transport: any PlexTransport
    @ObservationIgnored private var testTask: Task<Void, Never>?
    /// The scores come from somewhere else now.
    @ObservationIgnored var onSwitch: @MainActor () -> Void = {}

    init(storage: SessionStorage, transport: any PlexTransport) {
        self.storage = storage
        self.transport = transport
        isOn = storage.mdblistEnabled
        key = storage.mdblistKey
        makeClient()
    }

    var isActive: Bool { client != nil }

    func setOn(_ on: Bool) {
        guard on != isOn else { return }
        Diag.event(.integration, "mdblist.switch", ["on": on])
        testTask?.cancel()
        isOn = on
        storage.mdblistEnabled = on
        check = .untested
        makeClient()
    }

    /// Forgetting the key also deletes the scores kept from it.
    func save(key: String?) {
        guard key != self.key else { return }
        testTask?.cancel()
        if key == nil, let client = client ?? makeClient(for: self.key) { Task { await client.forget() } }
        self.key = key
        storage.mdblistKey = key
        check = .untested
        makeClient()
    }

    func test() {
        guard let client else { return }
        testTask?.cancel()
        check = .testing
        testTask = Task {
            let result: Check
            do {
                result = .connected(try await client.account())
            } catch {
                result = .failed(error as? MDBListError ?? .down)
                Diag.event(.integration, "mdblist.test.failed", ["error": error], .warning)
            }
            guard !Task.isCancelled else { return }
            check = result
        }
    }

    private func makeClient() {
        let was = isActive
        client = isOn ? makeClient(for: key) : nil
        if was != isActive { onSwitch() }
    }

    private func makeClient(for key: String?) -> MDBListClient? {
        guard let key else { return nil }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return MDBListClient(
            apiKey: key, userAgent: "Marquee/\(version)",
            cache: FakePlex.isActive ? nil : caches.appending(path: "mdblist.json"), transport: transport
        )
    }
}

/// The MDBList integration (DESIGN §8.7): the switch, the key, and what the key has used today.
struct MDBListView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme
    @State private var key = ""
    @State private var loaded = false
    @FocusState private var editing: Bool

    var body: some View {
        let mdblist = session.mdblist
        List {
            Section {
                Toggle("MDBList", isOn: Binding(get: { mdblist.isOn }, set: { on in
                    editing = false
                    mdblist.setOn(on)
                    if on { mdblist.test() }
                }))
                .accessibilityIdentifier("mdblist.enabled")
            } footer: {
                Text("Adds IMDb, Critics, Audience and Metacritic scores to movies in Discover, and to Rating in Refine.")
                    .foregroundStyle(theme.ink2)
            }
            .listRowBackground(theme.sheet)

            Section {
                LabeledContent("API Key") {
                    SecureField("API Key", text: $key, prompt: Text("Required").foregroundStyle(theme.ink3))
                        .submitLabel(.done)
                        .focused($editing)
                        .onSubmit { mdblist.test() }
                        .plainEntry()
                        .accessibilityIdentifier("mdblist.key")
                }
            } footer: {
                if !key.isEmpty, !editing, !MDBListClient.isKey(key) {
                    ProblemLine(text: "That is not an MDBList key. A key is letters and digits only.")
                } else {
                    Text("The key is free at mdblist.com, under Preferences. It stays on this iPhone, in the Keychain like the Plex sign-in.")
                        .foregroundStyle(theme.ink2)
                }
            }
            .listRowBackground(theme.sheet)
            .labeledContentStyle(.field)

            if mdblist.isActive {
                Section {
                    Button {
                        editing = false
                        mdblist.test()
                    } label: {
                        HStack {
                            Text("Test Connection")
                            Spacer()
                            if mdblist.check == .testing { ProgressView() }
                        }
                    }
                    .disabled(mdblist.check == .testing)
                    .accessibilityIdentifier("mdblist.test")
                } footer: {
                    status(mdblist.check)
                        .accessibilityIdentifier("mdblist.status")
                }
                .listRowBackground(theme.sheet)
            }
        }
        .themedList(theme)
        .navigationTitle("MDBList")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            key = mdblist.key ?? ""
        }
        .onChange(of: key) { _, text in
            guard loaded else { return }
            let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { mdblist.save(key: nil) } else if MDBListClient.isKey(text) { mdblist.save(key: text) }
        }
        // MDBList is asked once typing is over, not at every key.
        .onChange(of: editing) { _, editing in
            if !editing, mdblist.check == .untested { mdblist.test() }
        }
    }

    @ViewBuilder
    private func status(_ check: MDBListSettings.Check) -> some View {
        switch check {
        case .untested:
            Text("Not tested yet.").foregroundStyle(theme.ink2)
        case .testing:
            Text("Checking the key…").foregroundStyle(theme.ink2)
        case .connected(let account):
            StatusLine(
                symbol: "checkmark.circle.fill", tint: theme.positive,
                text: "Connected\(account.name.isEmpty ? "" : " as \(account.name)"). \(account.callsToday) of \(account.dailyLimit) calls used today."
            )
        case .failed(let error):
            ProblemLine(text: error.message)
        }
    }
}
