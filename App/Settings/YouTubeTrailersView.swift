import MarqueeCore
import SwiftUI

/// The YouTube trailers integration (DESIGN §8.7): the switch, the Yattee server's address and login, and whether it
/// answers.
struct YouTubeTrailersView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme
    @State private var address = ""
    @State private var username = ""
    @State private var password = ""
    @State private var loaded = false
    @FocusState private var focus: Field?

    private enum Field { case address, username, password }

    var body: some View {
        let trailers = session.trailers
        List {
            Section {
                Toggle(YatteeWording.name, isOn: Binding(get: { trailers.isOn }, set: { on in
                    focus = nil
                    trailers.setOn(on)
                }))
                .accessibilityIdentifier("yattee.enabled")
            } footer: {
                Text(YatteeWording.row)
                    .foregroundStyle(theme.ink2)
            }
            .listRowBackground(theme.sheet)

            Section {
                fields
            } header: {
                Text("Yattee Server")
                    .foregroundStyle(theme.ink2)
            } footer: {
                if let problem = shownProblem {
                    ProblemLine(text: problem.message)
                        .accessibilityIdentifier("yattee.problem")
                }
            }
            .listRowBackground(theme.sheet)
            .labeledContentStyle(.field)

            if trailers.settings.activeConfig != nil {
                Section {
                    status(trailers.check)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("yattee.status")
                    Button("Test Connection") {
                        focus = nil
                        trailers.connect()
                    }
                    .disabled(trailers.check == .checking)
                    .accessibilityIdentifier("yattee.check")
                }
                .listRowBackground(theme.sheet)
            }

            Section {} footer: {
                Text(YatteeWording.note)
                    .foregroundStyle(theme.ink2)
            }
        }
        .themedList(theme)
        .navigationTitle(YatteeWording.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            address = trailers.settings.config?.address.absoluteString ?? ""
            username = trailers.settings.config?.username ?? ""
            password = trailers.settings.config?.password ?? ""
            if trailers.check == .untested { trailers.connect() }
        }
        // All fields empty forgets the server; anything half typed leaves the saved one alone.
        .onChange(of: [address, username, password]) { _, fields in
            guard loaded else { return }
            if case .success(let config) = parsed {
                trailers.save(config)
            } else if fields.allSatisfy(\.isEmpty) {
                trailers.save(nil)
            }
        }
        // The server is asked once typing is over, not at every key.
        .onChange(of: focus) { _, focus in
            if focus == nil, trailers.check == .untested { trailers.connect() }
        }
    }

    @ViewBuilder
    private var fields: some View {
        LabeledContent("Address") {
            TextField("Address", text: $address, prompt: prompt("https://yattee.example.com"))
                .keyboardType(.URL)
                .textContentType(.URL)
                .submitLabel(.next)
                .focused($focus, equals: .address)
                .onSubmit { focus = .username }
                .modifier(PlainEntry())
                .accessibilityIdentifier("yattee.address")
        }
        LabeledContent("User Name") {
            TextField("User Name", text: $username, prompt: prompt("Required"))
                .textContentType(.username)
                .submitLabel(.next)
                .focused($focus, equals: .username)
                .onSubmit { focus = .password }
                .modifier(PlainEntry())
                .accessibilityIdentifier("yattee.username")
        }
        LabeledContent("Password") {
            SecureField("Password", text: $password, prompt: prompt("Required"))
                .textContentType(.password)
                .submitLabel(.done)
                .focused($focus, equals: .password)
                .modifier(PlainEntry())
                .accessibilityIdentifier("yattee.password")
        }
    }

    private struct PlainEntry: ViewModifier {
        func body(content: Content) -> some View {
            content
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .multilineTextAlignment(.trailing)
        }
    }

    private func prompt(_ text: String) -> Text {
        Text(verbatim: text).foregroundStyle(theme.ink3)
    }

    private var parsed: Result<YatteeConfig, YatteeConfig.Problem> {
        YatteeConfig.parse(address: address, username: username, password: password)
    }

    /// A problem shows once its field is left, not while it is being typed.
    private var shownProblem: YatteeConfig.Problem? {
        guard case .failure(let problem) = parsed else { return nil }
        return switch problem {
        case .username: username.isEmpty || focus == .username ? nil : problem
        case .password: password.isEmpty || focus == .password ? nil : problem
        default: address.isEmpty || focus == .address ? nil : problem
        }
    }

    @ViewBuilder
    private func status(_ check: TrailerCenter.Check) -> some View {
        switch check {
        case .untested, .checking:
            HStack {
                Text(YatteeWording.checking)
                    .foregroundStyle(theme.ink2)
                Spacer()
                ProgressView()
            }
        case .connected:
            StatusLine(symbol: "checkmark.circle.fill", tint: theme.positive, text: YatteeWording.connected)
        case .failed(let error):
            ProblemLine(text: error.message)
        }
    }
}
