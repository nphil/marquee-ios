import MarqueeCore
import SwiftUI

/// Settings (DESIGN §8.7). Home rows and playback, audio and subtitle choices belong to the active Plex
/// profile; the theme and the integrations belong to the iPhone. Each section is a view of its own: together
/// in one body they take most of a phone's stack.
struct SettingsView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme
    @Environment(ThemeStore.self) private var store
    @State private var showsBackup = false

    var body: some View {
        @Bindable var session = session
        List {
            AccountSection()
            AppearanceSection()
            HomeRowsSection()
            LibrarySection()
            PlaybackSection()
            IntegrationsSection()
            BackupSection()
            VersionSection()
            SignOutSection()
            DeleteDataSection()
        }
        .themedList(theme)
        .navigationTitle("Settings")
        .toolbarTitleDisplayMode(.inlineLarge)
        .sheet(isPresented: $session.showsProfileSwitcher) {
            ProfileSwitcher()
                .preferredColorScheme(store.presentationScheme(for: theme))
        }
        .navigationDestination(isPresented: $showsBackup) {
            BackupSyncView()
        }
        // A backup opened from Files lands on its page.
        .onAppear(perform: showOpenedBackup)
        .onChange(of: session.backup.pendingOpen) { showOpenedBackup() }
    }

    private func showOpenedBackup() {
        if session.backup.pendingOpen != nil, !session.backup.pageIsOpen { showsBackup = true }
    }
}

private struct AccountSection: View {
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme

    var body: some View {
        Section("Account") {
            Button {
                session.showsProfileSwitcher = true
            } label: {
                HStack(spacing: Space.s3) {
                    AvatarView(user: session.user, size: Size.target - Space.s2)
                    VStack(alignment: .leading, spacing: Space.s1) {
                        Text(session.user?.title ?? "Plex Account")
                            .foregroundStyle(theme.ink)
                        Text("Switch Profile")
                            .textRole(.caption)
                            .foregroundStyle(theme.ink2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("settings.profile")
            SettingsRow("Server", value: session.server?.name ?? "", id: "settings.server") { ServerListView() }
        }
        .listRowBackground(theme.sheet)
    }
}

private struct AppearanceSection: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Section {
            SettingsRow("Appearance", value: theme.name, id: "settings.appearance") { AppearanceView() }
        }
        .listRowBackground(theme.sheet)
    }
}

private struct HomeRowsSection: View {
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme

    var body: some View {
        Section("Home") {
            SettingsRow("Rows", value: session.settings.homeRows.isDefault ? "Default" : "Custom", id: "settings.homeRows") { HomeRowsView() }
        }
        .listRowBackground(theme.sheet)
    }
}

private struct LibrarySection: View {
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme

    var body: some View {
        Section("Library") {
            SettingsRow("Favorite Libraries", value: session.settings.hiddenLibraries.isEmpty ? "All" : "Some", id: "settings.favoriteLibraries") { FavoriteLibrariesView() }
            SettingsRow("Under Posters", value: session.settings.posterLabels.summary, id: "settings.underPosters") { UnderPostersView() }
        }
        .listRowBackground(theme.sheet)
    }
}

private struct PlaybackSection: View {
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme

    var body: some View {
        Section {
            NavigationLink("Video & Playback") {
                VideoPlaybackSettingsView()
            }
            .accessibilityIdentifier("settings.video")
            NavigationLink("Audio & Subtitles") {
                AudioSubtitleSettingsView()
            }
            .accessibilityIdentifier("settings.audio")
            NavigationLink("Saved to iPhone") {
                DownloadSettingsView()
            }
            .accessibilityIdentifier("settings.downloads")
        } header: {
            Text("Playback")
        } footer: {
            Text("Saved for \(session.user?.title ?? "this profile").")
                .foregroundStyle(theme.ink2)
        }
        .listRowBackground(theme.sheet)
    }
}

private struct IntegrationsSection: View {
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme

    var body: some View {
        Section("Integrations") {
            SettingsRow("SpeechDock", value: session.speechDock.origin == nil ? "Off" : "On", id: "settings.speechDock") { SpeechDockView() }
            SettingsRow("Bazarr", value: session.bazarr.config == nil ? "Off" : "On", id: "settings.bazarr") { BazarrView() }
            ForEach(ArrKind.allCases, id: \.self) { kind in
                SettingsRow(kind.appName, value: session.arr.config(kind) == nil ? "Off" : "On", id: "settings.\(kind.rawValue)") { ArrView(kind: kind) }
            }
            SettingsRow("NZBGet", value: session.nzbget.config == nil ? "Off" : "On", id: "settings.nzbget") { NZBGetView() }
            SettingsRow("MDBList", value: session.mdblist.isActive ? "On" : "Off", id: "settings.mdblist") { MDBListView() }
            SettingsRow("HomeLabber Quality Map", value: session.homelabber.config == nil ? "Off" : "On", id: "settings.homelabber") { HomeLabberView() }
            SettingsRow(MRayWording.name, value: session.mray.isOn ? "On" : "Off", id: "settings.mray") { MRayView() }
            SettingsRow(YatteeWording.name, value: session.trailers.isOn ? "On" : "Off", id: "settings.yattee") { YouTubeTrailersView() }
            SettingsRow("Seerr", value: session.seerr.isEnabled ? "On" : "Off", id: "settings.seerr") { SeerrView() }
            SettingsRow("Chromecast", value: session.cast.isEnabled ? "On" : "Off", id: "settings.cast") { CastView() }
            SettingsRow("LumaTV Remote", value: session.remote.isEnabled ? "On" : "Off", id: "settings.remote") { TVRemoteSettingsView() }
            SettingsRow("XR Glasses & TV", value: session.glasses.isEnabled ? "On" : "Off", id: "settings.glasses") { GlassesSettingsView() }
            SettingsRow("Linked Phones", value: session.link.isEnabled ? "On" : "Off", id: "settings.link") { LinkSettingsView() }
            SettingsRow("Diagnostic Logs", value: session.diagnostics.config == nil ? "Off" : "On", id: "settings.diagnostics") { DiagnosticsView() }
        }
        .listRowBackground(theme.sheet)
    }
}

private struct BackupSection: View {
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme

    var body: some View {
        Section {
            SettingsRow("Backup & Sync", value: session.backup.summary, id: "settings.backup") { BackupSyncView() }
        }
        .listRowBackground(theme.sheet)
    }
}

private struct VersionSection: View {
    @Environment(\.theme) private var theme

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        Section("About") {
            LabeledContent {
                Text(version).foregroundStyle(theme.ink2)
            } label: {
                Text("Version")
            }
            NavigationLink("Open-Source Notices") {
                NoticesView()
            }
            .accessibilityIdentifier("settings.notices")
        }
        .listRowBackground(theme.sheet)
    }
}

private struct SignOutSection: View {
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme
    @State private var confirming = false

    var body: some View {
        Section {
            // Signing out is not something going wrong, so the row keeps the accent; the
            // confirmation carries the destructive style (DESIGN §5.2, §11).
            Button("Sign Out") {
                confirming = true
            }
            .foregroundStyle(theme.accentText)
            .accessibilityIdentifier("settings.signOut")
            // On the button, so the dialog points at the row that opened it.
            .signOutConfirmation(isPresented: $confirming, session: session)
        }
        .listRowBackground(theme.sheet)
    }
}

private struct DeleteDataSection: View {
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme
    @Environment(ThemeStore.self) private var store
    @State private var confirming = false

    var body: some View {
        Section {
            Button("Delete All Local Data", role: .destructive) {
                confirming = true
            }
            .accessibilityIdentifier("settings.deleteData")
            .confirmationDialog("Delete all local data?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Delete All Local Data", role: .destructive) {
                    let store = store
                    Task {
                        await session.deleteAllLocalData()
                        store.reset()
                    }
                }
                .accessibilityIdentifier("settings.deleteData.confirm")
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This signs out and removes everything Marquee keeps on this iPhone: the sign-in, every profile's settings, remembered tracks, themes, Live TV lists, paired TVs, linked phones, cached artwork and the diagnostic log. Nothing on the Plex server changes. Backup files stay where they were saved, and the key that opens them stays in the Keychain.")
            }
        } footer: {
            Text("Signs out and returns Marquee to how it was when first installed.")
                .foregroundStyle(theme.ink2)
        }
        .listRowBackground(theme.sheet)
    }
}

/// A row that opens a page, with what is chosen there at its end.
private struct SettingsRow<Page: View>: View {
    @Environment(\.theme) private var theme
    private let title: String
    private let value: String
    private let id: String
    private let page: () -> Page

    init(_ title: String, value: String, id: String, @ViewBuilder page: @escaping () -> Page) {
        self.title = title
        self.value = value
        self.id = id
        self.page = page
    }

    var body: some View {
        NavigationLink(destination: page) {
            LabeledContent(title) {
                Text(value).foregroundStyle(theme.ink2)
            }
        }
        .accessibilityIdentifier(id)
    }
}

extension View {
    /// A system inset-grouped list on the theme's canvas, rows 56 pt minimum, under the chosen header style.
    /// A partial sheet passes `onCanvas: false` to keep the system glass behind it (DESIGN §6) and the soft
    /// edge with it.
    func themedList(_ theme: Theme, onCanvas: Bool = true) -> some View {
        listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(onCanvas ? theme.canvas : .clear)
            .foregroundStyle(theme.ink, theme.ink2)
            .environment(\.defaultMinListRowHeight, Size.rowMin)
            .scrollHeader(band: onCanvas)
    }
}
