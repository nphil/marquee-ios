import Foundation
@testable import MarqueeCore

/// Plex metadata and queues of the titles behind the partner's and Nphil's playback reports, with the times Plex
/// and the files gave. Replay tests drive Core's decisions with these values, never with log text.
enum Replay {
    static func episode(
        _ ratingKey: String, number: Int, season: Int = 1, duration: Int, show: String = "100",
        markers: [[String: Any]] = [], chapters: [[String: Any]] = [], offset: Int = 0, viewed: Date? = nil
    ) throws -> PlexMetadata {
        var fields: [String: Any] = [
            "ratingKey": ratingKey, "type": "episode", "title": "Episode \(number)", "duration": duration,
            "grandparentRatingKey": show, "parentRatingKey": "\(show)-s\(season)", "parentIndex": season, "index": number,
            "viewOffset": offset, "Marker": markers, "Chapter": chapters,
        ]
        if let viewed {
            fields["lastViewedAt"] = Int(viewed.timeIntervalSince1970)
            fields["viewCount"] = 1
        }
        return try decode(PlexMetadata.self, fields)
    }

    static func marker(_ kind: String, _ start: Int, _ end: Int, final: Bool = false) -> [String: Any] {
        ["type": kind, "startTimeOffset": start, "endTimeOffset": end, "final": final]
    }

    static func chapter(_ name: String, _ start: Int, _ end: Int) -> [String: Any] {
        ["tag": name, "startTimeOffset": start, "endTimeOffset": end]
    }

    /// The Apothecary Diaries S2 E24 (item 18890): Plex's credits and the file's Ending chapter agree, and
    /// Part C, 101 s of story, follows them.
    static func apothecaryS2E24() throws -> PlexMetadata {
        try episode(
            "18890", number: 24, season: 2, duration: 1_424_021, show: "18000",
            markers: [marker("intro", 1752, 87_462), marker("credits", 1_234_440, 1_322_780)],
            chapters: [
                chapter("Opening", 0, 90_007), chapter("Part A", 90_007, 637_011), chapter("Part B", 637_011, 1_234_440),
                chapter("Ending", 1_234_440, 1_322_780), chapter("Part C", 1_322_780, 1_424_020),
            ]
        )
    }

    /// One-Punch Man S1 E9 (item 15505): the credits chapter holds Plex's first credits and a Preview follows it,
    /// then Plex's final credits. The intro is Plex's own marker; the "Intro" chapter's span is not in the log.
    static func opmS1E9(introMarker: Bool = true) throws -> PlexMetadata {
        try episode(
            "15505", number: 9, duration: 1_462_060, show: "15000",
            markers: (introMarker ? [marker("intro", 110_800, 201_512)] : [])
                + [marker("credits", 1_323_900, 1_363_900), marker("credits", 1_443_900, 1_462_100, final: true)],
            chapters: [
                chapter("Intro", 0, 110_800), chapter("Episode", 110_800, 1_320_000),
                chapter("End Credits", 1_320_000, 1_409_000), chapter("Preview", 1_409_000, 1_462_000),
            ]
        )
    }

    /// One-Punch Man S1 E10, the episode Up Next offers after `opmS1E9`.
    static func opmS1E10() throws -> PlexMetadata {
        try episode("15506", number: 10, duration: 1_470_000, show: "15000")
    }

    /// The One-Punch Man episode (item 15499) whose intro the partner's phone skipped in Picture in Picture (rfe15). Only
    /// the file's chapters mark it: "Title Sequence" is the intro and "End Credits" the ending.
    static func opmPiPEpisode() throws -> PlexMetadata {
        try episode(
            "15499", number: 2, duration: 1_472_148, show: "15000",
            chapters: [
                chapter("Start", 0, 77_000), chapter("Title Sequence", 77_000, 181_056), chapter("Scene 1", 181_056, 1_343_000),
                chapter("End Credits", 1_343_000, 1_472_200),
            ]
        )
    }

    /// The Apothecary Diaries S1 finale (item 22544): Plex's credits end 76 s before the file's end, with an
    /// epilogue after them (0.1.102).
    static func finale() throws -> PlexMetadata {
        try episode(
            "22544", number: 24, duration: 1_372_159, show: "18000",
            markers: [marker("credits", 1_265_500, 1_296_500)]
        )
    }

    static func queue(_ items: [PlexMetadata]) -> PlexPlayQueue {
        PlexPlayQueue(id: 1, selectedItemID: nil, selectedItemOffset: 0, totalCount: items.count, version: 1, items: items)
    }
}
