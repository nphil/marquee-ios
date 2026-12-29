import MarqueeCore
import SwiftUI

/// Home's profile button (DESIGN §8.1): the profile's photo in an accent ring. Its menu opens what belongs to
/// the profile (Watchlist, My Requests, Saved), any other place that is not a tab, the profiles and Settings.
/// It stands on its own, without the bar's glass capsule (HomeView), so the ring reads as the edge.
struct ProfileButton: View {
    @Environment(AppSession.self) private var session
    @Environment(ThemeStore.self) private var store
    @Environment(\.theme) private var theme
    @Environment(\.tabSelection) private var tabs
    @Environment(\.openDestination) private var openDestination
    @State private var switchesProfile = false

    /// The profile's own places, always, then the ones taken off the tab bar.
    private var places: [Destination] {
        let own: [Destination] = [.watchlist, .requests, .saved]
        return own + store.tabLayout.order.filter { !own.contains($0) && !tabs.isTab($0) }
    }

    var body: some View {
        Menu {
            Section {
                ForEach(places) { place in
                    Button(place.title, systemImage: place.systemImage) { openDestination(place) }
                }
            }
            Section {
                Button("Switch Profile", systemImage: "person.2") { switchesProfile = true }
                Button("Settings", systemImage: "gearshape") { session.showsSettings = true }
            }
        } label: {
            // The photo, a gap and a 2 pt ring fill exactly the bar item's height (`Size.barButton`); a taller
            // frame is cut by the bar, at rest and in the sheet's zoom back into the button.
            AvatarView(user: session.user, size: Size.barButton - 2 * Space.s1)
                .padding(Space.s1)
                .overlay(Circle().strokeBorder(theme.accent, lineWidth: 2))
                .frame(width: Size.barButton, height: Size.barButton)
                .contentShape(Circle())
        }
        .accessibilityLabel("Profile")
        .accessibilityValue(session.user?.title ?? "")
        .accessibilityHint("Watchlist, requests, saved titles and settings.")
        .accessibilityShowsLargeContentViewer {
            Label("Profile", systemImage: "person.crop.circle")
        }
        .accessibilityIdentifier("profile.button")
        .sheet(isPresented: $switchesProfile) {
            ProfileSwitcher()
                .preferredColorScheme(store.presentationScheme(for: theme))
        }
        .diagPresentation("profiles", isPresented: switchesProfile)
    }
}

/// Closes Settings from the profile button's corner and at its size, so the sheet shrinks back into the round photo.
struct SettingsCloseButton: View {
    let close: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: close) {
            Image(systemName: "xmark")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.ink)
                .frame(width: Size.barButton, height: Size.barButton)
                .background(theme.glassRaised, in: Circle())
                .overlay(Circle().strokeBorder(theme.edge, lineWidth: 1))
                // 44 pt to touch.
                .contentShape(Circle().inset(by: -Space.s1))
        }
        .buttonStyle(PressButtonStyle(cornerRadius: Size.barButton / 2))
        // The profile button is a menu, which the bar sets this much further in.
        .padding(.trailing, Space.s2)
        .accessibilityLabel("Close")
        .accessibilityShowsLargeContentViewer {
            Label("Close", systemImage: "xmark")
        }
        .accessibilityIdentifier("settings.close")
    }
}

/// The Plex Home's profiles in a sheet (DESIGN §7). A protected profile asks for its PIN on a page
/// pushed inside the sheet; the sheet closes once the switch is done.
struct ProfileSwitcher: View {
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var path: [PlexHomeUser] = []
    @State private var detent = PresentationDetent.medium
    @State private var switching: PlexHomeUser?
    @State private var failed: PlexHomeUser?

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    ForEach(profiles) { profile in
                        Button {
                            pick(profile)
                        } label: {
                            ProfileRow(profile: profile, isCurrent: profile.uuid == session.user?.uuid, isSwitching: profile == switching)
                        }
                        .disabled(switching != nil)
                        .accessibilityIdentifier("profile.\(profile.uuid)")
                    }
                }
                .listRowBackground(theme.sheet)

                if let failed {
                    Section {
                        HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .foregroundStyle(theme.danger)
                                .accessibilityHidden(true)
                            Text("Couldn't switch to \(failed.title). Check the connection and try again.")
                                .foregroundStyle(theme.ink)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("profile.failed")
                    }
                    .listRowBackground(theme.sheet)
                }
            }
            // A partial sheet keeps the system glass; at full height iOS makes the sheet opaque and the
            // list takes the canvas (DESIGN §6). A landscape phone always shows the sheet at full height.
            .themedList(theme, onCanvas: detent == .large || verticalSizeClass == .compact)
            .navigationTitle("Profiles")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                        .accessibilityIdentifier("profile.close")
                }
            }
            .navigationDestination(for: PlexHomeUser.self) { profile in
                PINPadView(profile: profile) { dismiss() }
            }
        }
        // The keypad needs the full height, so the PIN page allows only that.
        .presentationDetents(path.isEmpty ? [.medium, .large] : [.large], selection: $detent)
    }

    /// An account outside a Plex Home has no list; it shows itself.
    private var profiles: [PlexHomeUser] {
        if !session.homeUsers.isEmpty { return session.homeUsers }
        return session.user.map { [$0] } ?? []
    }

    private func pick(_ profile: PlexHomeUser) {
        guard profile.uuid != session.user?.uuid else {
            dismiss()
            return
        }
        failed = nil
        if profile.isProtected {
            detent = .large
            path.append(profile)
            return
        }
        switching = profile
        Task {
            do {
                try await session.switchUser(profile, pin: nil)
                Haptics.success()
                dismiss()
            } catch {
                Haptics.error()
                failed = profile
            }
            switching = nil
        }
    }
}

private struct ProfileRow: View {
    let profile: PlexHomeUser
    let isCurrent: Bool
    let isSwitching: Bool

    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: Space.s3) {
            AvatarView(user: profile, size: Size.target - Space.s2)
            VStack(alignment: .leading, spacing: Space.s1) {
                Text(profile.title)
                    .textRole(.headline)
                    .foregroundStyle(theme.ink)
                if profile.isRestricted {
                    Text("Restricted")
                        .textRole(.caption)
                        .foregroundStyle(theme.ink2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isSwitching {
                ProgressView()
            } else if isCurrent {
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(theme.accentText)
                    .accessibilityHidden(true)
            } else if profile.isProtected {
                Image(systemName: "lock.fill")
                    .foregroundStyle(theme.ink2)
                    .accessibilityLabel("Needs a PIN")
            }
        }
        .frame(minHeight: Size.rowMin)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}
