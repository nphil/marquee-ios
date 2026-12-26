import MarqueeCore
import SwiftUI

/// The row that opens the full track list.
struct TracksRow: View {
    let tracks: MediaTracks
    let open: @MainActor () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: open) {
            HStack(spacing: Space.s3) {
                VStack(alignment: .leading, spacing: Space.s1 / 2) {
                    Text("Audio & Subtitles")
                        .textRole(.headline)
                        .foregroundStyle(theme.ink)
                    Text(summary)
                        .textRole(.label)
                        .foregroundStyle(theme.ink2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(theme.ink2)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: Size.rowMin)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var summary: String {
        let audio = tracks.audio.first(where: \.isDefault) ?? tracks.audio.first
        let subtitles = tracks.visibleSubtitles.count
        return [
            audio?.label,
            subtitles == 0 ? "No subtitles" : (subtitles == 1 ? "1 subtitle" : "\(subtitles) subtitles"),
        ]
        .compactMap(\.self)
        .joined(separator: " · ")
    }
}

/// Every audio and subtitle track in technical terms (DESIGN §8.3 item 6): codec and channels, PCM and
/// Dolby chips, and the picture format only on image subtitles.
struct TracksSheet: View {
    let tracks: MediaTracks

    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if !tracks.audio.isEmpty {
                    Section("Audio") {
                        ForEach(tracks.audio) { track in
                            TrackRow(title: track.label, detail: Self.audioDetail(track), chips: Self.audioChips(track))
                        }
                    }
                }
                if !tracks.visibleSubtitles.isEmpty {
                    Section("Subtitles") {
                        ForEach(tracks.visibleSubtitles) { track in
                            TrackRow(title: track.label, detail: Self.subtitleDetail(track), chips: Self.subtitleChips(track))
                        }
                    }
                }
            }
            .themedList(theme)
            .navigationTitle("Audio & Subtitles")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private static func audioDetail(_ track: AudioTrack) -> String {
        [track.codec.uppercased(), channelLayout(track.channels)].compactMap(\.self).joined(separator: " · ")
    }

    private static func audioChips(_ track: AudioTrack) -> [String] {
        let codec = track.codec.lowercased()
        var chips: [String] = []
        if codec.hasPrefix("pcm") { chips.append("PCM") }
        if ["ac3", "eac3", "truehd"].contains(codec) { chips.append("Dolby") }
        if track.title?.localizedCaseInsensitiveContains("Atmos") == true { chips.append("Atmos") }
        return chips + track.badges.map(\.rawValue)
    }

    private static func subtitleDetail(_ track: SubtitleTrack) -> String {
        track.isExternal ? track.codec.uppercased() + " · External file" : track.codec.uppercased()
    }

    private static func subtitleChips(_ track: SubtitleTrack) -> [String] {
        (track.imageFormat.map { [$0] } ?? []) + track.badges.map(\.rawValue)
    }

    private static func channelLayout(_ channels: Int?) -> String? {
        switch channels {
        case nil: nil
        case 1: "Mono"
        case 2: "Stereo"
        case 6: "5.1"
        case 8: "7.1"
        case let count?: "\(count) channels"
        }
    }
}

private struct TrackRow: View {
    let title: String
    let detail: String
    let chips: [String]

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Text(title)
                .textRole(.headline)
                .foregroundStyle(theme.ink)
            Text(detail)
                .textRole(.label)
                .foregroundStyle(theme.ink2)
            if !chips.isEmpty {
                ChipFlow {
                    ForEach(chips, id: \.self) { Chip(title: $0) }
                }
            }
        }
        .padding(.vertical, Space.s1)
        .listRowBackground(theme.sheet)
        .accessibilityElement(children: .combine)
    }
}
