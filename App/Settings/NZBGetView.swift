import MarqueeCore
import SwiftUI

/// NZBGet's address and login, and the last connection test since they changed. It only adds the download
/// speed to a request's status; nothing is asked of it until an address is saved.
@MainActor @Observable
final class NZBGetSettings {
    enum Check: Equatable {
        case untested
        case testing
        case connected(version: String)
        case failed(NZBGetError)
    }

    private(set) var config: NZBGetConfig?
    private(set) var check = Check.untested
    @ObservationIgnored private let storage: SessionStorage
    @ObservationIgnored private let transport: any PlexTransport
    @ObservationIgnored private var testTask: Task<Void, Never>?

    init(storage: SessionStorage, transport: any PlexTransport) {
        self.storage = storage
        self.transport = transport
        config = storage.nzbget
    }

    var client: NZBGetClient? {
        config.map { NZBGetClient(config: $0, transport: transport) }
    }

    func save(_ config: NZBGetConfig?) {
        guard config != self.config else { return }
        testTask?.cancel()
        self.config = config
        storage.nzbget = config
        check = .untested
    }

    func test() {
        guard let client else { return }
        testTask?.cancel()
        check = .testing
        testTask = Task {
            let result: Check
            do {
                result = .connected(version: try await client.version())
            } catch {
                result = .failed(error as? NZBGetError ?? .unreachable)
                Diag.event(.integration, "nzbget.test.failed", ["error": error], .warning)
            }
            guard !Task.isCancelled else { return }
            check = result
        }
    }
}

/// The NZBGet integration (DESIGN §8.7): an address and login, a connection test, and Forget.
struct NZBGetView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme
    @State private var address = ""
    @State private var username = ""
    @State private var password = ""
    @State private var loaded = false
    @State private var confirmsForget = false
    @FocusState private var focus: Field?

    private enum Field { case address, username, password }

    var body: some View {
        let nzbget = session.nzbget
        List {
            Section {
                fields
            } footer: {
                if let problem = shownProblem {
                    ProblemLine(text: BazarrView.text(for: problem))
                } else {
                    Text("Shows how fast a title is downloading. The progress itself comes from Radarr and Sonarr. The login is NZBGet's control user name and password.")
                        .foregroundStyle(theme.ink2)
                }
            }
            .listRowBackground(theme.sheet)
            .labeledContentStyle(.field)

            Section {
                Button(action: test) {
                    HStack {
                        Text("Test Connection")
                        Spacer()
                        if nzbget.check == .testing { ProgressView() }
                    }
                }
                .disabled(draft == nil || nzbget.check == .testing)
                .accessibilityIdentifier("nzbget.test")
            } footer: {
                status(nzbget)
                    .accessibilityIdentifier("nzbget.status")
            }
            .listRowBackground(theme.sheet)

            if nzbget.config != nil {
                Section {
                    Button("Forget This Login", role: .destructive) { confirmsForget = true }
                        .accessibilityIdentifier("nzbget.forget")
                        .confirmationDialog("Forget NZBGet?", isPresented: $confirmsForget, titleVisibility: .visible) {
                            Button("Forget", role: .destructive) {
                                nzbget.save(nil)
                                (address, username, password) = ("", "", "")
                            }
                        } message: {
                            Text("The address and login are removed from this iPhone. Downloads no longer show their speed.")
                        }
                }
                .listRowBackground(theme.sheet)
            }
        }
        .themedList(theme)
        .navigationTitle("NZBGet")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            address = nzbget.config?.address.absoluteString ?? ""
            username = nzbget.config?.username ?? ""
            password = nzbget.config?.password ?? ""
        }
        .onChange(of: draft) { _, config in
            if loaded, let config { nzbget.save(config) }
        }
    }

    @ViewBuilder
    private var fields: some View {
        LabeledContent("Address") {
            TextField("Address", text: $address, prompt: Text(verbatim: "https://nzbget.local").foregroundStyle(theme.ink3))
                .keyboardType(.URL)
                .textContentType(.URL)
                .submitLabel(.next)
                .focused($focus, equals: .address)
                .onSubmit { focus = .username }
                .plainEntry()
                .accessibilityIdentifier("nzbget.address")
        }
        LabeledContent("User Name") {
            TextField("User Name", text: $username, prompt: Text("Optional").foregroundStyle(theme.ink3))
                .textContentType(.username)
                .submitLabel(.next)
                .focused($focus, equals: .username)
                .onSubmit { focus = .password }
                .plainEntry()
                .accessibilityIdentifier("nzbget.username")
        }
        LabeledContent("Password") {
            SecureField("Password", text: $password, prompt: Text("Optional").foregroundStyle(theme.ink3))
                .textContentType(.password)
                .submitLabel(.done)
                .focused($focus, equals: .password)
                .onSubmit(test)
                .plainEntry()
                .accessibilityIdentifier("nzbget.password")
        }
    }

    private var parsed: Result<NZBGetConfig, BazarrConfig.Problem> {
        NZBGetConfig.parse(address: address, username: username, password: password)
    }

    private var draft: NZBGetConfig? { try? parsed.get() }

    /// A problem shows once the address is left, not while it is being typed.
    private var shownProblem: BazarrConfig.Problem? {
        guard case .failure(let problem) = parsed, !address.isEmpty, focus != .address else { return nil }
        return problem
    }

    private func test() {
        guard let draft else { return }
        focus = nil
        session.nzbget.save(draft)
        session.nzbget.test()
    }

    @ViewBuilder
    private func status(_ nzbget: NZBGetSettings) -> some View {
        switch nzbget.check {
        case _ where nzbget.config == nil:
            Text("Not set up. The password stays on this iPhone, in the Keychain like the Plex sign-in.")
                .foregroundStyle(theme.ink2)
        case .untested:
            Text("Not tested yet.").foregroundStyle(theme.ink2)
        case .testing:
            Text("Checking… Asking NZBGet for its version.").foregroundStyle(theme.ink2)
        case .connected(let version):
            StatusLine(symbol: "checkmark.circle.fill", tint: theme.positive, text: "Connected · NZBGet \(version).")
        case .failed(.badLogin):
            ProblemLine(text: "NZBGet refused the login. The address answers, but the user name or password is wrong.")
        case .failed(.notNZBGet):
            ProblemLine(text: "That is not NZBGet. The address answers, but not like NZBGet. Check the address and its port.")
        case .failed(.unreachable):
            ProblemLine(text: "Can't reach NZBGet. No answer from that address. Check it, and that this iPhone is on the same network.")
        }
    }
}

extension View {
    /// An address or login field in a settings row: nothing is corrected or capitalised, and it lines up with
    /// the values of the rows around it.
    func plainEntry() -> some View {
        textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .multilineTextAlignment(.trailing)
    }
}
