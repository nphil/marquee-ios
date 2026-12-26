import Foundation
import Testing
@testable import MarqueeCore

struct SubtitleLookTests {
    @Test func aBuiltInPresetPutsBackEverySettingButTheRevealAndFileStyling() {
        var look = SubtitleLook(preset: .classic)
        look.size = 200
        look.reveal = .word
        look.keepsFileStyling = true
        look.apply(.classic)
        #expect(look.preset == .classic && look.background == .lineBox && look.size == 100)
        #expect(look.reveal == .word && look.keepsFileStyling)
    }

    @Test func fileStylingIsOffUnlessChosen() throws {
        #expect(!SubtitleLook().keepsFileStyling)
        // What was stored while keeping was the default does not count as a choice.
        let old = Data(#"{"preset":"blend","keepsFileStyling":true}"#.utf8)
        #expect(!(try JSONDecoder().decode(SubtitleLook.self, from: old)).keepsFileStyling)
        var chosen = SubtitleLook()
        chosen.keepsFileStyling = true
        #expect(try JSONDecoder().decode(SubtitleLook.self, from: JSONEncoder().encode(chosen)).keepsFileStyling)
    }

    @Test func storedLooksKeepCustomAndSurviveUnknownValues() throws {
        var custom = SubtitleLook(preset: .netflix)
        custom.edgeWidth = 6
        let decoded = try JSONDecoder().decode(SubtitleLook.self, from: JSONEncoder().encode(custom))
        #expect(decoded == custom)

        let unknown = try JSONDecoder().decode(SubtitleLook.self, from: Data(#"{"preset":"neon","font":"comic","size":128,"opacity":7000}"#.utf8))
        #expect(unknown.preset == .blend && unknown.font == .standard && unknown.size == 130 && unknown.opacity == 100)

        let old = Data(#"{"size":"large","colour":"yellow","edge":"shadow","isBold":false}"#.utf8)
        #expect(try JSONDecoder().decode(SubtitleLook.self, from: old) == SubtitleLook())
    }

    @Test func whatAndroidStoredUntil020IsTheSameLook() throws {
        func read(_ json: String) throws -> SubtitleLook { try JSONDecoder().decode(SubtitleLook.self, from: Data(json.utf8)) }
        let print = #"{"preset":"LargePrint","font":"Legible","bold":true,"size":150,"colour":"White","opacity":100,"edge":"Outline","box":false,"boxOpacity":75,"softens":false,"reveal":"Word","keepsFileStyling":true}"#
        var expected = SubtitleLook(preset: .largePrint)
        expected.reveal = .word
        expected.keepsFileStyling = true
        #expect(try read(print).isSame(as: expected))
        let changed = #"{"preset":"HighContrast","font":"Legible","bold":true,"size":130,"colour":"SoftWhite","opacity":100,"edge":"DropShadow","box":true,"boxOpacity":90,"softens":false,"reveal":"Off","keepsFileStyling":false}"#
        expected = SubtitleLook(preset: .highContrast)
        (expected.size, expected.colour, expected.edge) = (130, .softWhite, .dropShadow)
        #expect(try read(changed) == expected)
    }

    @Test func allFontChoicesRoundTripWithoutChangingExistingIdentifiers() throws {
        #expect(SubtitleLook.Font.allCases.map(\.rawValue) == ["standard", "serif", "mono", "legible", "rounded", "avenirNext"])
        for font in SubtitleLook.Font.allCases {
            var look = SubtitleLook()
            look.font = font
            let decoded = try JSONDecoder().decode(SubtitleLook.self, from: JSONEncoder().encode(look))
            #expect(decoded.font == font)
        }
    }

    @Test func wordsAppearInOrderWithPausesAndATail() {
        let words = SubtitleReveal.estimate("Run, now.\nWhere?", duration: 3, by: .word)
        #expect(words.map(\.offset) == [0, 5, 10])
        #expect(words.map(\.length) == [4, 4, 6])
        #expect(words[0].start == 0 && words[1].start > words[0].start && words[2].start > words[1].start)
        #expect(words[2].start < 2.7)
        #expect(abs(SubtitleReveal.visibility(of: words[1], at: words[1].start + SubtitleReveal.fade / 2) - 0.5) < 1e-9)
    }

    @Test func linesAppearWholeAndOffMeansNoReveal() {
        let lines = SubtitleReveal.estimate("One two\nthree", duration: 2, by: .line)
        #expect(lines[0].start == lines[1].start && lines[2].start > lines[1].start)
        #expect(SubtitleReveal.estimate("One two", duration: 2, by: .off).isEmpty)
        #expect(SubtitleReveal.estimate("東京へ", duration: 1, by: .word).count == 3)
    }

    @Test func measuredWordsTakeSpeechDocksTimesOnlyForTheSameWords() throws {
        let words = try #require(SubtitleReveal.measured("Run, now.\nWhere?", starts: [0.1, 0.6, 1.4], by: .word))
        #expect(words.map(\.offset) == [0, 5, 10] && words.map(\.start) == [0.1, 0.6, 1.4])
        #expect(SubtitleReveal.measured("One two\nthree", starts: [0.2, 0.5, 1.1], by: .line)?.map(\.start) == [0.2, 0.2, 1.1])
        #expect(SubtitleReveal.measured("Run, now.", starts: [0.1], by: .word) == nil)
        // Five syllables a second: "Hello" is two, "there." one and a full stop's pause.
        #expect(abs(SubtitleReveal.spoken("Hello there.") - (2.25 + 1.25 + 1) / 5) < 1e-9)
    }
}
