import Foundation
import Testing
@testable import MarqueeCore

struct SubtitlePresetsTests {
    private func style(_ changes: (inout SubtitleLook) -> Void = { _ in }) -> SubtitleStyle {
        var style = SubtitleStyle()
        changes(&style.look)
        return style
    }

    @Test func savingIsOfferedWhileNoPresetHasTheLook() throws {
        var style = style()
        #expect(style.selection == .builtIn(.blend) && !style.offersSave && style.resetTitle == nil)
        style.look.size = 150
        #expect(style.selection == .custom && style.offersSave && style.title == "Custom" && style.resetTitle == "Blend with Video")
        try style.save(as: "  Movie\n night ")
        let saved = try #require(style.presets.all.first)
        #expect(saved.name == "Movie night" && style.selection == .saved(saved) && !style.offersSave)
        // A built-in look with a reveal is not one of the presets, though the built-in stays the one in use.
        style.apply(.netflix)
        #expect(!style.offersSave)
        style.look.reveal = .word
        #expect(style.selection == .builtIn(.netflix) && style.offersSave)
    }

    @Test func aChangedPresetIsMarkedAndOnlyUpdatedWhenAsked() throws {
        var style = style { $0.colour = .yellow }
        try style.save(as: "Yellow")
        let saved = style.presets.all[0]
        style.look.size = 130
        #expect(style.selection == .changed(saved) && style.offersSave && style.title == "Yellow, changed" && style.resetTitle == "Yellow")
        #expect(style.presets.all == [saved])
        style.reset()
        #expect(style.selection == .saved(saved))
        style.look.size = 130
        style.update(saved.id)
        #expect(style.presets.all.map(\.look.size) == [130] && style.selection == .saved(style.presets.all[0]))
        // Applying it from another look brings back every setting, the reveal too.
        style.look.reveal = .line
        style.update(saved.id)
        style.apply(.classic)
        style.look.reveal = .off
        style.apply(saved.id)
        #expect(style.look.reveal == .line && style.look.size == 130 && style.look.colour == .yellow)
    }

    @Test func namesAreCheckedAgainstEveryOther() throws {
        var style = style { $0.size = 85 }
        try style.save(as: "Café")
        let id = style.presets.all[0].id
        #expect(style.presets.problem(with: " \n ") == .empty)
        #expect(style.presets.problem(with: String(repeating: "é", count: 24)) == nil)
        #expect(style.presets.problem(with: String(repeating: "é", count: 25)) == .tooLong)
        #expect(style.presets.problem(with: "netflix") == .builtIn("Netflix"))
        #expect(style.presets.problem(with: "CAFE") == .taken(id: id, name: "Café"))
        #expect(style.presets.problem(with: "cafe", for: id) == nil)
        #expect(throws: SubtitlePresets.Problem.taken(id: id, name: "Café")) { try style.save(as: "cafe") }
        style.look.size = 75
        try style.save(as: "cafe", replacing: id)
        #expect(style.presets.all.map(\.name) == ["cafe"] && style.presets.all[0].look.size == 75 && style.presets.all[0].id == id)
        try style.presets.rename(id, to: "Small")
        #expect(style.title == "Small")
    }

    @Test func tenIsTheLimitAndReplacingOneStillWorks() throws {
        var style = style()
        for number in 1...10 {
            style.look.edgeDistance = SubtitleLook.edgeDistances[number % 7]
            try style.save(as: "Look \(number)")
        }
        #expect(style.presets.all.first?.name == "Look 10" && style.presets.isFull)
        #expect(style.presets.problem(with: "Eleven") == .full)
        #expect(throws: SubtitlePresets.Problem.full) { try style.save(as: "Eleven") }
        let oldest = style.presets.all[9].id
        try style.save(as: "Eleven", replacing: oldest)
        #expect(style.presets.all.count == 10 && style.presets.all.first?.name == "Eleven" && style.presets["none"] == nil)
        style.presets.delete(oldest)
        #expect(!style.presets.isFull && style.presets.all.count == 9)
    }

    @Test func suggestionsNameWhatStandsOutAndAreFree() throws {
        #expect(style().suggestedName == "My Style")
        var style = style { ($0.size, $0.colour, $0.font) = (150, .yellow, .serif) }
        #expect(style.suggestedName == "Large Yellow Serif")
        try style.save(as: "large yellow serif")
        style.look.background = .window
        try style.presets.rename(style.presets.all[0].id, to: style.suggestedName)
        #expect(style.presets.all[0].name == "Large Yellow Serif Boxed")
        #expect(style.suggestedName == "Large Yellow Serif 2")
    }

    @Test func aStoredPresetIsNeverLostToWhatThisVersionCannotRead() throws {
        let json = #"""
        {"version": 7, "later": true, "presets": [
          {"id": "a", "name": "Neon", "look": {"preset": "neon", "colour": "ultraviolet", "font": "serif", "size": 1234, "glow": 3}},
          {"id": "b", "name": "A name longer than the limit of twenty-four", "look": 5},
          {"id": "a", "name": "Same id"}, 7, {}
        ]}
        """#
        let presets = try JSONDecoder().decode(SubtitlePresets.self, from: Data(json.utf8))
        #expect(presets.all.map(\.name) == ["Neon", "A name longer than the li", "Preset"].map { String($0.prefix(24)) })
        #expect(presets.all[0].look.font == .serif && presets.all[0].look.size == 200 && presets.all[0].look.colour == .white)
        #expect(presets.all[1].look == SubtitleLook())
        #expect(try JSONDecoder().decode(SubtitlePresets.self, from: JSONEncoder().encode(presets)) == presets)
    }

    @Test func presetsCrossPlatformsInABackup() throws {
        var style = style { ($0.font, $0.reveal) = (.avenirNext, .word) }
        try style.save(as: "Mine")
        let blob = try JSONEncoder().encode(style.presets)
        let phone = BackupPayload(platform: BackupPlatform.ios, appVersion: "1", entries: [
            BackupEntry(store: "defaults", key: "marquee.subtitles.presets.uuid", group: .profiles, value: .data(blob)),
            BackupEntry(store: "defaults", key: "marquee.settings.uuid", group: .profiles, value: .data(Data())),
        ])
        #expect(BackupContents(phone, restoringOn: BackupPlatform.ios).lines == [.init(title: "Profile settings", detail: "1 profile")])
        #expect(BackupScope.phone.classify(store: "defaults", key: "marquee.subtitles.presets.uuid")?.group == .profiles)
        let shared = BackupScope.subtitlePresets(fromPhone: phone.entries)
        #expect(shared == ["uuid": style.presets])

        let android = try JSONDecoder().decode(BackupPayload.self, from: JSONEncoder().encode(
            BackupPayload(platform: BackupPlatform.android, appVersion: "1", entries: [], subtitlePresets: shared.merging(["other": SubtitlePresets()]) { a, _ in a })
        ))
        #expect(BackupContents(android, restoringOn: BackupPlatform.ios).lines == [.init(title: "Subtitle presets", detail: "1 preset")])
        let plan = BackupRestore.plan(android)
        #expect(!plan.replacesAll && plan.entries.map(\.key) == ["marquee.subtitles.presets.uuid"])
        #expect(BackupScope.subtitlePresets(fromPhone: plan.entries) == shared)
    }
}
