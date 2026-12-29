import MarqueeCore
import SwiftUI

/// What the player is doing, as M-Ray needs to know it.
enum MRayMoment: Equatable {
    case playing(MRayTitle)
    case paused(MRayTitle, positionMs: Int, ownCast: [MRayPerson])
    /// Seeking, waiting, or the viewer went back to the usual controls.
    case away
    /// Nothing M-Ray can show: no title, or the picture is not on this screen.
    case closed
}

/// The M-Ray plugin: its server, whether it is on, what the server last said, and what the pause screen shows.
/// While it is off nothing is sent.
@MainActor @Observable
final class MRayCenter {
    enum Check: Equatable {
        case untested
        case checking
        case connected(MRayStatus)
        case failed(MRayError)
    }

    private enum Event {
        case settings(MRaySettings)
        case moment(MRayMoment)
        case read(Int)
        case forget
    }

    private(set) var settings: MRaySettings
    private(set) var check = Check.untested
    private(set) var state = MRayState.hidden
    /// Told when the pause screen's content changes.
    @ObservationIgnored weak var player: PlayerModel?

    @ObservationIgnored private let storage: SessionStorage
    @ObservationIgnored private let transport: any PlexTransport
    @ObservationIgnored private let events: AsyncStream<Event>.Continuation
    @ObservationIgnored private var checkTask: Task<Void, Never>?

    /// `readFile` keeps which facts were read; nil keeps it until the app ends.
    init(storage: SessionStorage, transport: any PlexTransport, readFile: URL?) {
        self.storage = storage
        self.transport = transport
        let saved = storage.mray
        settings = saved
        let engine = MRayEngine(transport: transport)
        let (stream, continuation) = AsyncStream.makeStream(of: Event.self)
        events = continuation
        // One reader each, for the app's life: the moments stay in order, and the engine's updates end for good
        // with their first reader.
        Task {
            if let readFile { await engine.remember(in: readFile) }
            await engine.apply(saved)
            for await event in stream {
                switch event {
                case .settings(let settings): await engine.apply(settings)
                // VideoEngine does not say where a remux's first keyframe is, so none is passed on.
                case .moment(.playing(let title)): await engine.playing(title)
                case .moment(.paused(let title, let ms, let cast)): await engine.paused(title, positionMs: ms, ownCast: cast)
                case .moment(.away): await engine.seeking()
                case .moment(.closed): await engine.closed()
                case .read(let fact): await engine.read(fact)
                case .forget: await engine.forget()
                }
            }
        }
        Task { [weak self] in
            for await state in engine.updates { self?.show(state) }
        }
    }

    var isOn: Bool { settings.isOn }

    /// On, with a server to ask.
    var isActive: Bool { settings.activeConfig != nil }

    func report(_ moment: MRayMoment) {
        guard isActive else { return }
        events.yield(.moment(moment))
    }

    /// A fact was on screen for `MRayTrivia.readingTime`.
    func read(_ fact: MRayTrivia) {
        guard isActive, let id = fact.id else { return }
        events.yield(.read(id))
    }

    /// Drops the server and what was read, for Delete All Local Data.
    func eraseAll() {
        setOn(false)
        save(nil)
        events.yield(.forget)
    }

    func setOn(_ on: Bool) {
        guard on != settings.isOn else { return }
        Diag.event(.integration, "mray.switch", ["on": on])
        change { $0.isOn = on }
        if on { connect() }
    }

    /// Saves the address and token without asking the server anything.
    func save(_ config: MRayConfig?) {
        guard config != settings.config else { return }
        change { $0.config = config }
    }

    /// Turns M-Ray on at the server, which also tells whether the address and token are right.
    func connect() {
        ask(announced: true) { try await $0.enable() }
    }

    /// The status again, while the page is open.
    func refresh() {
        guard check != .checking else { return }
        ask(announced: false) { try await $0.status() }
    }

    private func change(_ edit: (inout MRaySettings) -> Void) {
        checkTask?.cancel()
        check = .untested
        edit(&settings)
        storage.mray = settings
        events.yield(.settings(settings))
    }

    private func ask(announced: Bool, _ request: @escaping @Sendable (MRayClient) async throws -> MRayStatus) {
        guard let config = settings.activeConfig else { return }
        checkTask?.cancel()
        if announced { check = .checking }
        let client = MRayClient(config: config, transport: transport)
        checkTask = Task {
            let result: Check
            do {
                result = .connected(try await request(client))
            } catch {
                result = .failed(error as? MRayError ?? .unreachable)
                if !Task.isCancelled { Diag.event(.integration, "mray.check.failed", ["error": error], .warning) }
            }
            guard !Task.isCancelled else { return }
            check = result
        }
    }

    private func show(_ state: MRayState) {
        self.state = state
        player?.mrayChanged()
    }
}

/// The M-Ray integration (DESIGN §8.7): the switch, the server's address and token, and what the server says.
struct MRayView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme
    @State private var address = ""
    @State private var token = ""
    @State private var loaded = false
    @FocusState private var focus: Field?

    private enum Field { case address, token }

    var body: some View {
        let mray = session.mray
        List {
            Section {
                Toggle(MRayWording.name, isOn: Binding(get: { mray.isOn }, set: { on in
                    focus = nil
                    mray.setOn(on)
                }))
                .accessibilityIdentifier("mray.enabled")
            } footer: {
                Text(MRayWording.row)
                    .foregroundStyle(theme.ink2)
            }
            .listRowBackground(theme.sheet)

            Section {
                LabeledContent("Address") {
                    TextField("Address", text: $address, prompt: Text(verbatim: "http://192.168.1.10:8090").foregroundStyle(theme.ink3))
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .multilineTextAlignment(.trailing)
                        .submitLabel(.next)
                        .focused($focus, equals: .address)
                        .onSubmit { focus = .token }
                        .accessibilityIdentifier("mray.address")
                }
                LabeledContent("Token") {
                    SecureField("Token", text: $token, prompt: Text("Required").foregroundStyle(theme.ink3))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .multilineTextAlignment(.trailing)
                        .submitLabel(.done)
                        .focused($focus, equals: .token)
                        .accessibilityIdentifier("mray.token")
                }
            } footer: {
                if let problem = shownProblem {
                    ProblemLine(text: Self.text(for: problem))
                        .accessibilityIdentifier("mray.problem")
                }
            }
            .listRowBackground(theme.sheet)
            .labeledContentStyle(.field)

            if mray.isActive {
                Section {
                    status(mray.check)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("mray.status")
                    if case .connected(let status) = mray.check, let amazon = status.amazon {
                        LabeledContent("Amazon") {
                            Text(amazon.label)
                                .foregroundStyle(theme.ink2)
                        }
                        .accessibilityIdentifier("mray.amazon")
                        if amazon.configured {
                            Text(amazon.usageLine)
                                .monospacedDigit()
                                .foregroundStyle(theme.ink2)
                                .accessibilityIdentifier("mray.usage")
                        }
                    }
                }
                .listRowBackground(theme.sheet)
            } else if mray.isOn {
                Section {
                    Text(MRayWording.needsServer)
                        .foregroundStyle(theme.ink2)
                        .accessibilityIdentifier("mray.needsServer")
                }
                .listRowBackground(theme.sheet)
            }

            Section {} footer: {
                Text(MRayWording.offNote)
                    .foregroundStyle(theme.ink2)
            }
        }
        .themedList(theme)
        .navigationTitle(MRayWording.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            address = mray.settings.config?.address.absoluteString ?? ""
            token = mray.settings.config?.token ?? ""
        }
        // Both fields empty forgets the server; anything half typed leaves the saved one alone.
        .onChange(of: address + "\n" + token) {
            guard loaded else { return }
            if case .success(let config) = parsed { mray.save(config) } else if address.isEmpty, token.isEmpty { mray.save(nil) }
        }
        // The server is asked once typing is over, not at every key.
        .onChange(of: focus) { _, focus in
            if focus == nil, mray.check == .untested { mray.connect() }
        }
        .task(id: mray.settings.activeConfig) {
            guard mray.isActive else { return }
            if focus == nil, mray.check == .untested { mray.connect() }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                if !Task.isCancelled, focus == nil { mray.refresh() }
            }
        }
    }

    private var parsed: Result<MRayConfig, MRayConfig.Problem> {
        MRayConfig.parse(address: address, token: token)
    }

    /// A problem shows once its field is left, not while it is being typed.
    private var shownProblem: MRayConfig.Problem? {
        guard case .failure(let problem) = parsed else { return nil }
        if problem == .token {
            return token.isEmpty || focus == .token ? nil : problem
        }
        return address.isEmpty || focus == .address ? nil : problem
    }

    @ViewBuilder
    private func status(_ check: MRayCenter.Check) -> some View {
        switch check {
        case .untested, .checking:
            HStack {
                Text(MRayWording.checking)
                    .foregroundStyle(theme.ink2)
                Spacer()
                ProgressView()
            }
        case .connected:
            StatusLine(symbol: "checkmark.circle.fill", tint: theme.positive, text: MRayWording.connected)
        case .failed(let error):
            ProblemLine(text: error.message)
        }
    }

    static func text(for problem: MRayConfig.Problem) -> String {
        switch problem {
        case .scheme: "The address must start with https:// or http://."
        case .host: "That is not a valid address."
        case .plaintext: "Plain http:// is only for addresses on your home network. Use https:// for any other."
        case .token: "That is not a valid token."
        }
    }
}
