import MarqueeCore
import SwiftUI

/// Settings (DESIGN §8.7). Home rows and playback, audio and subtitle choices belong to the active Plex
/// profile; the theme and the integrations belong to the iPhone.
struct SettingsView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme
    @Environment(ThemeStore.self) private var store
    @State private var confirmingSignOut = false
    @State private var confirmingDelete = false
    @State private var showsBackup = false

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        @Bindable var session = session
        List {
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
                NavigationLink {
                    ServerListView()
                } label: {
                    LabeledContent("Server") {
                        Text(session.server?.name ?? "")
                            .foregroundStyle(theme.ink2)
                    }
                }
                .accessibilityIdentifier("settings.server")
            }
            .listRowBackground(theme.sheet)

            Section {
                NavigationLink {
                    AppearanceView()
                } label: {
                    LabeledContent {
                        Text(theme.name).foregroundStyle(theme.ink2)
                    } label: {
                        Text("Appearance")
                    }
                }
                .accessibilityIdentifier("settings.appearance")
            }
            .listRowBackground(theme.sheet)

            Section("Home") {
                NavigationLink {
                    HomeRowsView()
                } label: {
                    LabeledContent {
                        Text(session.settings.homeRows.isDefault ? "Default" : "Custom")
                            .foregroundStyle(theme.ink2)
                    } label: {
                        Text("Rows")
                    }
                }
                .accessibilityIdentifier("settings.homeRows")
            }
            .listRowBackground(theme.sheet)

            Section("Library") {
                NavigationLink {
                    FavoriteLibrariesView()
                } label: {
                    LabeledContent {
                        Text(session.settings.hiddenLibraries.isEmpty ? "All" : "Some")
                            .foregroundStyle(theme.ink2)
                    } label: {
                        Text("Favorite Libraries")
                    }
                }
                .accessibilityIdentifier("settings.favoriteLibraries")
                NavigationLink {
                    UnderPostersView()
                } label: {
                    LabeledContent {
                        Text(session.settings.posterLabels.summary)
                            .foregroundStyle(theme.ink2)
                    } label: {
                        Text("Under Posters")
                    }
                }
                .accessibilityIdentifier("settings.underPosters")
            }
            .listRowBackground(theme.sheet)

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

            Section("Integrations") {
                NavigationLink {
                    SpeechDockView()
                } label: {
                    LabeledContent("SpeechDock") {
                        Text(session.speechDock.origin == nil ? "Off" : "On")
                            .foregroundStyle(theme.ink2)
                    }
                }
                .accessibilityIdentifier("settings.speechDock")
                NavigationLink {
                    BazarrView()
                } label: {
                    LabeledContent("Bazarr") {
                        Text(session.bazarr.config == nil ? "Off" : "On")
                            .foregroundStyle(theme.ink2)
                    }
                }
                .accessibilityIdentifier("settings.bazarr")
                ForEach(ArrKind.allCases, id: \.self) { kind in
                    NavigationLink {
                        ArrView(kind: kind)
                    } label: {
                        LabeledContent(kind.appName) {
                            Text(session.arr.config(kind) == nil ? "Off" : "On")
                                .foregroundStyle(theme.ink2)
                        }
                    }
                    .accessibilityIdentifier("settings.\(kind.rawValue)")
                }
                NavigationLink {
                    NZBGetView()
                } label: {
                    LabeledContent("NZBGet") {
                        Text(session.nzbget.config == nil ? "Off" : "On")
                            .foregroundStyle(theme.ink2)
                    }
                }
                .accessibilityIdentifier("settings.nzbget")
                NavigationLink {
                    MDBListView()
                } label: {
                    LabeledContent("MDBList") {
                        Text(session.mdblist.isActive ? "On" : "Off")
                            .foregroundStyle(theme.ink2)
                    }
                }
                .accessibilityIdentifier("settings.mdblist")
                NavigationLink {
                    HomeLabberView()
                } label: {
                    LabeledContent("HomeLabber Quality Map") {
                        Text(session.homelabber.config == nil ? "Off" : "On")
                            .foregroundStyle(theme.ink2)
                    }
                }
                .accessibilityIdentifier("settings.homelabber")
                NavigationLink {
                    MRayView()
                } label: {
                    LabeledContent(MRayWording.name) {
                        Text(session.mray.isOn ? "On" : "Off")
                            .foregroundStyle(theme.ink2)
                    }
                }
                .accessibilityIdentifier("settings.mray")
                NavigationLink {
                    YouTubeTrailersView()
                } label: {
                    LabeledContent(YatteeWording.name) {
                        Text(session.trailers.isOn ? "On" : "Off")
                            .foregroundStyle(theme.ink2)
                    }
                }
                .accessibilityIdentifier("settings.yattee")
                NavigationLink {
                    SeerrView()
                } label: {
                    LabeledContent("Seerr") {
                        Text(session.seerr.isEnabled ? "On" : "Off")
                            .foregroundStyle(theme.ink2)
                    }
                }
                .accessibilityIdentifier("settings.seerr")
                NavigationLink {
                    CastView()
                } label: {
                    LabeledContent("Chromecast") {
                        Text(session.cast.isEnabled ? "On" : "Off")
                            .foregroundStyle(theme.ink2)
                    }
                }
                .accessibilityIdentifier("settings.cast")
                NavigationLink {
                    TVRemoteSettingsView()
                } label: {
                    LabeledContent("LumaTV Remote") {
                        Text(session.remote.isEnabled ? "On" : "Off")
                            .foregroundStyle(theme.ink2)
                    }
                }
                .accessibilityIdentifier("settings.remote")
                NavigationLink {
                    GlassesSettingsView()
                } label: {
                    LabeledContent("XR Glasses & TV") {
                        Text(session.glasses.isEnabled ? "On" : "Off")
                            .foregroundStyle(theme.ink2)
                    }
                }
                .accessibilityIdentifier("settings.glasses")
                NavigationLink {
                    LinkSettingsView()
                } label: {
                    LabeledContent("Linked Phones") {
                        Text(session.link.isEnabled ? "On" : "Off")
                            .foregroundStyle(theme.ink2)
                    }
                }
                .accessibilityIdentifier("settings.link")
                NavigationLink {
                    DiagnosticsView()
                } label: {
                    LabeledContent("Diagnostic Logs") {
                        Text(session.diagnostics.config == nil ? "Off" : "On")
                            .foregroundStyle(theme.ink2)
                    }
                }
                .accessibilityIdentifier("settings.diagnostics")
            }
            .listRowBackground(theme.sheet)

            Section {
                NavigationLink {
                    BackupSyncView()
                } label: {
                    LabeledContent("Backup & Sync") {
                        Text(session.backup.summary)
                            .foregroundStyle(theme.ink2)
                    }
                }
                .accessibilityIdentifier("settings.backup")
            }
            .listRowBackground(theme.sheet)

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

            Section {
                // Signing out is not something going wrong, so the row keeps the accent; the
                // confirmation carries the destructive style (DESIGN §5.2, §11).
                Button("Sign Out") {
                    confirmingSignOut = true
                }
                .foregroundStyle(theme.accentText)
                .accessibilityIdentifier("settings.signOut")
                // On the button, so the dialog points at the row that opened it.
                .signOutConfirmation(isPresented: $confirmingSignOut, session: session)
            }
            .listRowBackground(theme.sheet)

            Section {
                Button("Delete All Local Data", role: .destructive) {
                    confirmingDelete = true
                }
                .accessibilityIdentifier("settings.deleteData")
                .confirmationDialog("Delete all local data?", isPresented: $confirmingDelete, titleVisibility: .visible) {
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
